import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SyncedBlockRecord {
  const SyncedBlockRecord({
    required this.syncId,
    required this.revision,
    required this.childrenJson,
    this.originToken = '',
  });

  factory SyncedBlockRecord.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'] as List<dynamic>? ?? const [];
    return SyncedBlockRecord(
      syncId: json['syncId'] as String? ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      childrenJson: rawChildren.whereType<Map<String, dynamic>>().toList(),
      originToken: json['originToken'] as String? ?? '',
    );
  }

  final String syncId;
  final int revision;
  final List<Map<String, dynamic>> childrenJson;
  final String originToken;

  Map<String, dynamic> toJson() => {
        'syncId': syncId,
        'revision': revision,
        'children': childrenJson,
      };
}

/// Offline workspace store keeping Notion-style Synced Blocks synchronized across
/// multiple documents locally via SharedPreferences and an in-memory broadcast stream.
class SyncedBlockStore {
  SyncedBlockStore._();

  static final SyncedBlockStore instance = SyncedBlockStore._();
  static const String _keyPrefix = 'notely_synced_block_';
  static const String clipboardPrefix = 'notely://synced_block/';

  final Map<String, SyncedBlockRecord> _cache = {};
  final StreamController<SyncedBlockRecord> _controller =
      StreamController<SyncedBlockRecord>.broadcast();

  Stream<SyncedBlockRecord> streamFor(String syncId) =>
      _controller.stream.where((r) => r.syncId == syncId);

  SyncedBlockRecord? getCached(String syncId) => _cache[syncId];

  Future<SyncedBlockRecord?> load(String syncId) async {
    if (syncId.isEmpty) return null;
    if (_cache.containsKey(syncId)) {
      return _cache[syncId];
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyPrefix$syncId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final record = SyncedBlockRecord.fromJson(decoded);
        _cache[syncId] = record;
        return record;
      }
    } catch (_) {}
    return null;
  }

  Future<SyncedBlockRecord> save({
    required String syncId,
    required List<Map<String, dynamic>> childrenJson,
    String originToken = '',
    bool bumpRevision = true,
  }) async {
    final existing = _cache[syncId] ?? await load(syncId);
    final nextRevision =
        bumpRevision ? (existing?.revision ?? 0) + 1 : (existing?.revision ?? 1);
    final record = SyncedBlockRecord(
      syncId: syncId,
      revision: nextRevision,
      childrenJson: childrenJson,
      originToken: originToken,
    );
    _cache[syncId] = record;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$syncId', jsonEncode(record.toJson()));
    _controller.add(record);
    return record;
  }

  Future<void> reloadFromPrefs() async {
    _cache.clear();
  }

  @visibleForTesting
  void clearMemoryCache() {
    _cache.clear();
  }
}
