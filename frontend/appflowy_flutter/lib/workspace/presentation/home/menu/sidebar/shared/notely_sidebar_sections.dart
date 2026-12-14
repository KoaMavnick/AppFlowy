import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/recent/cached_recent_service.dart';
import 'package:appflowy/workspace/application/sidebar/sidebar_customization_service.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flutter/material.dart';

/// Renders customizable sidebar sections (`Recent`, `Writing Projects`, `Wikis`)
/// honoring user toggle & ordering preferences from [SidebarCustomizationService].
class NotelyRecentSidebarSection extends StatefulWidget {
  const NotelyRecentSidebarSection({
    super.key,
    required this.iconStyle,
  });

  final SidebarIconStyle iconStyle;

  @override
  State<NotelyRecentSidebarSection> createState() =>
      _NotelyRecentSidebarSectionState();
}

class _NotelyRecentSidebarSectionState
    extends State<NotelyRecentSidebarSection> {
  List<ViewPB> _recent = const [];
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final views = await getIt<CachedRecentService>().recentViews();
      if (mounted) {
        setState(() => _recent = views.take(5).map((r) => r.item).toList());
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_recent.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_right_rounded,
                  size: 14,
                  color: theme.hintColor,
                ),
                const SizedBox(width: 4),
                Text(
                  'Recent',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.hintColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final v in _recent)
            _SidebarQuickRow(
              label: v.name.isEmpty ? 'Untitled' : v.name,
              emoji: widget.iconStyle == SidebarIconStyle.emoji &&
                      v.icon.value.isNotEmpty
                  ? v.icon.value
                  : null,
              fallbackIcon: Icons.history_rounded,
              iconStyle: widget.iconStyle,
              onTap: () => getIt<TabsBloc>()
                  .add(TabsEvent.openTab(plugin: v.plugin(), view: v)),
            ),
      ],
    );
  }
}

class NotelyProjectsSidebarSection extends StatefulWidget {
  const NotelyProjectsSidebarSection({
    super.key,
    required this.iconStyle,
  });

  final SidebarIconStyle iconStyle;

  @override
  State<NotelyProjectsSidebarSection> createState() =>
      _NotelyProjectsSidebarSectionState();
}

class _NotelyProjectsSidebarSectionState
    extends State<NotelyProjectsSidebarSection> {
  List<WritingProject> _projects = const [];
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final map = await WritingProjectStore.instance.loadAll();
    if (mounted) setState(() => _projects = map.values.toList());
  }

  @override
  Widget build(BuildContext context) {
    if (_projects.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_right_rounded,
                  size: 14,
                  color: theme.hintColor,
                ),
                const SizedBox(width: 4),
                Text(
                  'Projects (${_projects.length})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.hintColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final p in _projects)
            _SidebarQuickRow(
              label: p.title,
              emoji: widget.iconStyle == SidebarIconStyle.emoji
                  ? (p.type == WritingProjectType.screenplay ? '🎬' : '📖')
                  : null,
              fallbackIcon: p.type == WritingProjectType.screenplay
                  ? Icons.movie_creation_outlined
                  : Icons.menu_book_rounded,
              iconStyle: widget.iconStyle,
              onTap: () async {
                if (p.rootViewId.isEmpty) return;
                final v = await ViewBackendService.getView(p.rootViewId)
                    .then((r) => r.fold((v) => v, (_) => null));
                if (v != null && mounted) {
                  getIt<TabsBloc>()
                      .add(TabsEvent.openTab(plugin: v.plugin(), view: v));
                }
              },
            ),
      ],
    );
  }
}

class NotelyWikisSidebarSection extends StatefulWidget {
  const NotelyWikisSidebarSection({
    super.key,
    required this.iconStyle,
  });

  final SidebarIconStyle iconStyle;

  @override
  State<NotelyWikisSidebarSection> createState() =>
      _NotelyWikisSidebarSectionState();
}

class _NotelyWikisSidebarSectionState extends State<NotelyWikisSidebarSection> {
  List<ViewPB> _wikis = const [];
  bool _expanded = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await ViewBackendService.getAllViews()
        .then((r) => r.fold((s) => s.items, (_) => <ViewPB>[]));
    final matches = all
        .where(
          (v) =>
              v.name.toLowerCase().contains('wiki') ||
              v.name.toLowerCase().contains('handbook'),
        )
        .take(6)
        .toList();
    if (mounted) setState(() => _wikis = matches);
  }

  @override
  Widget build(BuildContext context) {
    if (_wikis.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.keyboard_arrow_right_rounded,
                  size: 14,
                  color: theme.hintColor,
                ),
                const SizedBox(width: 4),
                Text(
                  'Wikis',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.hintColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final v in _wikis)
            _SidebarQuickRow(
              label: v.name,
              emoji: widget.iconStyle == SidebarIconStyle.emoji &&
                      v.icon.value.isNotEmpty
                  ? v.icon.value
                  : null,
              fallbackIcon: Icons.library_books_outlined,
              iconStyle: widget.iconStyle,
              onTap: () => getIt<TabsBloc>()
                  .add(TabsEvent.openTab(plugin: v.plugin(), view: v)),
            ),
      ],
    );
  }
}

class _SidebarQuickRow extends StatelessWidget {
  const _SidebarQuickRow({
    required this.label,
    required this.emoji,
    required this.fallbackIcon,
    required this.iconStyle,
    required this.onTap,
  });

  final String label;
  final String? emoji;
  final IconData fallbackIcon;
  final SidebarIconStyle iconStyle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          children: [
            if (emoji != null)
              Text(emoji!, style: const TextStyle(fontSize: 13.5))
            else
              Container(
                padding: iconStyle == SidebarIconStyle.outline
                    ? const EdgeInsets.all(2)
                    : EdgeInsets.zero,
                decoration: iconStyle == SidebarIconStyle.outline
                    ? BoxDecoration(
                        border: Border.all(
                          color: theme.dividerColor.withValues(alpha: 0.45),
                        ),
                        borderRadius: BorderRadius.circular(4),
                      )
                    : null,
                child: Icon(fallbackIcon, size: 14, color: theme.hintColor),
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
