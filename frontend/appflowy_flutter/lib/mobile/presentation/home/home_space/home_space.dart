import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/mobile/application/mobile_router.dart';
import 'package:appflowy/mobile/presentation/productivity/mobile_todos_page.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/workspace/application/favorite/favorite_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/mobile/presentation/home/mobile_folders.dart';
import 'package:appflowy/plugins/writing/new_writing_project_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/workspace/application/recent/prelude.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/home/home_sizes.dart';
import 'package:appflowy/workspace/presentation/templates/template_gallery_dialog.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class MobileHomeSpace extends StatefulWidget {
  const MobileHomeSpace({super.key, required this.userProfile});

  final UserProfilePB userProfile;

  @override
  State<MobileHomeSpace> createState() => _MobileHomeSpaceState();
}

class _MobileHomeSpaceState extends State<MobileHomeSpace>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WritingProjectStore.instance.loadAll();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final workspaceId =
        context.read<UserWorkspaceBloc>().state.currentWorkspace?.workspaceId ??
            '';
    return BlocProvider(
      create: (_) => RecentViewsBloc()..add(const RecentViewsEvent.initial()),
      child: RefreshIndicator(
        onRefresh: () async {
          final recentBloc = context.read<RecentViewsBloc>();
          await WritingProjectStore.instance.reloadFromPrefs();
          if (mounted) {
            recentBloc.add(const RecentViewsEvent.initial());
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.only(
              top: 8,
              bottom: HomeSpaceViewSizes.mVerticalPadding +
                  MediaQuery.of(context).padding.bottom +
                  72,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _NotionJumpBackInStrip(),
                const SizedBox(height: 10),
                MobileFolders(
                  user: widget.userProfile,
                  workspaceId: workspaceId,
                  showFavorite: false,
                ),
                const SizedBox(height: 6),
                const NotelyMobileFavoritesSection(),
                const SizedBox(height: 6),
                const NotelyMobileProjectsDropdown(),
                const SizedBox(height: 10),
                const NotelyBrowseTemplatesRow(),
                const SizedBox(height: 8),
                const NotelyMobileTodosEntryRow(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotionJumpBackInStrip extends StatelessWidget {
  const _NotionJumpBackInStrip();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocBuilder<RecentViewsBloc, RecentViewsState>(
      builder: (context, state) {
        final seen = <String>{};
        final recent = state.views
            .where((v) => v.item.id.isNotEmpty && seen.add(v.item.id))
            .take(8)
            .toList(growable: false);
        if (recent.isEmpty) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Text(
                'Recents',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 82,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: recent.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final view = recent[index].item;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.pushView(view),
                    child: Container(
                      width: 146,
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: theme.dividerColor.withValues(alpha: 0.45),
                          width: 0.8,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              NotelyViewIcon.fromView(
                                view,
                                fallbackIcon:
                                    view.layout == ViewLayoutPB.Document
                                        ? null
                                        : Icons.table_chart_outlined,
                                fallbackColor:
                                    theme.colorScheme.onSurfaceVariant,
                              ),
                              const Spacer(),
                              Icon(
                                Icons.north_east,
                                size: 12,
                                color: theme.colorScheme.onSurfaceVariant
                                    .withValues(alpha: 0.65),
                              ),
                            ],
                          ),
                          Text(
                            view.nameOrDefault,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class NotelyMobileFavoritesSection extends StatefulWidget {
  const NotelyMobileFavoritesSection({super.key});

  @override
  State<NotelyMobileFavoritesSection> createState() =>
      _NotelyMobileFavoritesSectionState();
}

class _NotelyMobileFavoritesSectionState
    extends State<NotelyMobileFavoritesSection> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    FavoriteState? favState;
    try {
      favState = context.watch<FavoriteBloc>().state;
    } catch (_) {
      favState = null;
    }
    final favs = favState?.views ?? const [];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  const SizedBox(width: 2),
                  Text(
                    'Favorites',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            if (favs.isEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Text(
                  'Star any page to see it here.',
                  style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                ),
              )
            else
              ...favs.map(
                (sv) {
                  final v = sv.item;
                  return ListTile(
                    dense: true,
                    minTileHeight: 44,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    leading: NotelyViewIcon.fromView(v, size: 18),
                    title: Text(
                      v.nameOrDefault,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onTap: () => context.pushView(v),
                  );
                },
              ),
        ],
      ),
    );
  }
}

class NotelyMobileProjectsDropdown extends StatefulWidget {
  const NotelyMobileProjectsDropdown({super.key});

  @override
  State<NotelyMobileProjectsDropdown> createState() =>
      _NotelyMobileProjectsDropdownState();
}

class _NotelyMobileProjectsDropdownState
    extends State<NotelyMobileProjectsDropdown> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<Map<String, WritingProject>>(
      valueListenable: WritingProjectStore.instance.projectsNotifier,
      builder: (context, projectsMap, _) {
        final projects = projectsMap.values.toList(growable: false);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            const SizedBox(width: 2),
                            Text(
                              'Projects',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              _expanded
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            if (projects.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Text(
                                '(${projects.length})',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.hintColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'New Writing Project',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    icon: Icon(
                      Icons.add,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () => showNewWritingProjectDialog(context),
                  ),
                ],
              ),
              if (_expanded) ...[
                if (projects.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showNewWritingProjectDialog(context),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: theme.dividerColor.withValues(alpha: 0.45),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_stories_outlined,
                              size: 17,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Create a Novel or Screenplay project',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  ...projects.map((p) {
                    final icon = p.type == WritingProjectType.screenplay
                        ? Icons.movie_creation_outlined
                        : Icons.menu_book_outlined;
                    return ListTile(
                      dense: true,
                      minTileHeight: 44,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      leading: Icon(
                        icon,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      title: Text(
                        NotelyViewIconHelper.sanitizeTitleOnly(
                          p.title,
                          fallback: 'Untitled Project',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        '${p.type.label} • ${p.activeDocuments.length} docs',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      onTap: () async {
                        if (p.rootViewId.isEmpty) return;
                        final view =
                            await ViewBackendService.getView(p.rootViewId).then(
                          (r) => r.fold((v) => v, (_) => null),
                        );
                        if (view != null && context.mounted) {
                          await context.pushView(view);
                        }
                      },
                    );
                  }),
              ],
            ],
          ),
        );
      },
    );
  }
}

class NotelyBrowseTemplatesRow extends StatelessWidget {
  const NotelyBrowseTemplatesRow({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => showTemplateGalleryDialog(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.35),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.4),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.dashboard_customize_outlined,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Browse templates',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      'Wiki, Finance Tracker, CRM, Writing & custom bundles',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NotelyMobileTodosEntryRow extends StatelessWidget {
  const NotelyMobileTodosEntryRow({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<List<GlobalTaskItem>>(
      valueListenable: ProductivityStore.instance.tasksNotifier,
      builder: (context, tasks, _) {
        final pending = tasks.where((t) => !t.done).length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => context.push(MobileTodosPage.routeName),
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.4),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'To-Dos',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          pending == 0
                              ? 'All caught up · Quick-add & lists'
                              : '$pending pending · Today, Upcoming, By list',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
