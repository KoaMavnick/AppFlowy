import 'dart:convert';

import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_surface.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'infinite_canvas/canvas_auto_layout.dart';
export 'infinite_canvas/infinite_canvas_model.dart';

typedef MindMapNodeItem = CanvasNodeItem;
typedef MindMapEdgeItem = CanvasEdgeItem;
typedef MindMapData = InfiniteCanvasData;

class MindMapCanvasBlockKeys {
  const MindMapCanvasBlockKeys._();

  static const String type = NotelyNoteLinker.mindMapBlockType;
  static const String data = 'data';

  /// When true the infinite canvas fills the whole page (a "Mind Map" note).
  static const String standalone = 'standalone';
}

Node mindMapCanvasNode({String? initialData, bool standalone = false}) {
  return Node(
    type: MindMapCanvasBlockKeys.type,
    attributes: {
      MindMapCanvasBlockKeys.data:
          initialData ?? jsonEncode(InfiniteCanvasData.starter().toJson()),
      if (standalone) MindMapCanvasBlockKeys.standalone: true,
    },
  );
}

final SelectionMenuItem mindMapCanvasSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Infinite Canvas & Mind Map',
  iconBuilder: (editorState, onSelected, style) => Icon(
    Icons.account_tree_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const [
    'mindmap',
    'mind map',
    'infinite',
    'canvas',
    'diagram',
    'flowchart',
    'whiteboard',
    'brainstorm',
  ],
  nodeBuilder: (editorState, _) => mindMapCanvasNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class MindMapCanvasBlockComponentBuilder extends BlockComponentBuilder {
  MindMapCanvasBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return MindMapCanvasBlockWidget(
      key: node.key,
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) => actionBuilder(
        blockComponentContext,
        state,
      ),
    );
  }

  @override
  BlockComponentValidate get validate => (node) => node.children.isEmpty;
}

class MindMapCanvasBlockWidget extends BlockComponentStatefulWidget {
  const MindMapCanvasBlockWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<MindMapCanvasBlockWidget> createState() =>
      _MindMapCanvasBlockWidgetState();
}

class _MindMapCanvasBlockWidgetState extends State<MindMapCanvasBlockWidget>
    with BlockComponentConfigurable {
  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  late final EditorState _editorState = context.read<EditorState>();

  InfiniteCanvasData _readData() {
    final raw = node.attributes[MindMapCanvasBlockKeys.data] as String?;
    return InfiniteCanvasData.fromJsonString(raw);
  }

  bool get _standalone =>
      node.attributes[MindMapCanvasBlockKeys.standalone] == true;

  Future<void> _commitData(InfiniteCanvasData data) async {
    final txn = _editorState.transaction
      ..updateNode(node, {
        MindMapCanvasBlockKeys.data: jsonEncode(data.toJson()),
      });
    await _editorState.apply(txn);
  }

  void _openFullscreen(BuildContext context) {
    final currentViewId = context.read<DocumentBloc?>()?.documentId ?? '';
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(_readData().title)),
          body: InfiniteCanvasSurface(
            initialData: _readData(),
            editorState: _editorState,
            currentViewId: currentViewId,
            isFullscreen: true,
            onChanged: _commitData,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentViewId = context.read<DocumentBloc?>()?.documentId ?? '';
    final screenH = MediaQuery.sizeOf(context).height;
    final height = _standalone ? (screenH - 210).clamp(480.0, 1500.0) : 540.0;

    Widget child = Container(
      height: height,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.65),
        ),
      ),
      child: InfiniteCanvasSurface(
        initialData: _readData(),
        editorState: _editorState,
        currentViewId: currentViewId,
        onChanged: _commitData,
        onOpenFullscreen: () => _openFullscreen(context),
      ),
    );

    if (widget.showActions && widget.actionBuilder != null && !_standalone) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }

    return child;
  }
}
