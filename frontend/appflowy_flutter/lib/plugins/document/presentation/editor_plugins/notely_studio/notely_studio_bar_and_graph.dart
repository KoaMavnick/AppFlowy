import 'dart:math' as math;

import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/mind_map_canvas_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_writing_formats.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/visual_wiki_board_block.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:universal_platform/universal_platform.dart';

/// Quick action bar placed above every note for 1-click access to:
/// - Mind Map & Freeform Canvas
/// - Canva-style Visual Wiki Studio
/// - Obsidian `[[Wiki-Link]]` note linker / creator
/// - Interactive Knowledge Graph & Backlinks
class NotelyStudioQuickBar extends StatelessWidget {
  const NotelyStudioQuickBar({
    super.key,
    required this.editorState,
  });

  final EditorState editorState;

  /// Screenplay + Novel formatting menu: turns the current line into any
  /// writing element, or inserts a full template.
  Widget _buildWritingMenu(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Screenplay & novel formats',
      onSelected: (value) async {
        if (value == '__screenplay_template') {
          await NotelyWritingFormats.insertNodes(
            editorState,
            NotelyWritingFormats.screenplayTemplate(),
          );
        } else if (value == '__novel_template') {
          await NotelyWritingFormats.insertNodes(
            editorState,
            NotelyWritingFormats.novelTemplate(),
          );
        } else {
          await NotelyWritingFormats.convertSelectionTo(editorState, value);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            'SCREENPLAY  (Tab cycles type, Enter flows to next)',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
        for (final e in NotelyWritingFormats.screenplayElements)
          PopupMenuItem<String>(
            value: e.type,
            height: 36,
            child: Row(
              children: [
                Icon(e.icon, size: 17),
                const SizedBox(width: 10),
                Text(e.label),
              ],
            ),
          ),
        const PopupMenuItem<String>(
          value: '__screenplay_template',
          height: 36,
          child: Text('+ Insert screenplay template'),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            'NOVEL / FICTION',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
        for (final e in NotelyWritingFormats.novelElements)
          PopupMenuItem<String>(
            value: e.type,
            height: 36,
            child: Row(
              children: [
                Icon(e.icon, size: 17),
                const SizedBox(width: 10),
                Text(e.label),
              ],
            ),
          ),
        const PopupMenuItem<String>(
          value: '__novel_template',
          height: 36,
          child: Text('+ Insert novel template'),
        ),
      ],
      child: const _StudioChipBody(
        icon: Icons.edit_note_rounded,
        color: Color(0xFFF59E0B),
        label: 'Writing formats \u25be',
      ),
    );
  }

  Future<void> _insertStudioNode(Node newNode) async {
    final selection = editorState.selection;
    final rootChildren = editorState.document.root.children;
    final insertIndex = selection != null && selection.end.path.isNotEmpty
        ? (selection.end.path.first + 1).clamp(0, rootChildren.length)
        : rootChildren.length;
    final txn = editorState.transaction
      ..insertNode([insertIndex], newNode)
      ..insertNode([insertIndex + 1], paragraphNode());
    await editorState.apply(txn);
  }

  @override
  Widget build(BuildContext context) {
    final docBloc = context.read<DocumentBloc?>();
    final currentViewId = docBloc?.documentId ?? '';
    final horizontalPad = UniversalPlatform.isMobile ? 16.0 : 44.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 6, horizontalPad, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _StudioActionChip(
              icon: Icons.account_tree_rounded,
              color: const Color(0xFF4F46E5),
              label: '+ Mind Map / Canvas',
              onTap: () => _insertStudioNode(mindMapCanvasNode()),
            ),
            const SizedBox(width: 8),
            _StudioActionChip(
              icon: Icons.dashboard_customize_rounded,
              color: const Color(0xFFEC4899),
              label: '+ Visual Wiki (Canva)',
              onTap: () => _insertStudioNode(visualWikiBoardNode()),
            ),
            const SizedBox(width: 8),
            _StudioActionChip(
              icon: Icons.link_rounded,
              color: const Color(0xFF0EA5E9),
              label: '[[ Link Note',
              onTap: () => NotelyNoteLinker.insertInlineWikiLink(
                context,
                editorState,
                currentViewId,
              ),
            ),
            const SizedBox(width: 8),
            _StudioActionChip(
              icon: Icons.hub_rounded,
              color: const Color(0xFF10B981),
              label: 'Note Graph & Backlinks',
              onTap: () => showNotelyKnowledgeGraphDialog(
                context,
                editorState: editorState,
                currentViewId: currentViewId,
              ),
            ),
            const SizedBox(width: 8),
            _buildWritingMenu(context),
          ],
        ),
      ),
    );
  }
}

class _StudioActionChip extends StatelessWidget {
  const _StudioActionChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: color.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14.5, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return FutureBuilder<NotelyGraphData>(
      future: _graphFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return const SizedBox.shrink();
        if (data.incomingToCurrent.isEmpty && data.outgoingFromCurrent.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 24, horizontalPad, 16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E293B).withValues(alpha: 0.55)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.hub_rounded,
                      size: 16,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Connected Notes (${data.incomingToCurrent.length} backlinks · ${data.outgoingFromCurrent.length} outgoing)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Refresh links',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      onPressed: _refresh,
                    ),
                    TextButton.icon(
                      onPressed: () => showNotelyKnowledgeGraphDialog(
                        context,
                        editorState: widget.editorState,
                        currentViewId: widget.currentViewId,
                      ),
                      icon: const Icon(Icons.bubble_chart_rounded, size: 15),
                      label: const Text(
                        'Open Graph',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                if (data.incomingToCurrent.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Linked to this note (Backlinks):',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in data.incomingToCurrent)
                        _buildNotePill(context, v, incoming: true),
                    ],
                  ),
                ],
                if (data.outgoingFromCurrent.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Outgoing links from this note:',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in data.outgoingFromCurrent)
                        _buildNotePill(context, v, incoming: false),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotePill(
    BuildContext context,
    ViewPB view, {
    required bool incoming,
  }) {
    final color = incoming ? const Color(0xFF10B981) : const Color(0xFF6366F1);
    final iconStr = view.icon.value.isNotEmpty ? view.icon.value : '📄';
    return ActionChip(
      visualDensity: VisualDensity.compact,
      avatar: Text(iconStr, style: const TextStyle(fontSize: 12)),
      label: Text(
        view.name,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      onPressed: () => NotelyNoteLinker.openLinkedNote(
        context,
        widget.editorState,
        view.id,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              child: Row(
                children: [
                  const Icon(
                    Icons.hub_rounded,
                    color: Color(0xFF10B981),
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
                      color: isDark
                          ? const Color(0xFF0B1120)
                          : const Color(0xFFF8FAFC),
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
    final pos = _positions[view.id] ?? const Offset(500, 340);
    final isCurrent = view.id == widget.currentViewId;
    final color =
        isCurrent ? const Color(0xFF10B981) : const Color(0xFF6366F1);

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
                color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                    .withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: color.withValues(alpha: isCurrent ? 0.8 : 0.3),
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
            ? const Color(0xFF10B981).withValues(alpha: 0.75)
            : (isDark ? Colors.white30 : Colors.black26)
        ..strokeWidth = touchesCurrent ? 2.2 : 1.3;
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GraphEdgePainter oldDelegate) => true;
}

/// Pill used as the visual for popup-menu chips in the studio bar.
class _StudioChipBody extends StatelessWidget {
  const _StudioChipBody({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14.5, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : const Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }
}
