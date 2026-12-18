import 'dart:math';

import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_constant.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/plugins.dart';
import 'package:appflowy_backend/log.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

class SimpleColumnChromeScope extends InheritedWidget {
  const SimpleColumnChromeScope({
    super.key,
    required this.showChrome,
    required super.child,
  });

  final bool showChrome;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<SimpleColumnChromeScope>()
            ?.showChrome ??
        false;
  }

  @override
  bool updateShouldNotify(SimpleColumnChromeScope oldWidget) =>
      oldWidget.showChrome != showChrome;
}

Future<void> resetColumnsToEqualWidth(
  EditorState editorState,
  Node? columnsNode,
) async {
  if (columnsNode == null || columnsNode.children.isEmpty) return;
  final equal = 1.0 / columnsNode.children.length;
  final txn = editorState.transaction;
  for (final col in columnsNode.children) {
    txn.updateNode(col, {
      ...col.attributes,
      SimpleColumnBlockKeys.ratio: equal,
    });
  }
  await editorState.apply(txn);
}

Future<void> insertColumnAfter(
  EditorState editorState,
  Node columnNode,
) async {
  final columnsNode = columnNode.parent;
  if (columnsNode == null ||
      columnsNode.type != SimpleColumnsBlockKeys.type ||
      columnsNode.children.length >= 6) {
    return;
  }
  final nextCount = columnsNode.children.length + 1;
  final equal = 1.0 / nextCount;
  final txn = editorState.transaction;
  for (final col in columnsNode.children) {
    txn.updateNode(col, {
      ...col.attributes,
      SimpleColumnBlockKeys.ratio: equal,
    });
  }
  final insertPath = columnNode.path.next;
  txn.insertNode(
    insertPath,
    simpleColumnNode(ratio: equal, children: [paragraphNode()]),
  );
  await editorState.apply(txn);
}

Future<void> deleteColumnExplicitly(
  EditorState editorState,
  Node columnNode,
) async {
  final columnsNode = columnNode.parent;
  if (columnsNode == null || columnsNode.type != SimpleColumnsBlockKeys.type) {
    return;
  }
  final txn = editorState.transaction;
  if (columnsNode.children.length <= 2) {
    final keptChildren = columnsNode.children
        .where((c) => c.id != columnNode.id)
        .expand((c) => c.children)
        .map((c) => c.deepCopy())
        .toList();
    if (keptChildren.isEmpty) keptChildren.add(paragraphNode());
    txn.insertNodes(columnsNode.path, keptChildren);
    txn.deleteNode(columnsNode);
  } else {
    txn.deleteNode(columnNode);
    final remaining =
        columnsNode.children.where((c) => c.id != columnNode.id).toList();
    final equal = 1.0 / remaining.length;
    for (final col in remaining) {
      txn.updateNode(col, {
        ...col.attributes,
        SimpleColumnBlockKeys.ratio: equal,
      });
    }
  }
  await editorState.apply(txn);
}

// if the children is not provided, it will create two columns by default.
// if the columnCount is provided, it will create the specified number of columns.
Node simpleColumnsNode({
  List<Node>? children,
  int? columnCount,
  double? ratio,
}) {
  columnCount ??= 2;
  children ??= List.generate(
    columnCount,
    (index) => simpleColumnNode(
      ratio: ratio,
      children: [paragraphNode()],
    ),
  );

  // check the type of children
  for (final child in children) {
    if (child.type != SimpleColumnBlockKeys.type) {
      Log.error('the type of children must be column, but got ${child.type}');
    }
  }

  return Node(
    type: SimpleColumnsBlockKeys.type,
    children: children,
  );
}

class SimpleColumnsBlockKeys {
  const SimpleColumnsBlockKeys._();

  static const String type = 'simple_columns';

  /// Optional per-columns-block toggle to keep columns side-by-side (with
  /// horizontal scroll) below [stackBreakpoint] instead of stacking vertically.
  static const String keepSideBySide = 'keep_side_by_side';

  /// Responsive stacking breakpoint in logical pixels (defaults to `560.0`).
  static const String stackBreakpoint = 'stack_breakpoint';
}

const double kDefaultColumnStackBreakpoint = 560.0;

class SimpleColumnsBlockComponentBuilder extends BlockComponentBuilder {
  SimpleColumnsBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return ColumnsBlockComponent(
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

class ColumnsBlockComponent extends BlockComponentStatefulWidget {
  const ColumnsBlockComponent({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<ColumnsBlockComponent> createState() => ColumnsBlockComponentState();
}

class ColumnsBlockComponentState extends State<ColumnsBlockComponent>
    with SelectableMixin, BlockComponentConfigurable {
  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  RenderBox? get _renderBox => context.findRenderObject() as RenderBox?;

  final columnsKey = GlobalKey();

  late final EditorState editorState = context.read<EditorState>();

  final ScrollController scrollController = ScrollController();

  final ValueNotifier<double?> heightValueNotifier = ValueNotifier(null);
  bool _isHovered = false;
  bool _hasFocusInside = false;

  @override
  void initState() {
    super.initState();
    _updateColumnsBlock();
    editorState.selectionNotifier.addListener(_onSelectionChange);
  }

  @override
  void dispose() {
    editorState.selectionNotifier.removeListener(_onSelectionChange);
    scrollController.dispose();
    heightValueNotifier.dispose();
    super.dispose();
  }

  void _onSelectionChange() {
    final sel = editorState.selectionNotifier.value;
    bool inside = false;
    if (sel != null) {
      final colPath = node.path;
      inside = (sel.start.path.length > colPath.length &&
              const ListEquality<int>()
                  .equals(sel.start.path.sublist(0, colPath.length), colPath)) ||
          (sel.end.path.length > colPath.length &&
              const ListEquality<int>()
                  .equals(sel.end.path.sublist(0, colPath.length), colPath));
    }
    if (inside != _hasFocusInside && mounted) {
      setState(() => _hasFocusInside = inside);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showChrome =
        _isHovered || (UniversalPlatform.isMobile && _hasFocusInside);

    final keepSideBySide =
        node.attributes[SimpleColumnsBlockKeys.keepSideBySide] == true;
    final stackBreakpoint =
        (node.attributes[SimpleColumnsBlockKeys.stackBreakpoint] as num?)
                ?.toDouble() ??
            kDefaultColumnStackBreakpoint;

    Widget child = LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final isNarrow = maxW < stackBreakpoint;

        if (isNarrow && !keepSideBySide && node.children.length > 1) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _buildStackedChildren(),
          );
        }

        final row = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _buildChildren(showChrome),
        );

        if (isNarrow && keepSideBySide && node.children.length > 1) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: max(maxW, node.children.length * 220.0),
              child: row,
            ),
          );
        }

        return Align(
          alignment: Alignment.topLeft,
          child: row,
        );
      },
    );

    child = Padding(
      key: columnsKey,
      padding: padding,
      child: child,
    );

    child = SimpleColumnChromeScope(
      showChrome: showChrome,
      child: MouseRegion(
        onEnter: (_) {
          if (!_isHovered && mounted) setState(() => _isHovered = true);
        },
        onExit: (_) {
          if (_isHovered && mounted) setState(() => _isHovered = false);
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            Positioned(
              top: -10,
              right: 8,
              child: IgnorePointer(
                ignoring: !showChrome,
                child: AnimatedOpacity(
                  opacity: showChrome ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 140),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: theme.dividerColor.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.drag_indicator_rounded,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        if (node.children.length < 6)
                          IconButton(
                            tooltip: 'Add column',
                            constraints: const BoxConstraints(
                              minWidth: 24,
                              minHeight: 24,
                            ),
                            padding: EdgeInsets.zero,
                            iconSize: 14,
                            icon: Icon(
                              Icons.add_rounded,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            onPressed: () => insertColumnAfter(
                              editorState,
                              node.children.last,
                            ),
                          ),
                        IconButton(
                          tooltip: keepSideBySide
                              ? 'Stack columns on mobile (currently side-by-side)'
                              : 'Keep side-by-side on mobile',
                          constraints: const BoxConstraints(
                            minWidth: 24,
                            minHeight: 24,
                          ),
                          padding: EdgeInsets.zero,
                          iconSize: 13,
                          icon: Icon(
                            keepSideBySide
                                ? Icons.view_week_rounded
                                : Icons.view_agenda_outlined,
                            color: keepSideBySide
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            final txn = editorState.transaction
                              ..updateNode(node, {
                                ...node.attributes,
                                SimpleColumnsBlockKeys.keepSideBySide:
                                    !keepSideBySide,
                              });
                            editorState.apply(txn);
                          },
                        ),
                        IconButton(
                          tooltip: 'Reset column widths to equal',
                          constraints: const BoxConstraints(
                            minWidth: 24,
                            minHeight: 24,
                          ),
                          padding: EdgeInsets.zero,
                          iconSize: 13,
                          icon: Icon(
                            Icons.view_column_outlined,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () =>
                              resetColumnsToEqualWidth(editorState, node),
                        ),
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

    if (SimpleColumnsBlockConstants.enableDebugBorder) {
      child = DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.red,
            width: 3.0,
          ),
        ),
        child: child,
      );
    }

    // the columns block does not support the block actions and selection
    // because the columns block is a layout wrapper, it does not have a content
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (v) => updateHeightValueNotifier(v),
      child: SizeChangedLayoutNotifier(child: child),
    );
  }

  List<Widget> _buildStackedChildren() {
    final stacked = <Widget>[];
    for (var i = 0; i < node.children.length; i++) {
      final childNode = node.children[i];
      stacked.add(editorState.renderer.build(context, childNode));
      if (i != node.children.length - 1) {
        stacked.add(const SizedBox(height: 10));
      }
    }
    return stacked;
  }

  List<Widget> _buildChildren(bool showChrome) {
    final length = node.children.length;
    final children = <Widget>[];
    for (var i = 0; i < length; i++) {
      final childNode = node.children[i];
      final double ratio =
          childNode.attributes[SimpleColumnBlockKeys.ratio]?.toDouble() ??
              1.0 / length;

      Widget child = editorState.renderer.build(context, childNode);

      child = Expanded(
        flex: (max(ratio, 0.1) * 10000).toInt(),
        child: child,
      );

      children.add(child);

      if (i != length - 1) {
        children.add(
          ValueListenableBuilder(
            valueListenable: heightValueNotifier,
            builder: (context, height, child) {
              return SimpleColumnBlockWidthResizer(
                columnNode: childNode,
                editorState: editorState,
                height: height,
                showChrome: showChrome,
              );
            },
          ),
        );
      }
    }
    return children;
  }

  // Update the existing columns block data
  // if the column ratio is not existing, it will be set to 1.0 / columnCount
  void _updateColumnsBlock() {
    final transaction = editorState.transaction;
    final length = node.children.length;
    for (int i = 0; i < length; i++) {
      final childNode = node.children[i];
      final ratio = childNode.attributes[SimpleColumnBlockKeys.ratio];
      if (ratio == null) {
        transaction.updateNode(childNode, {
          ...childNode.attributes,
          SimpleColumnBlockKeys.ratio: 1.0 / length,
        });
      }
    }
    if (transaction.operations.isNotEmpty) {
      editorState.apply(transaction);
    }
  }

  bool updateHeightValueNotifier(SizeChangedLayoutNotification notification) {
    if (!mounted) return true;
    final height = _renderBox?.size.height;
    final prev = heightValueNotifier.value;
    if (height == null || (prev != null && (prev - height).abs() < 0.5)) {
      return true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) heightValueNotifier.value = height;
    });
    return true;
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
    final renderBox = columnsKey.currentContext?.findRenderObject();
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
