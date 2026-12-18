import 'dart:io';

import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/startup/tasks/rust_sdk.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nanoid/nanoid.dart';
import 'package:path/path.dart' as p;

/// Shows the New Writing Project dialog (Novel or Screenplay + Beat Sheet /
/// Import Fountain / Import `.notelyproj.json` bundle).
Future<void> showNewWritingProjectDialog(
  BuildContext context, {
  WritingProjectType initialType = WritingProjectType.novel,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _NewWritingProjectDialog(
      parentContext: context,
      initialType: initialType,
    ),
  );
}

class _NewWritingProjectDialog extends StatefulWidget {
  const _NewWritingProjectDialog({
    required this.parentContext,
    required this.initialType,
  });

  final BuildContext parentContext;
  final WritingProjectType initialType;

  @override
  State<_NewWritingProjectDialog> createState() =>
      _NewWritingProjectDialogState();
}

class _NewWritingProjectDialogState extends State<_NewWritingProjectDialog> {
  late WritingProjectType _type = widget.initialType;
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _genreCtrl = TextEditingController(text: 'Drama');
  final TextEditingController _loglineCtrl = TextEditingController();
  final TextEditingController _authorCtrl = TextEditingController(text: 'Author');
  final TextEditingController _wordGoalCtrl =
      TextEditingController(text: '50000');
  String _beatTemplate = 'Three-Act Structure';
  bool _creating = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _genreCtrl.dispose();
    _loglineCtrl.dispose();
    _authorCtrl.dispose();
    _wordGoalCtrl.dispose();
    super.dispose();
  }

  String _resolveWorkspaceId() {
    return widget.parentContext
            .read<UserWorkspaceBloc>()
            .state
            .currentWorkspace
            ?.workspaceId ??
        '';
  }

  Future<void> _createProject() async {
    if (_creating) return;
    final workspaceId = _resolveWorkspaceId();
    if (workspaceId.isEmpty) return;

    setState(() => _creating = true);
    final project = WritingProjectCoordinator.buildStarterProject(
      type: _type,
      title: _titleCtrl.text,
      genre: _genreCtrl.text.trim(),
      logline: _loglineCtrl.text.trim(),
      author: _authorCtrl.text.trim().isEmpty
          ? 'Author'
          : _authorCtrl.text.trim(),
      wordGoal: int.tryParse(_wordGoalCtrl.text.trim()) ??
          (_type == WritingProjectType.screenplay ? 22000 : 50000),
      beatTemplate: _beatTemplate,
    );

    await WritingProjectCoordinator.createProjectInWorkspace(
      project: project,
      parentViewId: workspaceId,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    showMessageToast('Created ${project.type.label}: ${project.title}');
  }

  Future<void> _importFountain() async {
    final workspaceId = _resolveWorkspaceId();
    if (workspaceId.isEmpty || _creating) return;
    final picked = await getIt<FilePickerService>().pickFiles();
    if (picked == null || picked.files.isEmpty) return;
    final path = picked.files.first.path;
    if (path == null) return;

    setState(() => _creating = true);
    final raw = await File(path).readAsString();
    final project = FountainCodec.parse(
      raw,
      projectId: 'proj_${nanoid(10)}',
      fallbackTitle: picked.files.first.name.replaceAll('.fountain', ''),
    );
    await WritingProjectCoordinator.createProjectInWorkspace(
      project: project,
      parentViewId: workspaceId,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    showMessageToast('Imported Fountain screenplay: ${project.title}');
  }

  Future<void> _importBundle() async {
    final workspaceId = _resolveWorkspaceId();
    if (workspaceId.isEmpty || _creating) return;
    final picked = await getIt<FilePickerService>().pickFiles();
    if (picked == null || picked.files.isEmpty) return;
    final path = picked.files.first.path;
    if (path == null) return;

    setState(() => _creating = true);
    WritingProject parsed;
    if (path.toLowerCase().endsWith('.zip')) {
      final bytes = await File(path).readAsBytes();
      final appDir = await appFlowyApplicationDataDirectory();
      parsed = WritingProjectZipCodec.importZipBytes(
        bytes,
        assetsTargetDirPath:
            p.join(appDir.path, 'writing_assets', 'import_${nanoid(6)}'),
      );
    } else {
      final raw = await File(path).readAsString();
      parsed = WritingProjectStore.instance.parseBundleJson(raw);
    }
    final fresh = WritingProject.fromJson({
      ...parsed.toJson(),
      'id': 'proj_${nanoid(10)}',
      'rootViewId': '',
      'sectionViewIds': <String, String>{},
    });
    await WritingProjectCoordinator.createProjectInWorkspace(
      project: fresh,
      parentViewId: workspaceId,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    showMessageToast('Imported project bundle: ${fresh.title}');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      title: const Text(
        'New Writing Project',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<WritingProjectType>(
                segments: const [
                  ButtonSegment(
                    value: WritingProjectType.novel,
                    icon: Icon(Icons.menu_book_rounded, size: 17),
                    label: Text('Novel'),
                  ),
                  ButtonSegment(
                    value: WritingProjectType.screenplay,
                    icon: Icon(Icons.movie_creation_outlined, size: 17),
                    label: Text('Screenplay'),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (set) {
                  final next = set.first;
                  setState(() {
                    _type = next;
                    _wordGoalCtrl.text =
                        next == WritingProjectType.screenplay ? '22000' : '50000';
                    _beatTemplate = next == WritingProjectType.screenplay
                        ? 'Save the Cat'
                        : 'Three-Act Structure';
                  });
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Project Title',
                  hintText: _type == WritingProjectType.screenplay
                      ? 'Untitled Screenplay'
                      : 'Untitled Novel',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _authorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Author',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _genreCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Genre',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _beatTemplate,
                      decoration: const InputDecoration(
                        labelText: 'Outline Template',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final t in StoryStructureTemplates.names)
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _beatTemplate = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _wordGoalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Word Goal',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _loglineCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Logline (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _creating ? null : _importFountain,
                    icon: const Icon(Icons.file_open_outlined, size: 16),
                    label: const Text('Import .fountain'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _creating ? null : _importBundle,
                    icon: const Icon(Icons.unarchive_outlined, size: 16),
                    label: const Text('Import .notelyproj.json'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: _creating ? null : _createProject,
          child: _creating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create Project'),
        ),
      ],
    );
  }
}
