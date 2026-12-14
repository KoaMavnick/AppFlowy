import 'dart:async';
import 'dart:convert';

import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_store.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

class SyncedBlockKeys {
  const SyncedBlockKeys._();

  static const String type = 'synced_block';
  static const String syncId = 'sync_id';
  static const String label = 'label';
  static const String revision = 'sync_revision';
}

Node syncedBlockNode({
  String? syncId,
  String label = 'Synced block',
  int revision = 1,
  Iterable<Node>? children,
}) {
  final id = syncId ?? nanoid(10);
  return Node(
    type: SyncedBlockKeys.type,
    attributes: {
      SyncedBlockKeys.syncId: id,
      SyncedBlockKeys.label: label,
      SyncedBlockKeys.revision: revision,
    },
    children: children ?? [paragraphNode()],
  );
}

SelectionMenuItem syncedBlockSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Synced block',
  iconData: Icons.sync_rounded,
  keywords: ['synced block', 'sync', 'reusable', 'mirror', 'snippet'],
  nodeBuilder: (_, __) => syncedBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
  updateSelection: (_, path, __, ___) {
    return Selection.single(path: [...path, 0], startOffset: 0);
  },
);

class SyncedBlockComponentBuilder extends BlockComponentBuilder {
  SyncedBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return SyncedBlockWidget(
      key: node.key,
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) => actionBuilder(
        blockComponentContext,
        state,
      ),
      actionTrailingBuilder: (context, state) => actionTrailingBuilder(
        blockComponentContext,
        state,
      ),
    );
  }

  @override
  BlockComponentValidate get validate => (_) => true;
}

class SyncedBlockWidget extends BlockComponentStatefulWidget {
  const SyncedBlockWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<SyncedBlockWidget> createState() => _SyncedBlockWidgetState();
}

class _SyncedBlockWidgetState extends State<SyncedBlockWidget>
    with
        BlockComponentConfigurable,
        BlockComponentTextDirectionMixin,
        DefaultSelectableMixin,
        SelectableMixin {
  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  @override
  late EditorState editorState = context.read<EditorState>();

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: SyncedBlockKeys.type,
  );

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> get forwardKey => widget.node.key;

  late final String _instanceToken = nanoid(8);
  StreamSubscription<EditorTransactionValue>? _editorSub;
  StreamSubscription<SyncedBlockRecord>? _storeSub;
  Timer? _publishDebounce;
  bool _applyingRemoteSync = false;
  bool _hovered = false;
  String _lastPublishedHash = '';

  String get _syncId {
    final id = node.attributes[SyncedBlockKeys.syncId] as String? ?? '';
    return id;
  }

  int get _localRevision =>
      (node.attributes[SyncedBlockKeys.revision] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _initSync();
  }

  @override
  void dispose() {
    _publishDebounce?.cancel();
    _editorSub?.cancel();
    _storeSub?.cancel();
    super.dispose();
  }

  Future<void> _initSync() async {
    var syncId = _syncId;
    if (syncId.isEmpty) {
      syncId = nanoid(10);
      final txn = editorState.transaction
        ..updateNode(node, {SyncedBlockKeys.syncId: syncId});
      await editorState.apply(txn);
    }

    final existing = await SyncedBlockStore.instance.load(syncId);
    if (!mounted) return;

    if (existing != null && existing.revision > _localRevision) {
      await _applyChildrenFromStore(existing);
    } else if (existing == null) {
      final childrenJson = _serializeChildren();
      _lastPublishedHash = jsonEncode(childrenJson);
      await SyncedBlockStore.instance.save(
        syncId: syncId,
        childrenJson: childrenJson,
        originToken: _instanceToken,
        bumpRevision: false,
      );
    } else {
      _lastPublishedHash = jsonEncode(_serializeChildren());
    }

    _storeSub = SyncedBlockStore.instance.streamFor(syncId).listen((record) {
      if (!mounted || record.originToken == _instanceToken) return;
      _applyChildrenFromStore(record);
    });

    _editorSub = editorState.transactionStream.listen((value) {
      if (_applyingRemoteSync || !mounted) return;
      _schedulePublishIfChanged();
    });
  }

  List<Map<String, dynamic>> _serializeChildren() {
    return node.children.map((c) => c.toJson()).toList();
  }

  void _schedulePublishIfChanged() {
    final syncId = _syncId;
    if (syncId.isEmpty) return;

    final childrenJson = _serializeChildren();
    final encoded = jsonEncode(childrenJson);
    if (encoded == _lastPublishedHash) return;

    _publishDebounce?.cancel();
    _publishDebounce = Timer(const Duration(milliseconds: 180), () async {
      if (!mounted || _applyingRemoteSync) return;
      final latestJson = _serializeChildren();
      final latestEncoded = jsonEncode(latestJson);
      if (latestEncoded == _lastPublishedHash) return;
      _lastPublishedHash = latestEncoded;

      final saved = await SyncedBlockStore.instance.save(
        syncId: syncId,
        childrenJson: latestJson,
        originToken: _instanceToken,
      );
      if (!mounted) return;
      _applyingRemoteSync = true;
      try {
        final txn = editorState.transaction
          ..updateNode(node, {SyncedBlockKeys.revision: saved.revision});
        await editorState.apply(txn, options: const ApplyOptions(recordUndo: false));
      } finally {
        _applyingRemoteSync = false;
      }
    });
  }

  Future<void> _applyChildrenFromStore(SyncedBlockRecord record) async {
    if (_applyingRemoteSync || !mounted) return;
    final decodedNodes = record.childrenJson
        .map((m) => Node.fromJson(Map<String, Object>.from(m)))
        .toList();
    final replacementNodes =
        decodedNodes.isEmpty ? [paragraphNode()] : decodedNodes;

    final newHash = jsonEncode(record.childrenJson);
    if (newHash == jsonEncode(_serializeChildren()) &&
        _localRevision == record.revision) {
      return;
    }

    _applyingRemoteSync = true;
    try {
      _lastPublishedHash = newHash;
      final txn = editorState.transaction;
      if (node.children.isNotEmpty) {
        txn.deleteNodes(node.children.toList());
      }
      txn.insertNodes([...node.path, 0], replacementNodes);
      txn.updateNode(node, {SyncedBlockKeys.revision: record.revision});
      await editorState.apply(
        txn,
        options: const ApplyOptions(recordUndo: false),
      );
    } finally {
      _applyingRemoteSync = false;
    }
  }

  Future<void> _copyReference() async {
    await Clipboard.setData(
      ClipboardData(text: '${SyncedBlockStore.clipboardPrefix}$_syncId'),
    );
    if (!mounted) return;
    showToastNotification(
      message: 'Synced reference copied — paste/insert a synced link anywhere',
    );
  }

  Future<void> _duplicateLinkedBelow() async {
    final clone = syncedBlockNode(
      syncId: _syncId,
      label: node.attributes[SyncedBlockKeys.label] as String? ?? 'Synced block',
      revision: _localRevision,
      children: node.children.map((c) => Node.fromJson(c.toJson())),
    );
    final txn = editorState.transaction..insertNode(node.path.next, clone);
    await editorState.apply(txn);
  }

  Future<void> _linkExistingSyncId() async {
    final controller = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Connect to existing Synced block'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Synced block ID or reference',
              hintText: 'notely://synced_block/abc123 or abc123',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Link & Sync'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (pasted == null || pasted.isEmpty) return;
    final cleanId = pasted.startsWith(SyncedBlockStore.clipboardPrefix)
        ? pasted.substring(SyncedBlockStore.clipboardPrefix.length).trim()
        : pasted;
    if (cleanId.isEmpty || cleanId == _syncId) return;

    final targetRecord = await SyncedBlockStore.instance.load(cleanId);
    if (targetRecord == null) {
      if (mounted) {
        showToastNotification(message: 'No synced block found for "$cleanId"');
      }
      return;
    }

    await _storeSub?.cancel();
    _applyingRemoteSync = true;
    try {
      final txn = editorState.transaction
        ..updateNode(node, {SyncedBlockKeys.syncId: cleanId});
      await editorState.apply(txn);
    } finally {
      _applyingRemoteSync = false;
    }
    await _applyChildrenFromStore(targetRecord);
    if (mounted) {
      _storeSub = SyncedBlockStore.instance.streamFor(cleanId).listen((record) {
        if (!mounted || record.originToken == _instanceToken) return;
        _applyChildrenFromStore(record);
      });
      showToastNotification(message: 'Linked to synced block $cleanId');
    }
  }

  Future<void> _unsync() async {
    final childrenCopies =
        node.children.map((c) => Node.fromJson(c.toJson())).toList();
    final txn = editorState.transaction..deleteNode(node);
    if (childrenCopies.isNotEmpty) {
      txn.insertNodes(node.path, childrenCopies);
    }
    await editorState.apply(txn);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    Widget content = MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: Container(
        key: blockComponentKey,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: accent.withValues(alpha: _hovered ? 0.85 : 0.45),
            width: 1.2,
          ),
          color: accent.withValues(alpha: _hovered ? 0.05 : 0.02),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.sync_rounded, size: 13.5, color: accent),
                const SizedBox(width: 5),
                Text(
                  'Synced block',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '#$_syncId',
                  style: TextStyle(fontSize: 10.5, color: theme.hintColor),
                ),
                const Spacer(),
                _MiniSyncAction(
                  tooltip: 'Copy synced reference',
                  icon: Icons.link_rounded,
                  label: 'Copy sync',
                  onTap: _copyReference,
                ),
                const SizedBox(width: 4),
                _MiniSyncAction(
                  tooltip: 'Duplicate synced instance below',
                  icon: Icons.copy_all_rounded,
                  label: 'Mirror',
                  onTap: _duplicateLinkedBelow,
                ),
                const SizedBox(width: 4),
                _MiniSyncAction(
                  tooltip: 'Connect to another synced block by ID',
                  icon: Icons.merge_type_rounded,
                  label: 'Link ID',
                  onTap: _linkExistingSyncId,
                ),
                const SizedBox(width: 4),
                _MiniSyncAction(
                  tooltip: 'Unsync (keep blocks locally)',
                  icon: Icons.link_off_rounded,
                  label: 'Unsync',
                  onTap: _unsync,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Provider(
              create: (_) => DatabasePluginWidgetBuilderSize(
                horizontalPadding: 0.0,
              ),
              child: NestedListWidget(
                indentPadding: EdgeInsets.zero,
                child: const SizedBox.shrink(),
                children: editorState.renderer.buildList(
                  context,
                  widget.node.children,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    content = Padding(padding: padding, child: content);

    content = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      selectionAboveBlock: true,
      supportTypes: const [BlockSelectionType.block],
      child: content,
    );

    if (UniversalPlatform.isDesktopOrWeb &&
        widget.showActions &&
        widget.actionBuilder != null) {
      content = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: content,
      );
    }

    return content;
  }
}

class _MiniSyncAction extends StatelessWidget {
  const _MiniSyncAction({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.45),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: theme.hintColor),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
