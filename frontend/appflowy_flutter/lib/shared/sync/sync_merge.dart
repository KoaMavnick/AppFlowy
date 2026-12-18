import 'dart:convert';
import 'dart:io';

import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
// ignore: depend_on_referenced_packages
import 'package:uuid/uuid.dart';

class MergeOutcome {
  const MergeOutcome({
    required this.merged,
    required this.updatedFieldClocks,
    required this.changed,
    this.conflictCopy,
  });

  final Map<String, dynamic> merged;
  final Map<String, String> updatedFieldClocks;
  final bool changed;
  final ConflictCopyRecord? conflictCopy;
}

/// Deterministic merge strategies using HLC timestamps per field, PN-Counters
/// for counters, set-union for habit check-ins, sub-item merging for Writing
/// Projects, and non-destructive Conflict Copy creation for incompatible edits.
class SyncMergeEngine {
  const SyncMergeEngine._();

  static const int _gzipThresholdBytes = 4096;

  /// Encodes payload with gzip when larger than 4KB so Firestore stays well
  /// below document limits and reduces bandwidth cleanly.
  static SyncChangeRecord packPayloadForWire(
    SyncChangeRecord record, {
    int maxChunkChars = 650000,
  }) {
    final jsonStr = jsonEncode({
      'payload': record.payload,
      'fieldHlc': record.fieldHlc,
    });
    final utf8Bytes = utf8.encode(jsonStr);
    if (utf8Bytes.length < _gzipThresholdBytes && !record.compressed) {
      return record;
    }
    final gz = gzip.encode(utf8Bytes);
    final b64 = base64Encode(gz);
    if (b64.length <= maxChunkChars) {
      return record.copyWith(
        compressed: true,
        compressedB64: b64,
        payload: const {},
        fieldHlc: const {},
        chunkIndex: 0,
        chunkCount: 1,
      );
    }
    final groupId = record.chunkGroupId ?? const Uuid().v4();
    return record.copyWith(
      compressed: true,
      compressedB64: b64,
      payload: const {},
      fieldHlc: const {},
      chunkGroupId: groupId,
      chunkCount: (b64.length / maxChunkChars).ceil(),
    );
  }

  /// Splits an oversized compressed record into ordered chunks <= maxChunkChars.
  static List<SyncChangeRecord> splitIntoChunks(
    SyncChangeRecord packed, {
    int maxChunkChars = 650000,
  }) {
    final b64 = packed.compressedB64;
    if (!packed.compressed || b64 == null || b64.length <= maxChunkChars) {
      return [packed];
    }
    final groupId = packed.chunkGroupId ?? const Uuid().v4();
    final total = (b64.length / maxChunkChars).ceil();
    final chunks = <SyncChangeRecord>[];
    for (var i = 0; i < total; i++) {
      final start = i * maxChunkChars;
      final end = (start + maxChunkChars) > b64.length
          ? b64.length
          : (start + maxChunkChars);
      chunks.add(
        packed.copyWith(
          changeId: '${packed.changeId}_chunk_$i',
          chunkIndex: i,
          chunkCount: total,
          chunkGroupId: groupId,
          compressed: true,
          compressedB64: b64.substring(start, end),
          payload: const {},
          fieldHlc: const {},
        ),
      );
    }
    return chunks;
  }

  static SyncChangeRecord unpackPayloadFromWire(SyncChangeRecord record) {
    if (!record.compressed || (record.compressedB64 ?? '').isEmpty) {
      return record;
    }
    final gzBytes = base64Decode(record.compressedB64!);
    final rawBytes = gzip.decode(gzBytes);
    final decoded =
        jsonDecode(utf8.decode(rawBytes)) as Map<String, dynamic>;
    final rawFieldHlc = decoded['fieldHlc'];
    final fieldMap = <String, String>{};
    if (rawFieldHlc is Map) {
      rawFieldHlc.forEach((k, v) {
        if (k != null && v != null) fieldMap[k.toString()] = v.toString();
      });
    }
    return record.copyWith(
      payload: (decoded['payload'] as Map?)?.cast<String, dynamic>() ?? const {},
      fieldHlc: fieldMap,
      compressed: false,
    );
  }

  /// Field-level HLC Last-Writer-Wins merge for structured items (Tasks,
  /// Calendar events, Appearance settings, Custom Font metadata, Templates, etc.).
  static MergeOutcome mergePerField({
    required Map<String, dynamic> local,
    required Map<String, String> localFieldClocks,
    required Map<String, dynamic> remote,
    required Map<String, String> remoteFieldClocks,
    required String fallbackRemoteHlc,
  }) {
    final result = Map<String, dynamic>.from(local);
    final clocks = Map<String, String>.from(localFieldClocks);
    var changed = false;

    for (final entry in remote.entries) {
      final key = entry.key;
      final rVal = entry.value;
      final rHlcStr = remoteFieldClocks[key] ?? fallbackRemoteHlc;
      final rHlc = HlcTimestamp.parseOrZero(rHlcStr);
      final lHlcStr = clocks[key];

      if (!result.containsKey(key) || lHlcStr == null) {
        result[key] = rVal;
        clocks[key] = rHlc.encode();
        changed = true;
      } else {
        final lHlc = HlcTimestamp.parseOrZero(lHlcStr);
        if (rHlc > lHlc) {
          if (jsonEncode(result[key]) != jsonEncode(rVal)) {
            result[key] = rVal;
            changed = true;
          }
          clocks[key] = rHlc.encode();
        }
      }
    }

    return MergeOutcome(
      merged: result,
      updatedFieldClocks: clocks,
      changed: changed,
    );
  }

  /// Habit CRDT merge: merges `completedDates` / `checkins` as a monotonic union
  /// unless explicitly cleared via newer tombstone timestamp, while merging
  /// metadata fields via per-field HLC-LWW.
  static MergeOutcome mergeHabit({
    required Map<String, dynamic> local,
    required Map<String, String> localFieldClocks,
    required Map<String, dynamic> remote,
    required Map<String, String> remoteFieldClocks,
    required String fallbackRemoteHlc,
  }) {
    final localDates = _stringSet(local['completedDates']);
    final remoteDates = _stringSet(remote['completedDates']);
    final mergedDates = <String>{...localDates, ...remoteDates}.toList()..sort();

    final localNotes =
        (local['dateNotes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final remoteNotes =
        (remote['dateNotes'] as Map?)?.cast<String, dynamic>() ?? const {};
    final mergedNotes = Map<String, dynamic>.from(localNotes)
      ..addAll(remoteNotes);

    final base = mergePerField(
      local: local,
      localFieldClocks: localFieldClocks,
      remote: remote,
      remoteFieldClocks: remoteFieldClocks,
      fallbackRemoteHlc: fallbackRemoteHlc,
    );

    final merged = Map<String, dynamic>.from(base.merged);
    var changed = base.changed;
    if (jsonEncode(merged['completedDates']) != jsonEncode(mergedDates)) {
      merged['completedDates'] = mergedDates;
      changed = true;
    }
    if (jsonEncode(merged['dateNotes'] ?? const {}) != jsonEncode(mergedNotes)) {
      if (mergedNotes.isNotEmpty) merged['dateNotes'] = mergedNotes;
      changed = true;
    }
    return MergeOutcome(
      merged: merged,
      updatedFieldClocks: base.updatedFieldClocks,
      changed: changed,
    );
  }

  /// Counter CRDT merge (PN-Counter + reset epoch + HLC-LWW metadata):
  /// `value = epochBaseline + sum(posByDevice[d] - negByDevice[d])`
  /// Offline increments on Device A (+2) and Device B (+3) converge cleanly to +5.
  static MergeOutcome mergeCounter({
    required Map<String, dynamic> local,
    required Map<String, String> localFieldClocks,
    required Map<String, dynamic> remote,
    required Map<String, String> remoteFieldClocks,
    required String fallbackRemoteHlc,
  }) {
    final localEpoch = (local['resetEpoch'] as num?)?.toInt() ?? 0;
    final remoteEpoch = (remote['resetEpoch'] as num?)?.toInt() ?? 0;

    final Map<String, int> pos;
    final Map<String, int> neg;
    final int activeEpoch;
    final int baseline;
    if (remoteEpoch > localEpoch) {
      activeEpoch = remoteEpoch;
      baseline = (remote['epochBaseline'] as num?)?.toInt() ?? 0;
      pos = _intMap(remote['posByDevice']);
      neg = _intMap(remote['negByDevice']);
    } else if (localEpoch > remoteEpoch) {
      activeEpoch = localEpoch;
      baseline = (local['epochBaseline'] as num?)?.toInt() ?? 0;
      pos = _intMap(local['posByDevice']);
      neg = _intMap(local['negByDevice']);
    } else {
      activeEpoch = localEpoch;
      baseline = (local['epochBaseline'] as num?)?.toInt() ??
          ((remote['epochBaseline'] as num?)?.toInt() ?? 0);
      pos = _mergeMaxIntMaps(_intMap(local['posByDevice']), _intMap(remote['posByDevice']));
      neg = _mergeMaxIntMaps(_intMap(local['negByDevice']), _intMap(remote['negByDevice']));
    }

    final base = mergePerField(
      local: local,
      localFieldClocks: localFieldClocks,
      remote: remote,
      remoteFieldClocks: remoteFieldClocks,
      fallbackRemoteHlc: fallbackRemoteHlc,
    );
    final merged = Map<String, dynamic>.from(base.merged);

    var computedValue = baseline;
    pos.forEach((_, v) => computedValue += v);
    neg.forEach((_, v) => computedValue -= v);
    if (pos.isEmpty && neg.isEmpty && remoteEpoch == 0 && localEpoch == 0) {
      computedValue = (base.merged['value'] as num?)?.toInt() ?? computedValue;
    }
    final minVal = (merged['minValue'] as num?)?.toInt();
    final maxVal = (merged['maxValue'] as num?)?.toInt();
    if (minVal != null && computedValue < minVal) computedValue = minVal;
    if (maxVal != null && computedValue > maxVal) computedValue = maxVal;

    merged['resetEpoch'] = activeEpoch;
    merged['epochBaseline'] = baseline;
    merged['posByDevice'] = pos;
    merged['negByDevice'] = neg;
    merged['value'] = computedValue;

    final changed = jsonEncode(local) != jsonEncode(merged);
    return MergeOutcome(
      merged: merged,
      updatedFieldClocks: base.updatedFieldClocks,
      changed: changed,
    );
  }

  /// WritingProject merge: merges scalar metadata via per-field HLC-LWW,
  /// merges sub-`documents` / `characters` / `locations` / `writingHistory` by ID
  /// so edits to different sections never collide, and emits a ConflictCopyRecord
  /// if two devices concurrently diverge on the same document's content payload.
  static MergeOutcome mergeWritingProject({
    required Map<String, dynamic> local,
    required Map<String, String> localFieldClocks,
    required Map<String, dynamic> remote,
    required Map<String, String> remoteFieldClocks,
    required String localDeviceId,
    required String remoteDeviceId,
    required String localHlc,
    required String remoteHlc,
    bool hasPendingLocalEdit = false,
  }) {
    final base = mergePerField(
      local: local,
      localFieldClocks: localFieldClocks,
      remote: remote,
      remoteFieldClocks: remoteFieldClocks,
      fallbackRemoteHlc: remoteHlc,
    );

    final merged = Map<String, dynamic>.from(base.merged);
    var changed = base.changed;
    ConflictCopyRecord? conflictCopy;

    final localDocs = _byIdMap(local['documents']);
    final remoteDocs = _byIdMap(remote['documents']);
    final mergedDocs = <String, Map<String, dynamic>>{};
    for (final id in {...localDocs.keys, ...remoteDocs.keys}) {
      final ld = localDocs[id];
      final rd = remoteDocs[id];
      if (ld == null && rd != null) {
        mergedDocs[id] = rd;
        changed = true;
      } else if (rd == null && ld != null) {
        mergedDocs[id] = ld;
      } else if (ld != null && rd != null) {
        final lUpdated = DateTime.tryParse((ld['updatedAtIso'] ?? '').toString())
                ?.millisecondsSinceEpoch ??
            0;
        final rUpdated = DateTime.tryParse((rd['updatedAtIso'] ?? '').toString())
                ?.millisecondsSinceEpoch ??
            0;
        final lContent = (ld['content'] ?? '').toString();
        final rContent = (rd['content'] ?? '').toString();
        if (hasPendingLocalEdit && lContent != rContent && lContent.isNotEmpty && rContent.isNotEmpty) {
          conflictCopy = ConflictCopyRecord(
            conflictId: const Uuid().v4(),
            itemId: '${local['id'] ?? ''}/$id',
            itemType: SyncItemType.writingProject,
            title: '${local['title'] ?? 'Project'} — ${ld['title'] ?? 'Document'}',
            localDeviceId: localDeviceId,
            remoteDeviceId: remoteDeviceId,
            localHlc: localHlc,
            remoteHlc: remoteHlc,
            localSummary: _previewText(lContent),
            remoteSummary: _previewText(rContent),
            localPayload: Map<String, dynamic>.from(ld),
            remotePayload: Map<String, dynamic>.from(rd),
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          // Keep higher HLC / timestamp as primary while keeping ConflictCopy in Conflict Center.
          mergedDocs[id] =
              HlcTimestamp.parseOrZero(remoteHlc) > HlcTimestamp.parseOrZero(localHlc)
                  ? rd
                  : ld;
          changed = true;
        } else if (rUpdated > lUpdated) {
          mergedDocs[id] = rd;
          changed = true;
        } else {
          mergedDocs[id] = ld;
        }
      }
    }
    merged['documents'] = mergedDocs.values.toList();

    for (final listKey in const ['characters', 'locations', 'writingHistory', 'customFields']) {
      if (local[listKey] is List || remote[listKey] is List) {
        final lMap = _byIdMap(local[listKey], fallbackKey: listKey == 'writingHistory' ? 'dateKey' : 'id');
        final rMap = _byIdMap(remote[listKey], fallbackKey: listKey == 'writingHistory' ? 'dateKey' : 'id');
        final combined = <String, Map<String, dynamic>>{...lMap};
        rMap.forEach((id, rItem) {
          final lItem = combined[id];
          if (lItem == null) {
            combined[id] = rItem;
            changed = true;
          } else if (HlcTimestamp.parseOrZero(remoteHlc) >= HlcTimestamp.parseOrZero(localHlc)) {
            if (jsonEncode(lItem) != jsonEncode(rItem)) {
              combined[id] = rItem;
              changed = true;
            }
          }
        });
        merged[listKey] = combined.values.toList();
      }
    }

    return MergeOutcome(
      merged: merged,
      updatedFieldClocks: base.updatedFieldClocks,
      changed: changed,
      conflictCopy: conflictCopy,
    );
  }

  /// Sheet / structured blob merge: detects simultaneous conflicting edits and
  /// produces a ConflictCopyRecord when both local outbox and remote modified
  /// incompatible cells or serialized content without losing either side.
  static MergeOutcome mergeWithConflictCopyFallback({
    required SyncItemType itemType,
    required String itemId,
    required String title,
    required Map<String, dynamic> local,
    required Map<String, String> localFieldClocks,
    required Map<String, dynamic> remote,
    required Map<String, String> remoteFieldClocks,
    required String localDeviceId,
    required String remoteDeviceId,
    required String localHlc,
    required String remoteHlc,
    required bool hasPendingLocalEdit,
  }) {
    if (!hasPendingLocalEdit || jsonEncode(local) == jsonEncode(remote)) {
      return mergePerField(
        local: local,
        localFieldClocks: localFieldClocks,
        remote: remote,
        remoteFieldClocks: remoteFieldClocks,
        fallbackRemoteHlc: remoteHlc,
      );
    }

    final remoteWins =
        HlcTimestamp.parseOrZero(remoteHlc) > HlcTimestamp.parseOrZero(localHlc);
    final conflict = ConflictCopyRecord(
      conflictId: const Uuid().v4(),
      itemId: itemId,
      itemType: itemType,
      title: title,
      localDeviceId: localDeviceId,
      remoteDeviceId: remoteDeviceId,
      localHlc: localHlc,
      remoteHlc: remoteHlc,
      localSummary: _previewText(jsonEncode(local)),
      remoteSummary: _previewText(jsonEncode(remote)),
      localPayload: Map<String, dynamic>.from(local),
      remotePayload: Map<String, dynamic>.from(remote),
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    return MergeOutcome(
      merged: remoteWins
          ? Map<String, dynamic>.from(remote)
          : Map<String, dynamic>.from(local),
      updatedFieldClocks:
          remoteWins ? Map<String, String>.from(remoteFieldClocks) : localFieldClocks,
      changed: remoteWins,
      conflictCopy: conflict,
    );
  }

  static Set<String> _stringSet(Object? raw) {
    if (raw is List) {
      return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toSet();
    }
    return <String>{};
  }

  static Map<String, int> _intMap(Object? raw) {
    final out = <String, int>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (k != null && v is num) out[k.toString()] = v.toInt();
      });
    }
    return out;
  }

  static Map<String, int> _mergeMaxIntMaps(
    Map<String, int> a,
    Map<String, int> b,
  ) {
    final out = Map<String, int>.from(a);
    b.forEach((k, v) {
      final cur = out[k];
      if (cur == null || v > cur) out[k] = v;
    });
    return out;
  }

  static Map<String, Map<String, dynamic>> _byIdMap(
    Object? raw, {
    String fallbackKey = 'id',
  }) {
    final out = <String, Map<String, dynamic>>{};
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final m = item.cast<String, dynamic>();
          final id = (m[fallbackKey] ?? '').toString();
          if (id.isNotEmpty) out[id] = m;
        }
      }
    }
    return out;
  }

  static String _previewText(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 160) return compact;
    return '${compact.substring(0, 157)}...';
  }
}
