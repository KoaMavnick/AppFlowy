import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_listener.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

class BreadcrumbsBlockKeys {
  const BreadcrumbsBlockKeys._();

  static const String type = 'breadcrumbs';
}

Node breadcrumbsBlockNode() => Node(type: BreadcrumbsBlockKeys.type);

SelectionMenuItem breadcrumbsSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Breadcrumbs',
  iconData: Icons.linear_scale_rounded,
  keywords: ['breadcrumbs', 'breadcrumb', 'path', 'navigation', 'wiki'],
  nodeBuilder: (_, __) => breadcrumbsBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class BreadcrumbsBlockComponentBuilder extends BlockComponentBuilder {
  BreadcrumbsBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return BreadcrumbsBlockWidget(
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
  BlockComponentValidate get validate => (node) => node.children.isEmpty;
}

class BreadcrumbsBlockWidget extends BlockComponentStatefulWidget {
  const BreadcrumbsBlockWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<BreadcrumbsBlockWidget> createState() => _BreadcrumbsBlockWidgetState();
}

class _BreadcrumbsBlockWidgetState extends State<BreadcrumbsBlockWidget>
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
    debugLabel: BreadcrumbsBlockKeys.type,
  );

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> get forwardKey => widget.node.key;

  List<ViewPB> _ancestors = [];
  bool _loading = true;
  ViewListener? _viewListener;

  @override
  void initState() {
    super.initState();
    _loadAncestors();
  }

  @override
  void dispose() {
    _viewListener?.stop();
    super.dispose();
  }

  Future<void> _loadAncestors() async {
    final viewId = context.read<DocumentBloc?>()?.documentId;
    if (viewId == null || viewId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    _viewListener ??= ViewListener(viewId: viewId)
      ..start(
        onViewUpdated: (_) => _refreshAncestors(viewId),
        onViewChildViewsUpdated: (_) => _refreshAncestors(viewId),
      );

    await _refreshAncestors(viewId);
  }

  Future<void> _refreshAncestors(String viewId) async {
    final result = await ViewBackendService.getViewAncestors(viewId);
    final items = result.fold(
      (s) => s.items,
      (_) => <ViewPB>[],
    );
    if (!mounted) return;
    setState(() {
      _ancestors = items.length > 1 ? items.sublist(1) : items;
      _loading = false;
    });
  }

  void _openAncestor(ViewPB view) {
    if (getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().openTab(view);
      return;
    }
    try {
      context.read<TabsBloc>().openTab(view);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget child = Container(
      key: blockComponentKey,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.25),
        ),
      ),
      child: _loading
          ? Text(
              'Loading path...',
              style: TextStyle(fontSize: 12, color: theme.hintColor),
            )
          : _ancestors.isEmpty
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.linear_scale_rounded,
                      size: 14,
                      color: theme.hintColor,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Top-level page',
                      style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                    ),
                  ],
                )
              : Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 2,
                  runSpacing: 4,
                  children: [
                    for (int i = 0; i < _ancestors.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: theme.hintColor,
                          ),
                        ),
                      _BreadcrumbChip(
                        view: _ancestors[i],
                        isCurrent: i == _ancestors.length - 1,
                        onTap: i == _ancestors.length - 1
                            ? null
                            : () => _openAncestor(_ancestors[i]),
                      ),
                    ],
                  ],
                ),
    );

    child = Padding(padding: padding, child: child);

    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      selectionAboveBlock: true,
      supportTypes: const [BlockSelectionType.block],
      child: child,
    );

    if (UniversalPlatform.isDesktopOrWeb &&
        widget.showActions &&
        widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return child;
  }
}

class _BreadcrumbChip extends StatelessWidget {
  const _BreadcrumbChip({
    required this.view,
    required this.isCurrent,
    required this.onTap,
  });

  final ViewPB view;
  final bool isCurrent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconText = view.icon.value.trim();
    final title = view.name.isEmpty ? 'Untitled' : view.name;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconText.isNotEmpty) ...[
            Text(iconText, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(width: 4),
          ] else ...[
            Icon(
              Icons.description_outlined,
              size: 13,
              color: isCurrent
                  ? theme.textTheme.bodyMedium?.color
                  : theme.hintColor,
            ),
            const SizedBox(width: 4),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                color: isCurrent
                    ? theme.textTheme.bodyMedium?.color
                    : theme.hintColor,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return content;

    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: content,
    );
  }
}
