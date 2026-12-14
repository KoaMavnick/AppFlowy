import 'dart:math' as math;
import 'dart:ui';

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';

/// Deterministic auto-layout, spatial culling, and polyline simplification
/// algorithms engineered to stay smooth across 300+ nodes.
class CanvasAutoLayout {
  const CanvasAutoLayout._();

  /// Returns only the nodes whose bounding rectangle intersects [worldViewport].
  static List<CanvasNodeItem> cullVisibleNodes(
    List<CanvasNodeItem> nodes,
    Rect worldViewport, {
    double margin = 180.0,
  }) {
    final expanded = worldViewport.inflate(margin);
    return nodes.where((n) {
      final r = Rect.fromLTWH(n.x, n.y, n.width, n.height);
      return expanded.overlaps(r);
    }).toList();
  }

  /// Applies the requested [mode] to [nodes] in place based on [edges]
  /// connectivity. Preserves disconnected components cleanly without overlap.
  static void applyLayout({
    required CanvasLayoutMode mode,
    required List<CanvasNodeItem> nodes,
    required List<CanvasEdgeItem> edges,
  }) {
    if (nodes.isEmpty || mode == CanvasLayoutMode.freeform) return;

    final byId = {for (final n in nodes) n.id: n};
    final inDegree = <String, int>{for (final n in nodes) n.id: 0};
    final adj = <String, List<String>>{for (final n in nodes) n.id: []};

    for (final e in edges) {
      if (byId.containsKey(e.fromId) &&
          byId.containsKey(e.toId) &&
          e.fromId != e.toId) {
        adj[e.fromId]!.add(e.toId);
        inDegree[e.toId] = (inDegree[e.toId] ?? 0) + 1;
      }
    }

    final roots = nodes.where((n) => (inDegree[n.id] ?? 0) == 0).toList();
    if (roots.isEmpty) {
      roots.add(nodes.first);
    }

    // Build acyclic spanning forest via BFS so cycles never hang layout
    final childrenMap = <String, List<String>>{for (final n in nodes) n.id: []};
    final visited = <String>{};
    final queue = <String>[];
    final orderedRoots = <String>[];

    void enqueueRoot(String rootId) {
      if (!visited.add(rootId)) return;
      orderedRoots.add(rootId);
      queue.add(rootId);
      while (queue.isNotEmpty) {
        final cur = queue.removeAt(0);
        for (final next in adj[cur] ?? const <String>[]) {
          if (visited.add(next)) {
            childrenMap[cur]!.add(next);
            queue.add(next);
          }
        }
      }
    }

    for (final r in roots) {
      enqueueRoot(r.id);
    }
    for (final n in nodes) {
      enqueueRoot(n.id);
    }

    if (mode == CanvasLayoutMode.treeRight) {
      _layoutTree(
        orderedRoots: orderedRoots,
        childrenMap: childrenMap,
        byId: byId,
        horizontal: true,
      );
    } else if (mode == CanvasLayoutMode.treeDown) {
      _layoutTree(
        orderedRoots: orderedRoots,
        childrenMap: childrenMap,
        byId: byId,
        horizontal: false,
      );
    } else if (mode == CanvasLayoutMode.radial) {
      _layoutRadial(
        orderedRoots: orderedRoots,
        childrenMap: childrenMap,
        byId: byId,
      );
    }
  }

  static void _layoutTree({
    required List<String> orderedRoots,
    required Map<String, List<String>> childrenMap,
    required Map<String, CanvasNodeItem> byId,
    required bool horizontal,
  }) {
    const double levelGap = 90.0;
    const double siblingGap = 34.0;
    final subtreeSpan = <String, double>{};

    double measureSpan(String id) {
      final node = byId[id]!;
      final nodeSize = horizontal ? node.height : node.width;
      final children = childrenMap[id] ?? const [];
      if (children.isEmpty) {
        subtreeSpan[id] = nodeSize;
        return nodeSize;
      }
      double total = 0;
      for (int i = 0; i < children.length; i++) {
        if (i > 0) total += siblingGap;
        total += measureSpan(children[i]);
      }
      final span = math.max(nodeSize, total);
      subtreeSpan[id] = span;
      return span;
    }

    void place(String id, double depthOffset, double spanStart) {
      final node = byId[id]!;
      final span = subtreeSpan[id]!;
      final nodeSecondarySize = horizontal ? node.height : node.width;
      final nodePrimarySize = horizontal ? node.width : node.height;
      final center = spanStart + (span - nodeSecondarySize) / 2.0;

      if (horizontal) {
        node.x = depthOffset;
        node.y = center;
      } else {
        node.x = center;
        node.y = depthOffset;
      }

      final children = childrenMap[id] ?? const [];
      if (children.isEmpty) return;

      double childrenTotal = 0;
      for (int i = 0; i < children.length; i++) {
        if (i > 0) childrenTotal += siblingGap;
        childrenTotal += subtreeSpan[children[i]]!;
      }

      double cursor = spanStart + math.max(0.0, (span - childrenTotal) / 2.0);
      final nextDepth = depthOffset + nodePrimarySize + levelGap;
      for (final c in children) {
        place(c, nextDepth, cursor);
        cursor += subtreeSpan[c]! + siblingGap;
      }
    }

    double totalRootSpan = 0;
    for (int i = 0; i < orderedRoots.length; i++) {
      if (i > 0) totalRootSpan += siblingGap * 1.5;
      totalRootSpan += measureSpan(orderedRoots[i]);
    }

    double rootCursor = -totalRootSpan / 2.0;
    for (final rootId in orderedRoots) {
      place(rootId, horizontal ? -280.0 : -180.0, rootCursor);
      rootCursor += subtreeSpan[rootId]! + siblingGap * 1.5;
    }
  }

  static void _layoutRadial({
    required List<String> orderedRoots,
    required Map<String, List<String>> childrenMap,
    required Map<String, CanvasNodeItem> byId,
  }) {
    final leafWeight = <String, int>{};

    int measureWeight(String id) {
      final children = childrenMap[id] ?? const [];
      if (children.isEmpty) {
        leafWeight[id] = 1;
        return 1;
      }
      int sum = 0;
      for (final c in children) {
        sum += measureWeight(c);
      }
      leafWeight[id] = math.max(1, sum);
      return leafWeight[id]!;
    }

    void placeSubtree(
      String id,
      int depth,
      double angleStart,
      double angleSpan,
      double originX,
      double originY,
    ) {
      final node = byId[id]!;
      if (depth == 0) {
        node.x = originX - node.width / 2.0;
        node.y = originY - node.height / 2.0;
      } else {
        final radius = depth * 310.0;
        final mid = angleStart + angleSpan / 2.0;
        node.x = originX + math.cos(mid) * radius - node.width / 2.0;
        node.y = originY + math.sin(mid) * radius - node.height / 2.0;
      }

      final children = childrenMap[id] ?? const [];
      if (children.isEmpty) return;
      final totalW =
          children.fold<int>(0, (acc, c) => acc + (leafWeight[c] ?? 1));
      double cursor = angleStart;
      for (final c in children) {
        final w = (leafWeight[c] ?? 1) / math.max(1, totalW);
        final childSpan = angleSpan * w;
        placeSubtree(c, depth + 1, cursor, childSpan, originX, originY);
        cursor += childSpan;
      }
    }

    for (int i = 0; i < orderedRoots.length; i++) {
      final rootId = orderedRoots[i];
      measureWeight(rootId);
      final originX = i == 0 ? 0.0 : i * 950.0;
      placeSubtree(rootId, 0, 0.0, math.pi * 2.0, originX, 0.0);
    }
  }

  /// Ramer-Douglas-Peucker polyline decimation keeping freehand strokes crisp
  /// and compact even after long sketching sessions.
  static List<CanvasPoint> simplifyRdp(
    List<CanvasPoint> points, {
    double epsilon = 2.0,
  }) {
    if (points.length <= 2) return points;

    double maxDist = 0.0;
    int splitIdx = 0;
    final first = points.first;
    final last = points.last;

    for (int i = 1; i < points.length - 1; i++) {
      final d = _perpDistance(points[i], first, last);
      if (d > maxDist) {
        maxDist = d;
        splitIdx = i;
      }
    }

    if (maxDist > epsilon) {
      final left = simplifyRdp(points.sublist(0, splitIdx + 1), epsilon: epsilon);
      final right = simplifyRdp(points.sublist(splitIdx), epsilon: epsilon);
      return [...left.sublist(0, left.length - 1), ...right];
    }
    return [first, last];
  }

  static double _perpDistance(CanvasPoint p, CanvasPoint a, CanvasPoint b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    if (dx == 0 && dy == 0) {
      final px = p.x - a.x;
      final py = p.y - a.y;
      return math.sqrt(px * px + py * py);
    }
    final num = (dy * p.x - dx * p.y + b.x * a.y - b.y * a.x).abs();
    return num / math.sqrt(dx * dx + dy * dy);
  }
}
