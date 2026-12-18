import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_block_height_resizer.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_constant.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

Node simpleColumnNode({
  List<Node>? children,
  double? ratio,
}) {
  return Node(
    type: SimpleColumnBlockKeys.type,
    children: children ?? [paragraphNode()],
    attributes: {
      SimpleColumnBlockKeys.ratio: ratio,
    },
  );
}

extension SimpleColumnBlockAttributes on Node {
  // get the next column node of the current column node
  // if the current column node is the last column node, return null
  Node? get nextColumn {
    final index = path.last;
    final parent = this.parent;
    if (parent == null || index == parent.children.length - 1) {
      return null;
    }
    return parent.children[index + 1];
  }

  // get the previous column node of the current column node
  // if the current column node is the first column node, return null
  Node? get previousColumn {
    final index = path.last;
    final parent = this.parent;
    if (parent == null || index == 0) {
      return null;
    }
    return parent.children[index - 1];
  }
}

class SimpleColumnBlockKeys {
  const SimpleColumnBlockKeys._();

  static const String type = 'simple_column';

  /// @Deprecated Use [SimpleColumnBlockKeys.ratio] instead.
  ///
  /// This field is no longer used since v0.6.9
  @Deprecated('Use [SimpleColumnBlockKeys.ratio] instead.')
  static const String width = 'width';

  /// The ratio of the column width.
  ///
  /// The value is a double number between 0 and 1.
  static const String ratio = 'ratio';

  /// Optional per-column max height preset:
  /// `'none' | 'small' | 'medium' | 'large' | 'custom'` (absent defaults to `'none'`).
  static const String maxHeightPreset = 'max_height_preset';

  /// Optional custom max height in logical pixels when [maxHeightPreset] == `'custom'`.
  static const String maxHeightPx = 'max_height_px';

  /// Deterministic height mode: `'auto'` (content-driven) | `'fixed'`.
  static const String heightMode = 'height_mode';

  /// Stored explicit column height in logical pixels when [heightMode] == `'fixed'`.
  static const String heightPx = 'height_px';
}

const double kMinColumnHeightPx = 100.0;
const double kMaxColumnHeightPx = 1400.0;

class ColumnHeightSpec {
  const ColumnHeightSpec._({required this.isFixed, this.heightPx});

  const ColumnHeightSpec.auto() : this._(isFixed: false);

  const ColumnHeightSpec.fixed(double height)
      : this._(isFixed: true, heightPx: height);

  final bool isFixed;
  final double? heightPx;
}

double? resolveColumnMaxHeightPx(Map<String, dynamic> attributes) {
  final preset = attributes[SimpleColumnBlockKeys.maxHeightPreset]?.toString();
  switch (preset) {
    case 'small':
      return 220.0;
    case 'medium':
      return 360.0;
    case 'large':
      return 520.0;
    case 'custom':
      final raw = (attributes[SimpleColumnBlockKeys.maxHeightPx] as num?)
          ?.toDouble();
      return (raw ?? 320.0).clamp(kMinColumnHeightPx, kMaxColumnHeightPx);
    case 'none':
    case null:
    default:
      return null;
  }
}

/// Resolves the deterministic height rule for a column block:
/// either `auto` (purely content-driven) or an explicit fixed pixel height
/// that remains invariant regardless of window width.
ColumnHeightSpec resolveColumnHeightSpec(Map<String, dynamic> attributes) {
  final mode = attributes[SimpleColumnBlockKeys.heightMode]?.toString();
  if (mode == 'auto') {
    return const ColumnHeightSpec.auto();
  }
  final explicit =
      (attributes[SimpleColumnBlockKeys.heightPx] as num?)?.toDouble();
  if (mode == 'fixed' || explicit != null) {
    final resolved =
        (explicit ?? resolveColumnMaxHeightPx(attributes) ?? 320.0)
            .clamp(kMinColumnHeightPx, kMaxColumnHeightPx)
            .toDouble();
    return ColumnHeightSpec.fixed(resolved);
  }
  final legacyMax = resolveColumnMaxHeightPx(attributes);
  if (legacyMax != null) {
    return ColumnHeightSpec.fixed(legacyMax);
  }
  return const ColumnHeightSpec.auto();
}

class SimpleColumnBlockComponentBuilder extends BlockComponentBuilder {
  SimpleColumnBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return SimpleColumnBlockComponent(
      key: node.key,
      node: node,
      showActions: showActions(node),
      configuration: configuration,
      actionBuilder: (_, state) => actionBuilder(blockComponentContext, state),
    );
  }

  @override
  BlockComponentValidate get validate => (node) => node.children.isNotEmpty;
}

class SimpleColumnBlockComponent extends BlockComponentStatefulWidget {
  const SimpleColumnBlockComponent({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<SimpleColumnBlockComponent> createState() =>
      SimpleColumnBlockComponentState();
}

class SimpleColumnBlockComponentState extends State<SimpleColumnBlockComponent>
    with SelectableMixin, BlockComponentConfigurable {
  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  RenderBox? get _renderBox => context.findRenderObject() as RenderBox?;

  final columnKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();

  late final EditorState editorState = context.read<EditorState>();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showChrome = SimpleColumnChromeScope.of(context);
    final heightSpec = resolveColumnHeightSpec(node.attributes);

    Widget child = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: node.children.map(
        (e) {
          Widget item = Provider(
            create: (_) => DatabasePluginWidgetBuilderSize(
              verticalPadding: 0,
              horizontalPadding: 0,
            ),
            child: editorState.renderer.build(context, e),
          );
          if (SimpleColumnsBlockConstants.enableDebugBorder) {
            item = DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.blue,
                ),
              ),
              child: item,
            );
          }
          return item;
        },
      ).toList(),
    );

    if (heightSpec.isFixed && heightSpec.heightPx != null) {
      child = SizedBox(
        height: heightSpec.heightPx,
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          thickness: 4,
          radius: const Radius.circular(4),
          child: SingleChildScrollView(
            controller: _scrollController,
            child: child,
          ),
        ),
      );
    }

    child = Padding(
      key: columnKey,
      padding: padding,
      child: child,
    );

    // Subtle non-layout-shifting outline rendered on hover (desktop) or focus (touch).
    child = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: showChrome
              ? theme.dividerColor.withValues(alpha: 0.45)
              : Colors.transparent,
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: 2,
            right: 2,
            child: IgnorePointer(
              ignoring: !showChrome,
              child: AnimatedOpacity(
                opacity: showChrome ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 140),
                child: _ColumnOptionsButton(
                  columnNode: node,
                  editorState: editorState,
                ),
              ),
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 0,
            child: SimpleColumnBlockHeightResizer(
              columnNode: node,
              editorState: editorState,
              showChrome: showChrome,
              measureCurrentHeight: () => _renderBox?.size.height ?? 220.0,
            ),
          ),
        ],
      ),
    );

    if (SimpleColumnsBlockConstants.enableDebugBorder) {
      child = Container(
        color: Colors.green.withValues(
          alpha: 0.3,
        ),
        child: child,
      );
    }

    // the column block does not support the block actions and selection
    // because the column block is a layout wrapper, it does not have a content
    return child;
  }

  @override
  Position start() => Position(path: widget.node.path);

  @override
  Position end() => Position(path: widget.node.path, offset: 1);

  @override
  Position getPositionInOffset(Offset start) => end();

  @override
  bool get shouldCursorBlink => false;

  @override
  CursorStyle get cursorStyle => CursorStyle.cover;

  @override
  Rect getBlockRect({
    bool shiftWithBaseOffset = false,
  }) {
    return getRectsInSelection(Selection.invalid()).first;
  }

  @override
  Rect? getCursorRectInPosition(
    Position position, {
    bool shiftWithBaseOffset = false,
  }) {
    final rects = getRectsInSelection(
      Selection.collapsed(position),
      shiftWithBaseOffset: shiftWithBaseOffset,
    );
    return rects.firstOrNull;
  }

  @override
  List<Rect> getRectsInSelection(
    Selection selection, {
    bool shiftWithBaseOffset = false,
  }) {
    if (_renderBox == null) {
      return [];
    }
    final parentBox = context.findRenderObject();
    final renderBox = columnKey.currentContext?.findRenderObject();
    if (parentBox is RenderBox && renderBox is RenderBox) {
      return [
        renderBox.localToGlobal(Offset.zero, ancestor: parentBox) &
            renderBox.size,
      ];
    }
    return [Offset.zero & _renderBox!.size];
  }

  @override
  Selection getSelectionInRange(Offset start, Offset end) =>
      Selection.single(path: widget.node.path, startOffset: 0, endOffset: 1);

  @override
  Offset localToGlobal(Offset offset, {bool shiftWithBaseOffset = false}) =>
      _renderBox!.localToGlobal(offset);
}

class _ColumnOptionsButton extends StatelessWidget {
  const _ColumnOptionsButton({
    required this.columnNode,
    required this.editorState,
  });

  final Node columnNode;
  final EditorState editorState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heightSpec = resolveColumnHeightSpec(columnNode.attributes);
    final parentAttrs = columnNode.parent?.attributes ?? const {};
    final keepSideBySide =
        parentAttrs[SimpleColumnsBlockKeys.keepSideBySide] == true;
    final stackBreakpoint =
        (parentAttrs[SimpleColumnsBlockKeys.stackBreakpoint] as num?)
                ?.toDouble() ??
            kDefaultColumnStackBreakpoint;
    final preset = columnNode.attributes[SimpleColumnBlockKeys.maxHeightPreset]
            ?.toString() ??
        (heightSpec.isFixed ? 'custom' : 'none');
    final customPx = heightSpec.heightPx;

    return Material(
      color: theme.colorScheme.surface.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(4),
      child: PopupMenuButton<String>(
        tooltip: 'Column settings',
        padding: EdgeInsets.zero,
        icon: Icon(
          Icons.more_horiz_rounded,
          size: 15,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        onSelected: (action) async {
          switch (action) {
            case 'h_none':
              await _setMaxHeight('none', null);
              break;
            case 'h_small':
              await _setMaxHeight('small', 220.0);
              break;
            case 'h_medium':
              await _setMaxHeight('medium', 360.0);
              break;
            case 'h_large':
              await _setMaxHeight('large', 520.0);
              break;
            case 'h_custom':
              await _promptCustomHeight(context, customPx);
              break;
            case 'toggle_mobile_side_by_side':
              final parent = columnNode.parent;
              if (parent != null) {
                final txn = editorState.transaction
                  ..updateNode(parent, {
                    ...parent.attributes,
                    SimpleColumnsBlockKeys.keepSideBySide: !keepSideBySide,
                  });
                await editorState.apply(txn);
              }
              break;
            case 'bp_480':
            case 'bp_560':
            case 'bp_640':
              final parent = columnNode.parent;
              if (parent != null) {
                final nextBp = switch (action) {
                  'bp_480' => 480.0,
                  'bp_640' => 640.0,
                  _ => 560.0,
                };
                final txn = editorState.transaction
                  ..updateNode(parent, {
                    ...parent.attributes,
                    SimpleColumnsBlockKeys.stackBreakpoint: nextBp,
                  });
                await editorState.apply(txn);
              }
              break;
            case 'reset_widths':
              await resetColumnsToEqualWidth(editorState, columnNode.parent);
              break;
            case 'add_column':
              await insertColumnAfter(editorState, columnNode);
              break;
            case 'delete_column':
              await deleteColumnExplicitly(editorState, columnNode);
              break;
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem<String>(
            enabled: false,
            height: 26,
            child: Text(
              'COLUMN HEIGHT',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
            ),
          ),
          CheckedPopupMenuItem<String>(
            value: 'h_none',
            checked: !heightSpec.isFixed,
            child: const Text('Auto (content)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'h_small',
            checked: heightSpec.isFixed && preset == 'small',
            child: const Text('Small (220 px)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'h_medium',
            checked: heightSpec.isFixed && preset == 'medium',
            child: const Text('Medium (360 px)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'h_large',
            checked: heightSpec.isFixed && preset == 'large',
            child: const Text('Large (520 px)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'h_custom',
            checked: heightSpec.isFixed && preset == 'custom',
            child: Text(
              customPx != null
                  ? 'Custom (${customPx.round()} px)...'
                  : 'Custom px...',
            ),
          ),
          const PopupMenuDivider(),
          CheckedPopupMenuItem<String>(
            value: 'toggle_mobile_side_by_side',
            checked: keepSideBySide,
            child: const Text('Keep side-by-side on mobile'),
          ),
          const PopupMenuItem<String>(
            enabled: false,
            height: 24,
            child: Text(
              'MOBILE STACK BREAKPOINT',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
          CheckedPopupMenuItem<String>(
            value: 'bp_480',
            checked: stackBreakpoint == 480.0,
            child: const Text('480 px (Phone)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'bp_560',
            checked: stackBreakpoint == 560.0,
            child: const Text('560 px (Default)'),
          ),
          CheckedPopupMenuItem<String>(
            value: 'bp_640',
            checked: stackBreakpoint == 640.0,
            child: const Text('640 px (Tablet)'),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: 'reset_widths',
            child: Text('Reset widths to equal'),
          ),
          const PopupMenuItem<String>(
            value: 'add_column',
            child: Text('Add column after'),
          ),
          PopupMenuItem<String>(
            value: 'delete_column',
            child: Text(
              'Delete column',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _setMaxHeight(String preset, double? px) async {
    final txn = editorState.transaction;
    final attrs = Map<String, dynamic>.from(columnNode.attributes);
    if (preset == 'none') {
      attrs[SimpleColumnBlockKeys.heightMode] = 'auto';
      attrs[SimpleColumnBlockKeys.heightPx] = null;
      attrs[SimpleColumnBlockKeys.maxHeightPreset] = null;
      attrs[SimpleColumnBlockKeys.maxHeightPx] = null;
    } else {
      final clamped = (px ?? 320.0)
          .clamp(kMinColumnHeightPx, kMaxColumnHeightPx)
          .roundToDouble();
      attrs[SimpleColumnBlockKeys.heightMode] = 'fixed';
      attrs[SimpleColumnBlockKeys.heightPx] = clamped;
      attrs[SimpleColumnBlockKeys.maxHeightPreset] = preset;
      if (preset == 'custom') {
        attrs[SimpleColumnBlockKeys.maxHeightPx] = clamped;
      } else {
        attrs[SimpleColumnBlockKeys.maxHeightPx] = null;
      }
    }
    txn.updateNode(columnNode, attrs);
    await editorState.apply(txn);
  }

  Future<void> _promptCustomHeight(
    BuildContext context,
    double? currentPx,
  ) async {
    final ctrl = TextEditingController(
      text: (currentPx ?? 320).round().toString(),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Column Max Height (px)'),
        content: SizedBox(
          width: 260,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Height in pixels (100–1400)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) async {
              final val = double.tryParse(v.trim());
              if (val != null) await _setMaxHeight('custom', val);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final val = double.tryParse(ctrl.text.trim());
              if (val != null) await _setMaxHeight('custom', val);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }
}
