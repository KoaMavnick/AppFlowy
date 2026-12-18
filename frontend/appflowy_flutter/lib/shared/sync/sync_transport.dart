import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/sync_merge.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:http/http.dart' as http;

class SyncTransportException implements Exception {
  SyncTransportException(
    this.message, {
    this.statusCode = 0,
    this.isOffline = false,
    this.isQuotaExceeded = false,
    this.isUnauthorized = false,
  });

  final String message;
  final int statusCode;
  final bool isOffline;
  final bool isQuotaExceeded;
  final bool isUnauthorized;

  @override
  String toString() => 'SyncTransportException($statusCode): $message';
}

class SyncHeadMetadata {
  const SyncHeadMetadata({
    this.latestHlc = '',
    this.changeCount = 0,
    this.countsByType = const {},
    this.updatedAtMs = 0,
    this.lastDeviceId = '',
  });

  factory SyncHeadMetadata.fromJson(Map<String, dynamic> json) {
    final rawCounts = json['countsByType'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        if (k != null && v is num) counts[k.toString()] = v.toInt();
      });
    }
    return SyncHeadMetadata(
      latestHlc: (json['latestHlc'] ?? '').toString(),
      changeCount: (json['changeCount'] as num?)?.toInt() ?? 0,
      countsByType: counts,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      lastDeviceId: (json['lastDeviceId'] ?? '').toString(),
    );
  }

  final String latestHlc;
  final int changeCount;
  final Map<String, int> countsByType;
  final int updatedAtMs;
  final String lastDeviceId;

  Map<String, dynamic> toJson() => {
        'latestHlc': latestHlc,
        'changeCount': changeCount,
        'countsByType': countsByType,
        'updatedAtMs': updatedAtMs,
        'lastDeviceId': lastDeviceId,
      };
}

class SyncChangePage {
  const SyncChangePage({
    required this.changes,
    this.nextAfterHlc = '',
    this.hasMore = false,
  });

  final List<SyncChangeRecord> changes;
  final String nextAfterHlc;
  final bool hasMore;
}

abstract class SyncCloudTransport {
  Future<SyncHeadMetadata?> fetchHead({
    required String uid,
    required String idToken,
  });

  Future<SyncChangePage> fetchChangesAfter({
    required String uid,
    required String idToken,
    required String afterHlc,
    int limit = 100,
  });

  Future<void> pushChangeBatch({
    required String uid,
    required String idToken,
    required List<SyncChangeRecord> batch,
    required SyncHeadMetadata nextHead,
    SyncDeviceInfo? currentDevice,
  });

  Future<List<SyncDeviceInfo>> listDevices({
    required String uid,
    required String idToken,
    String? currentDeviceId,
  });

  Future<void> upsertDevice({
    required String uid,
    required String idToken,
    required SyncDeviceInfo device,
  });

  Future<void> removeDevice({
    required String uid,
    required String idToken,
    required String deviceId,
  });
}

/// Firestore REST v1 transport using single-doc `sync_meta/head` cursor check,
/// `runQuery` ordered incremental change log (`users/{uid}/sync_changes`), and
/// batched `:commit` writes with gzip compression & chunk splitting.
class FirestoreSyncTransport implements SyncCloudTransport {
  FirestoreSyncTransport({
    required this.projectId,
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final String projectId;
  final http.Client Function() _clientFactory;

  String get _dbBase =>
      'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents';

  String get _commitUrl =>
      'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents:commit';

  String _docName(String relativePath) =>
      'projects/$projectId/databases/(default)/documents/$relativePath';

  static String _extractFirestoreErrorMessage(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return '';
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic>) {
          final errStatus = (err['status'] ?? '').toString().trim();
          final msg = (err['message'] ?? '').toString().trim();
          if (errStatus.isNotEmpty && msg.isNotEmpty) {
            return '$errStatus: $msg';
          }
          if (msg.isNotEmpty) return msg;
          if (errStatus.isNotEmpty) return errStatus;
        }
      }
    } catch (_) {}
    return trimmed.length > 160 ? trimmed.substring(0, 160) : trimmed;
  }

  Never _throwHttpError(int status, String body) {
    if (status == 429) {
      throw SyncTransportException(
        'Cloud sync quota temporarily reached. Local edits are queued safely and will retry.',
        statusCode: status,
        isQuotaExceeded: true,
      );
    }
    if (status == 401) {
      final detail = _extractFirestoreErrorMessage(body);
      throw SyncTransportException(
        detail.isNotEmpty
            ? 'Cloud sync session expired (401: $detail). Please re-verify sign-in.'
            : 'Cloud sync session expired (401). Please re-verify sign-in.',
        statusCode: status,
        isUnauthorized: true,
      );
    }
    if (status == 403) {
      final detail = _extractFirestoreErrorMessage(body);
      throw SyncTransportException(
        detail.isNotEmpty
            ? 'Cloud sync permission denied (403: $detail). Re-verify sign-in or ensure account approval and latest Firestore rules are deployed.'
            : 'Cloud sync permission denied (403). Re-verify sign-in or ensure account approval and latest Firestore rules are deployed.',
        statusCode: status,
        isUnauthorized: true,
      );
    }
    throw SyncTransportException(
      'Cloud sync HTTP $status: ${body.length > 200 ? body.substring(0, 200) : body}',
      statusCode: status,
    );
  }

  @override
  Future<SyncHeadMetadata?> fetchHead({
    required String uid,
    required String idToken,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$_dbBase/users/$uid/sync_meta/head');
      final res = await client
          .get(uri, headers: {'Authorization': 'Bearer $idToken'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwHttpError(res.statusCode, res.body);
      }
      final doc = jsonDecode(res.body) as Map<String, dynamic>;
      final fields = _decodeFields(doc['fields'] as Map<String, dynamic>?);
      return SyncHeadMetadata.fromJson(fields);
    } on TimeoutException {
      throw SyncTransportException(
        'Cloud sync timed out reaching Firestore.',
        isOffline: true,
      );
    } on SocketException catch (e) {
      throw SyncTransportException(
        'Network unavailable (${e.message}).',
        isOffline: true,
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<SyncChangePage> fetchChangesAfter({
    required String uid,
    required String idToken,
    required String afterHlc,
    int limit = 100,
  }) async {
    final client = _clientFactory();
    try {
      final parentUrl = Uri.parse('$_dbBase/users/$uid:runQuery');
      final query = <String, dynamic>{
        'structuredQuery': {
          'from': [
            {'collectionId': 'sync_changes'},
          ],
          if (afterHlc.isNotEmpty)
            'where': {
              'fieldFilter': {
                'field': {'fieldPath': 'hlc'},
                'op': 'GREATER_THAN',
                'value': {'stringValue': afterHlc},
              },
            },
          'orderBy': [
            {
              'field': {'fieldPath': 'hlc'},
              'direction': 'ASCENDING',
            },
          ],
          'limit': limit,
        },
      };

      final res = await client
          .post(
            parentUrl,
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(query),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwHttpError(res.statusCode, res.body);
      }

      final rows = jsonDecode(res.body);
      final changes = <SyncChangeRecord>[];
      if (rows is List) {
        for (final row in rows) {
          if (row is Map<String, dynamic> && row['document'] is Map) {
            final doc = (row['document'] as Map).cast<String, dynamic>();
            final fields =
                _decodeFields(doc['fields'] as Map<String, dynamic>?);
            if (fields.isNotEmpty) {
              changes.add(SyncChangeRecord.fromJson(fields));
            }
          }
        }
      }

      final nextCursor = changes.isNotEmpty ? changes.last.hlc : afterHlc;
      return SyncChangePage(
        changes: changes,
        nextAfterHlc: nextCursor,
        hasMore: changes.length >= limit,
      );
    } on TimeoutException {
      throw SyncTransportException(
        'Timed out reading cloud change log.',
        isOffline: true,
      );
    } on SocketException catch (e) {
      throw SyncTransportException(
        'Network unavailable (${e.message}).',
        isOffline: true,
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<void> pushChangeBatch({
    required String uid,
    required String idToken,
    required List<SyncChangeRecord> batch,
    required SyncHeadMetadata nextHead,
    SyncDeviceInfo? currentDevice,
  }) async {
    if (batch.isEmpty) return;
    final wireRecords = <SyncChangeRecord>[];
    for (final rec in batch) {
      final packed = SyncMergeEngine.packPayloadForWire(rec);
      wireRecords.addAll(SyncMergeEngine.splitIntoChunks(packed));
    }

    // Keep Firestore :commit batches bounded cleanly (<= 25 writes/request)
    const maxOpsPerCommit = 25;
    final client = _clientFactory();
    try {
      for (var i = 0; i < wireRecords.length; i += maxOpsPerCommit) {
        final end = (i + maxOpsPerCommit) > wireRecords.length
            ? wireRecords.length
            : (i + maxOpsPerCommit);
        final slice = wireRecords.sublist(i, end);
        final writes = <Map<String, dynamic>>[];

        for (final rec in slice) {
          final jsonMap = rec.toJson()
            ..remove('retryCount')
            ..remove('nextRetryMs')
            ..['uid'] = uid
            ..['updatedAt'] = rec.createdAtMs > 0
                ? rec.createdAtMs
                : DateTime.now().millisecondsSinceEpoch;
          writes.add({
            'update': {
              'name': _docName('users/$uid/sync_changes/${rec.changeId}'),
              'fields': _encodeFields(jsonMap),
            },
          });
        }

        if (end == wireRecords.length) {
          final headMap = nextHead.toJson()..['uid'] = uid;
          writes.add({
            'update': {
              'name': _docName('users/$uid/sync_meta/head'),
              'fields': _encodeFields(headMap),
            },
          });
          if (currentDevice != null) {
            final devMap = currentDevice.toJson()..['uid'] = uid;
            writes.add({
              'update': {
                'name': _docName('users/$uid/devices/${currentDevice.deviceId}'),
                'fields': _encodeFields(devMap),
              },
            });
          }
        }

        final res = await client
            .post(
              Uri.parse(_commitUrl),
              headers: {
                'Authorization': 'Bearer $idToken',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'writes': writes}),
            )
            .timeout(const Duration(seconds: 20));

        if (res.statusCode < 200 || res.statusCode >= 300) {
          _throwHttpError(res.statusCode, res.body);
        }
      }
    } on TimeoutException {
      throw SyncTransportException(
        'Timed out uploading changes to Firestore.',
        isOffline: true,
      );
    } on SocketException catch (e) {
      throw SyncTransportException(
        'Network unavailable (${e.message}).',
        isOffline: true,
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<List<SyncDeviceInfo>> listDevices({
    required String uid,
    required String idToken,
    String? currentDeviceId,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$_dbBase/users/$uid/devices?pageSize=50');
      final res = await client
          .get(uri, headers: {'Authorization': 'Bearer $idToken'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 404) return const [];
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwHttpError(res.statusCode, res.body);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final docs = (body['documents'] as List?) ?? const [];
      return docs
          .whereType<Map<String, dynamic>>()
          .map((d) => _decodeFields(d['fields'] as Map<String, dynamic>?))
          .where((m) => (m['deviceId'] ?? '').toString().isNotEmpty)
          .map(
            (m) => SyncDeviceInfo.fromJson(
              m,
              currentDeviceId: currentDeviceId,
            ),
          )
          .toList()
        ..sort((a, b) => b.lastSeenMs.compareTo(a.lastSeenMs));
    } finally {
      client.close();
    }
  }

  @override
  Future<void> upsertDevice({
    required String uid,
    required String idToken,
    required SyncDeviceInfo device,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$_dbBase/users/$uid/devices/${device.deviceId}');
      final devMap = device.toJson()..['uid'] = uid;
      final res = await client
          .patch(
            uri,
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'fields': _encodeFields(devMap)}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwHttpError(res.statusCode, res.body);
      }
    } finally {
      client.close();
    }
  }

  @override
  Future<void> removeDevice({
    required String uid,
    required String idToken,
    required String deviceId,
  }) async {
    final client = _clientFactory();
    try {
      final uri = Uri.parse('$_dbBase/users/$uid/devices/$deviceId');
      final res = await client
          .delete(uri, headers: {'Authorization': 'Bearer $idToken'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 404 && (res.statusCode < 200 || res.statusCode >= 300)) {
        _throwHttpError(res.statusCode, res.body);
      }
    } finally {
      client.close();
    }
  }

  static Map<String, dynamic> _encodeFields(Map<String, dynamic> raw) {
    final out = <String, dynamic>{};
    raw.forEach((k, v) {
      if (v != null) {
        out[k] = _encodeValue(v);
      }
    });
    return out;
  }

  static Map<String, dynamic> _encodeValue(Object? v) {
    if (v == null) return {'nullValue': null};
    if (v is bool) return {'booleanValue': v};
    if (v is int) return {'integerValue': '$v'};
    if (v is double) return {'doubleValue': v};
    if (v is String) return {'stringValue': v};
    if (v is List) {
      return {
        'arrayValue': {
          'values': v.map(_encodeValue).toList(),
        },
      };
    }
    if (v is Map) {
      final fields = <String, dynamic>{};
      v.forEach((k, val) {
        if (k != null && val != null) {
          fields[k.toString()] = _encodeValue(val);
        }
      });
      return {
        'mapValue': {'fields': fields},
      };
    }
    return {'stringValue': v.toString()};
  }

  static Map<String, dynamic> _decodeFields(Map<String, dynamic>? raw) {
    if (raw == null) return <String, dynamic>{};
    final out = <String, dynamic>{};
    raw.forEach((k, v) {
      if (v is Map<String, dynamic>) {
        out[k] = _decodeValue(v);
      }
    });
    return out;
  }

  static dynamic _decodeValue(Map<String, dynamic> v) {
    if (v.containsKey('stringValue')) return v['stringValue'];
    if (v.containsKey('booleanValue')) return v['booleanValue'] == true;
    if (v.containsKey('integerValue')) {
      return int.tryParse(v['integerValue'].toString()) ?? 0;
    }
    if (v.containsKey('doubleValue')) {
      return (v['doubleValue'] as num?)?.toDouble() ?? 0.0;
    }
    if (v.containsKey('mapValue')) {
      final mv = (v['mapValue'] as Map?)?.cast<String, dynamic>();
      return _decodeFields(
        (mv?['fields'] as Map?)?.cast<String, dynamic>(),
      );
    }
    if (v.containsKey('arrayValue')) {
      final av = (v['arrayValue'] as Map?)?.cast<String, dynamic>();
      final vals = (av?['values'] as List?) ?? const [];
      return vals
          .whereType<Map>()
          .map((e) => _decodeValue(e.cast<String, dynamic>()))
          .toList();
    }
    return null;
  }
}

/// Deterministic in-memory Firestore-compatible cloud transport for automated
/// multi-device, offline, crash-recovery, tombstone, clock-skew & soak tests.
class InMemorySyncTransport implements SyncCloudTransport {
  final Map<String, Map<String, SyncChangeRecord>> _changesByUser = {};
  final Map<String, SyncHeadMetadata> _headByUser = {};
  final Map<String, Map<String, SyncDeviceInfo>> _devicesByUser = {};
  final StreamController<String> headChangeController =
      StreamController<String>.broadcast();

  bool simulateOffline = false;
  bool failNextPushAfterCommit = false;
  int failNextNRequests = 0;
  int totalReads = 0;
  int totalWrites = 0;

  void _checkFaults() {
    if (simulateOffline) {
      throw SyncTransportException('Simulated offline state', isOffline: true);
    }
    if (failNextNRequests > 0) {
      failNextNRequests--;
      throw SyncTransportException(
        'Simulated transient network failure',
        isOffline: true,
      );
    }
  }

  List<SyncChangeRecord> rawChangesForUser(String uid) {
    final map = _changesByUser[uid] ?? const {};
    final list = map.values.toList()
      ..sort(
        (a, b) => HlcTimestamp.parseOrZero(a.hlc)
            .compareTo(HlcTimestamp.parseOrZero(b.hlc)),
      );
    return list;
  }

  @override
  Future<SyncHeadMetadata?> fetchHead({
    required String uid,
    required String idToken,
  }) async {
    _checkFaults();
    totalReads++;
    return _headByUser[uid];
  }

  @override
  Future<SyncChangePage> fetchChangesAfter({
    required String uid,
    required String idToken,
    required String afterHlc,
    int limit = 100,
  }) async {
    _checkFaults();
    final all = rawChangesForUser(uid);
    final after = afterHlc.isEmpty ? null : HlcTimestamp.tryParse(afterHlc);
    final filtered = after == null
        ? all
        : all.where((c) => HlcTimestamp.parseOrZero(c.hlc) > after).toList();
    final page = filtered.take(limit).toList();
    totalReads += page.isEmpty ? 1 : page.length;
    return SyncChangePage(
      changes: page,
      nextAfterHlc: page.isNotEmpty ? page.last.hlc : afterHlc,
      hasMore: filtered.length > limit,
    );
  }

  @override
  Future<void> pushChangeBatch({
    required String uid,
    required String idToken,
    required List<SyncChangeRecord> batch,
    required SyncHeadMetadata nextHead,
    SyncDeviceInfo? currentDevice,
  }) async {
    _checkFaults();
    final userMap = _changesByUser.putIfAbsent(uid, () => {});
    for (final rec in batch) {
      final packed = SyncMergeEngine.packPayloadForWire(rec);
      for (final chunk in SyncMergeEngine.splitIntoChunks(packed)) {
        userMap[chunk.changeId] = chunk;
        totalWrites++;
      }
    }
    final cur = _headByUser[uid];
    if (cur == null ||
        HlcTimestamp.parseOrZero(nextHead.latestHlc) >=
            HlcTimestamp.parseOrZero(cur.latestHlc)) {
      _headByUser[uid] = nextHead;
      totalWrites++;
    }
    if (currentDevice != null) {
      _devicesByUser.putIfAbsent(uid, () => {})[currentDevice.deviceId] =
          currentDevice;
      totalWrites++;
    }
    headChangeController.add(uid);
    if (failNextPushAfterCommit) {
      failNextPushAfterCommit = false;
      throw SyncTransportException(
        'Simulated crash right after server commit before client ACK',
        isOffline: true,
      );
    }
  }

  @override
  Future<List<SyncDeviceInfo>> listDevices({
    required String uid,
    required String idToken,
    String? currentDeviceId,
  }) async {
    _checkFaults();
    totalReads++;
    return (_devicesByUser[uid]?.values ?? const <SyncDeviceInfo>[])
        .map(
          (d) => SyncDeviceInfo(
            deviceId: d.deviceId,
            name: d.name,
            platform: d.platform,
            lastSeenMs: d.lastSeenMs,
            appVersion: d.appVersion,
            fcmToken: d.fcmToken,
            isCurrent: currentDeviceId != null && d.deviceId == currentDeviceId,
          ),
        )
        .toList();
  }

  @override
  Future<void> upsertDevice({
    required String uid,
    required String idToken,
    required SyncDeviceInfo device,
  }) async {
    _checkFaults();
    _devicesByUser.putIfAbsent(uid, () => {})[device.deviceId] = device;
    totalWrites++;
  }

  @override
  Future<void> removeDevice({
    required String uid,
    required String idToken,
    required String deviceId,
  }) async {
    _checkFaults();
    _devicesByUser[uid]?.remove(deviceId);
    totalWrites++;
  }

  void dispose() {
    headChangeController.close();
  }
}
