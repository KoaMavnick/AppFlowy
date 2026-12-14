import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:flutter/material.dart';

Color parseCanvasHexColor(String hex, Color fallback) {
  final clean = hex.trim().replaceAll('#', '');
  if (clean.length == 6) {
    final val = int.tryParse(clean, radix: 16);
    if (val != null) return Color(0xFF000000 | val);
  }
  return fallback;
}

/// High-performance world-space painter rendering:
/// 1. Infinite adaptive dot grid
/// 2. Snap & align guide lines
/// 3. Attached connectors (`curved`, `straight`, `elbow`) with labels & arrow styles
/// 4. Freehand pen & highlighter strokes with viewport culling
/// 5. Marquee selection box
class InfiniteCanvasPainter extends CustomPainter {
  InfiniteCanvasPainter({
    required this.nodesById,
    required this.edges,
    required this.strokes,
    required this.activeStroke,
    required this.pan,
    required this.zoom,
    required this.worldViewport,
    required this.gridColor,
    required this.defaultEdgeColor,
    required this.labelBgColor,
    required this.labelTextColor,
    this.selectedEdgeId,
    this.connectingFromNodeId,
    this.connectingWorldEnd,
    this.verticalGuides = const [],
    this.horizontalGuides = const [],
    this.marqueeWorldRect,
  });

  final Map<String, CanvasNodeItem> nodesById;
  final List<CanvasEdgeItem> edges;
  final List<CanvasStrokeItem> strokes;
  final CanvasStrokeItem? activeStroke;
  final Offset pan;
  final double zoom;
  final Rect worldViewport;
  final Color gridColor;
  final Color defaultEdgeColor;
  final Color labelBgColor;
  final Color labelTextColor;
  final String? selectedEdgeId;
  final String? connectingFromNodeId;
  final Offset? connectingWorldEnd;
  final List<double> verticalGuides;
  final List<double> horizontalGuides;
  final Rect? marqueeWorldRect;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2 + pan.dx, size.height / 2 + pan.dy);
    canvas.scale(zoom);

    _paintDotGrid(canvas);
    _paintAlignGuides(canvas);
    _paintEdges(canvas);
    _paintConnectingPreview(canvas);
    _paintStrokes(canvas);
    _paintMarquee(canvas);

    canvas.restore();
  }

  void _paintDotGrid(Canvas canvas) {
    double step = 32.0;
    if (zoom < 0.4) {
      step = 128.0;
    } else if (zoom < 0.75) {
      step = 64.0;
    }

    final startX = (worldViewport.left / step).floor() * step;
    final endX = (worldViewport.right / step).ceil() * step;
    final startY = (worldViewport.top / step).floor() * step;
    final endY = (worldViewport.bottom / step).ceil() * step;

    final dotPaint = Paint()
      ..color = gridColor
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (1.6 / zoom).clamp(1.0, 3.5);

    final pts = <Offset>[];
    for (double x = startX; x <= endX; x += step) {
      for (double y = startY; y <= endY; y += step) {
        pts.add(Offset(x, y));
      }
    }
    canvas.drawPoints(ui.PointMode.points, pts, dotPaint);
  }

  void _paintAlignGuides(Canvas canvas) {
    if (verticalGuides.isEmpty && horizontalGuides.isEmpty) return;
    final guidePaint = Paint()
      ..color = defaultEdgeColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.2 / zoom;
    for (final gx in verticalGuides) {
      canvas.drawLine(
        Offset(gx, worldViewport.top - 400),
        Offset(gx, worldViewport.bottom + 400),
        guidePaint,
      );
    }
    for (final gy in horizontalGuides) {
      canvas.drawLine(
        Offset(worldViewport.left - 400, gy),
        Offset(worldViewport.right + 400, gy),
        guidePaint,
      );
    }
  }

  (Offset start, Offset ctrl1, Offset ctrl2, Offset end, bool horizontal)
      _edgeGeometry(
    CanvasNodeItem a,
    CanvasNodeItem b,
  ) {
    final ac = Offset(a.x + a.width / 2, a.y + a.height / 2);
    final bc = Offset(b.x + b.width / 2, b.y + b.height / 2);
    final dx = bc.dx - ac.dx;
    final dy = bc.dy - ac.dy;

    final Offset start;
    final Offset end;
    final Offset ctrl1;
    final Offset ctrl2;
    final horizontal = dx.abs() >= dy.abs();

    if (horizontal) {
      final dir = dx >= 0 ? 1.0 : -1.0;
      start = Offset(ac.dx + dir * (a.width / 2), ac.dy);
      end = Offset(bc.dx - dir * (b.width / 2), bc.dy);
      final handle = math.max(55.0, (end.dx - start.dx).abs() * 0.42);
      ctrl1 = Offset(start.dx + dir * handle, start.dy);
      ctrl2 = Offset(end.dx - dir * handle, end.dy);
    } else {
      final dir = dy >= 0 ? 1.0 : -1.0;
      start = Offset(ac.dx, ac.dy + dir * (a.height / 2));
      end = Offset(bc.dx, bc.dy - dir * (b.height / 2));
      final handle = math.max(55.0, (end.dy - start.dy).abs() * 0.42);
      ctrl1 = Offset(start.dx, start.dy + dir * handle);
      ctrl2 = Offset(end.dx, end.dy - dir * handle);
    }
    return (start, ctrl1, ctrl2, end, horizontal);
  }

  void _paintEdges(Canvas canvas) {
    final expanded = worldViewport.inflate(220);

    for (final edge in edges) {
      final a = nodesById[edge.fromId];
      final b = nodesById[edge.toId];
      if (a == null || b == null) continue;

      final edgeBounds = Rect.fromPoints(
        Offset(math.min(a.x, b.x), math.min(a.y, b.y)),
        Offset(
          math.max(a.x + a.width, b.x + b.width),
          math.max(a.y + a.height, b.y + b.height),
        ),
      );
      if (!expanded.overlaps(edgeBounds)) continue;

      final isSelected = edge.id == selectedEdgeId;
      final baseColor = edge.colorHex.isNotEmpty
          ? parseCanvasHexColor(edge.colorHex, defaultEdgeColor)
          : defaultEdgeColor;
      final paint = Paint()
        ..color = isSelected ? baseColor : baseColor.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.8 : 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final (start, ctrl1, ctrl2, end, horizontal) = _edgeGeometry(a, b);
      final path = Path()..moveTo(start.dx, start.dy);
      Offset arrowFromEnd = ctrl2;
      Offset arrowFromStart = ctrl1;
      Offset labelPos;

      switch (edge.routing) {
        case CanvasEdgeRouting.straight:
          path.lineTo(end.dx, end.dy);
          arrowFromEnd = start;
          arrowFromStart = end;
          labelPos = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
        case CanvasEdgeRouting.elbow:
          if (horizontal) {
            final midX = (start.dx + end.dx) / 2;
            path
              ..lineTo(midX, start.dy)
              ..lineTo(midX, end.dy)
              ..lineTo(end.dx, end.dy);
            arrowFromEnd = Offset(midX, end.dy);
            arrowFromStart = Offset(midX, start.dy);
            labelPos = Offset(midX, (start.dy + end.dy) / 2);
          } else {
            final midY = (start.dy + end.dy) / 2;
            path
              ..lineTo(start.dx, midY)
              ..lineTo(end.dx, midY)
              ..lineTo(end.dx, end.dy);
            arrowFromEnd = Offset(end.dx, midY);
            arrowFromStart = Offset(start.dx, midY);
            labelPos = Offset((start.dx + end.dx) / 2, midY);
          }
        case CanvasEdgeRouting.curved:
          path.cubicTo(ctrl1.dx, ctrl1.dy, ctrl2.dx, ctrl2.dy, end.dx, end.dy);
          labelPos = _cubicPoint(start, ctrl1, ctrl2, end, 0.5);
      }

      if (edge.arrowStyle == CanvasConnectorArrow.dashed) {
        _drawDashedPath(canvas, path, paint);
      } else {
        canvas.drawPath(path, paint);
      }

      if (edge.arrowStyle != CanvasConnectorArrow.line) {
        _drawArrowHead(canvas, arrowFromEnd, end, paint.color, isSelected ? 10 : 8);
      }
      if (edge.arrowStyle == CanvasConnectorArrow.bidirectional) {
        _drawArrowHead(
          canvas,
          arrowFromStart,
          start,
          paint.color,
          isSelected ? 10 : 8,
        );
      }

      if (edge.label.isNotEmpty) {
        _drawEdgeLabel(canvas, labelPos, edge.label, isSelected);
      }
    }
  }

  void _paintConnectingPreview(Canvas canvas) {
    if (connectingFromNodeId == null || connectingWorldEnd == null) return;
    final from = nodesById[connectingFromNodeId];
    if (from == null) return;
    final start = Offset(from.x + from.width / 2, from.y + from.height / 2);
    final end = connectingWorldEnd!;
    final paint = Paint()
      ..color = defaultEdgeColor.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(end.dx, end.dy);
    _drawDashedPath(canvas, path, paint);
    _drawArrowHead(canvas, start, end, paint.color, 9.0);
  }

  void _paintStrokes(Canvas canvas) {
    final allStrokes = [
      ...strokes,
      if (activeStroke != null) activeStroke!,
    ];
    final expanded = worldViewport.inflate(100);
    for (final s in allStrokes) {
      if (s.points.isEmpty) continue;
      final (minX, minY, maxX, maxY) = s.bounds;
      final bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
      if (!expanded.overlaps(bounds)) continue;

      final baseColor = parseCanvasHexColor(s.colorHex, defaultEdgeColor);
      final paint = Paint()
        ..color = s.isHighlighter ? baseColor.withValues(alpha: 0.32) : baseColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.isHighlighter ? s.strokeWidth * 4.5 : s.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final path = Path()..moveTo(s.points.first.x, s.points.first.y);
      if (s.points.length == 1) {
        path.lineTo(s.points.first.x + 0.1, s.points.first.y + 0.1);
      } else {
        for (int i = 1; i < s.points.length - 1; i++) {
          final p0 = s.points[i];
          final p1 = s.points[i + 1];
          final midX = (p0.x + p1.x) / 2;
          final midY = (p0.y + p1.y) / 2;
          path.quadraticBezierTo(p0.x, p0.y, midX, midY);
        }
        path.lineTo(s.points.last.x, s.points.last.y);
      }
      canvas.drawPath(path, paint);
    }
  }

  void _paintMarquee(Canvas canvas) {
    final rect = marqueeWorldRect;
    if (rect == null) return;
    canvas.drawRect(
      rect,
      Paint()..color = defaultEdgeColor.withValues(alpha: 0.10),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = defaultEdgeColor.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 / zoom,
    );
  }

  void _drawDashedPath(Canvas canvas, Path path, Paint paint) {
    const dashLen = 7.0;
    const gapLen = 5.0;
    for (final metric in path.computeMetrics()) {
      double dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist = next + gapLen;
      }
    }
  }

  void _drawArrowHead(
    Canvas canvas,
    Offset tail,
    Offset tip,
    Color color,
    double size,
  ) {
    final angle = math.atan2(tip.dy - tail.dy, tip.dx - tail.dx);
    const spread = 0.45;
    final p1 = Offset(
      tip.dx - size * math.cos(angle - spread),
      tip.dy - size * math.sin(angle - spread),
    );
    final p2 = Offset(
      tip.dx - size * math.cos(angle + spread),
      tip.dy - size * math.sin(angle + spread),
    );
    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  Offset _cubicPoint(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
    final u = 1.0 - t;
    final tt = t * t;
    final uu = u * u;
    final uuu = uu * u;
    final ttt = tt * t;
    return Offset(
      uuu * p0.dx + 3 * uu * t * p1.dx + 3 * u * tt * p2.dx + ttt * p3.dx,
      uuu * p0.dy + 3 * uu * t * p1.dy + 3 * u * tt * p2.dy + ttt * p3.dy,
    );
  }

  void _drawEdgeLabel(
    Canvas canvas,
    Offset center,
    String text,
    bool isSelected,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: labelTextColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 160);

    final rect = Rect.fromCenter(
      center: center,
      width: tp.width + 14,
      height: tp.height + 6,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    canvas.drawRRect(rrect, Paint()..color = labelBgColor);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 1.5 : 1.0
        ..color = isSelected
            ? defaultEdgeColor
            : labelTextColor.withValues(alpha: 0.2),
    );
    tp.paint(canvas, Offset(rect.left + 7, rect.top + 3));
  }

  @override
  bool shouldRepaint(covariant InfiniteCanvasPainter oldDelegate) => true;
}

/// Vector renderer for Whiteboard geometric shapes (rect, rounded rect, ellipse,
/// diamond, triangle, line, arrow, star) with fill, stroke, opacity & radius.
class ShapeVectorPainter extends CustomPainter {
  const ShapeVectorPainter({
    required this.shapeType,
    required this.fillColor,
    required this.strokeColor,
    required this.strokeWidth,
    required this.cornerRadius,
  });

  final CanvasShapeType shapeType;
  final Color fillColor;
  final Color strokeColor;
  final double strokeWidth;
  final double cornerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final pad = strokeWidth + 2;
    final rect = Rect.fromLTWH(
      pad,
      pad,
      math.max(4, size.width - pad * 2),
      math.max(4, size.height - pad * 2),
    );
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (shapeType) {
      case CanvasShapeType.rectangle:
        canvas.drawRect(rect, fillPaint);
        canvas.drawRect(rect, strokePaint);
      case CanvasShapeType.roundedRect:
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius));
        canvas.drawRRect(rr, fillPaint);
        canvas.drawRRect(rr, strokePaint);
      case CanvasShapeType.ellipse:
        canvas.drawOval(rect, fillPaint);
        canvas.drawOval(rect, strokePaint);
      case CanvasShapeType.diamond:
        final p = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom)
          ..lineTo(rect.left, rect.center.dy)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case CanvasShapeType.triangle:
        final p = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.bottom)
          ..lineTo(rect.left, rect.bottom)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case CanvasShapeType.line:
        canvas.drawLine(rect.centerLeft, rect.centerRight, strokePaint);
      case CanvasShapeType.arrow:
        canvas.drawLine(rect.centerLeft, rect.centerRight, strokePaint);
        final head = Path()
          ..moveTo(rect.right, rect.center.dy)
          ..lineTo(rect.right - 14, rect.center.dy - 9)
          ..moveTo(rect.right, rect.center.dy)
          ..lineTo(rect.right - 14, rect.center.dy + 9);
        canvas.drawPath(head, strokePaint);
      case CanvasShapeType.star:
        final p = Path();
        final cx = rect.center.dx;
        final cy = rect.center.dy;
        final outer = math.min(rect.width, rect.height) / 2;
        final inner = outer * 0.45;
        for (int i = 0; i < 10; i++) {
          final r = i.isEven ? outer : inner;
          final angle = -math.pi / 2 + i * math.pi / 5;
          final px = cx + r * math.cos(angle);
          final py = cy + r * math.sin(angle);
          if (i == 0) {
            p.moveTo(px, py);
          } else {
            p.lineTo(px, py);
          }
        }
        p.close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant ShapeVectorPainter oldDelegate) =>
      oldDelegate.shapeType != shapeType ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.cornerRadius != cornerRadius;
}
