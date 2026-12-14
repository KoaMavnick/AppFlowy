import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class MermaidBlockKeys {
  const MermaidBlockKeys._();

  static const String type = 'notely_mermaid';
  static const String source = 'source';
}

enum MermaidDiagramKind { flowchart, sequence }

class MermaidNode {
  MermaidNode({
    required this.id,
    required this.label,
    this.shape = 'rect', // rect, round, diamond, circle
  });
  final String id;
  final String label;
  final String shape;
}

class MermaidEdge {
  MermaidEdge({
    required this.fromId,
    required this.toId,
    this.label = '',
    this.dashed = false,
  });
  final String fromId;
  final String toId;
  final String label;
  final bool dashed;
}

class ParsedMermaidDiagram {
  const ParsedMermaidDiagram({
    required this.kind,
    required this.direction,
    required this.nodes,
    required this.edges,
  });

  final MermaidDiagramKind kind;
  final String direction; // TD | LR
  final List<MermaidNode> nodes;
  final List<MermaidEdge> edges;
}

/// Offline Mermaid parser supporting `flowchart TD/LR`, `graph TD/LR`,
/// `stateDiagram-v2`, and `sequenceDiagram`.
ParsedMermaidDiagram parseMermaidSource(String raw) {
  final lines = raw
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('%%'))
      .toList();

  var kind = MermaidDiagramKind.flowchart;
  var direction = 'TD';
  final nodeMap = <String, MermaidNode>{};
  final edges = <MermaidEdge>[];

  MermaidNode ensureNode(String token) {
    final t = token.trim();
    final boxMatch = RegExp(r'^([A-Za-z0-9_]+)\[(.*?)\]$').firstMatch(t);
    if (boxMatch != null) {
      final id = boxMatch.group(1)!;
      final label = boxMatch.group(2)!;
      return nodeMap.putIfAbsent(id, () => MermaidNode(id: id, label: label));
    }
    final roundMatch = RegExp(r'^([A-Za-z0-9_]+)\((.*?)\)$').firstMatch(t);
    if (roundMatch != null) {
      final id = roundMatch.group(1)!;
      final label = roundMatch.group(2)!;
      return nodeMap.putIfAbsent(
        id,
        () => MermaidNode(id: id, label: label, shape: 'round'),
      );
    }
    final diamMatch = RegExp(r'^([A-Za-z0-9_]+)\{(.*?)\}$').firstMatch(t);
    if (diamMatch != null) {
      final id = diamMatch.group(1)!;
      final label = diamMatch.group(2)!;
      return nodeMap.putIfAbsent(
        id,
        () => MermaidNode(id: id, label: label, shape: 'diamond'),
      );
    }
    final id = t.replaceAll(RegExp('[^A-Za-z0-9_ ]'), '').trim();
    final safeId = id.isEmpty ? 'N${nodeMap.length + 1}' : id;
    return nodeMap.putIfAbsent(safeId, () => MermaidNode(id: safeId, label: safeId));
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (i == 0) {
      if (line.startsWith('sequenceDiagram')) {
        kind = MermaidDiagramKind.sequence;
        continue;
      }
      if (line.startsWith('flowchart') || line.startsWith('graph')) {
        if (line.contains('LR') || line.contains('RL')) direction = 'LR';
        continue;
      }
      if (line.startsWith('stateDiagram')) {
        continue;
      }
    }

    if (kind == MermaidDiagramKind.sequence) {
      if (line.startsWith('participant ')) {
        final name = line.substring('participant '.length).trim();
        ensureNode(name);
        continue;
      }
      final seqMatch = RegExp(r'^([^:-]+?)\s*(->>|-->>|->|-->)\s*([^:]+?)(?::\s*(.*))?$')
          .firstMatch(line);
      if (seqMatch != null) {
        final from = ensureNode(seqMatch.group(1)!);
        final op = seqMatch.group(2)!;
        final to = ensureNode(seqMatch.group(3)!);
        final msg = (seqMatch.group(4) ?? '').trim();
        edges.add(
          MermaidEdge(
            fromId: from.id,
            toId: to.id,
            label: msg,
            dashed: op.contains('--'),
          ),
        );
      }
      continue;
    }

    // Flowchart / State edge patterns: A -->|label| B or A --> B or A -.-> B
    final labeled = RegExp(r'^(.+?)\s*(-->|-.->|==>|--)\s*\|([^|]+)\|\s*(.+)$')
        .firstMatch(line);
    if (labeled != null) {
      final from = ensureNode(labeled.group(1)!);
      final op = labeled.group(2)!;
      final label = labeled.group(3)!.trim();
      final to = ensureNode(labeled.group(4)!);
      edges.add(
        MermaidEdge(
          fromId: from.id,
          toId: to.id,
          label: label,
          dashed: op.contains('.'),
        ),
      );
      continue;
    }

    final plain = RegExp(r'^(.+?)\s*(-->|-.->|==>)\s*(.+)$').firstMatch(line);
    if (plain != null) {
      final from = ensureNode(plain.group(1)!);
      final op = plain.group(2)!;
      final to = ensureNode(plain.group(3)!);
      edges.add(
        MermaidEdge(
          fromId: from.id,
          toId: to.id,
          dashed: op.contains('.'),
        ),
      );
      continue;
    }

    ensureNode(line);
  }

  return ParsedMermaidDiagram(
    kind: kind,
    direction: direction,
    nodes: nodeMap.values.toList(),
    edges: edges,
  );
}

const String _defaultMermaidSource = '''flowchart LR
  A[Idea] --> B{Validate}
  B -->|Yes| C[Build Feature]
  B -->|No| D(Revise Plan)''';

Node mermaidBlockNode({String source = _defaultMermaidSource}) {
  return Node(
    type: MermaidBlockKeys.type,
    attributes: {MermaidBlockKeys.source: source},
  );
}

final SelectionMenuItem mermaidBlockSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Mermaid Diagram',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.schema_outlined,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['mermaid', 'diagram', 'flowchart', 'sequence', 'chart'],
  nodeBuilder: (_, __) => mermaidBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class MermaidBlockComponentBuilder extends BlockComponentBuilder {
  MermaidBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return MermaidBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class MermaidBlockWidget extends BlockComponentStatefulWidget {
  const MermaidBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<MermaidBlockWidget> createState() => _MermaidBlockWidgetState();
}

class _MermaidBlockWidgetState extends State<MermaidBlockWidget> {
  late EditorState _editorState;
  late TextEditingController _ctrl;
  bool _showSource = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.node.attributes[MermaidBlockKeys.source] as String? ??
          _defaultMermaidSource,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save(String src) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {MermaidBlockKeys.source: src});
    await _editorState.apply(txn);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parsed = parseMermaidSource(_ctrl.text);

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.schema_outlined,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                const Text(
                  'Mermaid Diagram (Offline)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _showSource = !_showSource),
                  child: Text(_showSource ? 'Preview Only' : 'Edit Source'),
                ),
              ],
            ),
          ),
          if (_showSource)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: TextField(
                controller: _ctrl,
                minLines: 4,
                maxLines: 10,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  setState(() {});
                  _save(v);
                },
              ),
            ),
          SizedBox(
            height: 240,
            child: parsed.nodes.isEmpty
                ? Center(
                    child: Text(
                      'Enter Mermaid syntax (flowchart TD/LR or sequenceDiagram)',
                      style: TextStyle(color: theme.hintColor),
                    ),
                  )
                : InteractiveViewer(
                    constrained: false,
                    boundaryMargin: const EdgeInsets.all(80),
                    child: CustomPaint(
                      size: Size(
                        math.max(540, parsed.nodes.length * 170.0),
                        parsed.kind == MermaidDiagramKind.sequence
                            ? math.max(240, parsed.edges.length * 46.0 + 100)
                            : 240,
                      ),
                      painter: _MermaidPainter(
                        diagram: parsed,
                        accent: theme.colorScheme.primary,
                        cardColor: theme.scaffoldBackgroundColor,
                        textColor: theme.colorScheme.onSurface,
                        borderColor: theme.dividerColor,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}

class _MermaidPainter extends CustomPainter {
  const _MermaidPainter({
    required this.diagram,
    required this.accent,
    required this.cardColor,
    required this.textColor,
    required this.borderColor,
  });

  final ParsedMermaidDiagram diagram;
  final Color accent;
  final Color cardColor;
  final Color textColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (diagram.kind == MermaidDiagramKind.sequence) {
      _paintSequence(canvas, size);
      return;
    }

    final count = diagram.nodes.length;
    final rects = <String, Rect>{};
    final isHorizontal = diagram.direction == 'LR';

    for (var i = 0; i < count; i++) {
      final n = diagram.nodes[i];
      final x = isHorizontal
          ? 28.0 + i * 165.0
          : (size.width / 2 - 64 + ((i.isEven ? -1 : 1) * (i > 0 ? 75 : 0)));
      final y = isHorizontal ? 86.0 + (i.isOdd ? 28.0 : -20.0) : 20.0 + i * 74.0;
      rects[n.id] = Rect.fromLTWH(x, y, 128, 44);
    }

    final edgePaint = Paint()
      ..color = accent.withValues(alpha: 0.78)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;

    for (final e in diagram.edges) {
      final a = rects[e.fromId];
      final b = rects[e.toId];
      if (a == null || b == null) continue;
      final start = isHorizontal ? a.centerRight : a.bottomCenter;
      final end = isHorizontal ? b.centerLeft : b.topCenter;
      canvas.drawLine(start, end, edgePaint);

      final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
      const sz = 7.0;
      canvas.drawLine(
        end,
        Offset(end.dx - sz * math.cos(angle - 0.5), end.dy - sz * math.sin(angle - 0.5)),
        edgePaint,
      );
      canvas.drawLine(
        end,
        Offset(end.dx - sz * math.cos(angle + 0.5), end.dy - sz * math.sin(angle + 0.5)),
        edgePaint,
      );

      if (e.label.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: e.label,
            style: TextStyle(fontSize: 10, color: textColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 100);
        final mid = Offset(
          (start.dx + end.dx) / 2 - tp.width / 2,
          (start.dy + end.dy) / 2 - tp.height - 2,
        );
        tp.paint(canvas, mid);
      }
    }

    final fillPaint = Paint()..color = cardColor;
    final borderPaint = Paint()
      ..color = accent
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (final n in diagram.nodes) {
      final rect = rects[n.id]!;
      if (n.shape == 'diamond') {
        final p = ui.Path()
          ..moveTo(rect.center.dx, rect.top - 4)
          ..lineTo(rect.right + 4, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom + 4)
          ..lineTo(rect.left - 4, rect.center.dy)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, borderPaint);
      } else {
        final rr = RRect.fromRectAndRadius(
          rect,
          Radius.circular(n.shape == 'round' ? 20 : 6),
        );
        canvas.drawRRect(rr, fillPaint);
        canvas.drawRRect(rr, borderPaint);
      }
      final tp = TextPainter(
        text: TextSpan(
          text: n.label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '...',
      )..layout(maxWidth: rect.width - 12);
      tp.paint(
        canvas,
        Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2),
      );
    }
  }

  void _paintSequence(Canvas canvas, Size size) {
    final xById = <String, double>{};
    for (var i = 0; i < diagram.nodes.length; i++) {
      final x = 70.0 + i * 160.0;
      xById[diagram.nodes[i].id] = x;
      final box = Rect.fromCenter(center: Offset(x, 28), width: 112, height: 32);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(6)),
        Paint()..color = cardColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(6)),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: diagram.nodes[i].label,
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 100);
      tp.paint(canvas, Offset(x - tp.width / 2, 28 - tp.height / 2));

      canvas.drawLine(
        Offset(x, 44),
        Offset(x, size.height - 16),
        Paint()
          ..color = borderColor
          ..strokeWidth = 1.2,
      );
    }

    for (var i = 0; i < diagram.edges.length; i++) {
      final e = diagram.edges[i];
      final x1 = xById[e.fromId] ?? 70;
      final x2 = xById[e.toId] ?? 230;
      final y = 78.0 + i * 42.0;
      canvas.drawLine(
        Offset(x1, y),
        Offset(x2, y),
        Paint()
          ..color = accent
          ..strokeWidth = 1.6,
      );
      if (e.label.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: e.label,
            style: TextStyle(fontSize: 10.5, color: textColor),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 140);
        tp.paint(canvas, Offset((x1 + x2) / 2 - tp.width / 2, y - 16));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MermaidPainter oldDelegate) => true;
}
