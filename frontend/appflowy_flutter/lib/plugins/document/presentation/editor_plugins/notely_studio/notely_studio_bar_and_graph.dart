import 'dart:math' as math;

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:universal_platform/universal_platform.dart';

/// Obsidian-style Backlinks & Outgoing Links panel shown in the document footer.
class NotelyBacklinksFooter extends StatefulWidget {
  const NotelyBacklinksFooter({
    super.key,
    required this.editorState,
    required this.currentViewId,
  });

  final EditorState editorState;
  final String currentViewId;

  @override
  State<NotelyBacklinksFooter> createState() => _NotelyBacklinksFooterState();
}

class _NotelyBacklinksFooterState extends State<NotelyBacklinksFooter> {
  Future<NotelyGraphData>? _graphFuture;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant NotelyBacklinksFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentViewId != widget.currentViewId) {
      _refresh();
    }
  }

  void _refresh() {
    if (widget.currentViewId.isEmpty) return;
    setState(() {
      _graphFuture = NotelyNoteLinker.buildKnowledgeGraph(widget.currentViewId);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.currentViewId.isEmpty || _graphFuture == null) {
      return const SizedBox.shrink();
    }

    final horizontalPad = UniversalPlatform.isMobile ? 16.0 : 44.0;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return FutureBuilder<NotelyGraphData>(
      future: _graphFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return const SizedBox.shrink();
        if (data.incomingToCurrent.isEmpty && data.outgoingFromCurrent.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.cardColor.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: theme.dividerColor.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          _expanded
                              ? Icons.expand_more_rounded
                              : Icons.chevron_right_rounded,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.link_rounded,
                          size: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Backlinks (${data.incomingToCurrent.length}) · Outgoing (${data.outgoingFromCurrent.length})',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (_expanded) ...[
                          IconButton(
                            tooltip: 'Refresh links',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.refresh_rounded,
                              size: 14,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            onPressed: _refresh,
                          ),
                          TextButton(
                            onPressed: () => showNotelyKnowledgeGraphDialog(
                              context,
                              editorState: widget.editorState,
                              currentViewId: widget.currentViewId,
                            ),
                            child: const Text(
                              'Graph',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_expanded) ...[
                  if (data.incomingToCurrent.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Backlinks',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final v in data.incomingToCurrent)
                          _buildNoteLinkButton(context, v),
                      ],
                    ),
                  ],
                  if (data.outgoingFromCurrent.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Outgoing links',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final v in data.outgoingFromCurrent)
                          _buildNoteLinkButton(context, v),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNoteLinkButton(BuildContext context, ViewPB view) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => NotelyNoteLinker.openLinkedNote(
        context,
        widget.editorState,
        view.id,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NotelyViewIcon.fromView(
              view,
              size: 13,
              fallbackIcon: Icons.description_outlined,
            ),
            const SizedBox(width: 5),
            Text(
              view.nameOrDefault,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showNotelyKnowledgeGraphDialog(
  BuildContext context, {
  required EditorState editorState,
  required String currentViewId,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _NotelyKnowledgeGraphModal(
      parentContext: context,
      editorState: editorState,
      currentViewId: currentViewId,
    ),
  );
}

class _NotelyKnowledgeGraphModal extends StatefulWidget {
  const _NotelyKnowledgeGraphModal({
    required this.parentContext,
    required this.editorState,
    required this.currentViewId,
  });

  final BuildContext parentContext;
  final EditorState editorState;
  final String currentViewId;

  @override
  State<_NotelyKnowledgeGraphModal> createState() =>
      _NotelyKnowledgeGraphModalState();
}

class _NotelyKnowledgeGraphModalState
    extends State<_NotelyKnowledgeGraphModal> {
  NotelyGraphData? _graph;
  bool _loading = true;
  String _filter = '';
  final Map<String, Offset> _positions = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data =
        await NotelyNoteLinker.buildKnowledgeGraph(widget.currentViewId);
    _computeForceDirectedPositions(data);
    if (!mounted) return;
    setState(() {
      _graph = data;
      _loading = false;
    });
  }

  void _computeForceDirectedPositions(NotelyGraphData data) {
    final ids = data.viewsById.keys.toList();
    if (ids.isEmpty) return;

    const cx = 500.0;
    const cy = 340.0;
    final n = ids.length;
    for (int i = 0; i < n; i++) {
      final id = ids[i];
      if (id == widget.currentViewId) {
        _positions[id] = const Offset(cx, cy);
      } else {
        final angle = (2 * math.pi * i) / math.max(1, n);
        final radius = 170.0 + (i % 3) * 55.0;
        _positions[id] = Offset(
          cx + radius * math.cos(angle),
          cy + radius * math.sin(angle),
        );
      }
    }

    // Run 60 iterations of spring-repulsion relaxation for clean Obsidian-like clustering
    for (int iter = 0; iter < 60; iter++) {
      final disp = <String, Offset>{for (final id in ids) id: Offset.zero};

      for (int i = 0; i < n; i++) {
        for (int j = i + 1; j < n; j++) {
          final a = ids[i];
          final b = ids[j];
          final delta = _positions[a]! - _positions[b]!;
          final dist = math.max(24.0, delta.distance);
          final repulse = (9500.0 / (dist * dist)).clamp(0.0, 18.0);
          final dir = delta / dist;
          disp[a] = disp[a]! + dir * repulse;
          disp[b] = disp[b]! - dir * repulse;
        }
      }

      for (final edge in data.edges) {
        final pa = _positions[edge.fromId];
        final pb = _positions[edge.toId];
        if (pa == null || pb == null) continue;
        final delta = pb - pa;
        final dist = math.max(1.0, delta.distance);
        final pull = ((dist - 165.0) * 0.05).clamp(-14.0, 14.0);
        final dir = delta / dist;
        disp[edge.fromId] = disp[edge.fromId]! + dir * pull;
        disp[edge.toId] = disp[edge.toId]! - dir * pull;
      }

      for (final id in ids) {
        if (id == widget.currentViewId) continue;
        final next = _positions[id]! + disp[id]!;
        _positions[id] = Offset(
          next.dx.clamp(80.0, 920.0),
          next.dy.clamp(60.0, 620.0),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final graph = _graph;

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 980,
        height: 680,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: theme.cardColor,
              child: Row(
                children: [
                  Icon(
                    Icons.hub_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Notely Knowledge Graph & Backlinks',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Filter notes...',
                        prefixIcon: const Icon(Icons.search, size: 16),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (v) => setState(() => _filter = v.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading || graph == null
                  ? const Center(child: CircularProgressIndicator())
                  : Container(
                      color: theme.scaffoldBackgroundColor,
                      child: InteractiveViewer(
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(400),
                        minScale: 0.4,
                        child: SizedBox(
                          width: 1000,
                          height: 680,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _GraphEdgePainter(
                                    edges: graph.edges,
                                    positions: _positions,
                                    currentViewId: widget.currentViewId,
                                    isDark: isDark,
                                  ),
                                ),
                              ),
                              for (final entry in graph.viewsById.entries)
                                if (_filter.isEmpty ||
                                    entry.value.name
                                        .toLowerCase()
                                        .contains(_filter.toLowerCase()))
                                  _buildGraphNode(entry.value, isDark),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGraphNode(ViewPB view, bool isDark) {
    final theme = Theme.of(context);
    final pos = _positions[view.id] ?? const Offset(500, 340);
    final isCurrent = view.id == widget.currentViewId;
    final color = isCurrent
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return Positioned(
      left: pos.dx - 70,
      top: pos.dy - 22,
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).pop();
          if (!isCurrent) {
            NotelyNoteLinker.openLinkedNote(
              widget.parentContext,
              widget.editorState,
              view.id,
            );
          }
        },
        onPanUpdate: (d) {
          setState(() {
            _positions[view.id] = Offset(
              (pos.dx + d.delta.dx).clamp(50.0, 950.0),
              (pos.dy + d.delta.dy).clamp(40.0, 640.0),
            );
          });
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: isCurrent ? 22 : 16,
              height: isCurrent ? 22 : 16,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.5),
                    blurRadius: isCurrent ? 14 : 8,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Container(
              constraints: const BoxConstraints(maxWidth: 140),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.cardColor.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: color.withValues(alpha: isCurrent ? 0.8 : 0.35),
                ),
              ),
              child: Text(
                view.name.isEmpty ? 'Untitled' : view.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GraphEdgePainter extends CustomPainter {
  _GraphEdgePainter({
    required this.edges,
    required this.positions,
    required this.currentViewId,
    required this.isDark,
  });

  final List<NotelyLinkEdge> edges;
  final Map<String, Offset> positions;
  final String currentViewId;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in edges) {
      final a = positions[e.fromId];
      final b = positions[e.toId];
      if (a == null || b == null) continue;
      final touchesCurrent =
          e.fromId == currentViewId || e.toId == currentViewId;
      final paint = Paint()
        ..color = touchesCurrent
            ? const Color(0xFF1A6DC4).withValues(alpha: 0.72)
            : (isDark ? Colors.white30 : Colors.black26)
        ..strokeWidth = touchesCurrent ? 2.2 : 1.3;
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GraphEdgePainter oldDelegate) => true;
}
