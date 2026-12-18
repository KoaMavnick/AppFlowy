import 'dart:io';

import 'package:appflowy/core/helpers/url_launcher.dart';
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
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// Card / Shape / Embed rendered on the Infinite Whiteboard supporting:
/// - Direct in-place text editing without a popup dialog
/// - Working `/` slash commands inside card bodies
/// - Free corner/edge resizing & rotation handle
/// - Optional "Open in Popup / Full Page" button
class CanvasNodeCard extends StatefulWidget {
  const CanvasNodeCard({
    super.key,
    required this.node,
    required this.selected,
    required this.connectSource,
    required this.editorState,
    required this.onTap,
    required this.onOpenPopup,
    required this.onNodeChanged,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onResizeDelta,
    required this.onRotateRad,
    required this.onAddChildInDirection,
    required this.onStartConnect,
    required this.onToggleLock,
    required this.onBringToFront,
    required this.onDelete,
  });

  final CanvasNodeItem node;
  final bool selected;
  final bool connectSource;
  final EditorState editorState;
  final VoidCallback onTap;
  final VoidCallback onOpenPopup;
  final VoidCallback onNodeChanged;
  final ValueChanged<Offset> onDragDelta;
  final VoidCallback onDragEnd;
  final void Function(Alignment handle, Offset delta) onResizeDelta;
  final ValueChanged<double> onRotateRad;
  final ValueChanged<Offset> onAddChildInDirection;
  final VoidCallback onStartConnect;
  final VoidCallback onToggleLock;
  final VoidCallback onBringToFront;
  final VoidCallback onDelete;

  @override
  State<CanvasNodeCard> createState() => _CanvasNodeCardState();
}

class WhiteboardSlashCommand {
  const WhiteboardSlashCommand({
    required this.cmd,
    required this.label,
    required this.keywords,
    required this.snippet,
    required this.icon,
    this.targetKind,
  });

  final String cmd;
  final String label;
  final List<String> keywords;
  final String snippet;
  final IconData icon;
  final CanvasCardKind? targetKind;
}

/// Unified whiteboard slash-command catalog mirroring the main editor's
/// `/` block types for in-place use inside both shapes and cards.
const List<WhiteboardSlashCommand> kWhiteboardSlashCommands = [
  WhiteboardSlashCommand(
    cmd: 'h1',
    label: 'Heading 1',
    keywords: ['heading', 'h1', 'title'],
    snippet: '# ',
    icon: Icons.title,
  ),
  WhiteboardSlashCommand(
    cmd: 'h2',
    label: 'Heading 2',
    keywords: ['heading', 'h2', 'subtitle'],
    snippet: '## ',
    icon: Icons.text_fields,
  ),
  WhiteboardSlashCommand(
    cmd: 'h3',
    label: 'Heading 3',
    keywords: ['heading', 'h3'],
    snippet: '### ',
    icon: Icons.format_size,
  ),
  WhiteboardSlashCommand(
    cmd: 'bullet',
    label: 'Bulleted List',
    keywords: ['list', 'bullet', 'ul'],
    snippet: '• ',
    icon: Icons.format_list_bulleted,
  ),
  WhiteboardSlashCommand(
    cmd: 'numbered',
    label: 'Numbered List',
    keywords: ['list', 'numbered', 'ol'],
    snippet: '1. ',
    icon: Icons.format_list_numbered,
  ),
  WhiteboardSlashCommand(
    cmd: 'todo',
    label: 'To-Do Checkbox',
    keywords: ['todo', 'task', 'checkbox', 'check'],
    snippet: '[ ] ',
    icon: Icons.check_box_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'toggle',
    label: 'Toggle List',
    keywords: ['toggle', 'collapse', 'accordion'],
    snippet: '▸ ',
    icon: Icons.arrow_right_rounded,
  ),
  WhiteboardSlashCommand(
    cmd: 'callout',
    label: 'Callout',
    keywords: ['callout', 'note', 'info', 'banner'],
    snippet: '💡 Callout: ',
    icon: Icons.lightbulb_outline,
  ),
  WhiteboardSlashCommand(
    cmd: 'quote',
    label: 'Quote',
    keywords: ['quote', 'blockquote'],
    snippet: '> ',
    icon: Icons.format_quote,
  ),
  WhiteboardSlashCommand(
    cmd: 'divider',
    label: 'Divider',
    keywords: ['divider', 'hr', 'line'],
    snippet: '\n---\n',
    icon: Icons.horizontal_rule,
  ),
  WhiteboardSlashCommand(
    cmd: 'table',
    label: 'Simple Table',
    keywords: ['table', 'grid', 'rows'],
    snippet: '| Col 1 | Col 2 |\n| --- | --- |\n|  |  |',
    icon: Icons.table_chart_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'columns',
    label: 'Columns',
    keywords: ['columns', 'layout', 'split'],
    snippet: '[Left column] | [Right column]',
    icon: Icons.view_column_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'code',
    label: 'Code Block',
    keywords: ['code', 'snippet', 'programming'],
    snippet: '```\ncode\n```',
    icon: Icons.code,
  ),
  WhiteboardSlashCommand(
    cmd: 'mermaid',
    label: 'Mermaid Diagram',
    keywords: ['mermaid', 'diagram', 'flowchart'],
    snippet: '```mermaid\ngraph TD\n  A-->B\n```',
    icon: Icons.account_tree_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'math',
    label: 'Equation (LaTeX)',
    keywords: ['math', 'equation', 'latex', 'katex', 'formula'],
    snippet: r'$$E = mc^2$$',
    icon: Icons.functions,
  ),
  WhiteboardSlashCommand(
    cmd: 'date',
    label: 'Today Date',
    keywords: ['date', 'today', 'reminder', 'calendar'],
    snippet: '@today ',
    icon: Icons.calendar_today_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'link',
    label: 'Page Link / Mention',
    keywords: ['page', 'link', 'mention', 'subpage'],
    snippet: '[[Page]] ',
    icon: Icons.link_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'counter',
    label: 'Counter Widget',
    keywords: ['counter', 'tally', 'habit', 'count'],
    snippet: '[Counter: 0]',
    icon: Icons.exposure_plus_1_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'button',
    label: 'Action Button',
    keywords: ['button', 'action', 'workflow'],
    snippet: '[Button: Run action]',
    icon: Icons.smart_button_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'image',
    label: 'Image Embed',
    keywords: ['image', 'photo', 'picture', 'media'],
    snippet: '[image: url]',
    icon: Icons.image_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'audio',
    label: 'Audio Embed',
    keywords: ['audio', 'voice', 'recording', 'sound'],
    snippet: '[audio: url]',
    icon: Icons.audiotrack_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'video',
    label: 'Video Embed',
    keywords: ['video', 'clip', 'movie'],
    snippet: '[video: url]',
    icon: Icons.videocam_outlined,
  ),
  WhiteboardSlashCommand(
    cmd: 'bookmark',
    label: 'Web Bookmark',
    keywords: ['bookmark', 'web', 'url'],
    snippet: '[bookmark: https://]',
    icon: Icons.bookmark_outline,
  ),
];

class _CanvasNodeCardState extends State<CanvasNodeCard> {
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.node.title);
  late final TextEditingController _bodyCtrl =
      TextEditingController(text: widget.node.body);

  final LayerLink _slashLayerLink = LayerLink();
  OverlayEntry? _slashOverlay;
  TextEditingController? _activeSlashCtrl;
  bool _slashMenuOpen = false;
  String _slashQuery = '';
  int _slashStartOffset = -1;
  int _highlightedSlashIdx = 0;

  @override
  void didUpdateWidget(covariant CanvasNodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.node.title != _titleCtrl.text) {
      _titleCtrl.text = widget.node.title;
    }
    if (widget.node.body != _bodyCtrl.text) {
      _bodyCtrl.text = widget.node.body;
    }
    if (!widget.selected && _slashMenuOpen) {
      _closeSlashMenu();
    }
  }

  @override
  void dispose() {
    _removeSlashOverlay();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  List<WhiteboardSlashCommand> get _filteredSlashCommands {
    final q = _slashQuery.trim().toLowerCase();
    return kWhiteboardSlashCommands
        .where(
          (c) =>
              q.isEmpty ||
              c.cmd.contains(q) ||
              c.label.toLowerCase().contains(q) ||
              c.keywords.any((k) => k.contains(q)),
        )
        .toList();
  }

  void _removeSlashOverlay() {
    _slashOverlay?.remove();
    _slashOverlay = null;
  }

  void _closeSlashMenu() {
    _removeSlashOverlay();
    if (mounted) {
      setState(() {
        _slashMenuOpen = false;
        _activeSlashCtrl = null;
        _highlightedSlashIdx = 0;
      });
    } else {
      _slashMenuOpen = false;
      _activeSlashCtrl = null;
    }
  }

  void _showOrRefreshSlashOverlay() {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _removeSlashOverlay();
    final filtered = _filteredSlashCommands;
    if (filtered.isEmpty) return;

    final theme = Theme.of(context);
    final accent = parseCanvasHexColor(
      widget.node.colorHex,
      theme.colorScheme.primary,
    );

    _slashOverlay = OverlayEntry(
      builder: (_) => Positioned(
        width: 240,
        child: CompositedTransformFollower(
          link: _slashLayerLink,
          showWhenUnlinked: false,
          offset: Offset(0, widget.node.height + 6),
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(10),
            color: theme.cardColor,
            child: Container(
              constraints: const BoxConstraints(maxHeight: 240),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.dividerColor),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: filtered.length,
                itemBuilder: (ctx, i) {
                  final item = filtered[i];
                  final isHighlighted = i == _highlightedSlashIdx;
                  return InkWell(
                    onTap: () => _applySlashCommand(item),
                    child: Container(
                      color: isHighlighted
                          ? accent.withValues(alpha: 0.1)
                          : Colors.transparent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(item.icon, size: 15, color: accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          Text(
                            '/${item.cmd}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: theme.hintColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_slashOverlay!);
  }

  void _handleTextFieldChanged({
    required TextEditingController ctrl,
    required String value,
    required bool isShapeTitle,
  }) {
    if (isShapeTitle) {
      widget.node.title = value;
    } else {
      widget.node.body = value;
    }
    widget.onNodeChanged();

    final sel = ctrl.selection;
    final cursor = sel.isValid ? sel.baseOffset : value.length;
    if (cursor > 0 && cursor <= value.length) {
      final before = value.substring(0, cursor);
      final slashIdx = before.lastIndexOf('/');
      final validTrigger = slashIdx >= 0 &&
          (slashIdx == 0 ||
              before[slashIdx - 1] == '\n' ||
              before[slashIdx - 1] == ' ') &&
          !before.substring(slashIdx + 1).contains(' ') &&
          !before.substring(slashIdx + 1).contains('\n');
      if (validTrigger) {
        setState(() {
          _slashMenuOpen = true;
          _activeSlashCtrl = ctrl;
          _slashStartOffset = slashIdx;
          _slashQuery = before.substring(slashIdx + 1).toLowerCase();
          _highlightedSlashIdx = 0;
        });
        _showOrRefreshSlashOverlay();
        return;
      }
    }
    if (_slashMenuOpen) {
      _closeSlashMenu();
    }
  }

  void _onBodyChanged(String value) => _handleTextFieldChanged(
        ctrl: _bodyCtrl,
        value: value,
        isShapeTitle: false,
      );

  void _onShapeTextChanged(String value) => _handleTextFieldChanged(
        ctrl: _titleCtrl,
        value: value,
        isShapeTitle: true,
      );

  String _resolvedSnippet(WhiteboardSlashCommand item) {
    if (item.cmd == 'date') {
      final now = DateTime.now();
      final d =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      return '@$d ';
    }
    return item.snippet;
  }

  void _applySlashCommand(WhiteboardSlashCommand item) {
    final ctrl = _activeSlashCtrl ??
        (widget.node.kind == CanvasCardKind.shape ? _titleCtrl : _bodyCtrl);
    final snippet = _resolvedSnippet(item);
    final text = ctrl.text;
    final sel = ctrl.selection;
    final cursor = sel.isValid ? sel.baseOffset : text.length;
    final start = (_slashStartOffset >= 0 && _slashStartOffset <= cursor)
        ? _slashStartOffset
        : cursor;
    final nextText = text.replaceRange(start, cursor, snippet);
    final nextCursor = start + snippet.length;
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextCursor),
    );
    if (identical(ctrl, _titleCtrl)) {
      widget.node.title = nextText;
    } else {
      widget.node.body = nextText;
    }
    widget.onNodeChanged();
    _closeSlashMenu();
  }

  KeyEventResult _handleSlashKeyEvent(FocusNode _, KeyEvent event) {
    if (!_slashMenuOpen || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final filtered = _filteredSlashCommands;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _closeSlashMenu();
      return KeyEventResult.handled;
    }
    if (filtered.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() {
        _highlightedSlashIdx = (_highlightedSlashIdx + 1) % filtered.length;
      });
      _showOrRefreshSlashOverlay();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() {
        _highlightedSlashIdx =
            (_highlightedSlashIdx - 1 + filtered.length) % filtered.length;
      });
      _showOrRefreshSlashOverlay();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _applySlashCommand(filtered[_highlightedSlashIdx.clamp(0, filtered.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final theme = Theme.of(context);
    final accent = parseCanvasHexColor(
      node.colorHex,
      theme.colorScheme.primary,
    );
    final isPill = node.shape == 'pill';
    final isSticky = node.kind == CanvasCardKind.sticky;
    final isShape = node.kind == CanvasCardKind.shape;
    final borderRadius = BorderRadius.circular(
      isPill ? 24 : node.cornerRadius,
    );

    final bgColor = node.fillColorHex.isNotEmpty
        ? parseCanvasHexColor(node.fillColorHex, theme.cardColor)
        : isSticky
            ? (theme.brightness == Brightness.dark
                ? const Color(0xFF332D1B)
                : const Color(0xFFFEF9E7))
            : theme.cardColor;

    final filteredSlash = _filteredSlashCommands;

    Widget cardSurface;
    if (isShape) {
      final strokeColor = node.strokeColorHex.isNotEmpty
          ? parseCanvasHexColor(node.strokeColorHex, accent)
          : accent;
      cardSurface = Opacity(
        opacity: node.opacity,
        child: SizedBox(
          width: node.width,
          height: node.height,
          child: CustomPaint(
            painter: ShapeVectorPainter(
              shapeType: node.shapeType,
              fillColor: node.fillColorHex.isNotEmpty
                  ? bgColor
                  : strokeColor.withValues(alpha: 0.12),
              strokeColor: strokeColor,
              strokeWidth: node.strokeWidth,
              cornerRadius: node.cornerRadius,
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Center(
                child: Focus(
                  onKeyEvent: _handleSlashKeyEvent,
                  child: TextField(
                    controller: _titleCtrl,
                    textAlign: TextAlign.center,
                    maxLines: null,
                    readOnly: node.locked,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Type or / for commands...',
                    ),
                    onTap: widget.onTap,
                    onChanged: _onShapeTextChanged,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      cardSurface = Opacity(
        opacity: node.opacity,
        child: Container(
          width: node.width,
          height: node.height,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: borderRadius,
            border: Border.all(
              color: widget.connectSource
                  ? Colors.amber
                  : widget.selected
                      ? accent
                      : theme.dividerColor.withValues(alpha: 0.85),
              width: widget.selected || widget.connectSource ? 2.0 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.35 : 0.08,
                ),
                blurRadius: widget.selected ? 14 : 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isSticky) Container(height: 3.5, color: accent),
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
      );
    }

    return Transform.rotate(
      angle: node.rotationRad,
      child: CompositedTransformTarget(
        link: _slashLayerLink,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onPanUpdate:
              node.locked ? null : (details) => widget.onDragDelta(details.delta),
          onPanEnd: node.locked ? null : (_) => widget.onDragEnd(),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              cardSurface,
            if (widget.selected) ...[
              Positioned(
                top: -36,
                right: 0,
                child: _SelectionFloatingBar(
                  accent: accent,
                  locked: node.locked,
                  onOpenPopup: widget.onOpenPopup,
                  onConnect: widget.onStartConnect,
                  onToggleLock: widget.onToggleLock,
                  onBringToFront: widget.onBringToFront,
                  onDelete: widget.onDelete,
                ),
              ),
              if (!node.locked) ...[
                // Rotation handle above top center
                Positioned(
                  top: -28,
                  left: node.width / 2 - 9,
                  child: GestureDetector(
                    onPanUpdate: (d) =>
                        widget.onRotateRad(d.delta.dx * 0.015),
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: accent, width: 1.5),
                      ),
                      child: Icon(Icons.rotate_right, size: 12, color: accent),
                    ),
                  ),
                ),
                // Corner + Edge resize handles
                ..._buildResizeHandles(accent, theme),
              ],
              // 4-way quick-branch + handles
              Positioned(
                right: -12,
                top: node.height / 2 - 11,
                child: _BranchPortHandle(
                  tooltip: 'Add connected card right',
                  accent: accent,
                  onTap: () => widget.onAddChildInDirection(const Offset(1, 0)),
                ),
              ),
              Positioned(
                bottom: -12,
                left: node.width / 2 - 11,
                child: _BranchPortHandle(
                  tooltip: 'Add connected card below',
                  accent: accent,
                  onTap: () => widget.onAddChildInDirection(const Offset(0, 1)),
                ),
              ),
              Positioned(
                left: -12,
                top: node.height / 2 - 11,
                child: _BranchPortHandle(
                  tooltip: 'Add connected card left',
                  accent: accent,
                  onTap: () => widget.onAddChildInDirection(const Offset(-1, 0)),
                ),
              ),
              Positioned(
                top: -12,
                left: node.width / 2 - 11,
                child: _BranchPortHandle(
                  tooltip: 'Add connected card above',
                  accent: accent,
                  onTap: () => widget.onAddChildInDirection(const Offset(0, -1)),
                ),
              ),
            ],
            if (_slashMenuOpen &&
                filteredSlash.isNotEmpty &&
                _slashOverlay == null)
              Positioned(
                left: 0,
                top: node.height + 6,
                width: 225,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(10),
                  color: theme.cardColor,
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 220),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      children: [
                        for (final item in filteredSlash)
                          InkWell(
                            onTap: () => _applySlashCommand(item),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                children: [
                                  Icon(item.icon, size: 15, color: accent),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    );
  }

  List<Widget> _buildResizeHandles(Color accent, ThemeData theme) {
    final node = widget.node;
    Widget dot(Alignment align, double? left, double? top, double? right, double? bottom, SystemMouseCursor cursor) {
      return Positioned(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            onPanUpdate: (d) => widget.onResizeDelta(align, d.delta),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(color: accent, width: 1.5),
              ),
            ),
          ),
        ),
      );
    }

    return [
      dot(Alignment.topLeft, -5, -5, null, null, SystemMouseCursors.resizeUpLeft),
      dot(Alignment.topRight, null, -5, -5, null, SystemMouseCursors.resizeUpRight),
      dot(Alignment.bottomLeft, -5, null, null, -5, SystemMouseCursors.resizeDownLeft),
      dot(Alignment.bottomRight, null, null, -5, -5, SystemMouseCursors.resizeDownRight),
      dot(Alignment.centerRight, null, node.height / 2 - 22, -5, null, SystemMouseCursors.resizeLeftRight),
      dot(Alignment.bottomCenter, node.width / 2 - 22, null, null, -5, SystemMouseCursors.resizeUpDown),
    ];
  }

  Widget _buildBodyByKind(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    switch (widget.node.kind) {
      case CanvasCardKind.note:
      case CanvasCardKind.sticky:
        return _buildInPlaceNoteContent(context, theme, accent);
      case CanvasCardKind.shape:
        return const SizedBox.shrink();
      case CanvasCardKind.pageLink:
        return _buildPageLinkContent(context, theme, accent);
      case CanvasCardKind.databaseView:
        return _DatabaseCardContent(node: widget.node, accent: accent);
      case CanvasCardKind.image:
        return _buildImageContent(theme, accent);
      case CanvasCardKind.audio:
        return _buildAudioContent(theme, accent);
      case CanvasCardKind.video:
        return _buildVideoContent(theme, accent);
      case CanvasCardKind.bookmark:
        return _buildBookmarkContent(theme, accent);
      case CanvasCardKind.code:
        return _buildCodeContent(context, theme, accent);
      case CanvasCardKind.equation:
        return _buildEquationContent(theme, accent);
    }
  }

  Widget _buildInPlaceNoteContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    final node = widget.node;
    final hasTodoLine = node.body.contains('[ ] ') || node.body.contains('[x] ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                readOnly: node.locked,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  hintText: 'Card title...',
                ),
                onTap: widget.onTap,
                onChanged: (v) {
                  node.title = v;
                  widget.onNodeChanged();
                },
              ),
            ),
            if (hasTodoLine)
              Tooltip(
                message: 'Toggle first checkbox',
                child: InkWell(
                  onTap: () {
                    final next = node.body.contains('[ ] ')
                        ? node.body.replaceFirst('[ ] ', '[x] ')
                        : node.body.replaceFirst('[x] ', '[ ] ');
                    _bodyCtrl.text = next;
                    node.body = next;
                    widget.onNodeChanged();
                  },
                  child: Icon(Icons.check_box_outlined, size: 13, color: accent),
                ),
              ),
            if (node.linkedPageId.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: InkWell(
                  onTap: () => NotelyNoteLinker.openLinkedNote(
                    context,
                    widget.editorState,
                    node.linkedPageId,
                  ),
                  child: Icon(Icons.open_in_new_rounded, size: 13, color: accent),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Focus(
            onKeyEvent: _handleSlashKeyEvent,
            child: TextField(
              controller: _bodyCtrl,
              readOnly: node.locked,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                hintText: 'Write here... type / for commands',
                hintStyle: TextStyle(fontSize: 11.5, color: theme.hintColor),
              ),
              onTap: widget.onTap,
              onChanged: _onBodyChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPageLinkContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    final node = widget.node;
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
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          node.body.isEmpty ? 'Open linked note, project, or whiteboard' : node.body,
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
                widget.editorState,
                node.linkedPageId,
              ),
              icon: Icon(Icons.open_in_new_rounded, size: 12, color: accent),
              label: Text('Open Page', style: TextStyle(fontSize: 11, color: accent)),
            ),
          ),
      ],
    );
  }

  Widget _buildImageContent(ThemeData theme, Color accent) {
    final node = widget.node;
    final file = node.imagePath.isNotEmpty ? File(node.imagePath) : null;
    final hasFile = file != null && file.existsSync();
    final hasUrl = node.mediaUrl.trim().startsWith('http');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  hintText: 'Image caption...',
                ),
                onChanged: (v) {
                  node.title = v;
                  widget.onNodeChanged();
                },
              ),
            ),
            InkWell(
              onTap: widget.onOpenPopup,
              child: Icon(Icons.add_photo_alternate_outlined, size: 14, color: accent),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: hasFile
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(file, fit: BoxFit.cover),
                )
              : hasUrl
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(node.mediaUrl.trim(), fit: BoxFit.cover),
                    )
                  : InkWell(
                      onTap: widget.onOpenPopup,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: theme.dividerColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'Click to attach local image or URL',
                            style: TextStyle(fontSize: 11, color: theme.hintColor),
                          ),
                        ),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildAudioContent(ThemeData theme, Color accent) {
    final node = widget.node;
    final src = node.mediaUrl.isNotEmpty ? node.mediaUrl : node.imagePath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.audiotrack_rounded, size: 15, color: accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                node.title.isEmpty ? 'Audio Embed' : node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          src.isEmpty ? 'Attach audio URL or file via Popup button' : src,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: theme.hintColor),
        ),
        const Spacer(),
        if (src.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () {
                if (src.startsWith('http')) {
                  afLaunchUrlString(src);
                }
              },
              icon: Icon(Icons.play_arrow_rounded, size: 15, color: accent),
              label: const Text('Play Audio', style: TextStyle(fontSize: 11)),
            ),
          ),
      ],
    );
  }

  Widget _buildVideoContent(ThemeData theme, Color accent) {
    final node = widget.node;
    final url = node.mediaUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.ondemand_video_rounded, size: 15, color: accent),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                node.title.isEmpty ? 'Video Embed' : node.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.play_circle_outline, size: 28, color: accent),
                const SizedBox(height: 4),
                Text(
                  url.isEmpty ? 'Set video/YouTube URL' : url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10.5, color: theme.hintColor),
                ),
              ],
            ),
          ),
        ),
        if (url.startsWith('http'))
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => afLaunchUrlString(url),
              child: const Text('Open Video', style: TextStyle(fontSize: 11)),
            ),
          ),
      ],
    );
  }

  Widget _buildBookmarkContent(ThemeData theme, Color accent) {
    final node = widget.node;
    final uri = Uri.tryParse(node.mediaUrl.trim());
    final domain = (uri != null && uri.host.isNotEmpty) ? uri.host : 'Bookmark';
    return InkWell(
      onTap: () {
        if (node.mediaUrl.startsWith('http')) {
          afLaunchUrlString(node.mediaUrl.trim());
        } else {
          widget.onOpenPopup();
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.public, size: 13, color: accent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  domain,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: accent, fontWeight: FontWeight.w600),
                ),
              ),
              const Icon(Icons.open_in_new, size: 12),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            node.title.isEmpty ? 'Web Bookmark' : node.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Expanded(
            child: Text(
              node.bookmarkDescription.isNotEmpty
                  ? node.bookmarkDescription
                  : (node.body.isNotEmpty ? node.body : node.mediaUrl),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: theme.hintColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodeContent(
    BuildContext context,
    ThemeData theme,
    Color accent,
  ) {
    final node = widget.node;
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
              child: TextField(
                controller: _titleCtrl,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  node.title = v;
                  widget.onNodeChanged();
                },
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
            child: TextField(
              controller: _bodyCtrl,
              readOnly: node.locked,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                height: 1.35,
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
              ),
              onChanged: (v) {
                node.body = v;
                widget.onNodeChanged();
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEquationContent(ThemeData theme, Color accent) {
    final node = widget.node;
    final tex =
        node.equationTex.trim().isEmpty ? 'x^2 + y^2 = r^2' : node.equationTex;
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
            'Open popup to link a local database',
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
    required this.locked,
    required this.onOpenPopup,
    required this.onConnect,
    required this.onToggleLock,
    required this.onBringToFront,
    required this.onDelete,
  });

  final Color accent;
  final bool locked;
  final VoidCallback onOpenPopup;
  final VoidCallback onConnect;
  final VoidCallback onToggleLock;
  final VoidCallback onBringToFront;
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
              tooltip: 'Open in popup / configure',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: Icon(Icons.open_in_new_rounded, size: 14, color: accent),
              onPressed: onOpenPopup,
            ),
            IconButton(
              tooltip: 'Connect to another object',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: const Icon(Icons.polyline_outlined, size: 14),
              onPressed: onConnect,
            ),
            IconButton(
              tooltip: locked ? 'Unlock' : 'Lock position/size',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: Icon(
                locked ? Icons.lock_outline : Icons.lock_open_outlined,
                size: 14,
              ),
              onPressed: onToggleLock,
            ),
            IconButton(
              tooltip: 'Bring to front',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 26),
              icon: const Icon(Icons.flip_to_front_outlined, size: 14),
              onPressed: onBringToFront,
            ),
            IconButton(
              tooltip: 'Delete',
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
      child: Material(
        color: accent,
        shape: const CircleBorder(),
        elevation: 2,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: const SizedBox(
            width: 22,
            height: 22,
            child: Icon(Icons.add_rounded, size: 15, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Optional popup inspector for rich card/shape/embed configuration
/// (URL, local file picker, shape style, opacity, rotation, equation, linked DB).
Future<void> showCanvasCardPopupEditor(
  BuildContext context, {
  required CanvasNodeItem node,
  required VoidCallback onSave,
}) async {
  final titleCtrl = TextEditingController(text: node.title);
  final bodyCtrl = TextEditingController(text: node.body);
  final mediaCtrl = TextEditingController(
    text: node.mediaUrl.isNotEmpty ? node.mediaUrl : node.imagePath,
  );
  final descCtrl = TextEditingController(text: node.bookmarkDescription);
  final eqCtrl = TextEditingController(text: node.equationTex);
  final codeLangCtrl = TextEditingController(text: node.codeLanguage);

  var opacity = node.opacity;
  var cornerRadius = node.cornerRadius;
  var shapeType = node.shapeType;
  var accentHex = node.colorHex;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        title: Text('Configure ${node.kind.label}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Title / Shape Text',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                if (node.kind == CanvasCardKind.note ||
                    node.kind == CanvasCardKind.sticky ||
                    node.kind == CanvasCardKind.code)
                  TextField(
                    controller: bodyCtrl,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Content',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (node.kind == CanvasCardKind.code) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: codeLangCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Language (e.g. dart, html, sql)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (node.kind == CanvasCardKind.equation) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: eqCtrl,
                    decoration: const InputDecoration(
                      labelText: 'LaTeX Equation',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (node.kind == CanvasCardKind.shape) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<CanvasShapeType>(
                    value: shapeType,
                    decoration: const InputDecoration(
                      labelText: 'Geometry',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final s in CanvasShapeType.values)
                        DropdownMenuItem(value: s, child: Text(s.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => shapeType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Text('Corner Radius: ${cornerRadius.round()} px'),
                  Slider(
                    value: cornerRadius,
                    max: 36,
                    onChanged: (v) => setModalState(() => cornerRadius = v),
                  ),
                ],
                if (node.kind == CanvasCardKind.image ||
                    node.kind == CanvasCardKind.audio ||
                    node.kind == CanvasCardKind.video ||
                    node.kind == CanvasCardKind.bookmark) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: mediaCtrl,
                          decoration: const InputDecoration(
                            labelText: 'URL or local file path',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      if (node.kind == CanvasCardKind.image ||
                          node.kind == CanvasCardKind.audio ||
                          node.kind == CanvasCardKind.video)
                        IconButton(
                          tooltip: 'Pick local file',
                          icon: const Icon(Icons.folder_open),
                          onPressed: () async {
                            final res = await getIt<FilePickerService>().pickFiles();
                            if (res != null && res.files.isNotEmpty) {
                              mediaCtrl.text = res.files.first.path ?? '';
                            }
                          },
                        ),
                    ],
                  ),
                ],
                if (node.kind == CanvasCardKind.bookmark) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text('Opacity: ${(opacity * 100).round()}%'),
                Slider(
                  value: opacity,
                  min: 0.2,
                  onChanged: (v) => setModalState(() => opacity = v),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final hex in const [
                      '#1A6DC4',
                      '#4B5563',
                      '#1B7A43',
                      '#C28E0E',
                      '#C43838',
                      '#6D597A',
                    ])
                      GestureDetector(
                        onTap: () => setModalState(() => accentHex = hex),
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: parseCanvasHexColor(hex, Colors.blue),
                          child: accentHex == hex
                              ? const Icon(Icons.check, size: 14, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );

  if (ok == true) {
    node.title = titleCtrl.text;
    node.body = bodyCtrl.text;
    node.opacity = opacity;
    node.cornerRadius = cornerRadius;
    node.shapeType = shapeType;
    node.colorHex = accentHex;
    node.codeLanguage = codeLangCtrl.text;
    node.equationTex = eqCtrl.text;
    node.bookmarkDescription = descCtrl.text;
    final src = mediaCtrl.text.trim();
    if (src.startsWith('http')) {
      node.mediaUrl = src;
    } else if (src.isNotEmpty) {
      node.imagePath = src;
      node.mediaUrl = src;
    }
    onSave();
  }
}
