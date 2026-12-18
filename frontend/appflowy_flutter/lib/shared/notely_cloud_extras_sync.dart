import 'dart:async';
import 'dart:convert';

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/shared/sync/sync_engine.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

enum NotelySyncState {
  offline,
  synced,
  syncing,
}

/// Backward-compatible facade forwarding to [NotelySyncEngine].
/// Preserves existing callers (`start()`, `stop()`, `notifyLocalChange()`,
/// `syncNow()`, `statusNotifier`) while routing everything through the durable
/// v2 outbox/inbox/HLC change-feed engine.
class NotelyCloudExtrasSync {
  NotelyCloudExtrasSync._() {
    NotelySyncEngine.instance.statusNotifier.addListener(_mirrorStatus);
  }

  static final NotelyCloudExtrasSync instance = NotelyCloudExtrasSync._();

  // Firestore reserves IDs matching `__.*__` (HTTP 400 INVALID_ARGUMENT).
  static const String _collabId = 'notely_workspace_extras_v1';
  @visibleForTesting
  static String get collabDocumentId => _collabId;

  final ValueNotifier<NotelySyncState> statusNotifier =
      ValueNotifier<NotelySyncState>(NotelySyncState.offline);

  void _mirrorStatus() {
    final kind = NotelySyncEngine.instance.statusNotifier.value.kind;
    statusNotifier.value = switch (kind) {
      SyncStateKind.syncing => NotelySyncState.syncing,
      SyncStateKind.synced => NotelySyncState.synced,
      _ => NotelySyncState.offline,
    };
  }

  Future<void> start() => NotelySyncEngine.instance.start();

  void stop() => NotelySyncEngine.instance.stop();

  void notifyLocalChange() => NotelySyncEngine.instance.notifyLocalChange();

  Future<void> recordLocalDeletion({
    required String itemId,
    required SyncItemType itemType,
  }) =>
      NotelySyncEngine.instance.recordLocalDeletion(
        itemId: itemId,
        itemType: itemType,
      );

  Future<void> syncNow({http.Client? clientOverride}) async {
    await NotelySyncEngine.instance.syncNow(clientOverride: clientOverride);
  }

  /// Legacy compatibility helper preserved for existing tests.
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

  /// Legacy compatibility helper preserved for existing tests.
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
