import 'dart:io';

import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_painter.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// Semantic theme-aware card widget for every node on the Infinite Canvas,
/// supporting inline quick-branch `+` handles on selected nodes without leaving
/// the card.
class CanvasNodeCard extends StatelessWidget {
  const CanvasNodeCard({
    super.key,
    required this.node,
    required this.selected,
    required this.connectSource,
    required this.editorState,
    required this.onTap,
    required this.onDoubleTap,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onAddChildInDirection,
    required this.onStartConnect,
    required this.onDelete,
  });

  final CanvasNodeItem node;
  final bool selected;
  final bool connectSource;
  final EditorState editorState;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final ValueChanged<Offset> onDragDelta;
  final VoidCallback onDragEnd;

  /// Direction is an offset factor like `(1, 0)` right, `(-1, 0)` left,
  /// `(0, -1)` up, `(0, 1)` down.
  final ValueChanged<Offset> onAddChildInDirection;
  final VoidCallback onStartConnect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = parseCanvasHexColor(
      node.colorHex,
      theme.colorScheme.primary,
    );
    final isPill = node.shape == 'pill';
    final borderRadius = BorderRadius.circular(isPill ? 24 : 10);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onPanUpdate: (details) => onDragDelta(details.delta),
      onPanEnd: (_) => onDragEnd(),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: node.width,
            height: node.height,
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: borderRadius,
              border: Border.all(
                color: connectSource
                    ? Colors.amber
                    : selected
                        ? accent
                        : theme.dividerColor.withValues(alpha: 0.8),
                width: selected || connectSource ? 2.0 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: theme.brightness == Brightness.dark ? 0.35 : 0.08,
                  ),
                  blurRadius: selected ? 14 : 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: borderRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(height: 3.5, color: accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
                      child: _buildBodyByKind(context, theme, accent),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (selected) ...[
            Positioned(
              top: -32,
              right: 0,
              child: _SelectionFloatingBar(
                accent: accent,
                onEdit: onDoubleTap,
                onConnect: onStartConnect,
                onDelete: onDelete,
              ),
            ),
            Positioned(
              right: -12,
              top: node.height / 2 - 11,
              child: _BranchPortHandle(
                tooltip: 'Add connected node right',
                accent: accent,
                onTap: () => onAddChildInDirection(const Offset(1, 0)),
              ),
            ),
            Positioned(
              bottom: -12,
              left: node.width / 2 - 11,
              child: _BranchPortHandle(
                tooltip: 'Add connected node below',
                accent: accent,
                onTap: () => onAddChildInDirection(const Offset(0, 1)),
              ),
            ),
            Positioned(
              left: -12,
              top: node.height / 2 - 11,
              child: _BranchPortHandle(
                tooltip: 'Add connected node left',
                accent: accent,
                onTap: () => onAddChildInDirection(const Offset(-1, 0)),
              ),
            ),
            Positioned(
              top: -12,
              left: node.width / 2 - 11,
              child: _BranchPortHandle(
                tooltip: 'Add connected node above',
                accent: accent,
                onTap: () => onAddChildInDirection(const Offset(0, -1)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBodyByKind(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    switch (node.kind) {
      case CanvasCardKind.note:
        return _buildNoteContent(context, theme, accent);
      case CanvasCardKind.pageLink:
        return _buildPageLinkContent(context, theme, accent);
      case CanvasCardKind.databaseView:
        return _DatabaseCardContent(node: node, accent: accent);
      case CanvasCardKind.image:
        return _buildImageContent(theme);
      case CanvasCardKind.code:
        return _buildCodeContent(context, theme, accent);
      case CanvasCardKind.equation:
        return _buildEquationContent(theme, accent);
    }
  }

  Widget _buildNoteContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                node.title.isEmpty ? 'Untitled Idea' : node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.textTheme.bodyMedium?.color,
                ),
              ),
            ),
            if (node.linkedPageId.isNotEmpty)
              InkWell(
                onTap: () => NotelyNoteLinker.openLinkedNote(
                  context,
                  editorState,
                  node.linkedPageId,
                ),
                child: Icon(Icons.open_in_new_rounded, size: 13, color: accent),
              ),
          ],
        ),
        if (node.body.isNotEmpty) ...[
          const SizedBox(height: 4),
          Expanded(
            child: Text(
              node.body,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: theme.hintColor,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPageLinkContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.description_outlined, size: 14, color: accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                node.title.isEmpty
                    ? (node.linkedPageName.isEmpty
                        ? 'Linked Page'
                        : node.linkedPageName)
                    : node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          node.body.isEmpty ? 'Open linked note, screenplay, or novel' : node.body,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
        ),
        const Spacer(),
        if (node.linkedPageId.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              ),
              onPressed: () => NotelyNoteLinker.openLinkedNote(
                context,
                editorState,
                node.linkedPageId,
              ),
              icon: Icon(Icons.open_in_new_rounded, size: 12, color: accent),
              label: Text(
                'Open Page',
                style: TextStyle(fontSize: 11, color: accent),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildImageContent(ThemeData theme) {
    final file = node.imagePath.isNotEmpty ? File(node.imagePath) : null;
    final hasFile = file != null && file.existsSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          node.title.isEmpty ? 'Image Card' : node.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: hasFile
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(file, fit: BoxFit.cover),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Center(
                    child: Text(
                      'Double-click to pick local image',
                      style: TextStyle(fontSize: 11, color: theme.hintColor),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildCodeContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                node.codeLanguage.isEmpty ? 'code' : node.codeLanguage,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
            InkWell(
              onTap: () => Clipboard.setData(ClipboardData(text: node.body)),
              child: Icon(Icons.copy_rounded, size: 12, color: theme.hintColor),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(6),
            ),
            child: SingleChildScrollView(
              child: Text(
                node.body,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEquationContent(ThemeData theme, Color accent) {
    final tex = node.equationTex.trim().isEmpty ? 'x^2 + y^2 = r^2' : node.equationTex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.functions_rounded, size: 13, color: accent),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                node.title.isEmpty ? 'Equation' : node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(
                tex,
                textStyle: TextStyle(
                  fontSize: 13,
                  color: theme.textTheme.bodyMedium?.color,
                ),
                onErrorFallback: (_) => Text(
                  tex,
                  style: TextStyle(fontSize: 11, color: theme.hintColor),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DatabaseCardContent extends StatefulWidget {
  const _DatabaseCardContent({
    required this.node,
    required this.accent,
  });

  final CanvasNodeItem node;
  final Color accent;

  @override
  State<_DatabaseCardContent> createState() => _DatabaseCardContentState();
}

class _DatabaseCardContentState extends State<_DatabaseCardContent> {
  int _rowCount = 0;
  int _fieldCount = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  @override
  void didUpdateWidget(covariant _DatabaseCardContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.linkedDbViewId != widget.node.linkedDbViewId) {
      _loadStats();
    }
  }

  Future<void> _loadStats() async {
    final viewId = widget.node.linkedDbViewId;
    if (viewId.isEmpty) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    final db = await DatabaseViewBackendService(viewId: viewId)
        .openDatabase()
        .fold<DatabasePB?>((d) => d, (_) => null);
    final fields = await FieldBackendService.getFields(viewId: viewId)
        .fold<List<FieldPB>>((f) => f, (_) => []);
    if (!mounted) return;
    setState(() {
      _rowCount = db?.rows.length ?? 0;
      _fieldCount = fields.length;
      _loaded = true;
    });
  }

  Future<void> _openDatabase() async {
    if (widget.node.linkedDbViewId.isEmpty) return;
    final view = await ViewBackendService.getView(widget.node.linkedDbViewId)
        .fold<ViewPB?>((v) => v, (_) => null);
    if (view != null && getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().openTab(view);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.table_chart_outlined, size: 14, color: widget.accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                widget.node.linkedDbName.isEmpty
                    ? widget.node.title
                    : widget.node.linkedDbName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (!_loaded)
          Text(
            'Loading database...',
            style: TextStyle(fontSize: 11, color: theme.hintColor),
          )
        else if (widget.node.linkedDbViewId.isEmpty)
          Text(
            'Double-click to link a local database',
            style: TextStyle(fontSize: 11, color: theme.hintColor),
          )
        else
          Text(
            '$_rowCount rows · $_fieldCount properties',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          ),
        const Spacer(),
        if (widget.node.linkedDbViewId.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              ),
              onPressed: _openDatabase,
              icon: Icon(
                Icons.open_in_new_rounded,
                size: 12,
                color: widget.accent,
              ),
              label: Text(
                'Open Database',
                style: TextStyle(fontSize: 11, color: widget.accent),
              ),
            ),
          ),
      ],
    );
  }
}

class _SelectionFloatingBar extends StatelessWidget {
  const _SelectionFloatingBar({
    required this.accent,
    required this.onEdit,
    required this.onConnect,
    required this.onDelete,
  });

  final Color accent;
  final VoidCallback onEdit;
  final VoidCallback onConnect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      color: theme.cardColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Edit card',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: Icon(Icons.edit_outlined, size: 14, color: accent),
              onPressed: onEdit,
            ),
            IconButton(
              tooltip: 'Connect to another card',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: const Icon(Icons.polyline_outlined, size: 14),
              onPressed: onConnect,
            ),
            IconButton(
              tooltip: 'Delete card',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 14,
                color: theme.colorScheme.error,
              ),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchPortHandle extends StatelessWidget {
  const _BranchPortHandle({
    required this.tooltip,
    required this.accent,
    required this.onTap,
  });

  final String tooltip;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            border: Border.all(
              color: Theme.of(context).cardColor,
              width: 2,
            ),
          ),
          child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
        ),
      ),
    );
  }
}
