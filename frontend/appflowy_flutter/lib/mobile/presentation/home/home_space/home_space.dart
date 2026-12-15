import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/mobile/application/mobile_router.dart';
import 'package:appflowy/mobile/presentation/home/mobile_folders.dart';
import 'package:appflowy/plugins/writing/new_writing_project_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/workspace/application/recent/prelude.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/home/home_sizes.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
    final theme = Theme.of(context);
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
                _NotionWritingProjectsSection(theme: theme),
                const SizedBox(height: 6),
                MobileFolders(
                  user: widget.userProfile,
                  workspaceId: workspaceId,
                  showFavorite: false,
                ),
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
                'Jump back in',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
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
                  final iconStr = view.icon.value.trim();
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
                              if (iconStr.isNotEmpty)
                                Text(iconStr, style: const TextStyle(fontSize: 16))
                              else
                                Icon(
                                  view.layout == ViewLayoutPB.Document
                                      ? Icons.description_outlined
                                      : Icons.table_chart_outlined,
                                  size: 16,
                                  color: theme.colorScheme.onSurfaceVariant,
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
                            view.name.isEmpty ? 'Untitled' : view.name,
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

class _NotionWritingProjectsSection extends StatelessWidget {
  const _NotionWritingProjectsSection({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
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
                  const SizedBox(width: 2),
                  Text(
                    'Projects',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'New Writing Project',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.add,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () => showNewWritingProjectDialog(context),
                  ),
                ],
              ),
              if (projects.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showNewWritingProjectDialog(context),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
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
                          Text(
                            'Create a Novel or Screenplay project',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: theme.colorScheme.onSurfaceVariant,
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
                      p.title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '${p.type.label} • ${p.activeDocuments.length} docs',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onTap: () async {
                      if (p.rootViewId.isEmpty) return;
                      final view = await ViewBackendService.getView(p.rootViewId)
                          .then((r) => r.fold((v) => v, (_) => null));
                      if (view != null && context.mounted) {
                        await context.pushView(view);
                      }
                    },
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}
