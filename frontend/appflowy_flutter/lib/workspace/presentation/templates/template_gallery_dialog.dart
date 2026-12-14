import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/sidebar/space/space_bloc.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

String? resolveTemplateParentViewId(BuildContext context) {
  try {
    final space = context.read<SpaceBloc?>()?.state.currentSpace;
    if (space != null && space.id.isNotEmpty) {
      return space.id;
    }
  } catch (_) {}
  try {
    final wsId =
        context.read<UserWorkspaceBloc?>()?.state.currentWorkspace?.workspaceId;
    if (wsId != null && wsId.isNotEmpty) {
      return wsId;
    }
  } catch (_) {}
  return null;
}

Future<ViewPB?> instantiateTemplateAndOpen(
  BuildContext context,
  TemplateBundle bundle, {
  String? overrideParentViewId,
}) async {
  final parentViewId =
      overrideParentViewId ?? resolveTemplateParentViewId(context);
  if (parentViewId == null || parentViewId.isEmpty) return null;

  ViewSectionPB? section;
  try {
    final isCollab =
        context.read<UserWorkspaceBloc?>()?.state.isCollabWorkspaceOn ?? false;
    section = isCollab ? ViewSectionPB.Private : ViewSectionPB.Public;
  } catch (_) {
    section = ViewSectionPB.Public;
  }

  final createdRoot = await TemplateEngineService.instance.instantiateBundle(
    bundle: bundle,
    parentViewId: parentViewId,
    section: section,
  );
  if (createdRoot != null) {
    if (getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().openTab(createdRoot);
    }
    showToastNotification(message: 'Created "${bundle.name}"');
  }
  return createdRoot;
}

Future<void> showTemplateGalleryDialog(
  BuildContext context, {
  String? parentViewId,
}) {
  final resolvedParent = parentViewId ?? resolveTemplateParentViewId(context);
  return showDialog<void>(
    context: context,
    builder: (_) => _TemplateGalleryDialog(parentViewId: resolvedParent),
  );
}

Future<void> showSaveAsTemplateDialog(
  BuildContext context, {
  required ViewPB view,
}) async {
  final result = await showDialog<_SaveTemplateFormResult>(
    context: context,
    builder: (_) => _SaveAsTemplateDialog(view: view),
  );
  if (result == null) return;

  final bundle = await TemplateEngineService.instance.exportViewSubtreeAsBundle(
    rootView: view,
    name: result.name,
    description: result.description,
    icon: result.icon,
    category: result.category,
  );
  await TemplateEngineService.instance.saveCustomTemplate(bundle);

  if (result.alsoExportFile) {
    final exportedPath =
        await TemplateEngineService.instance.exportBundleToFile(bundle);
    if (exportedPath != null) {
      showToastNotification(message: 'Saved & exported to $exportedPath');
      return;
    }
  }
  showToastNotification(message: 'Saved "${bundle.name}" to My Templates');
}

/// Notion-style starter pills shown inside empty documents & quick starters.
class NewPageStarterBar extends StatelessWidget {
  const NewPageStarterBar({
    super.key,
    required this.currentViewId,
    required this.onApplyBundle,
  });

  final String currentViewId;
  final ValueChanged<TemplateBundle> onApplyBundle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final starters = [
      BuiltInTemplateBundles.wiki,
      BuiltInTemplateBundles.personalDashboard,
      BuiltInTemplateBundles.projectTracker,
      BuiltInTemplateBundles.writingHub,
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Get started with',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.hintColor,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final bundle in starters)
                _StarterPill(
                  icon: bundle.icon,
                  label: bundle.name,
                  onTap: () => onApplyBundle(bundle),
                ),
              _StarterPill(
                icon: '🎬',
                label: 'Screenplay',
                onTap: () => NotelyPageTemplates.createPage(
                  context,
                  NotelyPageKind.screenplay,
                ),
              ),
              _StarterPill(
                icon: '📖',
                label: 'Novel / Manuscript',
                onTap: () => NotelyPageTemplates.createPage(
                  context,
                  NotelyPageKind.novel,
                ),
              ),
              _StarterPill(
                icon: '📂',
                label: 'Templates',
                onTap: () => showTemplateGalleryDialog(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StarterPill extends StatelessWidget {
  const _StarterPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color:
              theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          border: Border.all(
            color: theme.dividerColor.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: const TextStyle(fontSize: 13.5)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: theme.textTheme.bodyMedium?.color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateGalleryDialog extends StatefulWidget {
  const _TemplateGalleryDialog({this.parentViewId});

  final String? parentViewId;

  @override
  State<_TemplateGalleryDialog> createState() => _TemplateGalleryDialogState();
}

class _TemplateGalleryDialogState extends State<_TemplateGalleryDialog> {
  List<TemplateBundle> _templates = [];
  TemplateBundle? _selected;
  String _search = '';
  String _categoryFilter = 'All';
  bool _loading = true;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await TemplateEngineService.instance.listAllTemplates();
    if (!mounted) return;
    setState(() {
      _templates = all;
      _selected ??= all.firstOrNull;
      _loading = false;
    });
  }

  List<TemplateBundle> get _filtered {
    final q = _search.trim().toLowerCase();
    return _templates.where((t) {
      if (_categoryFilter == 'Custom' && t.isBuiltIn) return false;
      if (_categoryFilter != 'All' &&
          _categoryFilter != 'Custom' &&
          t.category != _categoryFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return t.name.toLowerCase().contains(q) ||
          t.description.toLowerCase().contains(q) ||
          t.category.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _useSelected() async {
    final selected = _selected;
    if (selected == null || _creating) return;
    setState(() => _creating = true);
    try {
      await instantiateTemplateAndOpen(
        context,
        selected,
        overrideParentViewId: widget.parentViewId,
      );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _importTemplate() async {
    final imported = await TemplateEngineService.instance.importBundleFromFile();
    if (imported == null) return;
    await _load();
    if (!mounted) return;
    setState(() => _selected = imported);
    showToastNotification(message: 'Imported "${imported.name}"');
  }

  Future<void> _exportSelected() async {
    final selected = _selected;
    if (selected == null) return;
    final path =
        await TemplateEngineService.instance.exportBundleToFile(selected);
    if (path != null) {
      showToastNotification(message: 'Exported to $path');
    }
  }

  Future<void> _deleteCustom(TemplateBundle bundle) async {
    if (bundle.isBuiltIn) return;
    await TemplateEngineService.instance.deleteCustomTemplate(bundle.id);
    await _load();
    if (mounted) {
      setState(() {
        if (_selected?.id == bundle.id) {
          _selected = _templates.firstOrNull;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = ['All', 'Wiki', 'Dashboard', 'Projects', 'Writing', 'Custom'];
    final visible = _filtered;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 860,
        height: 580,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
              child: Row(
                children: [
                  const Text('📦', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Offline Template Gallery',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'All templates include full page trees, databases, relations, linked views & formats offline.',
                          style: TextStyle(fontSize: 12, color: theme.hintColor),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _importTemplate,
                    icon: const Icon(Icons.file_upload_outlined, size: 16),
                    label: const Text('Import .notelytpl'),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        hintText: 'Search templates...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(cat),
                                selected: _categoryFilter == cat,
                                onSelected: (_) =>
                                    setState(() => _categoryFilter = cat),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: visible.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, index) {
                              final t = visible[index];
                              final selected = _selected?.id == t.id;
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => _selected = t),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    color: selected
                                        ? theme.colorScheme.primary
                                            .withValues(alpha: 0.1)
                                        : theme.colorScheme.surfaceContainerHighest
                                            .withValues(alpha: 0.25),
                                    border: Border.all(
                                      color: selected
                                          ? theme.colorScheme.primary
                                          : theme.dividerColor
                                              .withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        t.icon,
                                        style: const TextStyle(fontSize: 22),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  t.name,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 13.5,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 1.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      4,
                                                    ),
                                                    color: theme.dividerColor
                                                        .withValues(alpha: 0.25),
                                                  ),
                                                  child: Text(
                                                    t.isBuiltIn
                                                        ? t.category
                                                        : 'Custom',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: theme.hintColor,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              t.description,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: theme.hintColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (!t.isBuiltIn)
                                        IconButton(
                                          tooltip: 'Delete custom template',
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () => _deleteCustom(t),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          flex: 4,
                          child: _selected == null
                              ? const Center(child: Text('Select a template'))
                              : _buildPreviewPane(_selected!, theme),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewPane(TemplateBundle bundle, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(bundle.icon, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  bundle.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            bundle.description,
            style: TextStyle(fontSize: 12.5, color: theme.hintColor),
          ),
          const SizedBox(height: 16),
          Text(
            'Included in bundle:',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in bundle.pages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        children: [
                          Text(
                            p.icon.isEmpty ? '📄' : p.icon,
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Page: ${p.title}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final db in bundle.databases)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        children: [
                          Text(db.icon, style: const TextStyle(fontSize: 13)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Database: ${db.title} (${db.fields.length} props, ${db.rows.length} rows'
                              '${db.linkedViews.isNotEmpty ? ', ${db.linkedViews.length} linked view' : ''})',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (bundle.syncedBlocks.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '• ${bundle.syncedBlocks.length} offline Synced block(s)',
                        style: TextStyle(fontSize: 12, color: theme.hintColor),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _exportSelected,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Export'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _creating ? null : _useSelected,
                  icon: _creating
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_rounded, size: 18),
                  label: Text(_creating ? 'Creating...' : 'Use Template'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SaveTemplateFormResult {
  const _SaveTemplateFormResult({
    required this.name,
    required this.description,
    required this.icon,
    required this.category,
    required this.alsoExportFile,
  });

  final String name;
  final String description;
  final String icon;
  final String category;
  final bool alsoExportFile;
}

class _SaveAsTemplateDialog extends StatefulWidget {
  const _SaveAsTemplateDialog({required this.view});

  final ViewPB view;

  @override
  State<_SaveAsTemplateDialog> createState() => _SaveAsTemplateDialogState();
}

class _SaveAsTemplateDialogState extends State<_SaveAsTemplateDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.view.name.isEmpty ? 'Untitled Template' : widget.view.name,
  );
  final TextEditingController _descCtrl = TextEditingController();
  late final TextEditingController _iconCtrl = TextEditingController(
    text: widget.view.icon.value.isEmpty ? '📄' : widget.view.icon.value,
  );
  String _category = 'Custom';
  bool _alsoExport = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save Page / Subtree as Template'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _iconCtrl,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(labelText: 'Icon'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Template name',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Captures this page, child pages, databases, and layouts',
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              items: const [
                DropdownMenuItem(value: 'Custom', child: Text('Custom')),
                DropdownMenuItem(value: 'Wiki', child: Text('Wiki')),
                DropdownMenuItem(value: 'Dashboard', child: Text('Dashboard')),
                DropdownMenuItem(value: 'Projects', child: Text('Projects')),
                DropdownMenuItem(value: 'Writing', child: Text('Writing')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Also export as .notelytpl file'),
              value: _alsoExport,
              onChanged: (v) => setState(() => _alsoExport = v ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(
              _SaveTemplateFormResult(
                name: _nameCtrl.text,
                description: _descCtrl.text,
                icon: _iconCtrl.text,
                category: _category,
                alsoExportFile: _alsoExport,
              ),
            );
          },
          child: const Text('Save Template'),
        ),
      ],
    );
  }
}
