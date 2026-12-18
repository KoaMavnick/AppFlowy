import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:uuid/uuid.dart';

/// Crash-safe persistent outbox, idempotent inbox, tombstone log, field-HLC
/// registry, conflict store, and automatic pre-sync backup manager.
class SyncJournal {
  SyncJournal({
    required this.uid,
    required this.deviceId,
    Directory? rootDirOverride,
  })  : _rootDirOverride = rootDirOverride,
        clock = HybridLogicalClock(nodeId: deviceId);

  static const int currentSchemaVersion = 2;
  static const int defaultTombstoneTtlMs = 30 * 24 * 3600 * 1000;
  static const int _maxAppliedInboxIds = 20000;
  static const int _maxErrorLog = 60;

  final String uid;
  final String deviceId;
  final Directory? _rootDirOverride;
  final HybridLogicalClock clock;
  final Random _jitterRandom = Random();

  bool _loaded = false;
  String lastAppliedHlc = '';
  String bootstrapPageToken = '';
  bool bootstrapComplete = false;
  bool paused = false;
  bool wifiOnlyMedia = false;
  bool keepInTrayOnClose = true;
  int lastSuccessMs = 0;
  int lastReconcileMs = 0;
  int backupCreatedAtMs = 0;
  int schemaVersion = currentSchemaVersion;

  final List<SyncChangeRecord> _outbox = [];
  final List<String> _appliedChangeIdsOrder = [];
  final Set<String> _appliedChangeIds = <String>{};
  final Map<String, SyncTombstone> _tombstones = {};
  final Map<String, Map<String, String>> _fieldClocks = {};
  final Map<String, String> _lastPushedItemSha = {};
  final List<ConflictCopyRecord> _conflicts = [];
  final List<SyncErrorEntry> _errors = [];
  final Map<String, SyncDeviceInfo> _devices = {};
  final Map<String, Map<int, SyncChangeRecord>> _pendingChunks = {};

  List<SyncChangeRecord> get outbox => List.unmodifiable(_outbox);
  List<ConflictCopyRecord> get conflicts => List.unmodifiable(_conflicts);
  List<SyncErrorEntry> get errors => List.unmodifiable(_errors);
  Map<String, SyncTombstone> get tombstones => Map.unmodifiable(_tombstones);
  Map<String, SyncDeviceInfo> get devices => Map.unmodifiable(_devices);

  Future<Directory> _baseDir() async {
    final root = _rootDirOverride ?? await getApplicationSupportDirectory();
    final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory(p.join(root.path, 'notely_sync_v2', safeUid));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _atomicWriteJson(String fileName, Object data) async {
    final dir = await _baseDir();
    final target = File(p.join(dir.path, fileName));
    final tmp = File(p.join(dir.path, '$fileName.tmp'));
    final encoded = jsonEncode(data);
    await tmp.writeAsString(encoded, flush: true);
    if (await target.exists()) {
      final bak = File(p.join(dir.path, '$fileName.bak'));
      try {
        await target.copy(bak.path);
      } catch (_) {}
    }
    await tmp.rename(target.path);
  }

  Future<dynamic> _readJsonSafe(String fileName) async {
    final dir = await _baseDir();
    for (final candidate in [
      File(p.join(dir.path, fileName)),
      File(p.join(dir.path, '$fileName.bak')),
    ]) {
      if (await candidate.exists()) {
        try {
          final raw = await candidate.readAsString();
          if (raw.trim().isNotEmpty) {
            return jsonDecode(raw);
          }
        } catch (_) {}
      }
    }
    return null;
  }

  Future<void> load() async {
    if (_loaded) return;
    final state = await _readJsonSafe('state.json');
    if (state is Map<String, dynamic>) {
      lastAppliedHlc = (state['lastAppliedHlc'] ?? '').toString();
      bootstrapPageToken = (state['bootstrapPageToken'] ?? '').toString();
      bootstrapComplete = state['bootstrapComplete'] == true;
      paused = state['paused'] == true;
      wifiOnlyMedia = state['wifiOnlyMedia'] == true;
      keepInTrayOnClose = state['keepInTrayOnClose'] != false;
      lastSuccessMs = (state['lastSuccessMs'] as num?)?.toInt() ?? 0;
      lastReconcileMs = (state['lastReconcileMs'] as num?)?.toInt() ?? 0;
      backupCreatedAtMs = (state['backupCreatedAtMs'] as num?)?.toInt() ?? 0;
      schemaVersion =
          (state['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion;
      final savedClock = state['hlc'];
      if (savedClock is Map<String, dynamic>) {
        clock.restore(HlcTimestamp.fromJson(savedClock));
      }
    }

    final outboxRaw = await _readJsonSafe('outbox.json');
    if (outboxRaw is List) {
      for (final entry in outboxRaw) {
        if (entry is Map<String, dynamic>) {
          _outbox.add(SyncChangeRecord.fromJson(entry));
        }
      }
    }

    // Replay WAL records that were written right before an abrupt process kill.
    await _replayOutboxWal();

    final inboxRaw = await _readJsonSafe('applied_inbox.json');
    if (inboxRaw is List) {
      for (final id in inboxRaw) {
        final s = id.toString();
        if (s.isNotEmpty && _appliedChangeIds.add(s)) {
          _appliedChangeIdsOrder.add(s);
        }
      }
    }

    final tombRaw = await _readJsonSafe('tombstones.json');
    if (tombRaw is Map<String, dynamic>) {
      tombRaw.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          _tombstones[k] = SyncTombstone.fromJson(v);
        }
      });
    }

    final fieldRaw = await _readJsonSafe('field_clocks.json');
    if (fieldRaw is Map<String, dynamic>) {
      fieldRaw.forEach((k, v) {
        if (v is Map) {
          final map = <String, String>{};
          v.forEach((fk, fv) {
            if (fk != null && fv != null) map[fk.toString()] = fv.toString();
          });
          _fieldClocks[k] = map;
        }
      });
    }

    final pushedRaw = await _readJsonSafe('pushed_hashes.json');
    if (pushedRaw is Map<String, dynamic>) {
      pushedRaw.forEach((k, v) {
        if (v != null) _lastPushedItemSha[k] = v.toString();
      });
    }

    final confRaw = await _readJsonSafe('conflicts.json');
    if (confRaw is List) {
      for (final item in confRaw) {
        if (item is Map<String, dynamic>) {
          _conflicts.add(ConflictCopyRecord.fromJson(item));
        }
      }
    }

    final errRaw = await _readJsonSafe('errors.json');
    if (errRaw is List) {
      for (final item in errRaw) {
        if (item is Map<String, dynamic>) {
          _errors.add(SyncErrorEntry.fromJson(item));
        }
      }
    }

    final devRaw = await _readJsonSafe('devices.json');
    if (devRaw is Map<String, dynamic>) {
      devRaw.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          _devices[k] = SyncDeviceInfo.fromJson(v, currentDeviceId: deviceId);
        }
      });
    }

    _loaded = true;
  }

  Future<void> _replayOutboxWal() async {
    final dir = await _baseDir();
    final wal = File(p.join(dir.path, 'outbox.wal'));
    if (!await wal.exists()) return;
    final lines = await wal.readAsLines();
    var modified = false;
    final existingIds = _outbox.map((e) => e.changeId).toSet();
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final json = jsonDecode(line) as Map<String, dynamic>;
        final rec = SyncChangeRecord.fromJson(json);
        if (rec.changeId.isNotEmpty && existingIds.add(rec.changeId)) {
          _upsertCoalescedInMemory(rec);
          modified = true;
        }
      } catch (_) {}
    }
    if (modified) {
      await _atomicWriteJson(
        'outbox.json',
        _outbox.map((e) => e.toJson()).toList(),
      );
    }
    try {
      await wal.delete();
    } catch (_) {}
  }

  Future<void> saveState() async {
    await _atomicWriteJson('state.json', {
      'schemaVersion': schemaVersion,
      'lastAppliedHlc': lastAppliedHlc,
      'bootstrapPageToken': bootstrapPageToken,
      'bootstrapComplete': bootstrapComplete,
      'paused': paused,
      'wifiOnlyMedia': wifiOnlyMedia,
      'keepInTrayOnClose': keepInTrayOnClose,
      'lastSuccessMs': lastSuccessMs,
      'lastReconcileMs': lastReconcileMs,
      'backupCreatedAtMs': backupCreatedAtMs,
      'hlc': clock.current.toJson(),
    });
  }

  /// Creates an idempotent, timestamped local backup of SharedPreferences keys
  /// & vault files prior to first v2 sync or manual reset.
  Future<String> ensurePreSyncBackup({
    bool force = false,
    SharedPreferences? prefsOverride,
    Directory? vaultDirOverride,
  }) async {
    if (!force && backupCreatedAtMs > 0) {
      final dir = await _baseDir();
      final existing = await dir
          .list()
          .where((e) => e is Directory && p.basename(e.path).startsWith('backup_'))
          .toList();
      if (existing.isNotEmpty) return existing.last.path;
    }

    final dir = await _baseDir();
    final now = DateTime.now().millisecondsSinceEpoch;
    final backupDir = Directory(p.join(dir.path, 'backup_$now'));
    await backupDir.create(recursive: true);

    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    final dump = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      if (key.startsWith('notely_')) {
        dump[key] = prefs.get(key);
      }
    }
    await File(p.join(backupDir.path, 'prefs_notely.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(dump),
      flush: true,
    );

    if (vaultDirOverride != null && await vaultDirOverride.exists()) {
      final vaultBackup = Directory(p.join(backupDir.path, 'vault'));
      await vaultBackup.create(recursive: true);
      await for (final entity in vaultDirOverride.list()) {
        if (entity is File) {
          await entity.copy(p.join(vaultBackup.path, p.basename(entity.path)));
        }
      }
    }

    backupCreatedAtMs = now;
    await saveState();
    return backupDir.path;
  }

  String computeSha256(Map<String, dynamic> payload) {
    final canonical = _canonicalJson(payload);
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static String _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      final entries = keys
          .map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k])}')
          .join(',');
      return '{$entries}';
    }
    if (value is List) {
      return '[${value.map(_canonicalJson).join(',')}]';
    }
    return jsonEncode(value);
  }

  /// Coalesces rapid local edits to the same `(itemType, itemId)` within the
  /// outbox queue so a burst of keystrokes produces one durable upload.
  Future<SyncChangeRecord> enqueueLocalChange({
    required String itemId,
    required SyncItemType itemType,
    required SyncOp op,
    Map<String, dynamic> payload = const {},
    Map<String, String>? fieldHlc,
    bool forceIfUnchanged = false,
  }) async {
    await load();
    final hash = computeSha256({'op': op.id, 'payload': payload});
    final key = '${itemType.id}:$itemId';
    if (!forceIfUnchanged &&
        op != SyncOp.counterDelta &&
        _lastPushedItemSha[key] == hash &&
        !_outbox.any((e) => e.compositeKey == key)) {
      // Unchanged against last pushed snapshot — skip duplicate work.
      return SyncChangeRecord(
        changeId: '',
        itemId: itemId,
        itemType: itemType,
        op: op,
        hlc: clock.current.encode(),
        deviceId: deviceId,
        sha256: hash,
      );
    }

    final hlc = clock.tick();
    final effectiveFieldHlc = Map<String, String>.from(fieldHlc ?? const {});
    if (op != SyncOp.delete) {
      final existingClocks = _fieldClocks[key] ?? <String, String>{};
      for (final fieldKey in payload.keys) {
        effectiveFieldHlc.putIfAbsent(fieldKey, () => hlc.encode());
        existingClocks[fieldKey] = effectiveFieldHlc[fieldKey]!;
      }
      _fieldClocks[key] = existingClocks;
      _tombstones.remove(key);
    } else {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      _tombstones[key] = SyncTombstone(
        compositeKey: key,
        itemId: itemId,
        itemType: itemType,
        deletedAtHlc: hlc.encode(),
        deletedAtMs: nowMs,
        deviceId: deviceId,
      );
    }

    final record = SyncChangeRecord(
      changeId: '${deviceId}_${hlc.encode()}_${const Uuid().v4().substring(0, 8)}',
      itemId: itemId,
      itemType: itemType,
      op: op,
      hlc: hlc.encode(),
      deviceId: deviceId,
      payload: payload,
      fieldHlc: effectiveFieldHlc,
      sha256: hash,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    // Durable WAL append before mutating in-memory & outbox.json.
    final dir = await _baseDir();
    final wal = File(p.join(dir.path, 'outbox.wal'));
      await wal.writeAsString(
        '${jsonEncode(record.toJson())}\n',
        mode: FileMode.append,
        flush: true,
      );

    _upsertCoalescedInMemory(record);
    await _persistOutboxAndClocks();
    return record;
  }

  void _upsertCoalescedInMemory(SyncChangeRecord next) {
    final idx = _outbox.indexWhere((e) => e.compositeKey == next.compositeKey);
    if (idx >= 0) {
      if (next.op == SyncOp.counterDelta &&
          _outbox[idx].op == SyncOp.counterDelta) {
        // Merge deltas cleanly if two offline increments occurred before push.
        final prevPayload = Map<String, dynamic>.from(_outbox[idx].payload);
        final delta = ((next.payload['delta'] as num?)?.toInt() ?? 0) +
            ((prevPayload['delta'] as num?)?.toInt() ?? 0);
        prevPayload.addAll(next.payload);
        prevPayload['delta'] = delta;
        _outbox[idx] = next.copyWith(payload: prevPayload);
      } else {
        _outbox[idx] = next;
      }
    } else {
      _outbox.add(next);
    }
  }

  Future<void> _persistOutboxAndClocks() async {
    await _atomicWriteJson(
      'outbox.json',
      _outbox.map((e) => e.toJson()).toList(),
    );
    await _atomicWriteJson('field_clocks.json', _fieldClocks);
    await _atomicWriteJson(
      'tombstones.json',
      _tombstones.map((k, v) => MapEntry(k, v.toJson())),
    );
    await saveState();
    final dir = await _baseDir();
    final wal = File(p.join(dir.path, 'outbox.wal'));
    if (await wal.exists()) {
      await wal.delete();
    }
  }

  List<SyncChangeRecord> readyOutboxBatch({
    int limit = 25,
    bool ignoreBackoff = false,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final ready = <SyncChangeRecord>[];
    for (final rec in _outbox) {
      if (ignoreBackoff || rec.nextRetryMs <= now) {
        ready.add(rec);
        if (ready.length >= limit) break;
      }
    }
    return ready;
  }

  Future<void> markOutboxAcked(List<SyncChangeRecord> pushed) async {
    if (pushed.isEmpty) return;
    final ackIds = pushed.map((e) => e.changeId).toSet();
    for (final rec in pushed) {
      _lastPushedItemSha[rec.compositeKey] = rec.sha256;
    }
    _outbox.removeWhere((e) => ackIds.contains(e.changeId));
    lastSuccessMs = DateTime.now().millisecondsSinceEpoch;
    await _atomicWriteJson(
      'outbox.json',
      _outbox.map((e) => e.toJson()).toList(),
    );
    await _atomicWriteJson('pushed_hashes.json', _lastPushedItemSha);
    await saveState();
  }

  Future<void> scheduleOutboxRetry(
    List<SyncChangeRecord> failed,
    String errorMessage, {
    int? nowMs,
  }) async {
    if (failed.isEmpty) return;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final failedIds = failed.map((e) => e.changeId).toSet();
    for (var i = 0; i < _outbox.length; i++) {
      final item = _outbox[i];
      if (!failedIds.contains(item.changeId)) continue;
      final retries = item.retryCount + 1;
      final baseMs = min(300000, 1500 * (1 << min(retries, 8)));
      final jitterMs = _jitterRandom.nextInt(max(250, baseMs ~/ 4));
      _outbox[i] = item.copyWith(
        retryCount: retries,
        nextRetryMs: now + baseMs + jitterMs,
      );
    }
    await recordError(errorMessage, code: 'outbox_retry');
    await _atomicWriteJson(
      'outbox.json',
      _outbox.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> markSyncedHash(
    String compositeKey,
    SyncOp op,
    Map<String, dynamic> payload,
  ) async {
    _lastPushedItemSha[compositeKey] =
        computeSha256({'op': op.id, 'payload': payload});
    await _atomicWriteJson('pushed_hashes.json', _lastPushedItemSha);
  }

  Future<void> clearSyncedHash(String compositeKey) async {
    if (_lastPushedItemSha.remove(compositeKey) != null) {
      await _atomicWriteJson('pushed_hashes.json', _lastPushedItemSha);
    }
  }

  bool isAlreadyApplied(String changeId) =>
      changeId.isNotEmpty && _appliedChangeIds.contains(changeId);

  bool isTombstonedAt(String compositeKey, String itemHlc) {
    final tomb = _tombstones[compositeKey];
    if (tomb == null) return false;
    final tombHlc = HlcTimestamp.parseOrZero(tomb.deletedAtHlc);
    final incomingHlc = HlcTimestamp.parseOrZero(itemHlc);
    return incomingHlc <= tombHlc;
  }

  Map<String, String> fieldClocksFor(String compositeKey) =>
      Map<String, String>.from(_fieldClocks[compositeKey] ?? const {});

  Future<void> setFieldClocks(
    String compositeKey,
    Map<String, String> clocks,
  ) async {
    _fieldClocks[compositeKey] = Map<String, String>.from(clocks);
    await _atomicWriteJson('field_clocks.json', _fieldClocks);
  }

  Future<void> recordAppliedChange(SyncChangeRecord rec) async {
    final remoteHlc = HlcTimestamp.tryParse(rec.hlc);
    if (remoteHlc != null) {
      clock.receive(remoteHlc);
      final curCursor = HlcTimestamp.tryParse(lastAppliedHlc);
      if (curCursor == null || remoteHlc > curCursor) {
        lastAppliedHlc = remoteHlc.encode();
      }
    }
    if (rec.changeId.isNotEmpty && _appliedChangeIds.add(rec.changeId)) {
      _appliedChangeIdsOrder.add(rec.changeId);
      while (_appliedChangeIdsOrder.length > _maxAppliedInboxIds) {
        final oldest = _appliedChangeIdsOrder.removeAt(0);
        _appliedChangeIds.remove(oldest);
      }
    }
    if (rec.op == SyncOp.delete) {
      final tomb = SyncTombstone(
        compositeKey: rec.compositeKey,
        itemId: rec.itemId,
        itemType: rec.itemType,
        deletedAtHlc: rec.hlc,
        deletedAtMs: rec.createdAtMs > 0
            ? rec.createdAtMs
            : DateTime.now().millisecondsSinceEpoch,
        deviceId: rec.deviceId,
      );
      final prev = _tombstones[rec.compositeKey];
      if (prev == null ||
          HlcTimestamp.parseOrZero(tomb.deletedAtHlc) >=
              HlcTimestamp.parseOrZero(prev.deletedAtHlc)) {
        _tombstones[rec.compositeKey] = tomb;
      }
    }
  }

  /// Accumulates multi-chunk compressed records cleanly before applying.
  SyncChangeRecord? acceptChunkAndReassemble(SyncChangeRecord rec) {
    if (rec.chunkCount <= 1 || rec.chunkGroupId == null) {
      return rec;
    }
    final group =
        _pendingChunks.putIfAbsent(rec.chunkGroupId!, () => <int, SyncChangeRecord>{});
    group[rec.chunkIndex] = rec;
    if (group.length < rec.chunkCount) {
      return null;
    }
    final buffer = StringBuffer();
    for (var i = 0; i < rec.chunkCount; i++) {
      final part = group[i];
      if (part == null) return null;
      buffer.write(part.compressedB64 ?? '');
    }
    _pendingChunks.remove(rec.chunkGroupId);
    return rec.copyWith(
        compressed: true,
        compressedB64: buffer.toString(),
      );
  }

  Future<void> flushInboxState() async {
    await _atomicWriteJson('applied_inbox.json', _appliedChangeIdsOrder);
    await _atomicWriteJson(
      'tombstones.json',
      _tombstones.map((k, v) => MapEntry(k, v.toJson())),
    );
    await _atomicWriteJson('field_clocks.json', _fieldClocks);
    await saveState();
  }

  /// Safe tombstone compaction: removes tombstones older than TTL (default 30d).
  Future<int> compactExpiredTombstones({
    int ttlMs = defaultTombstoneTtlMs,
    int? nowMs,
  }) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final cutoff = now - ttlMs;
    final before = _tombstones.length;
    _tombstones.removeWhere((_, t) => t.deletedAtMs > 0 && t.deletedAtMs < cutoff);
    final removed = before - _tombstones.length;
    if (removed > 0) {
      await _atomicWriteJson(
        'tombstones.json',
        _tombstones.map((k, v) => MapEntry(k, v.toJson())),
      );
    }
    return removed;
  }

  Future<void> addConflict(ConflictCopyRecord conflict) async {
    await load();
    _conflicts.removeWhere((c) => c.conflictId == conflict.conflictId);
    _conflicts.insert(0, conflict);
    await _atomicWriteJson(
      'conflicts.json',
      _conflicts.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> resolveConflict(
    String conflictId, {
    required String resolution,
  }) async {
    await load();
    for (var i = 0; i < _conflicts.length; i++) {
      if (_conflicts[i].conflictId == conflictId) {
        _conflicts[i] = _conflicts[i].copyWith(
          resolved: true,
          resolution: resolution,
        );
      }
    }
    await _atomicWriteJson(
      'conflicts.json',
      _conflicts.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> recordError(
    String message, {
    String code = '',
    String itemRef = '',
  }) async {
    _errors.insert(
      0,
      SyncErrorEntry(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        message: message,
        code: code,
        itemRef: itemRef,
      ),
    );
    while (_errors.length > _maxErrorLog) {
      _errors.removeLast();
    }
    await _atomicWriteJson(
      'errors.json',
      _errors.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> clearErrors() async {
    _errors.clear();
    await _atomicWriteJson('errors.json', const []);
  }

  Future<void> updateDeviceRegistry(List<SyncDeviceInfo> remoteDevices) async {
    _devices.clear();
    for (final d in remoteDevices) {
      _devices[d.deviceId] = d;
    }
    await _atomicWriteJson(
      'devices.json',
      _devices.map((k, v) => MapEntry(k, v.toJson())),
    );
  }

  Future<void> resetCursorAndCachesForResync() async {
    lastAppliedHlc = '';
    bootstrapPageToken = '';
    bootstrapComplete = false;
    _appliedChangeIds.clear();
    _appliedChangeIdsOrder.clear();
    _lastPushedItemSha.clear();
    await _atomicWriteJson('applied_inbox.json', const []);
    await _atomicWriteJson('pushed_hashes.json', const <String, String>{});
    await saveState();
  }

  SyncDryRunReport buildDryRunReport({
    required List<SyncChangeRecord> remoteChanges,
    required Map<String, Map<String, dynamic>> localSnapshotByKey,
    String backupPath = '',
  }) {
    final uploadList = _outbox.map((e) => '${e.itemType.id}:${e.itemId}').toList();
    final downloadList = <String>[];
    final conflictList = <String>[];
    var tombCount = _tombstones.length;

    for (final rec in remoteChanges) {
      if (rec.deviceId == deviceId || isAlreadyApplied(rec.changeId)) {
        continue;
      }
      if (rec.op == SyncOp.delete) {
        tombCount++;
        downloadList.add('delete:${rec.itemType.id}:${rec.itemId}');
        continue;
      }
      if (isTombstonedAt(rec.compositeKey, rec.hlc)) {
        continue;
      }
      downloadList.add('${rec.itemType.id}:${rec.itemId}');
      if (_outbox.any((o) => o.compositeKey == rec.compositeKey)) {
        conflictList.add('${rec.itemType.id}:${rec.itemId}');
      } else if (localSnapshotByKey.containsKey(rec.compositeKey) &&
          (_fieldClocks[rec.compositeKey]?.isNotEmpty ?? false)) {
        // Items with differing hashes while local edits aren't pushed yet
        final localSha = computeSha256(localSnapshotByKey[rec.compositeKey]!);
        if (rec.sha256.isNotEmpty && localSha != rec.sha256) {
          // Potential field-level merge
        }
      }
    }

    return SyncDryRunReport(
      toUploadCount: uploadList.length,
      toDownloadCount: downloadList.length,
      conflictCount: conflictList.length,
      tombstoneCount: tombCount,
      uploadItems: uploadList,
      downloadItems: downloadList,
      conflictItems: conflictList,
      backupPath: backupPath,
    );
  }
}
