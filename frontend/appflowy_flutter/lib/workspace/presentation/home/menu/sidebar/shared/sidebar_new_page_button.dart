import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/plugins/writing/new_writing_project_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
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
import 'package:flutter_bloc/flutter_bloc.dart';

class SidebarNewPageButton extends StatefulWidget {
  const SidebarNewPageButton({
    super.key,
  });

  @override
  State<SidebarNewPageButton> createState() => _SidebarNewPageButtonState();
}

class _SidebarNewPageButtonState extends State<SidebarNewPageButton> {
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
          // Notely: page formats + offline full workspace & user templates
          PopupMenuButton<String>(
            tooltip: 'New page from template, screenplay, novel or whiteboard',
            icon: const Icon(Icons.expand_more_rounded, size: 20),
            padding: EdgeInsets.zero,
            onOpened: _refreshCustomTemplates,
            onSelected: (value) {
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
                showTemplateGalleryDialog(context).then(
                  (_) => _refreshCustomTemplates(),
                );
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
            },
            itemBuilder: (_) => [
              const PopupMenuItem<String>(
                value: '__new_novel__',
                child: Row(
                  children: [
                    Text('📚', style: TextStyle(fontSize: 16)),
                    SizedBox(width: 10),
                    Text('New Novel Project...'),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: '__new_screenplay__',
                child: Row(
                  children: [
                    Text('🎬', style: TextStyle(fontSize: 16)),
                    SizedBox(width: 10),
                    Text('New Screenplay Project...'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              for (final kind in NotelyPageKind.values)
                PopupMenuItem<String>(
                  value: 'kind:${kind.name}',
                  child: Row(
                    children: [
                      Icon(kind.icon, size: 18),
                      const SizedBox(width: 10),
                      Text(kind.label),
                    ],
                  ),
                ),
              const PopupMenuDivider(),
              if (_customTemplates.isNotEmpty) ...[
                const PopupMenuItem<String>(
                  enabled: false,
                  height: 26,
                  child: Text(
                    'My Templates',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
                for (final bundle in _customTemplates.take(6))
                  PopupMenuItem<String>(
                    value: 'custom:${bundle.id}',
                    child: Row(
                      children: [
                        Text(bundle.icon, style: const TextStyle(fontSize: 16)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            bundle.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
              ],
              for (final bundle in BuiltInTemplateBundles.all.where(
                (b) => b.id != 'blank',
              ))
                PopupMenuItem<String>(
                  value: 'bundle:${bundle.id}',
                  child: Row(
                    children: [
                      Text(bundle.icon, style: const TextStyle(fontSize: 16)),
                      const SizedBox(width: 10),
                      Text(bundle.name),
                    ],
                  ),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: '__gallery__',
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_mosaic_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('New Page from Template & Manager...'),
                  ],
                ),
              ),
            ],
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
