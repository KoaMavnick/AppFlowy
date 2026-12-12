import 'dart:async';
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

  /// When true the mind map fills the whole page (a "Mind Map" note).
  static const String standalone = 'standalone';
}

Node mindMapCanvasNode({String? initialData, bool standalone = false}) {
  return Node(
    type: MindMapCanvasBlockKeys.type,
    attributes: {
      MindMapCanvasBlockKeys.data:
          initialData ?? jsonEncode(MindMapData.starter().toJson()),
      if (standalone) MindMapCanvasBlockKeys.standalone: true,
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

// ---------------------------------------------------------------------------
// Data model
// ---------------------------------------------------------------------------

class MindMapNodeItem {
  MindMapNodeItem({
    required this.id,
    required this.text,
    this.subtitle = '',
    this.doc = '',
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
      doc: json['doc']?.toString() ?? '',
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

  /// Legacy plain-text body (migrated into [doc] the first time it is shown).
  String subtitle;

  /// Rich-text body: a JSON-encoded AppFlowy editor `Document`.
  String doc;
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
        'doc': doc,
        'x': x,
        'y': y,
        'colorHex': colorHex,
        'shape': shape,
        'linkedPageId': linkedPageId,
        'linkedPageName': linkedPageName,
      };

  /// The rich body of this card as an editor document.
  Document body() {
    if (doc.isNotEmpty) {
      try {
        return Document.fromJson(jsonDecode(doc) as Map<String, dynamic>);
      } catch (_) {}
    }
    final doc0 = Document.blank();
    if (subtitle.trim().isNotEmpty) {
      doc0.insert([0], [paragraphNode(text: subtitle.trim())]);
    }
    return doc0;
  }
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
          subtitle: 'Double-click to write here. Use the + handles to branch.',
          x: 220,
          y: 220,
          shape: 'pill',
        ),
        MindMapNodeItem(
          id: 'b1',
          text: 'Key Concept',
          subtitle: 'Drag me anywhere',
          x: 560,
          y: 90,
          colorHex: '#0EA5E9',
        ),
        MindMapNodeItem(
          id: 'b2',
          text: 'Research Notes',
          subtitle: 'Link me to any note',
          x: 560,
          y: 250,
          colorHex: '#10B981',
        ),
        MindMapNodeItem(
          id: 'b3',
          text: 'Action Items',
          subtitle: 'Format with **rich text**',
          x: 560,
          y: 410,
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

// ---------------------------------------------------------------------------
// Editor block
// ---------------------------------------------------------------------------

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

  bool get _standalone =>
      node.attributes[MindMapCanvasBlockKeys.standalone] == true;

  Future<void> _commitData(MindMapData data) async {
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
    final currentViewId = context.read<DocumentBloc?>()?.documentId ?? '';
    final screenH = MediaQuery.sizeOf(context).height;
    final height = _standalone ? (screenH - 230).clamp(460.0, 1500.0) : 520.0;

    Widget child = Container(
      height: height,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: _InteractiveMindMapSurface(
        initialData: _readData(),
        editorState: _editorState,
        currentViewId: currentViewId,
        isFullscreen: false,
        onChanged: _commitData,
        onRequestFullscreen:
            _standalone ? null : () => _openFullscreen(context),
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

// ---------------------------------------------------------------------------
// Interactive surface
// ---------------------------------------------------------------------------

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

  /// Transparent margin around every card that hosts the quick-action handles.
  static const double _pad = 30;
  static const double _cardW = 230;
  static const double _cardWEditing = 350;
  static const double _canvasW = 2800;
  static const double _canvasH = 1900;

  late MindMapData _data;
  String? _selectedNodeId;
  String? _editingNodeId;
  String? _connectingFromId;
  final Map<String, Size> _sizes = {};
  final TransformationController _transformCtrl = TransformationController();
  final GlobalKey<_RichCardEditorState> _editorKey = GlobalKey();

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

  // ----- helpers -------------------------------------------------------

  Color _parseHex(String hex) {
    final clean = hex.replaceFirst('#', '');
    final val = int.tryParse(clean, radix: 16) ?? 0x4F46E5;
    return Color(0xFF000000 | val);
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  MindMapNodeItem? _nodeById(String? id) {
    if (id == null) return null;
    for (final n in _data.nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  MindMapNodeItem? get _selectedNode => _nodeById(_selectedNodeId);

  Size _sizeOf(MindMapNodeItem n) =>
      _sizes[n.id] ?? Size(_cardW, n.shape == 'pill' ? 70 : 90);

  void _save() {
    if (mounted) setState(() {});
    widget.onChanged(_data);
  }

  void _beginEdit(String id) {
    // The note editor must not keep a selection while we type in a card.
    widget.editorState.selection = null;
    setState(() {
      _selectedNodeId = id;
      _editingNodeId = id;
    });
  }

  void _endEdit() {
    _editorKey.currentState?.flushNow();
    if (_editingNodeId != null) {
      setState(() => _editingNodeId = null);
    }
  }

  void _updateDoc(String id, String docJson, {bool silent = false}) {
    final n = _nodeById(id);
    if (n == null) return;
    n.doc = docJson;
    n.subtitle = '';
    if (silent) {
      widget.onChanged(_data);
    } else {
      _save();
    }
  }

  // ----- graph operations ----------------------------------------------

  String _addChildOf(MindMapNodeItem parent) {
    final newId = _newId('n');
    final pSize = _sizeOf(parent);
    final childIds = _data.edges
        .where((e) => e.fromId == parent.id)
        .map((e) => e.toId)
        .toSet();
    final children = _data.nodes.where((n) => childIds.contains(n.id));
    var y = parent.y;
    if (children.isNotEmpty) {
      var maxBottom = -1e9;
      for (final c in children) {
        maxBottom = math.max(maxBottom, c.y + _sizeOf(c).height);
      }
      y = maxBottom + 36;
    }
    _data.nodes.add(
      MindMapNodeItem(
        id: newId,
        text: 'New idea',
        x: (parent.x + pSize.width + 90).clamp(16.0, _canvasW - 400),
        y: y.clamp(16.0, _canvasH - 200),
        colorHex: _palette[_data.nodes.length % _palette.length],
      ),
    );
    _data.edges.add(
      MindMapEdgeItem(id: _newId('e'), fromId: parent.id, toId: newId),
    );
    return newId;
  }

  void _addChildAndEdit(MindMapNodeItem parent) {
    final id = _addChildOf(parent);
    _save();
    _beginEdit(id);
  }

  void _addSiblingAndEdit(MindMapNodeItem sel) {
    final parentEdge = _data.edges.where((e) => e.toId == sel.id).toList();
    final newId = _newId('n');
    final size = _sizeOf(sel);
    _data.nodes.add(
      MindMapNodeItem(
        id: newId,
        text: 'New idea',
        x: sel.x,
        y: (sel.y + size.height + 40).clamp(16.0, _canvasH - 200),
        colorHex: sel.colorHex,
        shape: sel.shape,
      ),
    );
    if (parentEdge.isNotEmpty) {
      _data.edges.add(
        MindMapEdgeItem(
          id: _newId('e'),
          fromId: parentEdge.first.fromId,
          toId: newId,
        ),
      );
    }
    _save();
    _beginEdit(newId);
  }

  void _addNodeAt(Offset pos) {
    final newId = _newId('n');
    _data.nodes.add(
      MindMapNodeItem(
        id: newId,
        text: 'New idea',
        x: (pos.dx - 100).clamp(16.0, _canvasW - 300),
        y: (pos.dy - 30).clamp(16.0, _canvasH - 200),
        colorHex: _palette[_data.nodes.length % _palette.length],
      ),
    );
    _save();
    _beginEdit(newId);
  }

  void _addBranchFromToolbar() {
    final parent =
        _selectedNode ?? (_data.nodes.isNotEmpty ? _data.nodes.first : null);
    if (parent == null) {
      _addNodeAt(const Offset(300, 300));
    } else {
      _addChildAndEdit(parent);
    }
  }

  void _deleteNode(String id) {
    if (_data.nodes.length <= 1) return;
    _data.nodes.removeWhere((n) => n.id == id);
    _data.edges.removeWhere((e) => e.fromId == id || e.toId == id);
    _sizes.remove(id);
    if (_editingNodeId == id) _editingNodeId = null;
    _selectedNodeId = _data.nodes.first.id;
    _save();
  }

  void _toggleConnection(String from, String to) {
    if (from == to) return;
    final idx = _data.edges.indexWhere(
      (e) =>
          (e.fromId == from && e.toId == to) ||
          (e.fromId == to && e.toId == from),
    );
    if (idx >= 0) {
      _data.edges.removeAt(idx);
    } else {
      _data.edges.add(
        MindMapEdgeItem(id: _newId('e'), fromId: from, toId: to),
      );
    }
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
    var cursorY = 80.0;

    double layoutSubtree(String id, int depth) {
      visited.add(id);
      final kids =
          (childrenMap[id] ?? []).where((k) => !visited.contains(k)).toList();
      final node = byId[id];
      if (node == null) return cursorY;
      node.x = 100.0 + depth * (_cardW + 110);
      if (kids.isEmpty) {
        final y = cursorY;
        node.y = y;
        cursorY += _sizeOf(node).height + 50;
        return y;
      }
      final childYs = <double>[];
      for (final k in kids) {
        childYs.add(layoutSubtree(k, depth + 1));
      }
      node.y = (childYs.first + childYs.last) / 2;
      return node.y;
    }

    for (final r in roots) {
      if (!visited.contains(r)) {
        layoutSubtree(r, 0);
        cursorY += 40;
      }
    }
    for (final n in _data.nodes) {
      if (!visited.contains(n.id)) {
        n.x = 100;
        n.y = cursorY;
        cursorY += _sizeOf(n).height + 50;
      }
    }
    _save();
  }

  Future<void> _styleDialog(MindMapNodeItem item) async {
    var colorHex = item.colorHex;
    var shape = item.shape;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Card style'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Shape'),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'rounded', label: Text('Card')),
                  ButtonSegment(value: 'pill', label: Text('Pill')),
                  ButtonSegment(value: 'sticky', label: Text('Sticky')),
                ],
                selected: {shape},
                onSelectionChanged: (s) => setModalState(() => shape = s.first),
              ),
              const SizedBox(height: 14),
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
                        width: 30,
                        height: 30,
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
                                    color:
                                        _parseHex(hex).withValues(alpha: 0.6),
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
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      item.colorHex = colorHex;
      item.shape = shape;
      _save();
    }
  }

  Future<void> _linkNote(MindMapNodeItem node) async {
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
    if (_editingNodeId != null && _editingNodeId != item.id) _endEdit();
    if (_connectingFromId != null) {
      final from = _connectingFromId!;
      _connectingFromId = null;
      if (from != item.id) {
        _toggleConnection(from, item.id);
        return;
      }
    }
    setState(() => _selectedNodeId = item.id);
  }

  // ----- build ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final selected = _selectedNode;
    final editing = _editingNodeId != null;

    // Keys typed inside a card must never reach the surrounding note editor.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, __) =>
          editing ? KeyEventResult.skipRemainingHandlers : KeyEventResult.ignored,
      child: Container(
        color: bgColor,
        child: Stack(
          children: [
            InteractiveViewer(
              transformationController: _transformCtrl,
              constrained: false,
              panEnabled: !editing,
              scaleEnabled: !editing,
              boundaryMargin: const EdgeInsets.all(1200),
              minScale: 0.3,
              child: SizedBox(
                width: _canvasW,
                height: _canvasH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Canvas background: dots, deselect on tap, create on double-click.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (_editingNodeId != null) _endEdit();
                          setState(() {
                            _connectingFromId = null;
                          });
                        },
                        onDoubleTapDown: (d) => _addNodeAt(d.localPosition),
                        onDoubleTap: () {},
                        child: CustomPaint(
                          painter: _MindMapCanvasPainter(
                            nodes: _data.nodes,
                            edges: _data.edges,
                            sizes: _sizes,
                            isDark: isDark,
                            parseColor: _parseHex,
                            fallbackSize: (n) => _sizeOf(n),
                          ),
                        ),
                      ),
                    ),
                    for (final item in _data.nodes)
                      Positioned(
                        left: item.x - _pad,
                        top: item.y - _pad,
                        child: _Measured(
                          onSize: (s) {
                            final inner = Size(
                              s.width - _pad * 2,
                              s.height - _pad * 2,
                            );
                            if (_sizes[item.id] != inner) {
                              setState(() => _sizes[item.id] = inner);
                            }
                          },
                          child: _buildNode(item, isDark),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            _buildToolbar(isDark, selected),
            if (_connectingFromId != null)
              Positioned(
                bottom: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Click the card you want to connect to (click a connected card again to disconnect)',
                      style: TextStyle(color: Colors.white, fontSize: 12.5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(bool isDark, MindMapNodeItem? selected) {
    return Positioned(
      top: 10,
      left: 10,
      right: 10,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                .withValues(alpha: 0.96),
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
                onTap: _addBranchFromToolbar,
              ),
              _toolBtn(
                icon: Icons.add_box_outlined,
                label: '+ Card',
                onTap: () => _addNodeAt(
                  Offset(
                    300.0 + (_data.nodes.length * 34) % 500,
                    200.0 + (_data.nodes.length * 46) % 400,
                  ),
                ),
              ),
              _toolBtn(
                icon: Icons.timeline_rounded,
                label:
                    _connectingFromId != null ? 'Pick target…' : 'Connect',
                active: _connectingFromId != null,
                onTap: () => setState(() {
                  _connectingFromId =
                      _connectingFromId == null ? _selectedNodeId : null;
                }),
              ),
              _toolBtn(
                icon: Icons.auto_fix_high_rounded,
                label: 'Auto-Layout',
                onTap: _autoLayoutTree,
              ),
              _toolBtn(
                icon: Icons.center_focus_strong_rounded,
                label: 'Reset view',
                onTap: () => _transformCtrl.value = Matrix4.identity(),
              ),
              if (widget.onRequestFullscreen != null && !widget.isFullscreen)
                _toolBtn(
                  icon: Icons.open_in_full_rounded,
                  label: 'Expand',
                  onTap: widget.onRequestFullscreen!,
                ),
              const SizedBox(width: 8),
              Text(
                'Tip: double-click empty space to add a card',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.white54 : Colors.black45,
                ),
              ),
            ],
          ),
        ),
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
              Icon(icon, size: 15, color: active ? Colors.white : null),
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

  // ----- node card ------------------------------------------------------

  Widget _handle({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required Color color,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 4,
              ),
            ],
          ),
          child: Icon(icon, size: 13, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildNode(MindMapNodeItem item, bool isDark) {
    final accent = _parseHex(item.colorHex);
    final isSelected = item.id == _selectedNodeId;
    final isEditing = item.id == _editingNodeId;
    final showHandles = isSelected && !isEditing;

    final card = GestureDetector(
      onTap: () => _handleNodeTap(item),
      onDoubleTap: () => _beginEdit(item.id),
      onPanUpdate: isEditing
          ? null
          : (details) {
              setState(() {
                item.x = (item.x + details.delta.dx).clamp(16.0, _canvasW - 260);
                item.y = (item.y + details.delta.dy).clamp(16.0, _canvasH - 120);
              });
            },
      onPanEnd: isEditing ? null : (_) => _save(),
      child: _buildNodeCard(item, isDark, accent, isSelected, isEditing),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(padding: const EdgeInsets.all(_pad), child: card),
        if (showHandles) ...[
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: _handle(
                icon: Icons.add_rounded,
                tooltip: 'Add a connected card (branch)',
                color: const Color(0xFF4F46E5),
                onTap: () => _addChildAndEdit(item),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: _handle(
                icon: Icons.vertical_align_bottom_rounded,
                tooltip: 'Add a sibling card below',
                color: const Color(0xFF0EA5E9),
                onTap: () => _addSiblingAndEdit(item),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.topCenter,
              child: _handle(
                icon: Icons.timeline_rounded,
                tooltip: 'Connect to another card',
                color: const Color(0xFF10B981),
                onTap: () => setState(() => _connectingFromId = item.id),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _handle(
                icon: Icons.link_rounded,
                tooltip: 'Link to a note',
                color: const Color(0xFFF59E0B),
                onTap: () => _linkNote(item),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.topRight,
              child: _handle(
                icon: Icons.close_rounded,
                tooltip: 'Delete card',
                color: const Color(0xFFEF4444),
                onTap: () => _deleteNode(item.id),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.bottomRight,
              child: _handle(
                icon: Icons.palette_outlined,
                tooltip: 'Color & shape',
                color: const Color(0xFFEC4899),
                onTap: () => _styleDialog(item),
              ),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: Alignment.topLeft,
              child: _handle(
                icon: Icons.edit_rounded,
                tooltip: 'Write / format text',
                color: const Color(0xFF8B5CF6),
                onTap: () => _beginEdit(item.id),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildNodeCard(
    MindMapNodeItem item,
    bool isDark,
    Color accent,
    bool isSelected,
    bool isEditing,
  ) {
    final isSticky = item.shape == 'sticky';
    final isPill = item.shape == 'pill';
    final fg = isDark ? Colors.white : const Color(0xFF0F172A);

    return Container(
      width: isEditing ? _cardWEditing : _cardW,
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isSticky
            ? accent.withValues(alpha: isDark ? 0.30 : 0.18)
            : (isDark ? const Color(0xFF1E293B) : Colors.white),
        borderRadius: BorderRadius.circular(isPill ? 28 : 14),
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
      child: isEditing
          ? _RichCardEditor(
              key: _editorKey,
              nodeId: item.id,
              initialTitle: item.text,
              initialBody: item.body(),
              accent: accent,
              isDark: isDark,
              onTitleChanged: (t) {
                final n = _nodeById(item.id);
                if (n != null) {
                  n.text = t;
                  widget.onChanged(_data);
                }
              },
              onBodyChanged: (json, {bool silent = false}) =>
                  _updateDoc(item.id, json, silent: silent),
              onDone: _endEdit,
              onDrag: (delta) {
                setState(() {
                  item.x = (item.x + delta.dx).clamp(16.0, _canvasW - 260);
                  item.y = (item.y + delta.dy).clamp(16.0, _canvasH - 120);
                });
              },
              onDragEnd: _save,
            )
          : Column(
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
                      decoration:
                          BoxDecoration(color: accent, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        item.text,
                        textAlign: isPill ? TextAlign.center : TextAlign.start,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                ),
                _RichPreview(
                  document: item.body(),
                  isDark: isDark,
                  center: isPill,
                ),
                if (item.linkedPageId.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () => NotelyNoteLinker.openLinkedNote(
                      context,
                      widget.editorState,
                      item.linkedPageId,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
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
                                  ? 'Open note'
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

// ---------------------------------------------------------------------------
// Size measuring helper
// ---------------------------------------------------------------------------

class _Measured extends StatefulWidget {
  const _Measured({required this.child, required this.onSize});

  final Widget child;
  final ValueChanged<Size> onSize;

  @override
  State<_Measured> createState() => _MeasuredState();
}

class _MeasuredState extends State<_Measured> {
  Size? _last;

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = context.size;
      if (s != null && s != _last) {
        _last = s;
        widget.onSize(s);
      }
    });
    return widget.child;
  }
}

// ---------------------------------------------------------------------------
// Rich text card: read-only preview
// ---------------------------------------------------------------------------

class _RichPreview extends StatelessWidget {
  const _RichPreview({
    required this.document,
    required this.isDark,
    required this.center,
  });

  final Document document;
  final bool isDark;
  final bool center;

  TextSpan _spanFor(Node node, TextStyle base) {
    final delta = node.delta;
    if (delta == null) return TextSpan(text: '', style: base);
    final children = <InlineSpan>[];
    for (final op in delta) {
      if (op is! TextInsert) continue;
      final a = op.attributes ?? const {};
      var style = base;
      if (a['bold'] == true) {
        style = style.copyWith(fontWeight: FontWeight.w700);
      }
      if (a['italic'] == true) style = style.copyWith(fontStyle: FontStyle.italic);
      final deco = <TextDecoration>[
        if (a['underline'] == true) TextDecoration.underline,
        if (a['strikethrough'] == true) TextDecoration.lineThrough,
      ];
      if (deco.isNotEmpty) {
        style = style.copyWith(decoration: TextDecoration.combine(deco));
      }
      if (a['code'] == true) {
        style = style.copyWith(
          fontFamily: 'monospace',
          backgroundColor: Colors.grey.withValues(alpha: 0.25),
        );
      }
      if (a['href'] != null) {
        style = style.copyWith(
          color: const Color(0xFF3B82F6),
          decoration: TextDecoration.underline,
        );
      }
      children.add(TextSpan(text: op.text, style: style));
    }
    return TextSpan(children: children, style: base);
  }

  @override
  Widget build(BuildContext context) {
    final color = isDark ? Colors.white70 : const Color(0xFF475569);
    final base = TextStyle(fontSize: 12.5, height: 1.4, color: color);
    final rows = <Widget>[];
    var numbered = 0;
    for (final node in document.root.children) {
      final delta = node.delta;
      final plain = delta?.toPlainText() ?? '';
      if (node.type != NumberedListBlockKeys.type) numbered = 0;
      if (delta == null) continue;
      if (plain.trim().isEmpty) continue;
      var style = base;
      var prefix = '';
      switch (node.type) {
        case HeadingBlockKeys.type:
          final level = (node.attributes[HeadingBlockKeys.level] as int?) ?? 1;
          style = base.copyWith(
            fontSize: level == 1 ? 17 : (level == 2 ? 15 : 13.5),
            fontWeight: FontWeight.w800,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          );
        case BulletedListBlockKeys.type:
          prefix = '•  ';
        case NumberedListBlockKeys.type:
          numbered += 1;
          prefix = '$numbered.  ';
        case TodoListBlockKeys.type:
          prefix = (node.attributes[TodoListBlockKeys.checked] == true)
              ? '☑  '
              : '☐  ';
        case QuoteBlockKeys.type:
          style = base.copyWith(fontStyle: FontStyle.italic);
          prefix = '❝ ';
        default:
          break;
      }
      final span = _spanFor(node, style);
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text.rich(
            TextSpan(
              children: [
                if (prefix.isNotEmpty) TextSpan(text: prefix, style: style),
                span,
              ],
            ),
            textAlign: center ? TextAlign.center : TextAlign.start,
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          'Double-click to write…',
          style: base.copyWith(
            fontStyle: FontStyle.italic,
            color: color.withValues(alpha: 0.55),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment:
          center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

// ---------------------------------------------------------------------------
// Rich text card: live editor (real AppFlowy editor with formatting toolbar)
// ---------------------------------------------------------------------------

typedef _BodyChanged = void Function(String json, {bool silent});

class _RichCardEditor extends StatefulWidget {
  const _RichCardEditor({
    super.key,
    required this.nodeId,
    required this.initialTitle,
    required this.initialBody,
    required this.accent,
    required this.isDark,
    required this.onTitleChanged,
    required this.onBodyChanged,
    required this.onDone,
    required this.onDrag,
    required this.onDragEnd,
  });

  final String nodeId;
  final String initialTitle;
  final Document initialBody;
  final Color accent;
  final bool isDark;
  final ValueChanged<String> onTitleChanged;
  final _BodyChanged onBodyChanged;
  final VoidCallback onDone;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDragEnd;

  @override
  State<_RichCardEditor> createState() => _RichCardEditorState();
}

class _RichCardEditorState extends State<_RichCardEditor> {
  late final EditorState _es;
  late final TextEditingController _titleCtrl;
  StreamSubscription<dynamic>? _sub;
  Timer? _debounce;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _es = EditorState(document: widget.initialBody);
    _sub = _es.transactionStream.listen((event) {
      if (event.$1 != TransactionTime.after) return;
      _dirty = true;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 450), flushNow);
    });
  }

  /// Writes the latest body to the mind map immediately.
  void flushNow({bool silent = false}) {
    _debounce?.cancel();
    if (!_dirty) return;
    _dirty = false;
    widget.onBodyChanged(jsonEncode(_es.document.toJson()), silent: silent);
  }

  @override
  void dispose() {
    _sub?.cancel();
    // Save any pending text without triggering a rebuild while disposing.
    flushNow(silent: true);
    _es.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _block(String type, {Map<String, dynamic>? extra}) async {
    final sel = _es.selection;
    if (sel == null) return;
    await _es.formatNode(
      sel,
      (node) => node.copyWith(
        type: node.type == type ? ParagraphBlockKeys.type : type,
        attributes: {...node.attributes, ...?extra},
      ),
    );
  }

  Widget _btn(IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(
            icon,
            size: 16,
            color: widget.isDark ? Colors.white70 : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.isDark ? Colors.white : const Color(0xFF0F172A);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            GestureDetector(
              onPanUpdate: (d) => widget.onDrag(d.delta),
              onPanEnd: (_) => widget.onDragEnd(),
              child: const MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.drag_indicator_rounded, size: 18),
                ),
              ),
            ),
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: fg,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Card title',
                ),
                onChanged: widget.onTitleChanged,
              ),
            ),
            TextButton(
              onPressed: widget.onDone,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: widget.accent,
              ),
              child: const Text('Done'),
            ),
          ],
        ),
        Wrap(
          children: [
            _btn(
              Icons.format_bold_rounded,
              'Bold (Ctrl+B)',
              () => _es.toggleAttribute(AppFlowyRichTextKeys.bold),
            ),
            _btn(
              Icons.format_italic_rounded,
              'Italic (Ctrl+I)',
              () => _es.toggleAttribute(AppFlowyRichTextKeys.italic),
            ),
            _btn(
              Icons.format_underlined_rounded,
              'Underline (Ctrl+U)',
              () => _es.toggleAttribute(AppFlowyRichTextKeys.underline),
            ),
            _btn(
              Icons.strikethrough_s_rounded,
              'Strikethrough',
              () => _es.toggleAttribute(AppFlowyRichTextKeys.strikethrough),
            ),
            _btn(
              Icons.code_rounded,
              'Inline code',
              () => _es.toggleAttribute(AppFlowyRichTextKeys.code),
            ),
            _btn(
              Icons.title_rounded,
              'Heading',
              () => _block(HeadingBlockKeys.type, extra: {HeadingBlockKeys.level: 2}),
            ),
            _btn(
              Icons.format_list_bulleted_rounded,
              'Bulleted list',
              () => _block(BulletedListBlockKeys.type),
            ),
            _btn(
              Icons.format_list_numbered_rounded,
              'Numbered list',
              () => _block(NumberedListBlockKeys.type),
            ),
            _btn(
              Icons.check_box_outlined,
              'To-do',
              () => _block(
                TodoListBlockKeys.type,
                extra: {TodoListBlockKeys.checked: false},
              ),
            ),
            _btn(
              Icons.format_quote_rounded,
              'Quote',
              () => _block(QuoteBlockKeys.type),
            ),
          ],
        ),
        const Divider(height: 8),
        // Markdown shortcuts ("# ", "- ", "[] ", "**bold**") and "/" menu work here too.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 70),
          child: AppFlowyEditor(
            editorState: _es,
            shrinkWrap: true,
            autoFocus: true,
            editorStyle: EditorStyle.desktop(
              padding: EdgeInsets.zero,
              cursorColor: widget.accent,
              selectionColor: widget.accent.withValues(alpha: 0.28),
              textStyleConfiguration: TextStyleConfiguration(
                text: TextStyle(fontSize: 13.5, color: fg, height: 1.45),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Edge / grid painter
// ---------------------------------------------------------------------------

class _MindMapCanvasPainter extends CustomPainter {
  _MindMapCanvasPainter({
    required this.nodes,
    required this.edges,
    required this.sizes,
    required this.isDark,
    required this.parseColor,
    required this.fallbackSize,
  });

  final List<MindMapNodeItem> nodes;
  final List<MindMapEdgeItem> edges;
  final Map<String, Size> sizes;
  final bool isDark;
  final Color Function(String) parseColor;
  final Size Function(MindMapNodeItem) fallbackSize;

  @override
  void paint(Canvas canvas, Size size) {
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

      final fs = sizes[from.id] ?? fallbackSize(from);
      final ts = sizes[to.id] ?? fallbackSize(to);
      final fromCenter = Offset(from.x + fs.width / 2, from.y + fs.height / 2);
      final toCenter = Offset(to.x + ts.width / 2, to.y + ts.height / 2);
      final goingRight = toCenter.dx >= fromCenter.dx;
      final start = Offset(
        goingRight ? from.x + fs.width : from.x,
        from.y + fs.height / 2,
      );
      final end = Offset(
        goingRight ? to.x : to.x + ts.width,
        to.y + ts.height / 2,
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
