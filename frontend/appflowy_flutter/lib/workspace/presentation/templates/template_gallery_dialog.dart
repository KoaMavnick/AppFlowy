import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/sidebar/space/space_bloc.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_edit_session_service.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:appflowy/workspace/presentation/settings/shared/single_setting_action.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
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

/// Applies [bundle] directly inside the already-open untitled page
/// ([targetViewId] + [targetEditorState]) instead of creating a duplicate page.
Future<ViewPB?> instantiateTemplateInPlace(
  BuildContext context,
  TemplateBundle bundle, {
  required String targetViewId,
  required EditorState targetEditorState,
  String? overrideParentViewId,
}) async {
  final parentViewId =
      overrideParentViewId ?? resolveTemplateParentViewId(context) ?? targetViewId;

  ViewSectionPB? section;
  try {
    final isCollab =
        context.read<UserWorkspaceBloc?>()?.state.isCollabWorkspaceOn ?? false;
    section = isCollab ? ViewSectionPB.Private : ViewSectionPB.Public;
  } catch (_) {
    section = ViewSectionPB.Public;
  }

  final updatedRoot = await TemplateEngineService.instance.instantiateBundle(
    bundle: bundle,
    parentViewId: parentViewId,
    section: section,
    existingRootViewId: targetViewId,
    existingRootEditorState: targetEditorState,
  );
  if (updatedRoot != null && context.mounted) {
    try {
      showToastNotification(message: 'Applied "${bundle.name}"');
    } catch (_) {}
  }
  return updatedRoot;
}

Future<void> showTemplateGalleryDialog(
  BuildContext context, {
  String? parentViewId,
  String? targetViewId,
  EditorState? targetEditorState,
  VoidCallback? onAppliedInPlace,
}) {
  final resolvedParent = parentViewId ?? resolveTemplateParentViewId(context);
  return showDialog<void>(
    context: context,
    builder: (_) => _TemplateGalleryDialog(
      parentViewId: resolvedParent,
      targetViewId: targetViewId,
      targetEditorState: targetEditorState,
      onAppliedInPlace: onAppliedInPlace,
    ),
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
    includeDatabaseRows: result.includeDatabaseRows,
  );
  await TemplateEngineService.instance.saveCustomTemplate(bundle);
  await TemplateEngineService.instance.mirrorCustomTemplatesToBackupFile();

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

/// Saves a selected group of editor blocks (including synced blocks & embedded
/// database views) into a reusable user template in My Templates.
Future<void> showSaveBlocksAsTemplateDialog(
  BuildContext context, {
  required List<Node> nodes,
  String defaultTitle = 'Block Snippet',
}) async {
  if (nodes.isEmpty) return;
  final result = await showDialog<_SaveTemplateFormResult>(
    context: context,
    builder: (_) => _SaveAsTemplateDialog(initialName: defaultTitle),
  );
  if (result == null) return;

  final bundle =
      await TemplateEngineService.instance.exportSelectedBlocksAsBundle(
    selectedNodes: nodes,
    name: result.name,
    description: result.description,
    icon: result.icon,
    category: result.category,
    includeDatabaseRows: result.includeDatabaseRows,
  );
  await TemplateEngineService.instance.saveCustomTemplate(bundle);
  await TemplateEngineService.instance.mirrorCustomTemplatesToBackupFile();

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

/// Settings -> Manage Data card exposing the offline Template Manager and full
/// user template backup export/restore.
class NotelyTemplateSettingsSection extends StatelessWidget {
  const NotelyTemplateSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsCategory(
      title: 'Templates & Backups',
      children: [
        SingleSettingAction(
          labelMaxLines: 3,
          label:
              'Manage user-made templates (rename, edit, duplicate, delete, or import/export .notelytpl files).',
          buttonLabel: 'Template Manager',
          onPressed: () => showTemplateGalleryDialog(context),
        ),
        const SizedBox(height: 8),
        SingleSettingAction(
          labelMaxLines: 3,
          label:
              'Back up all custom templates into a single portable JSON file (also mirrored automatically in your data directory).',
          buttonLabel: 'Export Templates Backup',
          onPressed: () async {
            final saved = await TemplateEngineService.instance
                .exportAllUserTemplatesBackupToFile();
            if (saved != null) {
              showToastNotification(message: 'Backed up templates to $saved');
            }
          },
        ),
        const SizedBox(height: 8),
        SingleSettingAction(
          labelMaxLines: 3,
          label:
              'Restore user templates from a previous backup (.json) or single .notelytpl file.',
          buttonLabel: 'Restore Templates',
          onPressed: () async {
            final count = await TemplateEngineService.instance
                .importUserTemplatesBackupFromFile();
            if (count > 0) {
              showToastNotification(
                message: 'Restored $count user template(s)',
              );
            }
          },
        ),
      ],
    );
  }
}

/// Notion-style starter pills shown inside empty untitled documents.
class NewPageStarterBar extends StatelessWidget {
  const NewPageStarterBar({
    super.key,
    required this.currentViewId,
    required this.onApplyBundle,
    this.editorState,
    this.onStarted,
  });

  final String currentViewId;
  final ValueChanged<TemplateBundle> onApplyBundle;
  final EditorState? editorState;
  final VoidCallback? onStarted;

  static bool isUntitledStarterTitle(String? rawTitle) {
    final normalized = (rawTitle ?? '').trim().toLowerCase();
    return normalized.isEmpty ||
        normalized == 'untitled' ||
        normalized == 'new page' ||
        normalized == 'blank page' ||
        normalized == 'blank note';
  }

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
                  onTap: () {
                    onStarted?.call();
                    onApplyBundle(bundle);
                  },
                ),
              _StarterPill(
                icon: '🎬',
                label: 'Screenplay',
                onTap: () {
                  onStarted?.call();
                  if (editorState != null) {
                    NotelyPageTemplates.applyKindInPlace(
                      editorState: editorState!,
                      kind: NotelyPageKind.screenplay,
                      targetViewId: currentViewId,
                    );
                  } else {
                    NotelyPageTemplates.createPage(
                      context,
                      NotelyPageKind.screenplay,
                    );
                  }
                },
              ),
              _StarterPill(
                icon: '📖',
                label: 'Novel / Manuscript',
                onTap: () {
                  onStarted?.call();
                  if (editorState != null) {
                    NotelyPageTemplates.applyKindInPlace(
                      editorState: editorState!,
                      kind: NotelyPageKind.novel,
                      targetViewId: currentViewId,
                    );
                  } else {
                    NotelyPageTemplates.createPage(
                      context,
                      NotelyPageKind.novel,
                    );
                  }
                },
              ),
              _StarterPill(
                icon: '📂',
                label: 'Templates',
                onTap: () => showTemplateGalleryDialog(
                  context,
                  targetViewId: editorState != null ? currentViewId : null,
                  targetEditorState: editorState,
                  onAppliedInPlace: onStarted,
                ),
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
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
          border: Border.all(
            color: theme.dividerColor.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NotelyViewIcon.fromRawIcon(
              icon,
              size: 14,
              fallbackIcon: Icons.description_outlined,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: theme.textTheme.bodyMedium?.color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateGalleryDialog extends StatefulWidget {
  const _TemplateGalleryDialog({
    this.parentViewId,
    this.targetViewId,
    this.targetEditorState,
    this.onAppliedInPlace,
  });

  final String? parentViewId;
  final String? targetViewId;
  final EditorState? targetEditorState;
  final VoidCallback? onAppliedInPlace;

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
      if (widget.targetViewId != null &&
          widget.targetViewId!.isNotEmpty &&
          widget.targetEditorState != null) {
        widget.onAppliedInPlace?.call();
        await instantiateTemplateInPlace(
          context,
          selected,
          targetViewId: widget.targetViewId!,
          targetEditorState: widget.targetEditorState!,
          overrideParentViewId: widget.parentViewId,
        );
      } else {
        await instantiateTemplateAndOpen(
          context,
          selected,
          overrideParentViewId: widget.parentViewId,
        );
      }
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
    await TemplateEngineService.instance.mirrorCustomTemplatesToBackupFile();
    await _load();
    if (mounted) {
      setState(() {
        if (_selected?.id == bundle.id) {
          _selected = _templates.firstOrNull;
        }
      });
    }
  }

  Future<void> _renameCustom(TemplateBundle bundle) async {
    if (bundle.isBuiltIn) return;
    final ctrl = TextEditingController(text: bundle.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Template'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Template name'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.trim().isEmpty) return;
    final renamed = await TemplateEngineService.instance.renameCustomTemplate(
      bundle.id,
      newName,
    );
    if (renamed != null) {
      await _load();
      if (mounted) {
        setState(() => _selected = renamed);
      }
      showToastNotification(message: 'Renamed template to "${renamed.name}"');
    }
  }

  Future<void> _duplicateTemplate(TemplateBundle bundle) async {
    final copy = await TemplateEngineService.instance.duplicateTemplate(bundle);
    await _load();
    if (mounted) {
      setState(() => _selected = copy);
    }
    showToastNotification(message: 'Duplicated "${copy.name}" to My Templates');
  }

  Future<void> _editTemplate(TemplateBundle bundle) async {
    final navigator = Navigator.of(context);
    await TemplateEditSessionService.instance.openTemplateForEditing(
      context,
      bundle,
    );
    if (mounted) {
      navigator.pop();
    }
  }

  Future<void> _backupAllUserTemplates() async {
    final saved = await TemplateEngineService.instance
        .exportAllUserTemplatesBackupToFile();
    if (saved != null) {
      showToastNotification(message: 'Backed up user templates to $saved');
    }
  }

  Future<void> _restoreUserTemplatesBackup() async {
    final count = await TemplateEngineService.instance
        .importUserTemplatesBackupFromFile();
    if (count > 0) {
      await _load();
      showToastNotification(message: 'Restored $count user template(s)');
    }
  }

  Widget _buildSectionHeader(String label, int count, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Text(
        '$label ($count)',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: theme.hintColor,
        ),
      ),
    );
  }

  Widget _buildTemplateListItem(TemplateBundle t, ThemeData theme) {
    final selected = _selected?.id == t.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _selected = t),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: 0.1)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.dividerColor.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              NotelyViewIcon.fromRawIcon(
                t.icon,
                size: 22,
                fallbackIcon: Icons.description_outlined,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: theme.dividerColor.withValues(alpha: 0.25),
                          ),
                          child: Text(
                            t.isBuiltIn ? t.category : 'My Template',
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
              if (!t.isBuiltIn) ...[
                IconButton(
                  tooltip: 'Edit template',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: () => _editTemplate(t),
                ),
                IconButton(
                  tooltip: 'Rename template',
                  icon: const Icon(Icons.drive_file_rename_outline, size: 17),
                  onPressed: () => _renameCustom(t),
                ),
                IconButton(
                  tooltip: 'Delete custom template',
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  onPressed: () => _deleteCustom(t),
                ),
              ],
            ],
          ),
        ),
      ),
    );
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
                          'Offline Template Gallery & Manager',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Manage My Templates and built-in packs; supports {{date}}, {{time}}, and {{title}} placeholders.',
                          style: TextStyle(fontSize: 12, color: theme.hintColor),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Import / Backup Templates',
                    onSelected: (v) {
                      if (v == 'import_tpl') {
                        _importTemplate();
                      } else if (v == 'backup_all') {
                        _backupAllUserTemplates();
                      } else if (v == 'restore_all') {
                        _restoreUserTemplatesBackup();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'import_tpl',
                        child: Text('Import .notelytpl template...'),
                      ),
                      PopupMenuItem(
                        value: 'backup_all',
                        child: Text('Export all My Templates backup (.json)...'),
                      ),
                      PopupMenuItem(
                        value: 'restore_all',
                        child: Text('Restore backup (.json)...'),
                      ),
                    ],
                    child: IgnorePointer(
                      child: OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.file_upload_outlined, size: 16),
                        label: const Text('Import / Backup'),
                      ),
                    ),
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 600;
                  final searchBox = TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText: 'Search templates...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  );
                  final chipsRow = SingleChildScrollView(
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
                  );
                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchBox,
                        const SizedBox(height: 8),
                        chipsRow,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      SizedBox(width: 240, child: searchBox),
                      const SizedBox(width: 12),
                      Expanded(child: chipsRow),
                    ],
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final stacked = constraints.maxWidth < 680;
                        final listPane = Builder(
                          builder: (context) {
                            final userTemplates =
                                visible.where((t) => !t.isBuiltIn).toList();
                            final builtInTemplates =
                                visible.where((t) => t.isBuiltIn).toList();
                            if (visible.isEmpty) {
                              return const Center(
                                child: Text('No matching templates'),
                              );
                            }
                            return ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                                if (userTemplates.isNotEmpty) ...[
                                  _buildSectionHeader(
                                    'My Templates',
                                    userTemplates.length,
                                    theme,
                                  ),
                                  for (final t in userTemplates)
                                    _buildTemplateListItem(t, theme),
                                ],
                                if (builtInTemplates.isNotEmpty) ...[
                                  _buildSectionHeader(
                                    'Built-in Templates',
                                    builtInTemplates.length,
                                    theme,
                                  ),
                                  for (final t in builtInTemplates)
                                    _buildTemplateListItem(t, theme),
                                ],
                              ],
                            );
                          },
                        );
                        final previewPane = _selected == null
                            ? const Center(child: Text('Select a template'))
                            : _buildPreviewPane(_selected!, theme);
                        if (stacked) {
                          return Column(
                            children: [
                              Expanded(flex: 5, child: listPane),
                              const Divider(height: 1),
                              Expanded(flex: 4, child: previewPane),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(flex: 5, child: listPane),
                            const VerticalDivider(width: 1),
                            Expanded(flex: 4, child: previewPane),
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

  Widget _buildPreviewPane(TemplateBundle bundle, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              NotelyViewIcon.fromRawIcon(
                bundle.icon,
                size: 28,
                fallbackIcon: Icons.description_outlined,
              ),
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
                          NotelyViewIcon.fromRawIcon(
                            p.icon,
                            size: 13,
                            fallbackIcon: Icons.description_outlined,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Page: ${NotelyViewIconHelper.sanitizeTitleOnly(p.title)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                          NotelyViewIcon.fromRawIcon(
                            db.icon,
                            size: 13,
                            fallbackIcon: Icons.table_chart_outlined,
                          ),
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _exportSelected,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Export'),
              ),
              OutlinedButton.icon(
                onPressed: _selected == null
                    ? null
                    : () => _duplicateTemplate(_selected!),
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: const Text('Duplicate'),
              ),
              OutlinedButton.icon(
                onPressed: _selected == null
                    ? null
                    : () => _editTemplate(_selected!),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: Text(_selected?.isBuiltIn == true ? 'Copy & Edit' : 'Edit'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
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
    required this.includeDatabaseRows,
    required this.alsoExportFile,
  });

  final String name;
  final String description;
  final String icon;
  final String category;
  final bool includeDatabaseRows;
  final bool alsoExportFile;
}

class _SaveAsTemplateDialog extends StatefulWidget {
  const _SaveAsTemplateDialog({this.view, this.initialName});

  final ViewPB? view;
  final String? initialName;

  @override
  State<_SaveAsTemplateDialog> createState() => _SaveAsTemplateDialogState();
}

class _SaveAsTemplateDialogState extends State<_SaveAsTemplateDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: (widget.view != null && widget.view!.name.isNotEmpty)
        ? widget.view!.nameOrDefault
        : (widget.initialName ?? 'Untitled Template'),
  );
  final TextEditingController _descCtrl = TextEditingController();
  late final TextEditingController _iconCtrl = TextEditingController(
    text: () {
      final raw = widget.view?.icon.value ?? '';
      final editable = NotelyViewIconHelper.editableIconString(raw);
      return editable.isEmpty ? '📄' : editable;
    }(),
  );
  String _category = 'Custom';
  bool _includeDatabaseRows = true;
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
              title: const Text('Include database sample rows (include data)'),
              value: _includeDatabaseRows,
              onChanged: (v) =>
                  setState(() => _includeDatabaseRows = v ?? true),
            ),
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
                includeDatabaseRows: _includeDatabaseRows,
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
