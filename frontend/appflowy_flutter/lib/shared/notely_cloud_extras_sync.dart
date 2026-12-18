import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum NotelySyncState {
  offline,
  synced,
  syncing,
}

/// Real-time Firestore cloud sync for Notely's Flutter-side offline stores
/// (`WritingProject`s, Habits, Global Tasks) complementing Rust's
/// `firebase_sync.rs` CRDT document/folder engine.
class NotelyCloudExtrasSync {
  NotelyCloudExtrasSync._();

  static final NotelyCloudExtrasSync instance = NotelyCloudExtrasSync._();

  // Firestore reserves IDs matching `__.*__` (HTTP 400 INVALID_ARGUMENT).
  static const String _collabId = 'notely_workspace_extras_v1';
  @visibleForTesting
  static String get collabDocumentId => _collabId;
  static const String _deviceIdKey = 'notely_extras_sync_device_id';
  static const String _projectsKey = 'notely_writing_projects_v1';
  static const String _habitsKey = 'notely_habits_v1';
  static const String _tasksKey = 'notely_global_tasks_v1';

  final ValueNotifier<NotelySyncState> statusNotifier =
      ValueNotifier<NotelySyncState>(NotelySyncState.offline);

  Timer? _pollTimer;
  Timer? _debounceTimer;
  bool _running = false;
  bool _syncInFlight = false;
  int _lastRemoteTs = 0;
  int _lastPushedHash = 0;
  String? _deviceId;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _ensureDeviceId();
    unawaited(syncNow());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => unawaited(syncNow()),
    );
  }

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _running = false;
  }

  void notifyLocalChange() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(syncNow()),
    );
  }

  Future<String> _ensureDeviceId() async {
    if (_deviceId != null) return _deviceId!;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_deviceIdKey);
    if (id == null || id.isEmpty) {
      id = '${Platform.operatingSystem}_${DateTime.now().microsecondsSinceEpoch}';
      await prefs.setString(_deviceIdKey, id);
    }
    _deviceId = id;
    return id;
  }

  Future<void> syncNow({http.Client? clientOverride}) async {
    if (_syncInFlight) return;
    final AuthService auth;
    try {
      auth = getIt<AuthService>();
    } catch (_) {
      return;
    }
    if (auth is! FirebaseAuthService) {
      statusNotifier.value = NotelySyncState.offline;
      return;
    }

    final session = await auth.readSavedSession();
    if (session == null || !session.isValid) {
      statusNotifier.value = NotelySyncState.offline;
      return;
    }

    _syncInFlight = true;
    statusNotifier.value = NotelySyncState.syncing;
    final client = clientOverride ?? http.Client();
    final ownsClient = clientOverride == null;

    try {
      final deviceId = await _ensureDeviceId();
      final docUrl = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/${auth.readProjectId()}/databases/(default)/documents/users/${session.uid}/collabs/$_collabId',
      );

      // 1. Pull remote extras if newer
      final getRes = await client
          .get(
            docUrl,
            headers: {'Authorization': 'Bearer ${session.idToken}'},
          )
          .timeout(const Duration(seconds: 12));

      if (getRes.statusCode >= 200 && getRes.statusCode < 300) {
        final decoded = jsonDecode(getRes.body) as Map<String, dynamic>;
        final fields = decoded['fields'] as Map<String, dynamic>? ?? const {};
        final remoteDevice =
            (fields['deviceId']?['stringValue'] ?? '').toString();
        final remoteTs = int.tryParse(
              (fields['updatedAt']?['integerValue'] ?? '0').toString(),
            ) ??
            0;
        final b64 =
            (fields['encodedCollab']?['stringValue'] ?? '').toString();

        if (b64.isNotEmpty &&
            remoteDevice != deviceId &&
            remoteTs > _lastRemoteTs) {
          final jsonStr = utf8.decode(base64Decode(b64));
          final payload = jsonDecode(jsonStr) as Map<String, dynamic>;
          await _mergeRemotePayload(payload);
          _lastRemoteTs = remoteTs;
        }
      } else if (getRes.statusCode != 404) {
        statusNotifier.value = NotelySyncState.offline;
        return;
      }

      // 2. Push merged local payload if changed
      final localJson = await _buildLocalPayloadJson();
      final localHash = localJson.hashCode;
      if (localHash != _lastPushedHash) {
        final b64 = base64Encode(utf8.encode(localJson));
        if (b64.length <= 900000) {
          final now = DateTime.now().millisecondsSinceEpoch;
          final patchRes = await client
              .patch(
                docUrl,
                headers: {
                  'Authorization': 'Bearer ${session.idToken}',
                  'Content-Type': 'application/json',
                },
                body: jsonEncode({
                  'fields': {
                    'objectId': {'stringValue': _collabId},
                    'collabType': {'stringValue': 'NotelyExtras'},
                    'encodedCollab': {'stringValue': b64},
                    'updatedAt': {'integerValue': '$now'},
                    'deviceId': {'stringValue': deviceId},
                    'workspaceId': {'stringValue': 'extras'},
                  },
                }),
              )
              .timeout(const Duration(seconds: 12));
          if (patchRes.statusCode >= 200 && patchRes.statusCode < 300) {
            _lastPushedHash = localHash;
          } else {
            statusNotifier.value = NotelySyncState.offline;
            return;
          }
        }
      }

      statusNotifier.value = NotelySyncState.synced;
    } catch (_) {
      statusNotifier.value = NotelySyncState.offline;
    } finally {
      _syncInFlight = false;
      if (ownsClient) {
        client.close();
      }
    }
  }

  Future<String> _buildLocalPayloadJson() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> vaultPayload = const {};
    try {
      vaultPayload =
          await SecurityVaultService.instance.exportSyncedVaultState();
    } catch (_) {}
    return jsonEncode({
      'projects': prefs.getString(_projectsKey) ?? '[]',
      'habits': prefs.getString(_habitsKey) ?? '[]',
      'tasks': prefs.getString(_tasksKey) ?? '[]',
      if ((vaultPayload['views'] as Map?)?.isNotEmpty == true)
        'vault': vaultPayload,
    });
  }

  Future<void> _mergeRemotePayload(Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    var projectsChanged = false;

    final remoteVault = payload['vault'];
    if (remoteVault is Map<String, dynamic>) {
      try {
        await SecurityVaultService.instance.importSyncedVaultState(remoteVault);
      } catch (_) {}
    }

    final remoteProjectsRaw = (payload['projects'] ?? '').toString();
    if (remoteProjectsRaw.isNotEmpty) {
      final merged = mergeProjectsJson(
        localRaw: prefs.getString(_projectsKey) ?? '[]',
        remoteRaw: remoteProjectsRaw,
      );
      if (merged != null) {
        await prefs.setString(_projectsKey, merged);
        projectsChanged = true;
      }
    }

    final remoteHabitsRaw = (payload['habits'] ?? '').toString();
    if (remoteHabitsRaw.isNotEmpty &&
        (prefs.getString(_habitsKey) ?? '').isEmpty) {
      await prefs.setString(_habitsKey, remoteHabitsRaw);
    }

    final remoteTasksRaw = (payload['tasks'] ?? '').toString();
    if (remoteTasksRaw.isNotEmpty) {
      final mergedTasks = mergeJsonListById(
        localRaw: prefs.getString(_tasksKey) ?? '[]',
        remoteRaw: remoteTasksRaw,
      );
      if (mergedTasks != null) {
        await prefs.setString(_tasksKey, mergedTasks);
      }
    }

    if (projectsChanged) {
      await WritingProjectStore.instance.reloadFromPrefs();
    }
  }

  /// Pure helper to merge serialized `WritingProject` arrays by project ID,
  /// keeping whichever revision has the newer `updatedAt` timestamp (or merging missing projects).
  @visibleForTesting
  static String? mergeProjectsJson({
    required String localRaw,
    required String remoteRaw,
  }) {
    try {
      final localList = (jsonDecode(localRaw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(WritingProject.fromJson)
          .toList();
      final remoteList = (jsonDecode(remoteRaw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(WritingProject.fromJson)
          .toList();

      final byId = <String, WritingProject>{
        for (final p in localList)
          if (p.id.isNotEmpty) p.id: p,
      };
      var changed = false;

      for (final rp in remoteList) {
        if (rp.id.isEmpty) continue;
        final lp = byId[rp.id];
        if (lp == null) {
          byId[rp.id] = rp;
          changed = true;
        } else {
          final rTs = _projectTimestampMs(rp);
          final lTs = _projectTimestampMs(lp);
          if (rTs > lTs) {
            byId[rp.id] = rp;
            changed = true;
          }
        }
      }

      if (!changed) return null;
      return jsonEncode(byId.values.map((p) => p.toJson()).toList());
    } catch (_) {
      return null;
    }
  }

  static int _projectTimestampMs(WritingProject p) {
    int maxMs = DateTime.tryParse(p.lastWrittenDate)?.millisecondsSinceEpoch ?? 0;
    for (final doc in p.documents) {
      final dt = DateTime.tryParse(doc.updatedAtIso)?.millisecondsSinceEpoch ?? 0;
      if (dt > maxMs) maxMs = dt;
    }
    for (final log in p.writingHistory) {
      final dt = DateTime.tryParse(log.dateKey)?.millisecondsSinceEpoch ?? 0;
      if (dt > maxMs) maxMs = dt;
    }
    return maxMs;
  }

  @visibleForTesting
  static String? mergeJsonListById({
    required String localRaw,
    required String remoteRaw,
  }) {
    try {
      final localList = (jsonDecode(localRaw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
      final remoteList = (jsonDecode(remoteRaw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
      final byId = <String, Map<String, dynamic>>{};
      for (final item in localList) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty) byId[id] = item;
      }
      var changed = false;
      for (final item in remoteList) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty && !byId.containsKey(id)) {
          byId[id] = item;
          changed = true;
        }
      }
      if (!changed) return null;
      return jsonEncode(byId.values.toList());
    } catch (_) {
      return null;
    }
  }
}
