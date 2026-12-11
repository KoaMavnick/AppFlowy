import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class MindMapCanvasBlockKeys {
  const MindMapCanvasBlockKeys._();

  static const String type = NotelyNoteLinker.mindMapBlockType;
  static const String data = 'data';
}

Node mindMapCanvasNode({String? initialData}) {
  return Node(
    type: MindMapCanvasBlockKeys.type,
    attributes: {
      MindMapCanvasBlockKeys.data:
          initialData ?? jsonEncode(MindMapData.starter().toJson()),
    },
  );
}

final SelectionMenuItem mindMapCanvasSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Mind Map & Canvas',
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
    'canvas',
    'diagram',
    'flowchart',
    'obsidian',
    'brainstorm',
  ],
  nodeBuilder: (editorState, _) => mindMapCanvasNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class MindMapNodeItem {
  MindMapNodeItem({
    required this.id,
    required this.text,
    this.subtitle = '',
    required this.x,
    required this.y,
    this.colorHex = '#4F46E5',
    this.shape = 'rounded',
    this.linkedPageId = '',
    this.linkedPageName = '',
  });

  factory MindMapNodeItem.fromJson(Map<String, dynamic> json) {
    return MindMapNodeItem(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? 'Idea',
      subtitle: json['subtitle']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 400,
      y: (json['y'] as num?)?.toDouble() ?? 260,
      colorHex: json['colorHex']?.toString() ?? '#4F46E5',
      shape: json['shape']?.toString() ?? 'rounded',
      linkedPageId: json['linkedPageId']?.toString() ?? '',
      linkedPageName: json['linkedPageName']?.toString() ?? '',
    );
  }

  final String id;
  String text;
  String subtitle;
  double x;
  double y;
  String colorHex;
  String shape;
  String linkedPageId;
  String linkedPageName;

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'subtitle': subtitle,
        'x': x,
        'y': y,
        'colorHex': colorHex,
        'shape': shape,
        'linkedPageId': linkedPageId,
        'linkedPageName': linkedPageName,
      };
}

class MindMapEdgeItem {
  MindMapEdgeItem({
    required this.id,
    required this.fromId,
    required this.toId,
    this.label = '',
  });

  factory MindMapEdgeItem.fromJson(Map<String, dynamic> json) {
    return MindMapEdgeItem(
      id: json['id']?.toString() ?? '',
      fromId: json['fromId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
    );
  }

  final String id;
  final String fromId;
  final String toId;
  String label;

  Map<String, dynamic> toJson() => {
        'id': id,
        'fromId': fromId,
        'toId': toId,
        'label': label,
      };
}

class MindMapData {
  MindMapData({
    required this.title,
    required this.nodes,
    required this.edges,
  });

  factory MindMapData.starter() {
    return MindMapData(
      title: 'Mind Map & Canvas',
      nodes: [
        MindMapNodeItem(
          id: 'root',
          text: 'Central Topic',
          subtitle: 'Double-tap to edit or link a note',
          x: 220,
          y: 220,
          shape: 'pill',
        ),
        MindMapNodeItem(
          id: 'b1',
          text: 'Key Concept',
          subtitle: 'Drag anywhere',
          x: 540,
          y: 100,
          colorHex: '#0EA5E9',
        ),
        MindMapNodeItem(
          id: 'b2',
          text: 'Research Notes',
          subtitle: 'Link to any [[Note]]',
          x: 540,
          y: 230,
          colorHex: '#10B981',
        ),
        MindMapNodeItem(
          id: 'b3',
          text: 'Action Items',
          subtitle: 'Add child branches with +',
          x: 540,
          y: 360,
          colorHex: '#F59E0B',
        ),
      ],
      edges: [
        MindMapEdgeItem(id: 'e1', fromId: 'root', toId: 'b1'),
        MindMapEdgeItem(id: 'e2', fromId: 'root', toId: 'b2'),
        MindMapEdgeItem(id: 'e3', fromId: 'root', toId: 'b3'),
      ],
    );
  }

  factory MindMapData.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return MindMapData.starter();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final nodes = ((map['nodes'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MindMapNodeItem.fromJson)
          .toList();
      final edges = ((map['edges'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MindMapEdgeItem.fromJson)
          .toList();
      if (nodes.isEmpty) return MindMapData.starter();
      return MindMapData(
        title: map['title']?.toString() ?? 'Mind Map & Canvas',
        nodes: nodes,
        edges: edges,
      );
    } catch (_) {
      return MindMapData.starter();
    }
  }

  String title;
  List<MindMapNodeItem> nodes;
  List<MindMapEdgeItem> edges;

  Map<String, dynamic> toJson() => {
        'title': title,
        'nodes': nodes.map((e) => e.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      };
}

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

  late EditorState _editorState;

  @override
  void initState() {
    super.initState();
    _editorState = context.read<EditorState>();
  }

  MindMapData _readData() {
    final raw = node.attributes[MindMapCanvasBlockKeys.data] as String?;
    return MindMapData.fromJsonString(raw);
  }

  Future<void> _commitData(MindMapData data) async {
    final txn = _editorState.transaction
      ..updateNode(node, {
        MindMapCanvasBlockKeys.data: jsonEncode(data.toJson()),
      });
    await _editorState.apply(txn);
  }

  void _openFullscreen(BuildContext context) {
    final docBloc = context.read<DocumentBloc?>();
    final currentViewId = docBloc?.documentId ?? '';
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(_readData().title),
          ),
          body: _InteractiveMindMapSurface(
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
    final docBloc = context.read<DocumentBloc?>();
    final currentViewId = docBloc?.documentId ?? '';
    final data = _readData();

    Widget child = Container(
      height: 460,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: _InteractiveMindMapSurface(
        initialData: data,
        editorState: _editorState,
        currentViewId: currentViewId,
        isFullscreen: false,
        onChanged: _commitData,
        onRequestFullscreen: () => _openFullscreen(context),
      ),
    );

    child = Padding(padding: padding, child: child);

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}

class _InteractiveMindMapSurface extends StatefulWidget {
  const _InteractiveMindMapSurface({
    required this.initialData,
    required this.editorState,
    required this.currentViewId,
    required this.isFullscreen,
    required this.onChanged,
    this.onRequestFullscreen,
  });

  final MindMapData initialData;
  final EditorState editorState;
  final String currentViewId;
  final bool isFullscreen;
  final ValueChanged<MindMapData> onChanged;
  final VoidCallback? onRequestFullscreen;

  @override
  State<_InteractiveMindMapSurface> createState() =>
      _InteractiveMindMapSurfaceState();
}

class _InteractiveMindMapSurfaceState
    extends State<_InteractiveMindMapSurface> {
  static const List<String> _palette = [
    '#4F46E5',
    '#0EA5E9',
    '#10B981',
    '#F59E0B',
    '#EC4899',
    '#8B5CF6',
    '#EF4444',
    '#334155',
  ];

  late MindMapData _data;
  String? _selectedNodeId;
  String? _connectingFromId;
  final TransformationController _transformCtrl = TransformationController();

  @override
  void initState() {
    super.initState();
    _data = widget.initialData;
    _selectedNodeId = _data.nodes.isNotEmpty ? _data.nodes.first.id : null;
  }

  @override
  void didUpdateWidget(covariant _InteractiveMindMapSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (jsonEncode(oldWidget.initialData.toJson()) !=
        jsonEncode(widget.initialData.toJson())) {
      _data = widget.initialData;
    }
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  Color _parseHex(String hex) {
    final clean = hex.replaceFirst('#', '');
    final val = int.tryParse(clean, radix: 16) ?? 0x4F46E5;
    return Color(0xFF000000 | val);
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  MindMapNodeItem? get _selectedNode {
    for (final n in _data.nodes) {
      if (n.id == _selectedNodeId) return n;
    }
    return null;
  }

  void _save() {
    setState(() {});
    widget.onChanged(_data);
  }

  void _addBranch() {
    final parent = _selectedNode ?? (_data.nodes.isNotEmpty ? _data.nodes.first : null);
    final newId = _newId('n');
    final childCount = parent == null
        ? 0
        : _data.edges.where((e) => e.fromId == parent.id).length;
    final offsetY = (childCount - 1) * 110.0;
    final node = MindMapNodeItem(
      id: newId,
      text: 'New Branch',
      x: (parent?.x ?? 200) + 270,
      y: math.max(40, (parent?.y ?? 200) + offsetY),
      colorHex: _palette[(_data.nodes.length) % _palette.length],
    );
    _data.nodes.add(node);
    if (parent != null) {
      _data.edges.add(
        MindMapEdgeItem(id: _newId('e'), fromId: parent.id, toId: newId),
      );
    }
    _selectedNodeId = newId;
    _save();
  }

  void _addFloatingNode() {
    final newId = _newId('n');
    final node = MindMapNodeItem(
      id: newId,
      text: 'Canvas Card',
      subtitle: 'Freeform note',
      x: 180 + (_data.nodes.length * 32) % 400,
      y: 120 + (_data.nodes.length * 40) % 280,
      colorHex: _palette[(_data.nodes.length) % _palette.length],
      shape: 'sticky',
    );
    _data.nodes.add(node);
    _selectedNodeId = newId;
    _save();
  }

  void _autoLayoutTree() {
    if (_data.nodes.isEmpty) return;
    final incoming = <String, int>{for (final n in _data.nodes) n.id: 0};
    final childrenMap = <String, List<String>>{
      for (final n in _data.nodes) n.id: [],
    };
    for (final e in _data.edges) {
      if (incoming.containsKey(e.toId) && childrenMap.containsKey(e.fromId)) {
        incoming[e.toId] = (incoming[e.toId] ?? 0) + 1;
        childrenMap[e.fromId]!.add(e.toId);
      }
    }
    final roots = _data.nodes
        .where((n) => (incoming[n.id] ?? 0) == 0)
        .map((n) => n.id)
        .toList();
    if (roots.isEmpty) roots.add(_data.nodes.first.id);

    final byId = {for (final n in _data.nodes) n.id: n};
    final visited = <String>{};
    double cursorY = 80;

    double layoutSubtree(String id, int depth) {
      visited.add(id);
      final kids =
          (childrenMap[id] ?? []).where((k) => !visited.contains(k)).toList();
      final node = byId[id];
      if (node == null) return cursorY;
      node.x = 120.0 + depth * 280.0;
      if (kids.isEmpty) {
        final y = cursorY;
        node.y = y;
        cursorY += 120;
        return y;
      }
      final childYs = <double>[];
      for (final k in kids) {
        childYs.add(layoutSubtree(k, depth + 1));
      }
      final midY = (childYs.first + childYs.last) / 2;
      node.y = midY;
      return midY;
    }

    for (final r in roots) {
      if (!visited.contains(r)) {
        layoutSubtree(r, 0);
        cursorY += 40;
      }
    }
    for (final n in _data.nodes) {
      if (!visited.contains(n.id)) {
        n.x = 120;
        n.y = cursorY;
        cursorY += 120;
      }
    }
    _save();
  }

  void _deleteSelected() {
    final id = _selectedNodeId;
    if (id == null || _data.nodes.length <= 1) return;
    _data.nodes.removeWhere((n) => n.id == id);
    _data.edges.removeWhere((e) => e.fromId == id || e.toId == id);
    _selectedNodeId = _data.nodes.first.id;
    _save();
  }

  Future<void> _editNodeDialog(MindMapNodeItem item) async {
    final titleCtrl = TextEditingController(text: item.text);
    final subCtrl = TextEditingController(text: item.subtitle);
    String colorHex = item.colorHex;
    String shape = item.shape;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Edit Mind Map Node'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: subCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Details / Subtitle',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Shape'),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'rounded', label: Text('Card')),
                    ButtonSegment(value: 'pill', label: Text('Pill')),
                    ButtonSegment(value: 'sticky', label: Text('Sticky')),
                  ],
                  selected: {shape},
                  onSelectionChanged: (s) =>
                      setModalState(() => shape = s.first),
                ),
                const SizedBox(height: 12),
                const Text('Color'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hex in _palette)
                      GestureDetector(
                        onTap: () => setModalState(() => colorHex = hex),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _parseHex(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colorHex == hex
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                            boxShadow: colorHex == hex
                                ? [
                                    BoxShadow(
                                      color: _parseHex(hex)
                                          .withValues(alpha: 0.6),
                                      blurRadius: 6,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      item.text =
          titleCtrl.text.trim().isEmpty ? 'Untitled' : titleCtrl.text.trim();
      item.subtitle = subCtrl.text.trim();
      item.colorHex = colorHex;
      item.shape = shape;
      _save();
    }
  }

  Future<void> _linkNoteToSelected() async {
    final node = _selectedNode;
    if (node == null) return;
    final view = await NotelyNoteLinker.showNotePickerDialog(
      context,
      currentViewId: widget.currentViewId,
      dialogTitle: 'Link "${node.text}" to a Note',
    );
    if (view == null) return;
    node.linkedPageId = view.id;
    node.linkedPageName = view.name;
    _save();
  }

  void _handleNodeTap(MindMapNodeItem item) {
    if (_connectingFromId != null) {
      final from = _connectingFromId!;
      _connectingFromId = null;
      if (from != item.id) {
        final existingIdx = _data.edges.indexWhere(
          (e) =>
              (e.fromId == from && e.toId == item.id) ||
              (e.fromId == item.id && e.toId == from),
        );
        if (existingIdx >= 0) {
          _data.edges.removeAt(existingIdx);
        } else {
          _data.edges.add(
            MindMapEdgeItem(id: _newId('e'), fromId: from, toId: item.id),
          );
        }
        _save();
        return;
      }
    }
    setState(() => _selectedNodeId = item.id);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final selected = _selectedNode;

    return Container(
      color: bgColor,
      child: Stack(
        children: [
          // Infinite Pan & Zoom Mind Map / Canvas
          InteractiveViewer(
            transformationController: _transformCtrl,
            constrained: false,
            boundaryMargin: const EdgeInsets.all(1200),
            minScale: 0.35,
            child: SizedBox(
              width: 2400,
              height: 1600,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MindMapCanvasPainter(
                        nodes: _data.nodes,
                        edges: _data.edges,
                        isDark: isDark,
                        parseColor: _parseHex,
                      ),
                    ),
                  ),
                  for (final item in _data.nodes)
                    Positioned(
                      left: item.x,
                      top: item.y,
                      child: GestureDetector(
                        onTap: () => _handleNodeTap(item),
                        onDoubleTap: () => _editNodeDialog(item),
                        onPanUpdate: (details) {
                          setState(() {
                            item.x = (item.x + details.delta.dx)
                                .clamp(16.0, 2200.0);
                            item.y = (item.y + details.delta.dy)
                                .clamp(16.0, 1450.0);
                          });
                        },
                        onPanEnd: (_) => _save(),
                        child: _buildNodeCard(item, isDark),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Top Studio Toolbar
          Positioned(
            top: 10,
            left: 10,
            right: 10,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                      .withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.account_tree_rounded,
                      size: 18,
                      color: Color(0xFF6366F1),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _data.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 10),
                    _toolBtn(
                      icon: Icons.subdirectory_arrow_right_rounded,
                      label: '+ Branch',
                      onTap: _addBranch,
                    ),
                    _toolBtn(
                      icon: Icons.add_box_outlined,
                      label: '+ Card',
                      onTap: _addFloatingNode,
                    ),
                    _toolBtn(
                      icon: Icons.timeline_rounded,
                      label: _connectingFromId != null
                          ? 'Tap Target...'
                          : 'Connect',
                      active: _connectingFromId != null,
                      onTap: () {
                        setState(() {
                          _connectingFromId = _connectingFromId == null
                              ? _selectedNodeId
                              : null;
                        });
                      },
                    ),
                    _toolBtn(
                      icon: Icons.auto_fix_high_rounded,
                      label: 'Auto-Layout',
                      onTap: _autoLayoutTree,
                    ),
                    if (selected != null) ...[
                      _toolBtn(
                        icon: Icons.link_rounded,
                        label: 'Link Note',
                        onTap: _linkNoteToSelected,
                      ),
                      _toolBtn(
                        icon: Icons.edit_outlined,
                        label: 'Style',
                        onTap: () => _editNodeDialog(selected),
                      ),
                      if (_data.nodes.length > 1)
                        _toolBtn(
                          icon: Icons.delete_outline,
                          label: 'Delete',
                          onTap: _deleteSelected,
                        ),
                    ],
                    if (!widget.isFullscreen &&
                        widget.onRequestFullscreen != null)
                      _toolBtn(
                        icon: Icons.open_in_full_rounded,
                        label: 'Expand',
                        onTap: widget.onRequestFullscreen!,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF4F46E5)
                : Colors.grey.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? Colors.white : null,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: active ? Colors.white : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNodeCard(MindMapNodeItem item, bool isDark) {
    final accent = _parseHex(item.colorHex);
    final isSelected = item.id == _selectedNodeId;
    final isSticky = item.shape == 'sticky';
    final isPill = item.shape == 'pill';

    return Container(
      width: 200,
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isSticky
            ? accent.withValues(alpha: isDark ? 0.30 : 0.18)
            : (isDark ? const Color(0xFF1E293B) : Colors.white),
        borderRadius: BorderRadius.circular(isPill ? 999 : 14),
        border: Border.all(
          color: isSelected ? accent : accent.withValues(alpha: 0.55),
          width: isSelected ? 2.5 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? accent.withValues(alpha: 0.28)
                : Colors.black.withValues(alpha: 0.08),
            blurRadius: isSelected ? 14 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            isPill ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  item.text,
                  textAlign: isPill ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          if (item.subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              item.subtitle,
              textAlign: isPill ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontSize: 11.5,
                color: isDark ? Colors.white70 : const Color(0xFF475569),
              ),
            ),
          ],
          if (item.linkedPageId.isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => NotelyNoteLinker.openLinkedNote(
                context,
                widget.editorState,
                item.linkedPageId,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.north_east_rounded, size: 12, color: accent),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        item.linkedPageName.isEmpty
                            ? 'Open Note'
                            : item.linkedPageName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MindMapCanvasPainter extends CustomPainter {
  _MindMapCanvasPainter({
    required this.nodes,
    required this.edges,
    required this.isDark,
    required this.parseColor,
  });

  final List<MindMapNodeItem> nodes;
  final List<MindMapEdgeItem> edges;
  final bool isDark;
  final Color Function(String) parseColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle dot grid
    final dotPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08);
    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      for (double y = 0; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.1, dotPaint);
      }
    }

    final byId = {for (final n in nodes) n.id: n};
    for (final edge in edges) {
      final from = byId[edge.fromId];
      final to = byId[edge.toId];
      if (from == null || to == null) continue;

      final fromCenter = Offset(from.x + 100, from.y + 34);
      final toCenter = Offset(to.x + 100, to.y + 34);
      final goingRight = toCenter.dx >= fromCenter.dx;
      final start = Offset(
        goingRight ? from.x + 200 : from.x,
        from.y + 34,
      );
      final end = Offset(
        goingRight ? to.x : to.x + 200,
        to.y + 34,
      );

      final color = parseColor(to.colorHex).withValues(alpha: 0.78);
      final linePaint = Paint()
        ..color = color
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final ctrlOffset = ((end.dx - start.dx).abs() * 0.5).clamp(40.0, 160.0);
      final c1 = Offset(
        start.dx + (goingRight ? ctrlOffset : -ctrlOffset),
        start.dy,
      );
      final c2 = Offset(
        end.dx + (goingRight ? -ctrlOffset : ctrlOffset),
        end.dy,
      );

      final path = ui.Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
      canvas.drawPath(path, linePaint);

      // Arrowhead
      final angle = math.atan2(end.dy - c2.dy, end.dx - c2.dx);
      const arrowSize = 8.5;
      final arrowPath = ui.Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(
          end.dx - arrowSize * math.cos(angle - 0.45),
          end.dy - arrowSize * math.sin(angle - 0.45),
        )
        ..lineTo(
          end.dx - arrowSize * math.cos(angle + 0.45),
          end.dy - arrowSize * math.sin(angle + 0.45),
        )
        ..close();
      canvas.drawPath(
        arrowPath,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MindMapCanvasPainter oldDelegate) => true;
}
