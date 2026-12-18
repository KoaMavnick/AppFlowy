import 'dart:math';

/// Lexicographically sortable Hybrid Logical Clock (HLC) timestamp.
///
/// Format: `<16-digit ms>:<4-hex counter>:<nodeId>`
/// Fixed-width zero-padding makes Firestore `orderBy('hlc')` and range queries
/// (`hlc > cursor`) exact without custom server indexes or wall-clock fragility.
class HlcTimestamp implements Comparable<HlcTimestamp> {
  HlcTimestamp({
    required this.physicalMs,
    required this.counter,
    required String nodeId,
  }) : nodeId = _sanitizeNode(nodeId);

  factory HlcTimestamp.fromJson(Map<String, dynamic> json) => HlcTimestamp(
        physicalMs: (json['physicalMs'] as num?)?.toInt() ?? 0,
        counter: (json['counter'] as num?)?.toInt() ?? 0,
        nodeId: (json['nodeId'] ?? 'unknown').toString(),
      );

  static const int maxPhysicalMs = 9999999999999999;

  final int physicalMs;
  final int counter;
  final String nodeId;

  static String _sanitizeNode(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    if (cleaned.isEmpty) return 'unknown';
    return cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  }

  static final HlcTimestamp zero = HlcTimestamp(
    physicalMs: 0,
    counter: 0,
    nodeId: '0',
  );

  String encode() {
    final msStr = physicalMs.clamp(0, maxPhysicalMs).toString().padLeft(16, '0');
    final cntStr = (counter & 0xFFFF).toRadixString(16).padLeft(4, '0');
    return '$msStr:$cntStr:$nodeId';
  }

  @override
  String toString() => encode();

  static HlcTimestamp? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length < 3) return null;
    final ms = int.tryParse(parts[0]);
    final cnt = int.tryParse(parts[1], radix: 16);
    if (ms == null || cnt == null) return null;
    return HlcTimestamp(
      physicalMs: ms,
      counter: cnt,
      nodeId: parts.sublist(2).join(':'),
    );
  }

  static HlcTimestamp parseOrZero(String? raw) => tryParse(raw) ?? zero;

  @override
  int compareTo(HlcTimestamp other) {
    final msCmp = physicalMs.compareTo(other.physicalMs);
    if (msCmp != 0) return msCmp;
    final cntCmp = counter.compareTo(other.counter);
    if (cntCmp != 0) return cntCmp;
    return nodeId.compareTo(other.nodeId);
  }

  bool operator >(HlcTimestamp other) => compareTo(other) > 0;
  bool operator >=(HlcTimestamp other) => compareTo(other) >= 0;
  bool operator <(HlcTimestamp other) => compareTo(other) < 0;
  bool operator <=(HlcTimestamp other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is HlcTimestamp &&
      physicalMs == other.physicalMs &&
      counter == other.counter &&
      nodeId == other.nodeId;

  @override
  int get hashCode => Object.hash(physicalMs, counter, nodeId);

  Map<String, dynamic> toJson() => {
        'physicalMs': physicalMs,
        'counter': counter,
        'nodeId': nodeId,
      };
}

/// Generates strictly monotonic HLC timestamps across local ticks and remote
/// message merges, bounding runaway forward clock drift while keeping strict
/// causal ordering even when peer clocks differ by days.
class HybridLogicalClock {
  HybridLogicalClock({
    required this.nodeId,
    HlcTimestamp? initial,
    this.maxFutureDriftMs = 7 * 24 * 3600 * 1000,
  }) : _last = initial ?? HlcTimestamp(physicalMs: 0, counter: 0, nodeId: nodeId);

  final String nodeId;
  final int maxFutureDriftMs;
  HlcTimestamp _last;

  HlcTimestamp get current => _last;

  void restore(HlcTimestamp timestamp) {
    if (timestamp > _last) {
      _last = HlcTimestamp(
        physicalMs: timestamp.physicalMs,
        counter: timestamp.counter,
        nodeId: nodeId,
      );
    }
  }

  HlcTimestamp tick({int? wallNowMs}) {
    final pt = wallNowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (pt > _last.physicalMs) {
      _last = HlcTimestamp(physicalMs: pt, counter: 0, nodeId: nodeId);
    } else {
      _last = HlcTimestamp(
        physicalMs: _last.physicalMs,
        counter: _last.counter + 1,
        nodeId: nodeId,
      );
    }
    return _last;
  }

  HlcTimestamp receive(HlcTimestamp remote, {int? wallNowMs}) {
    final pt = wallNowMs ?? DateTime.now().millisecondsSinceEpoch;
    final clampedRemoteMs = min(remote.physicalMs, pt + maxFutureDriftMs);
    final nextPhysical = max(max(_last.physicalMs, clampedRemoteMs), pt);

    final int nextCounter;
    if (nextPhysical == _last.physicalMs && nextPhysical == clampedRemoteMs) {
      nextCounter = max(_last.counter, remote.counter) + 1;
    } else if (nextPhysical == _last.physicalMs) {
      nextCounter = _last.counter + 1;
    } else if (nextPhysical == clampedRemoteMs) {
      nextCounter = remote.counter + 1;
    } else {
      nextCounter = 0;
    }

    _last = HlcTimestamp(
      physicalMs: nextPhysical,
      counter: nextCounter,
      nodeId: nodeId,
    );
    return _last;
  }
}
