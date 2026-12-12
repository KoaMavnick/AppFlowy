import 'dart:convert';

import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_note_linker.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class VisualWikiBoardBlockKeys {
  const VisualWikiBoardBlockKeys._();

  static const String type = NotelyNoteLinker.visualWikiBlockType;
  static const String data = 'data';

  /// When true the board fills the whole page (a "Visual Wiki" note).
  static const String standalone = 'standalone';
}

Node visualWikiBoardNode({String? initialData}) {
  return Node(
    type: VisualWikiBoardBlockKeys.type,
    attributes: {
      VisualWikiBoardBlockKeys.data:
          initialData ?? jsonEncode(VisualWikiBoardData.starter().toJson()),
    },
  );
}

final SelectionMenuItem visualWikiBoardSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Visual Wiki Studio (Canva Board)',
  iconBuilder: (editorState, onSelected, style) => Icon(
    Icons.dashboard_customize_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const [
    'wiki',
    'canva',
    'visual wiki',
    'board',
    'dashboard',
    'drag',
    'portal',
  ],
  nodeBuilder: (editorState, _) => visualWikiBoardNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class WikiCardItem {
  WikiCardItem({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.emoji = '✨',
    this.imageUrl = '',
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.colorHex = '#6366F1',
    this.linkedPageId = '',
    this.linkedPageName = '',
    List<Map<String, dynamic>>? checklist,
  }) : checklist = checklist ?? [];

  factory WikiCardItem.fromJson(Map<String, dynamic> json) {
    return WikiCardItem(
      id: json['id']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'text',
      title: json['title']?.toString() ?? 'Wiki Section',
      body: json['body']?.toString() ?? '',
      emoji: json['emoji']?.toString() ?? '✨',
      imageUrl: json['imageUrl']?.toString() ?? '',
      x: (json['x'] as num?)?.toDouble() ?? 40,
      y: (json['y'] as num?)?.toDouble() ?? 40,
      width: (json['width'] as num?)?.toDouble() ?? 260,
      height: (json['height'] as num?)?.toDouble() ?? 150,
      colorHex: json['colorHex']?.toString() ?? '#6366F1',
      linkedPageId: json['linkedPageId']?.toString() ?? '',
      linkedPageName: json['linkedPageName']?.toString() ?? '',
      checklist: ((json['checklist'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }

  final String id;

  /// 'hero' | 'portal' | 'text' | 'checklist' | 'sticky' | 'media'
  String kind;
  String title;
  String body;
  String emoji;
  String imageUrl;
  double x;
  double y;
  double width;
  double height;
  String colorHex;
  String linkedPageId;
  String linkedPageName;
  List<Map<String, dynamic>> checklist;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'title': title,
        'body': body,
        'emoji': emoji,
        'imageUrl': imageUrl,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'colorHex': colorHex,
        'linkedPageId': linkedPageId,
        'linkedPageName': linkedPageName,
        'checklist': checklist,
      };
}

class VisualWikiBoardData {
  VisualWikiBoardData({
    required this.title,
    required this.cards,
  });

  factory VisualWikiBoardData.starter() {
    return VisualWikiBoardData(
      title: 'Visual Wiki Hub',
      cards: [
        WikiCardItem(
          id: 'hero_1',
          kind: 'hero',
          emoji: '🏛️',
          title: 'Knowledge Wiki Hub',
          body: 'Drag blocks from the palette, resize cards, and link sub-wikis.',
          x: 32,
          y: 24,
          width: 680,
          height: 128,
          colorHex: '#4F46E5',
        ),
        WikiCardItem(
          id: 'portal_1',
          kind: 'portal',
          emoji: '🧭',
          title: 'Getting Started Guide',
          body: 'Click "Link Note" to connect or create a wiki page.',
          x: 32,
          y: 172,
          width: 220,
          height: 156,
          colorHex: '#0EA5E9',
        ),
        WikiCardItem(
          id: 'text_1',
          kind: 'text',
          emoji: '📚',
          title: 'Core Principles',
          body: '• Offline-first notes\n• Bidirectional [[wiki-links]]\n• Visual canvases & mind maps',
          x: 268,
          y: 172,
          width: 220,
          height: 156,
          colorHex: '#10B981',
        ),
        WikiCardItem(
          id: 'check_1',
          kind: 'checklist',
          emoji: '✅',
          title: 'Wiki Milestones',
          x: 504,
          y: 172,
          width: 208,
          height: 156,
          colorHex: '#F59E0B',
          checklist: [
            {'text': 'Design wiki home', 'done': true},
            {'text': 'Link topic notes', 'done': false},
            {'text': 'Add mind map', 'done': false},
          ],
        ),
      ],
    );
  }

  factory VisualWikiBoardData.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return VisualWikiBoardData.starter();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final cards = ((map['cards'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WikiCardItem.fromJson)
          .toList();
      if (cards.isEmpty) return VisualWikiBoardData.starter();
      return VisualWikiBoardData(
        title: map['title']?.toString() ?? 'Visual Wiki Hub',
        cards: cards,
      );
    } catch (_) {
      return VisualWikiBoardData.starter();
    }
  }

  String title;
  List<WikiCardItem> cards;

  Map<String, dynamic> toJson() => {
        'title': title,
        'cards': cards.map((c) => c.toJson()).toList(),
      };
}

class VisualWikiBoardBlockComponentBuilder extends BlockComponentBuilder {
  VisualWikiBoardBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return VisualWikiBoardWidget(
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

class VisualWikiBoardWidget extends BlockComponentStatefulWidget {
  const VisualWikiBoardWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<VisualWikiBoardWidget> createState() => _VisualWikiBoardWidgetState();
}

class _VisualWikiBoardWidgetState extends State<VisualWikiBoardWidget>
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

  VisualWikiBoardData _readData() {
    final raw = node.attributes[VisualWikiBoardBlockKeys.data] as String?;
    return VisualWikiBoardData.fromJsonString(raw);
  }

  Future<void> _commitData(VisualWikiBoardData data) async {
    final txn = _editorState.transaction
      ..updateNode(node, {
        VisualWikiBoardBlockKeys.data: jsonEncode(data.toJson()),
      });
    await _editorState.apply(txn);
  }

  void _openFullscreen(BuildContext context) {
    final currentViewId = context.read<DocumentBloc?>()?.documentId ?? '';
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(_readData().title),
          ),
          body: _VisualWikiStudioSurface(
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
    final standalone =
        node.attributes[VisualWikiBoardBlockKeys.standalone] == true;
    final screenH = MediaQuery.sizeOf(context).height;
    Widget child = Container(
      height: standalone ? (screenH - 230).clamp(460.0, 1500.0) : 500,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: _VisualWikiStudioSurface(
        initialData: _readData(),
        editorState: _editorState,
        currentViewId: currentViewId,
        isFullscreen: false,
        onChanged: _commitData,
        onRequestFullscreen:
            standalone ? null : () => _openFullscreen(context),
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

class _VisualWikiStudioSurface extends StatefulWidget {
  const _VisualWikiStudioSurface({
    required this.initialData,
    required this.editorState,
    required this.currentViewId,
    required this.isFullscreen,
    required this.onChanged,
    this.onRequestFullscreen,
  });

  final VisualWikiBoardData initialData;
  final EditorState editorState;
  final String currentViewId;
  final bool isFullscreen;
  final ValueChanged<VisualWikiBoardData> onChanged;
  final VoidCallback? onRequestFullscreen;

  @override
  State<_VisualWikiStudioSurface> createState() =>
      _VisualWikiStudioSurfaceState();
}

class _VisualWikiStudioSurfaceState extends State<_VisualWikiStudioSurface> {
  static const List<String> _palette = [
    '#4F46E5',
    '#0EA5E9',
    '#10B981',
    '#F59E0B',
    '#EC4899',
    '#8B5CF6',
    '#14B8A6',
    '#334155',
  ];

  late VisualWikiBoardData _data;
  String? _selectedCardId;
  bool _snapToGrid = true;
  bool _previewMode = false;
  final GlobalKey _artboardKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _data = widget.initialData;
  }

  @override
  void didUpdateWidget(covariant _VisualWikiStudioSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (jsonEncode(oldWidget.initialData.toJson()) !=
        jsonEncode(widget.initialData.toJson())) {
      _data = widget.initialData;
    }
  }

  Color _parseHex(String hex) {
    final clean = hex.replaceFirst('#', '');
    final val = int.tryParse(clean, radix: 16) ?? 0x4F46E5;
    return Color(0xFF000000 | val);
  }

  double _snap(double v) => _snapToGrid ? (v / 16.0).round() * 16.0 : v;

  WikiCardItem? get _selectedCard {
    for (final c in _data.cards) {
      if (c.id == _selectedCardId) return c;
    }
    return null;
  }

  void _save() {
    setState(() {});
    widget.onChanged(_data);
  }

  void _spawnCard(String kind, {Offset? dropLocalPos}) {
    final id = '${kind}_${DateTime.now().microsecondsSinceEpoch}';
    final dx = _snap(dropLocalPos?.dx ?? (48.0 + (_data.cards.length * 24) % 240));
    final dy = _snap(dropLocalPos?.dy ?? (64.0 + (_data.cards.length * 24) % 200));

    late WikiCardItem card;
    switch (kind) {
      case 'hero':
        card = WikiCardItem(
          id: id,
          kind: 'hero',
          emoji: '🌟',
          title: 'New Wiki Banner',
          body: 'Double-tap to customize headline & subtitle',
          x: dx,
          y: dy,
          width: 520,
          height: 120,
          colorHex: '#4F46E5',
        );
        break;
      case 'portal':
        card = WikiCardItem(
          id: id,
          kind: 'portal',
          emoji: '🗂️',
          title: 'Sub-Wiki Portal',
          body: 'Link this card to any note or sub-wiki page',
          x: dx,
          y: dy,
          width: 224,
          height: 152,
          colorHex: '#0EA5E9',
        );
        break;
      case 'checklist':
        card = WikiCardItem(
          id: id,
          kind: 'checklist',
          emoji: '☑️',
          title: 'Checklist',
          x: dx,
          y: dy,
          width: 224,
          height: 168,
          colorHex: '#10B981',
          checklist: [
            {'text': 'First item', 'done': false},
            {'text': 'Second item', 'done': false},
          ],
        );
        break;
      case 'sticky':
        card = WikiCardItem(
          id: id,
          kind: 'sticky',
          emoji: '💡',
          title: 'Quick Callout',
          body: 'Highlight key takeaways or wiki tips here.',
          x: dx,
          y: dy,
          width: 208,
          height: 144,
          colorHex: '#F59E0B',
        );
        break;
      case 'media':
        card = WikiCardItem(
          id: id,
          kind: 'media',
          emoji: '🖼️',
          title: 'Visual Cover Card',
          body: 'Paste an image URL in Edit to display artwork.',
          x: dx,
          y: dy,
          width: 256,
          height: 176,
          colorHex: '#EC4899',
        );
        break;
      default:
        card = WikiCardItem(
          id: id,
          kind: 'text',
          emoji: '📝',
          title: 'Wiki Article Card',
          body: 'Write structured wiki notes and drag into place.',
          x: dx,
          y: dy,
          width: 240,
          height: 152,
          colorHex: '#8B5CF6',
        );
    }

    _data.cards.add(card);
    _selectedCardId = id;
    _save();
  }

  void _bringToFront(WikiCardItem card) {
    _data.cards.removeWhere((c) => c.id == card.id);
    _data.cards.add(card);
    _save();
  }

  Future<void> _linkCardToNote(WikiCardItem card) async {
    final view = await NotelyNoteLinker.showNotePickerDialog(
      context,
      currentViewId: widget.currentViewId,
      dialogTitle: 'Link Wiki Card "${card.title}" to Note',
    );
    if (view == null) return;
    card.linkedPageId = view.id;
    card.linkedPageName = view.name;
    if (card.title == 'Sub-Wiki Portal') {
      card.title = view.name;
    }
    _save();
  }

  Future<void> _editCardDialog(WikiCardItem card) async {
    final emojiCtrl = TextEditingController(text: card.emoji);
    final titleCtrl = TextEditingController(text: card.title);
    final bodyCtrl = TextEditingController(
      text: card.kind == 'checklist'
          ? card.checklist.map((e) => e['text']?.toString() ?? '').join('\n')
          : card.body,
    );
    final imgCtrl = TextEditingController(text: card.imageUrl);
    String colorHex = card.colorHex;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Customize Wiki Card'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: emojiCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Icon',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: titleCtrl,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: card.kind == 'checklist'
                        ? 'Checklist items (one per line)'
                        : 'Content / Description',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (card.kind == 'media') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: imgCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Image URL (https://...)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text('Theme Color'),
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
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      card.emoji = emojiCtrl.text.trim().isEmpty ? '✨' : emojiCtrl.text.trim();
      card.title =
          titleCtrl.text.trim().isEmpty ? 'Untitled' : titleCtrl.text.trim();
      card.colorHex = colorHex;
      if (card.kind == 'checklist') {
        final lines = bodyCtrl.text
            .split('\n')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        card.checklist = [
          for (final line in lines) {'text': line, 'done': false},
        ];
      } else {
        card.body = bodyCtrl.text;
      }
      if (card.kind == 'media') {
        card.imageUrl = imgCtrl.text.trim();
      }
      _save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = _selectedCard;

    return Container(
      color: isDark ? const Color(0xFF0B1120) : const Color(0xFFF1F5F9),
      child: Column(
        children: [
          // Canva-style Top Studio Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Icon(
                    Icons.dashboard_customize_rounded,
                    size: 18,
                    color: Color(0xFFEC4899),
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
                  if (!_previewMode) ...[
                    _paletteChip('hero', '🌟 Banner'),
                    _paletteChip('portal', '🗂️ Wiki Link'),
                    _paletteChip('text', '📝 Text Card'),
                    _paletteChip('checklist', '☑️ Tasks'),
                    _paletteChip('sticky', '💡 Sticky'),
                    _paletteChip('media', '🖼️ Cover'),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Snap', style: TextStyle(fontSize: 11)),
                      selected: _snapToGrid,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setState(() => _snapToGrid = v),
                    ),
                  ],
                  if (selected != null && !_previewMode) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Link to Note',
                      icon: const Icon(Icons.link_rounded, size: 17),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _linkCardToNote(selected),
                    ),
                    IconButton(
                      tooltip: 'Edit Card',
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _editCardDialog(selected),
                    ),
                    IconButton(
                      tooltip: 'Bring to Front',
                      icon: const Icon(Icons.flip_to_front_rounded, size: 17),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _bringToFront(selected),
                    ),
                    IconButton(
                      tooltip: 'Delete Card',
                      icon: const Icon(Icons.delete_outline, size: 17),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _data.cards.removeWhere((c) => c.id == selected.id);
                        _selectedCardId = null;
                        _save();
                      },
                    ),
                  ],
                  const SizedBox(width: 6),
                  FilledButton.tonalIcon(
                    onPressed: () => setState(() {
                      _previewMode = !_previewMode;
                      if (_previewMode) _selectedCardId = null;
                    }),
                    icon: Icon(
                      _previewMode
                          ? Icons.design_services_rounded
                          : Icons.visibility_outlined,
                      size: 15,
                    ),
                    label: Text(
                      _previewMode ? 'Design' : 'Preview Wiki',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (!widget.isFullscreen &&
                      widget.onRequestFullscreen != null) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Fullscreen Wiki Studio',
                      icon: const Icon(Icons.open_in_full_rounded, size: 17),
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onRequestFullscreen,
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Drag-and-Drop Artboard
          Expanded(
            child: DragTarget<String>(
              onAcceptWithDetails: (details) {
                final box = _artboardKey.currentContext?.findRenderObject()
                    as RenderBox?;
                final local = box?.globalToLocal(details.offset);
                _spawnCard(details.data, dropLocalPos: local);
              },
              builder: (context, candidateData, _) {
                return InteractiveViewer(
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(600),
                  minScale: 0.45,
                  maxScale: 2.2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => setState(() => _selectedCardId = null),
                    child: Container(
                      key: _artboardKey,
                      width: 1800,
                      height: 1200,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                      ),
                      child: Stack(
                        children: [
                          if (!_previewMode)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _WikiGridPainter(isDark: isDark),
                              ),
                            ),
                          for (final card in _data.cards)
                            Positioned(
                              left: card.x,
                              top: card.y,
                              width: card.width,
                              height: card.height,
                              child: _buildDraggableWikiCard(card, isDark),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Palette item supports BOTH Drag-and-Drop onto the Canva artboard AND 1-click spawn!
  Widget _paletteChip(String kind, String label) {
    final chip = Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: Colors.indigo.withValues(alpha: 0.10),
        border: Border.all(
          color: Colors.indigo.withValues(alpha: 0.25),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );

    return Draggable<String>(
      data: kind,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(opacity: 0.88, child: chip),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _spawnCard(kind),
        child: chip,
      ),
    );
  }

  Widget _buildDraggableWikiCard(WikiCardItem card, bool isDark) {
    final accent = _parseHex(card.colorHex);
    final isSelected = !_previewMode && card.id == _selectedCardId;
    final isHero = card.kind == 'hero';
    final isSticky = card.kind == 'sticky';

    final Widget content = Container(
      padding: EdgeInsets.all(isHero ? 18 : 13),
      decoration: BoxDecoration(
        gradient: isHero
            ? LinearGradient(
                colors: [
                  accent,
                  accent.withValues(alpha: 0.72),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isHero
            ? null
            : isSticky
                ? accent.withValues(alpha: isDark ? 0.28 : 0.16)
                : (isDark ? const Color(0xFF1E293B) : Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected
              ? accent
              : (isHero
                  ? Colors.transparent
                  : accent.withValues(alpha: 0.35)),
          width: isSelected ? 2.5 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isSelected ? 0.18 : 0.07),
            blurRadius: isSelected ? 16 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                card.emoji,
                style: TextStyle(fontSize: isHero ? 24 : 17),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  card.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isHero ? 20 : 14,
                    fontWeight: FontWeight.w800,
                    color: isHero
                        ? Colors.white
                        : (isDark ? Colors.white : const Color(0xFF0F172A)),
                  ),
                ),
              ),
              if (card.linkedPageId.isNotEmpty)
                InkWell(
                  onTap: () => NotelyNoteLinker.openLinkedNote(
                    context,
                    widget.editorState,
                    card.linkedPageId,
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: isHero
                          ? Colors.white24
                          : accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.north_east_rounded,
                          size: 12,
                          color: isHero ? Colors.white : accent,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'Open',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isHero ? Colors.white : accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _buildCardBody(card, isDark, isHero, accent),
          ),
        ],
      ),
    );

    if (_previewMode) {
      return GestureDetector(
        onTap: card.linkedPageId.isNotEmpty
            ? () => NotelyNoteLinker.openLinkedNote(
                  context,
                  widget.editorState,
                  card.linkedPageId,
                )
            : null,
        child: content,
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => setState(() => _selectedCardId = card.id),
            onDoubleTap: () => _editCardDialog(card),
            onPanUpdate: (d) {
              setState(() {
                _selectedCardId = card.id;
                card.x = (card.x + d.delta.dx).clamp(8.0, 1650.0);
                card.y = (card.y + d.delta.dy).clamp(8.0, 1080.0);
              });
            },
            onPanEnd: (_) {
              card.x = _snap(card.x);
              card.y = _snap(card.y);
              _save();
            },
            child: content,
          ),
        ),
        // Bottom-right Canva resize handle when selected
        if (isSelected)
          Positioned(
            right: -5,
            bottom: -5,
            child: GestureDetector(
              onPanUpdate: (d) {
                setState(() {
                  card.width = (card.width + d.delta.dx).clamp(150.0, 960.0);
                  card.height = (card.height + d.delta.dy).clamp(96.0, 640.0);
                });
              },
              onPanEnd: (_) {
                card.width = _snap(card.width);
                card.height = _snap(card.height);
                _save();
              },
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const Icon(
                  Icons.open_in_full_rounded,
                  size: 10,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCardBody(
    WikiCardItem card,
    bool isDark,
    bool isHero,
    Color accent,
  ) {
    if (card.kind == 'checklist') {
      return ListView.builder(
        padding: EdgeInsets.zero,
        itemCount: card.checklist.length,
        itemBuilder: (ctx, i) {
          final item = card.checklist[i];
          final done = item['done'] == true;
          return InkWell(
            onTap: () {
              item['done'] = !done;
              _save();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.5),
              child: Row(
                children: [
                  Icon(
                    done
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 16,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item['text']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        decoration: done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    if (card.kind == 'media' && card.imageUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          card.imageUrl,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Center(
            child: Text(
              card.body,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            card.body,
            overflow: TextOverflow.fade,
            style: TextStyle(
              fontSize: isHero ? 13.5 : 12,
              height: 1.35,
              color: isHero
                  ? Colors.white.withValues(alpha: 0.92)
                  : (isDark ? Colors.white70 : const Color(0xFF475569)),
            ),
          ),
        ),
        if (card.kind == 'portal' && card.linkedPageId.isEmpty && !_previewMode)
          InkWell(
            onTap: () => _linkCardToNote(card),
            child: Text(
              '+ Link or Create Wiki Page →',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
      ],
    );
  }
}

class _WikiGridPainter extends CustomPainter {
  _WikiGridPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WikiGridPainter oldDelegate) => false;
}
