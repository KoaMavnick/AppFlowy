import 'package:appflowy/plugins/writing/add_document_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/recent/cached_recent_service.dart';
import 'package:appflowy/workspace/application/sidebar/sidebar_customization_service.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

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
              label: v.nameOrDefault,
              view: widget.iconStyle == SidebarIconStyle.emoji &&
                      v.icon.value.isNotEmpty
                  ? v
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
  final Set<String> _expandedProjects = <String>{};
  final Set<String> _expandedBins = <String>{};

  @override
  void initState() {
    super.initState();
    WritingProjectStore.instance.projectsNotifier.addListener(_onStoreUpdate);
    _load();
  }

  @override
  void dispose() {
    WritingProjectStore.instance.projectsNotifier
        .removeListener(_onStoreUpdate);
    super.dispose();
  }

  void _onStoreUpdate() {
    if (!mounted) return;
    setState(() {
      _projects = WritingProjectStore.instance.projectsNotifier.value.values.toList();
    });
  }

  Future<void> _load() async {
    final map = await WritingProjectStore.instance.loadAll();
    if (mounted) setState(() => _projects = map.values.toList());
  }

  Future<void> _openProject(WritingProject p, {String? focusDocId}) async {
    if (focusDocId != null) {
      WritingProjectStore.instance.focusDocument(p.id, focusDocId);
    }
    if (p.rootViewId.isEmpty) return;
    final v = await ViewBackendService.getView(p.rootViewId)
        .then((r) => r.fold((v) => v, (_) => null));
    if (v != null && mounted) {
      getIt<TabsBloc>().add(TabsEvent.openTab(plugin: v.plugin(), view: v));
    }
  }

  Future<void> _addDocumentToProject(WritingProject project) async {
    final created = await showAddProjectDocumentDialog(
      context,
      folders: project.folders,
    );
    if (created == null) return;
    final nextDocs = [
      ...project.documents,
      created.copyWith(order: project.documents.length),
    ];
    final updated = project.copyWith(documents: nextDocs);
    await WritingProjectStore.instance.save(updated);
    await _openProject(updated, focusDocId: created.id);
  }

  Future<void> _addFolder(WritingProject project) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Project Folder'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Folder name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    final updated = project.copyWith(
      folders: [
        ...project.folders,
        ProjectFolder(
          id: 'fld_${nanoid(6)}',
          name: name,
          order: project.folders.length,
        ),
      ],
    );
    await WritingProjectStore.instance.save(updated);
  }

  Future<void> _renameDoc(WritingProject project, ProjectDocument doc) async {
    final ctrl = TextEditingController(text: doc.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Document'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty) return;
    final updatedDocs = project.documents
        .map((d) => d.id == doc.id ? d.copyWith(name: newName) : d)
        .toList();
    await WritingProjectStore.instance
        .save(project.copyWith(documents: updatedDocs));
  }

  Future<void> _duplicateDoc(WritingProject project, ProjectDocument doc) async {
    final clone = ProjectDocument.fromJson({
      ...doc.toJson(),
      'id': 'doc_${nanoid(10)}',
      'name': '${doc.name} (Copy)',
      'order': project.documents.length,
    });
    await WritingProjectStore.instance
        .save(project.copyWith(documents: [...project.documents, clone]));
  }

  Future<void> _moveDocToOtherProject(
    WritingProject source,
    ProjectDocument doc,
  ) async {
    final others = _projects.where((x) => x.id != source.id).toList();
    if (others.isEmpty) {
      showMessageToast('Create another project first to move documents.');
      return;
    }
    String targetId = others.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Move Document to Project'),
          content: DropdownButtonFormField<String>(
            value: targetId,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: [
              for (final p in others)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setDlg(() => targetId = v ?? others.first.id),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Move'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await WritingProjectStore.instance.moveDocumentBetweenProjects(
        sourceProjectId: source.id,
        targetProjectId: targetId,
        docId: doc.id,
      );
      showMessageToast('Moved "${doc.name}" to target project.');
    }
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
                Expanded(
                  child: Text(
                    'Projects (${_projects.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.hintColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final p in _projects) ...[
            InkWell(
              onTap: () {
                setState(() {
                  if (_expandedProjects.contains(p.id)) {
                    _expandedProjects.remove(p.id);
                  } else {
                    _expandedProjects.add(p.id);
                  }
                });
                _openProject(p);
              },
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      _expandedProjects.contains(p.id)
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 14,
                      color: theme.hintColor,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      p.type == WritingProjectType.screenplay
                          ? Icons.movie_creation_outlined
                          : Icons.menu_book_rounded,
                      size: 15,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        p.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 15,
                      tooltip: 'Project actions',
                      icon: Icon(Icons.more_horiz, size: 15, color: theme.hintColor),
                      onSelected: (action) async {
                        if (action == 'add_doc') {
                          await _addDocumentToProject(p);
                        } else if (action == 'add_folder') {
                          await _addFolder(p);
                        } else if (action == 'export_zip') {
                          final saved = await WritingProjectStore.instance
                              .exportProjectZipFile(p);
                          if (saved != null) {
                            showMessageToast('Exported zip: $saved');
                          }
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'add_doc',
                          child: Text('+ Add document'),
                        ),
                        PopupMenuItem(
                          value: 'add_folder',
                          child: Text('New folder'),
                        ),
                        PopupMenuItem(
                          value: 'export_zip',
                          child: Text('Export .zip bundle'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_expandedProjects.contains(p.id))
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final cat in ProjectDocumentCategory.values) ...[
                      Builder(
                        builder: (_) {
                          final catDocs = p.activeDocuments
                              .where((d) => d.type.category == cat)
                              .toList()
                            ..sort((a, b) => a.order.compareTo(b.order));
                          if (catDocs.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(6, 4, 6, 2),
                                child: Text(
                                  cat.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.hintColor,
                                  ),
                                ),
                              ),
                              for (final d in catDocs)
                                InkWell(
                                  onTap: () => _openProject(p, focusDocId: d.id),
                                  borderRadius: BorderRadius.circular(5),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 3,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          iconForProjectDocumentType(d.type),
                                          size: 13.5,
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            d.name,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          padding: EdgeInsets.zero,
                                          iconSize: 13,
                                          icon: Icon(
                                            Icons.more_vert,
                                            size: 13,
                                            color: theme.hintColor,
                                          ),
                                          onSelected: (act) async {
                                            if (act == 'rename') {
                                              await _renameDoc(p, d);
                                            } else if (act == 'dup') {
                                              await _duplicateDoc(p, d);
                                            } else if (act == 'move_proj') {
                                              await _moveDocToOtherProject(p, d);
                                            } else if (act == 'trash') {
                                              final next = p.documents
                                                  .map(
                                                    (x) => x.id == d.id
                                                        ? x.copyWith(
                                                            inRecycleBin: true,
                                                            deletedAtIso:
                                                                DateTime.now()
                                                                    .toIso8601String(),
                                                          )
                                                        : x,
                                                  )
                                                  .toList();
                                              await WritingProjectStore.instance
                                                  .save(p.copyWith(documents: next));
                                            }
                                          },
                                          itemBuilder: (_) => const [
                                            PopupMenuItem(
                                              value: 'rename',
                                              child: Text('Rename'),
                                            ),
                                            PopupMenuItem(
                                              value: 'dup',
                                              child: Text('Duplicate'),
                                            ),
                                            PopupMenuItem(
                                              value: 'move_proj',
                                              child: Text('Move to project...'),
                                            ),
                                            PopupMenuItem(
                                              value: 'trash',
                                              child: Text('Move to Recycle Bin'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                    if (p.recycledDocuments.isNotEmpty) ...[
                      InkWell(
                        onTap: () => setState(() {
                          if (_expandedBins.contains(p.id)) {
                            _expandedBins.remove(p.id);
                          } else {
                            _expandedBins.add(p.id);
                          }
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline,
                                size: 13.5,
                                color: theme.hintColor,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Recycle Bin (${p.recycledDocuments.length})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: theme.hintColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_expandedBins.contains(p.id))
                        for (final rd in p.recycledDocuments)
                          Padding(
                            padding: const EdgeInsets.only(left: 14, right: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    rd.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: theme.hintColor,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Restore',
                                  icon: const Icon(Icons.restore, size: 14),
                                  onPressed: () async {
                                    final next = p.documents
                                        .map(
                                          (x) => x.id == rd.id
                                              ? x.copyWith(
                                                  inRecycleBin: false,
                                                  deletedAtIso: '',
                                                )
                                              : x,
                                        )
                                        .toList();
                                    await WritingProjectStore.instance
                                        .save(p.copyWith(documents: next));
                                  },
                                ),
                              ],
                            ),
                          ),
                    ],
                    InkWell(
                      onTap: () => _addDocumentToProject(p),
                      borderRadius: BorderRadius.circular(5),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.add,
                              size: 14,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'Add document',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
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
              label: v.nameOrDefault,
              view: widget.iconStyle == SidebarIconStyle.emoji &&
                      v.icon.value.isNotEmpty
                  ? v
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
    this.view,
    required this.fallbackIcon,
    required this.iconStyle,
    required this.onTap,
  });

  final String label;
  final ViewPB? view;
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
            if (view != null && view!.icon.value.isNotEmpty)
              NotelyViewIcon.fromView(
                view!,
                size: 14,
                fallbackIcon: fallbackIcon,
                fallbackColor: theme.hintColor,
              )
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
              child: Tooltip(
                message: label,
                waitDuration: const Duration(milliseconds: 500),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
