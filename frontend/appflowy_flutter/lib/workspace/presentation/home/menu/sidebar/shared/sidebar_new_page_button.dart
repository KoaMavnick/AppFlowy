import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/plugins/writing/new_writing_project_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/workspace/application/menu/sidebar_sections_bloc.dart';
import 'package:appflowy/workspace/application/sidebar/space/space_bloc.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/presentation/home/home_sizes.dart';
import 'package:appflowy/workspace/presentation/home/hotkeys.dart';
import 'package:appflowy/workspace/presentation/home/menu/sidebar/shared/sidebar_selection_service.dart';
import 'package:appflowy/workspace/presentation/templates/template_gallery_dialog.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SidebarNewPageButton extends StatefulWidget {
  const SidebarNewPageButton({
    super.key,
  });

  @override
  State<SidebarNewPageButton> createState() => _SidebarNewPageButtonState();
}

class _SidebarNewPageButtonState extends State<SidebarNewPageButton> {
  final PopoverController _menuController = PopoverController();
  List<TemplateBundle> _customTemplates = const [];

  @override
  void initState() {
    super.initState();
    createNewPageNotifier.addListener(_createNewPage);
    _refreshCustomTemplates();
  }

  Future<void> _refreshCustomTemplates() async {
    final loaded = await TemplateEngineService.instance.loadCustomTemplates();
    if (!mounted) return;
    setState(() => _customTemplates = loaded);
  }

  @override
  void dispose() {
    createNewPageNotifier.removeListener(_createNewPage);
    super.dispose();
  }

  void _handleSelectedValue(String value) {
    if (value == '__new_novel__') {
      showNewWritingProjectDialog(context);
      return;
    }
    if (value == '__new_screenplay__') {
      showNewWritingProjectDialog(
        context,
        initialType: WritingProjectType.screenplay,
      );
      return;
    }
    if (value == '__gallery__') {
      showTemplateGalleryDialog(context).then((_) => _refreshCustomTemplates());
      return;
    }
    if (value.startsWith('custom:')) {
      final bundleId = value.substring('custom:'.length);
      final match = _customTemplates.where((b) => b.id == bundleId);
      if (match.isNotEmpty) {
        instantiateTemplateAndOpen(context, match.first);
      }
      return;
    }
    if (value.startsWith('bundle:')) {
      final bundleId = value.substring('bundle:'.length);
      final bundle = BuiltInTemplateBundles.byId(bundleId);
      if (bundle != null) {
        instantiateTemplateAndOpen(context, bundle);
      }
      return;
    }
    if (value.startsWith('kind:')) {
      final kindName = value.substring('kind:'.length);
      final kind = NotelyPageKind.values.firstWhere(
        (k) => k.name == kindName,
        orElse: () => NotelyPageKind.blank,
      );
      if (kind == NotelyPageKind.blank) {
        _createNewPage();
      } else {
        NotelyPageTemplates.createPage(context, kind);
      }
    }
  }

  List<NewPageMenuEntry> _buildEntries() {
    return [
      const NewPageMenuEntry(
        value: '__new_novel__',
        label: 'New Novel Project...',
        section: 'Projects',
        emoji: '📚',
      ),
      const NewPageMenuEntry(
        value: '__new_screenplay__',
        label: 'New Screenplay Project...',
        section: 'Projects',
        emoji: '🎬',
      ),
      for (final kind in NotelyPageKind.values)
        NewPageMenuEntry(
          value: 'kind:${kind.name}',
          label: kind.label,
          section: 'Page Formats',
          iconData: kind.icon,
        ),
      for (final bundle in _customTemplates.take(12))
        NewPageMenuEntry(
          value: 'custom:${bundle.id}',
          label: bundle.name,
          section: 'My Templates',
          emoji: bundle.icon,
        ),
      for (final bundle
          in BuiltInTemplateBundles.all.where((b) => b.id != 'blank'))
        NewPageMenuEntry(
          value: 'bundle:${bundle.id}',
          label: bundle.name,
          section: 'Templates',
          emoji: bundle.icon,
        ),
      const NewPageMenuEntry(
        value: '__gallery__',
        label: 'New Page from Template & Manager...',
        section: 'Templates',
        iconData: Icons.auto_awesome_mosaic_outlined,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      height: HomeSizes.newPageSectionHeight,
      child: Row(
        children: [
          Expanded(
            child: FlowyButton(
              onTap: () async => _createNewPage(),
              leftIcon: const FlowySvg(
                FlowySvgs.new_app_m,
                blendMode: null,
              ),
              leftIconSize: const Size.square(24.0),
              margin: const EdgeInsets.only(left: 4.0),
              iconPadding: 8.0,
              text: FlowyText.regular(
                LocaleKeys.newPageText.tr(),
                lineHeight: 1.15,
              ),
            ),
          ),
          // Notely: searchable page formats + templates dropdown
          AppFlowyPopover(
            controller: _menuController,
            direction: PopoverDirection.bottomWithRightAligned,
            constraints: const BoxConstraints(maxWidth: 300, maxHeight: 420),
            margin: EdgeInsets.zero,
            triggerActions: PopoverTriggerFlags.none,
            popupBuilder: (popoverCtx) => SearchableNewPageMenu(
              entries: _buildEntries(),
              onSelected: (value) {
                _menuController.close();
                _handleSelectedValue(value);
              },
              onCancel: _menuController.close,
            ),
            child: IconButton(
              tooltip: 'New page from template, screenplay, novel or whiteboard',
              icon: const Icon(Icons.expand_more_rounded, size: 20),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              onPressed: () async {
                await _refreshCustomTemplates();
                _menuController.show();
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: SidebarSelectionService.instance.selectionModeNotifier,
            builder: (context, active, _) => Tooltip(
              message: active
                  ? 'Exit multi-select'
                  : 'Select multiple pages (or Ctrl/Shift+Click)',
              child: IconButton(
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.checklist_rounded,
                  size: 17,
                  color: active
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).hintColor,
                ),
                onPressed: SidebarSelectionService.instance.toggleSelectionMode,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _createNewPage() async {
    // if the workspace is collaborative, create the view in the private section by default.
    final section = context.read<UserWorkspaceBloc>().state.isCollabWorkspaceOn
        ? ViewSectionPB.Private
        : ViewSectionPB.Public;
    final spaceState = context.read<SpaceBloc>().state;
    if (spaceState.spaces.isNotEmpty) {
      context.read<SpaceBloc>().add(
            const SpaceEvent.createPage(
              name: '',
              index: 0,
              layout: ViewLayoutPB.Document,
              openAfterCreate: true,
            ),
          );
    } else {
      context.read<SidebarSectionsBloc>().add(
            SidebarSectionsEvent.createRootViewInSection(
              name: '',
              viewSection: section,
              index: 0,
            ),
          );
    }
  }
}

class NewPageMenuEntry {
  const NewPageMenuEntry({
    required this.value,
    required this.label,
    required this.section,
    this.emoji,
    this.iconData,
  });

  final String value;
  final String label;
  final String section;
  final String? emoji;
  final IconData? iconData;
}

class SearchableNewPageMenu extends StatefulWidget {
  const SearchableNewPageMenu({
    super.key,
    required this.entries,
    required this.onSelected,
    this.onCancel,
  });

  final List<NewPageMenuEntry> entries;
  final ValueChanged<String> onSelected;
  final VoidCallback? onCancel;

  @override
  State<SearchableNewPageMenu> createState() => _SearchableNewPageMenuState();
}

class _SearchableNewPageMenuState extends State<SearchableNewPageMenu> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';
  int _highlightedIndex = 0;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<NewPageMenuEntry> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.entries;
    return widget.entries
        .where(
          (e) =>
              e.label.toLowerCase().contains(q) ||
              e.section.toLowerCase().contains(q),
        )
        .toList();
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final items = _filtered;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (items.isNotEmpty) {
        setState(() {
          _highlightedIndex = (_highlightedIndex + 1) % items.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (items.isNotEmpty) {
        setState(() {
          _highlightedIndex =
              (_highlightedIndex - 1 + items.length) % items.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (items.isNotEmpty) {
        final idx = _highlightedIndex.clamp(0, items.length - 1);
        widget.onSelected(items[idx].value);
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onCancel?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _filtered;
    final clampedIndex =
        items.isEmpty ? -1 : _highlightedIndex.clamp(0, items.length - 1);

    return Focus(
      onKeyEvent: _handleKeyEvent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300, maxHeight: 410),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
              child: TextField(
                controller: _searchCtrl,
                focusNode: _focusNode,
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, size: 17),
                  hintText: 'Search page types & templates...',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(),
                ),
                style: const TextStyle(fontSize: 13),
                onChanged: (v) => setState(() {
                  _query = v;
                  _highlightedIndex = 0;
                }),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        'No matching page types or templates',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final item = items[i];
                        final showSection = i == 0 ||
                            items[i - 1].section != item.section;
                        final highlighted = i == clampedIndex;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showSection)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                                child: Text(
                                  item.section,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.hintColor,
                                  ),
                                ),
                              ),
                            InkWell(
                              onTap: () => widget.onSelected(item.value),
                              child: Container(
                                color: highlighted
                                    ? theme.colorScheme.primary
                                        .withValues(alpha: 0.1)
                                    : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                child: Row(
                                  children: [
                                    if (item.emoji != null &&
                                        item.emoji!.isNotEmpty)
                                      NotelyViewIcon.fromRawIcon(
                                        item.emoji,
                                        fallbackIcon: item.iconData ??
                                            Icons.description_outlined,
                                      )
                                    else
                                      Icon(
                                        item.iconData ??
                                            Icons.description_outlined,
                                        size: 16,
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
