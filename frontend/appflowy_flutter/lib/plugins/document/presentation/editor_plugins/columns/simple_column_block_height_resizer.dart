import 'package:appflowy/plugins/document/presentation/editor_configuration.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/actions/drag_to_reorder/draggable_option_button.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_block_component.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:universal_platform/universal_platform.dart';

/// Bottom-edge height resize handle for [SimpleColumnBlockComponent].
///
/// Mirrors [SimpleColumnBlockWidthResizer]: shows a resize cursor on hover,
/// drags vertically to store an explicit deterministic `heightPx`, supports
/// touch long-press-then-drag, and double-click/tap resets back to `auto`.
class SimpleColumnBlockHeightResizer extends StatefulWidget {
  const SimpleColumnBlockHeightResizer({
    super.key,
    required this.columnNode,
    required this.editorState,
    required this.measureCurrentHeight,
    this.showChrome = false,
  });

  final Node columnNode;
  final EditorState editorState;
  final double Function() measureCurrentHeight;
  final bool showChrome;

  @override
  State<SimpleColumnBlockHeightResizer> createState() =>
      _SimpleColumnBlockHeightResizerState();
}

class _SimpleColumnBlockHeightResizerState
    extends State<SimpleColumnBlockHeightResizer> {
  final ValueNotifier<bool> _isHovering = ValueNotifier(false);
  bool _isDragging = false;
  double _startHeight = 220.0;
  double _currentDragHeight = 220.0;
  Offset? _longPressOrigin;

  @override
  void dispose() {
    _isHovering.dispose();
    super.dispose();
  }

  static double clampHeight(double raw) =>
      raw.clamp(kMinColumnHeightPx, kMaxColumnHeightPx).toDouble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeUpDown,
      onEnter: (_) => _isHovering.value = true,
      onExit: (_) {
        Future.delayed(const Duration(milliseconds: 90), () {
          if (mounted && !_isDragging) {
            _isHovering.value = false;
          }
        });
      },
      child: GestureDetector(
        key: ValueKey('column-height-resizer-${widget.columnNode.id}'),
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _resetToAuto,
        onVerticalDragStart: _onDragStart,
        onVerticalDragUpdate: _onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        onVerticalDragCancel: _onDragCancel,
        onLongPressStart: _onLongPressStart,
        onLongPressMoveUpdate: _onLongPressMoveUpdate,
        onLongPressEnd: _onLongPressEnd,
        child: ValueListenableBuilder<bool>(
          valueListenable: _isHovering,
          builder: (context, hovering, _) {
            final hideHandle = isDraggingAppFlowyEditorBlock.value ||
                (!hovering && !widget.showChrome && !_isDragging);
            final active = hovering || _isDragging;
            return SizedBox(
              height: UniversalPlatform.isMobile ? 22 : 14,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: active ? 48 : 32,
                  height: active ? 4 : 2.5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: hideHandle
                        ? Colors.transparent
                        : (active
                            ? theme.colorScheme.primary
                            : theme.dividerColor.withValues(alpha: 0.65)),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Node get _liveColumnNode =>
      widget.editorState.document.nodeAtPath(widget.columnNode.path) ??
      widget.columnNode;

  void _beginSession() {
    _isDragging = true;
    final spec = resolveColumnHeightSpec(_liveColumnNode.attributes);
    _startHeight = spec.heightPx ??
        widget.measureCurrentHeight().clamp(48.0, kMaxColumnHeightPx);
    _currentDragHeight = _startHeight;
    EditorGlobalConfiguration.enableDragMenu.value = false;
  }

  void _onDragStart(DragStartDetails details) {
    _beginSession();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_isDragging) return;
    _currentDragHeight = clampHeight(_currentDragHeight + details.delta.dy);
    _applyHeight(
      _currentDragHeight,
      inMemoryUpdate: true,
    );
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_isDragging) return;
    _commitFinalHeight();
  }

  void _onDragCancel() {
    _isDragging = false;
    _isHovering.value = false;
    EditorGlobalConfiguration.enableDragMenu.value = true;
  }

  void _onLongPressStart(LongPressStartDetails details) {
    HapticFeedback.selectionClick();
    _longPressOrigin = details.globalPosition;
    _beginSession();
    if (mounted) setState(() {});
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_isDragging || _longPressOrigin == null) return;
    final dy = details.globalPosition.dy - _longPressOrigin!.dy;
    _currentDragHeight = clampHeight(_startHeight + dy);
    _applyHeight(
      _currentDragHeight,
      inMemoryUpdate: true,
    );
  }

  void _onLongPressEnd(LongPressEndDetails details) {
    _longPressOrigin = null;
    if (_isDragging) {
      _commitFinalHeight();
    }
  }

  void _applyHeight(double heightPx, {required bool inMemoryUpdate}) {
    final targetNode = _liveColumnNode;
    final rounded = heightPx.roundToDouble();
    final txn = widget.editorState.transaction;
    txn.updateNode(targetNode, {
      ...targetNode.attributes,
      SimpleColumnBlockKeys.heightMode: 'fixed',
      SimpleColumnBlockKeys.heightPx: rounded,
      SimpleColumnBlockKeys.maxHeightPreset: 'custom',
      SimpleColumnBlockKeys.maxHeightPx: rounded,
    });
    widget.editorState.apply(
      txn,
      options: ApplyOptions(inMemoryUpdate: inMemoryUpdate),
    );
  }

  void _commitFinalHeight() {
    final finalHeight = clampHeight(_currentDragHeight);
    _isDragging = false;
    _isHovering.value = false;
    EditorGlobalConfiguration.enableDragMenu.value = true;
    _applyHeight(finalHeight, inMemoryUpdate: false);
  }

  Future<void> _resetToAuto() async {
    _isDragging = false;
    final targetNode = _liveColumnNode;
    final nextAttrs = Map<String, dynamic>.from(targetNode.attributes)
      ..[SimpleColumnBlockKeys.heightMode] = 'auto'
      ..[SimpleColumnBlockKeys.heightPx] = null
      ..[SimpleColumnBlockKeys.maxHeightPreset] = null
      ..[SimpleColumnBlockKeys.maxHeightPx] = null;
    final txn = widget.editorState.transaction..updateNode(targetNode, nextAttrs);
    await widget.editorState.apply(txn);
  }
}
