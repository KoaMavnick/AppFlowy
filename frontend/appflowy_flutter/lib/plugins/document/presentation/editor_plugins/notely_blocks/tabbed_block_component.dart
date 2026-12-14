import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';
import 'package:provider/provider.dart';

class TabbedBlockKeys {
  const TabbedBlockKeys._();

  static const String type = 'notely_tabbed_block';
  static const String data = 'data';
}

class TabItemBlockModel {
  TabItemBlockModel({
    required this.id,
    required this.title,
    this.bodyText = '',
  });

  factory TabItemBlockModel.fromJson(Map<String, dynamic> json) =>
      TabItemBlockModel(
        id: json['id']?.toString() ?? nanoid(6),
        title: json['title']?.toString() ?? 'Tab',
        bodyText: json['bodyText']?.toString() ?? '',
      );

  final String id;
  String title;
  String bodyText;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'bodyText': bodyText,
      };
}

class TabbedBlockData {
  TabbedBlockData({
    required this.tabs,
    this.activeIndex = 0,
  });

  factory TabbedBlockData.starter() => TabbedBlockData(
        tabs: [
          TabItemBlockModel(
            id: 't1',
            title: 'Overview',
            bodyText: 'Add notes, specs, or [ ] tasks inside this tab.',
          ),
          TabItemBlockModel(
            id: 't2',
            title: 'Details',
            bodyText: 'Switch tabs anytime without cluttering the page.',
          ),
        ],
      );

  factory TabbedBlockData.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return TabbedBlockData.starter();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final tabs = (map['tabs'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TabItemBlockModel.fromJson)
          .toList();
      if (tabs.isEmpty) return TabbedBlockData.starter();
      final idx = ((map['activeIndex'] as num?)?.toInt() ?? 0)
          .clamp(0, tabs.length - 1);
      return TabbedBlockData(tabs: tabs, activeIndex: idx);
    } catch (_) {
      return TabbedBlockData.starter();
    }
  }

  final List<TabItemBlockModel> tabs;
  int activeIndex;

  Map<String, dynamic> toJson() => {
        'tabs': tabs.map((t) => t.toJson()).toList(),
        'activeIndex': activeIndex,
      };
}

Node tabbedBlockNode({TabbedBlockData? initial}) {
  return Node(
    type: TabbedBlockKeys.type,
    attributes: {
      TabbedBlockKeys.data: jsonEncode((initial ?? TabbedBlockData.starter()).toJson()),
    },
  );
}

final SelectionMenuItem tabbedBlockSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Tabbed Block',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.tab_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['tabs', 'tabbed', 'container', 'panel', 'switch'],
  nodeBuilder: (_, __) => tabbedBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class TabbedBlockComponentBuilder extends BlockComponentBuilder {
  TabbedBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return TabbedBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class TabbedBlockWidget extends BlockComponentStatefulWidget {
  const TabbedBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<TabbedBlockWidget> createState() => _TabbedBlockWidgetState();
}

class _TabbedBlockWidgetState extends State<TabbedBlockWidget> {
  late EditorState _editorState;
  late TabbedBlockData _data;
  late TextEditingController _bodyCtrl;

  @override
  void initState() {
    super.initState();
    _data = TabbedBlockData.fromJsonString(
      widget.node.attributes[TabbedBlockKeys.data] as String?,
    );
    _bodyCtrl = TextEditingController(
      text: _data.tabs[_data.activeIndex].bodyText,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  void dispose() {
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        TabbedBlockKeys.data: jsonEncode(_data.toJson()),
      });
    await _editorState.apply(txn);
  }

  Future<void> _renameTab(TabItemBlockModel tab) async {
    final ctrl = TextEditingController(text: tab.title);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Tab'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      setState(() => tab.title = ctrl.text.trim());
      await _save();
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeTab = _data.tabs[_data.activeIndex];

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor.withValues(alpha: 0.65),
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _data.tabs.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onDoubleTap: () => _renameTab(_data.tabs[i]),
                        child: InputChip(
                          label: Text(
                            _data.tabs[i].title,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _data.activeIndex == i,
                          onSelected: (_) {
                            setState(() {
                              _data.activeIndex = i;
                              _bodyCtrl.text = _data.tabs[i].bodyText;
                            });
                            _save();
                          },
                          onDeleted: _data.tabs.length > 1
                              ? () {
                                  setState(() {
                                    _data.tabs.removeAt(i);
                                    _data.activeIndex = _data.activeIndex
                                        .clamp(0, _data.tabs.length - 1);
                                    _bodyCtrl.text =
                                        _data.tabs[_data.activeIndex].bodyText;
                                  });
                                  _save();
                                }
                              : null,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Add tab',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 17),
                    onPressed: () {
                      setState(() {
                        _data.tabs.add(
                          TabItemBlockModel(
                            id: nanoid(6),
                            title: 'Tab ${_data.tabs.length + 1}',
                          ),
                        );
                        _data.activeIndex = _data.tabs.length - 1;
                        _bodyCtrl.text = '';
                      });
                      _save();
                    },
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _bodyCtrl,
              minLines: 3,
              maxLines: null,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Write content for "${activeTab.title}"...',
              ),
              style: const TextStyle(fontSize: 13.5, height: 1.5),
              onChanged: (v) {
                activeTab.bodyText = v;
                _save();
              },
            ),
          ),
        ],
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}
