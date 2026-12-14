import 'dart:io';

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';

class DocumentAppearanceMatch {
  const DocumentAppearanceMatch({
    required this.sourceDocId,
    required this.sourceDocName,
    required this.sourceType,
    required this.excerpt,
  });

  final String sourceDocId;
  final String sourceDocName;
  final ProjectDocumentType sourceType;
  final String excerpt;
}

/// Scans `@Name` and `@[Name](docId)` links across a [WritingProject] for
/// Characters, Locations, and World documents, and propagates renames safely.
class ProjectMentionLinker {
  const ProjectMentionLinker._();

  static List<ProjectDocument> worldDocuments(WritingProject project) {
    return project.activeDocuments
        .where(
          (d) =>
              d.type == ProjectDocumentType.character ||
              d.type == ProjectDocumentType.location ||
              d.type == ProjectDocumentType.world,
        )
        .toList();
  }

  static List<DocumentAppearanceMatch> findAppearances({
    required WritingProject project,
    required ProjectDocument targetDoc,
  }) {
    final targetName = targetDoc.name.trim();
    if (targetName.isEmpty) return const [];
    final escaped = RegExp.escape(targetName);
    final pattern = RegExp(
      '(@\\[[^\\]]*\\]\\(${RegExp.escape(targetDoc.id)}\\)|@$escaped\\b|\\b$escaped\\b)',
      caseSensitive: false,
    );

    final matches = <DocumentAppearanceMatch>[];
    for (final doc in project.activeDocuments) {
      if (doc.id == targetDoc.id) continue;
      final text = doc.effectivePlainText();
      if (text.trim().isEmpty) continue;
      final m = pattern.firstMatch(text);
      if (m != null) {
        final start = (m.start - 35).clamp(0, text.length);
        final end = (m.end + 55).clamp(0, text.length);
        final snippet = text.substring(start, end).replaceAll('\n', ' ').trim();
        matches.add(
          DocumentAppearanceMatch(
            sourceDocId: doc.id,
            sourceDocName: doc.name,
            sourceType: doc.type,
            excerpt: '${start > 0 ? "..." : ""}$snippet${end < text.length ? "..." : ""}',
          ),
        );
      }
    }
    return matches;
  }

  /// Renames [docId] to [newName] and atomically updates `@OldName` /
  /// `@[OldName](docId)` links across every document and scene in [project].
  static WritingProject renameWorldDocAndPropagate({
    required WritingProject project,
    required String docId,
    required String newName,
  }) {
    final cleanNew = newName.trim();
    if (cleanNew.isEmpty) return project;
    final targetIdx = project.documents.indexWhere((d) => d.id == docId);
    if (targetIdx < 0) return project;
    final oldName = project.documents[targetIdx].name.trim();

    String rewrite(String text) {
      if (text.isEmpty || oldName.isEmpty || oldName == cleanNew) return text;
      var out = text.replaceAllMapped(
        RegExp('@\\[[^\\]]*\\]\\(${RegExp.escape(docId)}\\)'),
        (_) => '@[$cleanNew]($docId)',
      );
      out = out.replaceAllMapped(
        RegExp('@${RegExp.escape(oldName)}\\b', caseSensitive: false),
        (_) => '@$cleanNew',
      );
      return out;
    }

    final updatedDocs = project.documents.map((doc) {
      if (doc.id == docId) {
        return doc.copyWith(name: cleanNew);
      }
      final newContent = rewrite(doc.contentText);
      final newLines = doc.screenplayLines
          .map(
            (l) => l.copyWith(
              text: rewrite(l.text),
              secondDialogue: rewrite(l.secondDialogue),
            ),
          )
          .toList();
      var updated = doc.copyWith(
        contentText: newContent,
        screenplayLines: newLines,
      );
      if (doc.characterDetail != null) {
        final rels = doc.characterDetail!.relationships
            .map(
              (r) => r.targetDocId == docId
                  ? CharacterRelationshipLink(
                      targetDocId: docId,
                      targetName: cleanNew,
                      relationLabel: r.relationLabel,
                    )
                  : r,
            )
            .toList();
        updated = updated.copyWith(
          characterDetail: doc.characterDetail!.copyWith(
            relationships: rels,
            notes: rewrite(doc.characterDetail!.notes),
          ),
        );
      }
      return updated;
    }).toList();

    final updatedScenes = project.scenes
        .map(
          (s) => s.copyWith(
            bodyText: rewrite(s.bodyText),
            synopsis: rewrite(s.synopsis),
          ),
        )
        .toList();

    return project.copyWith(documents: updatedDocs, scenes: updatedScenes);
  }
}

/// Interactive hover/tap pill strip for `@` mentions inside any text field.
class MentionPreviewStrip extends StatelessWidget {
  const MentionPreviewStrip({
    super.key,
    required this.project,
    required this.text,
    required this.onOpenDocument,
  });

  final WritingProject project;
  final String text;
  final ValueChanged<String> onOpenDocument;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final world = ProjectMentionLinker.worldDocuments(project);
    final detected = <ProjectDocument>[];
    final lower = text.toLowerCase();
    for (final w in world) {
      final n = w.name.trim().toLowerCase();
      if (n.isEmpty) continue;
      if (lower.contains('@$n') || text.contains('(${w.id})')) {
        detected.add(w);
      }
    }
    if (detected.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final doc in detected)
          Tooltip(
            message: _previewSummary(doc),
            child: ActionChip(
              avatar: Icon(
                doc.type == ProjectDocumentType.character
                    ? Icons.person_outline
                    : doc.type == ProjectDocumentType.location
                        ? Icons.place_outlined
                        : Icons.public_outlined,
                size: 14,
              ),
              label: Text(
                '@${doc.name}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () => _showPreviewSheet(context, doc),
            ),
          ),
      ],
    );
  }

  String _previewSummary(ProjectDocument doc) {
    if (doc.characterDetail != null) {
      final c = doc.characterDetail!;
      return '${c.role}${c.age.isNotEmpty ? " · Age ${c.age}" : ""}\n${c.arc.isNotEmpty ? c.arc : c.backstory}';
    }
    if (doc.locationDetail != null) {
      return doc.locationDetail!.description;
    }
    if (doc.worldDetail != null) {
      return doc.worldDetail!.history;
    }
    return doc.type.label;
  }

  void _showPreviewSheet(BuildContext context, ProjectDocument doc) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${doc.name} (${doc.type.label})'),
        content: Text(
          _previewSummary(doc).trim().isEmpty
              ? 'No details filled yet.'
              : _previewSummary(doc),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              onOpenDocument(doc.id);
            },
            child: const Text('Open Sheet'),
          ),
        ],
      ),
    );
  }
}

class CharacterDocEditor extends StatefulWidget {
  const CharacterDocEditor({
    super.key,
    required this.project,
    required this.document,
    required this.onSaveProject,
    required this.onOpenDocument,
  });

  final WritingProject project;
  final ProjectDocument document;
  final ValueChanged<WritingProject> onSaveProject;
  final ValueChanged<String> onOpenDocument;

  @override
  State<CharacterDocEditor> createState() => _CharacterDocEditorState();
}

class _CharacterDocEditorState extends State<CharacterDocEditor> {
  late TextEditingController _nameCtrl;
  late TextEditingController _aliasesCtrl;
  late TextEditingController _roleCtrl;
  late TextEditingController _ageCtrl;
  late TextEditingController _appearanceCtrl;
  late TextEditingController _personalityCtrl;
  late TextEditingController _backstoryCtrl;
  late TextEditingController _goalsCtrl;
  late TextEditingController _flawsCtrl;
  late TextEditingController _arcCtrl;
  late TextEditingController _notesCtrl;
  late CharacterProfileDetail _detail;

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  @override
  void didUpdateWidget(covariant CharacterDocEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id) {
      _disposeControllers();
      _syncControllers();
    }
  }

  void _syncControllers() {
    _detail = widget.document.characterDetail ?? const CharacterProfileDetail();
    _nameCtrl = TextEditingController(text: widget.document.name);
    _aliasesCtrl = TextEditingController(text: _detail.aliases);
    _roleCtrl = TextEditingController(text: _detail.role);
    _ageCtrl = TextEditingController(text: _detail.age);
    _appearanceCtrl = TextEditingController(text: _detail.appearance);
    _personalityCtrl = TextEditingController(text: _detail.personality);
    _backstoryCtrl = TextEditingController(text: _detail.backstory);
    _goalsCtrl = TextEditingController(text: _detail.goals);
    _flawsCtrl = TextEditingController(text: _detail.flaws);
    _arcCtrl = TextEditingController(text: _detail.arc);
    _notesCtrl = TextEditingController(text: _detail.notes);
  }

  void _disposeControllers() {
    _nameCtrl.dispose();
    _aliasesCtrl.dispose();
    _roleCtrl.dispose();
    _ageCtrl.dispose();
    _appearanceCtrl.dispose();
    _personalityCtrl.dispose();
    _backstoryCtrl.dispose();
    _goalsCtrl.dispose();
    _flawsCtrl.dispose();
    _arcCtrl.dispose();
    _notesCtrl.dispose();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _save() {
    final nextDetail = _detail.copyWith(
      aliases: _aliasesCtrl.text.trim(),
      role: _roleCtrl.text.trim(),
      age: _ageCtrl.text.trim(),
      appearance: _appearanceCtrl.text.trim(),
      personality: _personalityCtrl.text.trim(),
      backstory: _backstoryCtrl.text.trim(),
      goals: _goalsCtrl.text.trim(),
      flaws: _flawsCtrl.text.trim(),
      arc: _arcCtrl.text.trim(),
      notes: _notesCtrl.text,
    );

    var updated = widget.project;
    if (_nameCtrl.text.trim() != widget.document.name.trim() &&
        _nameCtrl.text.trim().isNotEmpty) {
      updated = ProjectMentionLinker.renameWorldDocAndPropagate(
        project: updated,
        docId: widget.document.id,
        newName: _nameCtrl.text.trim(),
      );
    }

    final docs = updated.documents
        .map(
          (d) => d.id == widget.document.id
              ? d.copyWith(
                  characterDetail: nextDetail,
                  contentText: _notesCtrl.text,
                  updatedAtIso: DateTime.now().toIso8601String(),
                )
              : d,
        )
        .toList();
    widget.onSaveProject(updated.copyWith(documents: docs));
  }

  Future<void> _pickImage() async {
    final picked = await getIt<FilePickerService>().pickFiles();
    final path = picked?.files.firstOrNull?.path;
    if (path == null || path.isEmpty) return;
    setState(() => _detail = _detail.copyWith(imagePath: path));
    _save();
  }

  Future<void> _addRelationship() async {
    final others = widget.project.activeDocuments
        .where(
          (d) =>
              d.type == ProjectDocumentType.character &&
              d.id != widget.document.id,
        )
        .toList();
    if (others.isEmpty) return;
    String selectedId = others.first.id;
    final labelCtrl = TextEditingController(text: 'Ally');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Add Character Relationship'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: selectedId,
                decoration: const InputDecoration(
                  labelText: 'Related character',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final c in others)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) =>
                    setDlgState(() => selectedId = v ?? others.first.id),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Relationship label (e.g. Sister, Rival, Mentor)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Link'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final target = others.firstWhere((c) => c.id == selectedId);
      setState(() {
        _detail = _detail.copyWith(
          relationships: [
            ..._detail.relationships,
            CharacterRelationshipLink(
              targetDocId: target.id,
              targetName: target.name,
              relationLabel: labelCtrl.text.trim(),
            ),
          ],
        );
      });
      _save();
    }
    labelCtrl.dispose();
  }

  Future<void> _addCustomField() async {
    final kCtrl = TextEditingController();
    final vCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Custom Field'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: kCtrl,
              decoration: const InputDecoration(
                labelText: 'Field name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: vCtrl,
              decoration: const InputDecoration(
                labelText: 'Value',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok == true && kCtrl.text.trim().isNotEmpty) {
      setState(() {
        _detail = _detail.copyWith(
          customFields: {
            ..._detail.customFields,
            kCtrl.text.trim(): vCtrl.text.trim(),
          },
        );
      });
      _save();
    }
    kCtrl.dispose();
    vCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appearances = ProjectMentionLinker.findAppearances(
      project: widget.project,
      targetDoc: widget.document,
    );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: _pickImage,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.5),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _detail.imagePath.isNotEmpty &&
                        File(_detail.imagePath).existsSync()
                    ? Image.file(File(_detail.imagePath), fit: BoxFit.cover)
                    : const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined, size: 22),
                          SizedBox(height: 4),
                          Text('Image', style: TextStyle(fontSize: 11)),
                        ],
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  TextField(
                    controller: _nameCtrl,
                    onChanged: (_) => _save(),
                    decoration: const InputDecoration(
                      labelText: 'Character Name (renaming updates @mentions)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _aliasesCtrl,
                          onChanged: (_) => _save(),
                          decoration: const InputDecoration(
                            labelText: 'Aliases / Titles',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _roleCtrl,
                          onChanged: (_) => _save(),
                          decoration: const InputDecoration(
                            labelText: 'Role',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 80,
                        child: TextField(
                          controller: _ageCtrl,
                          onChanged: (_) => _save(),
                          decoration: const InputDecoration(
                            labelText: 'Age',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _ProfileField(
          label: 'Appearance',
          controller: _appearanceCtrl,
          onChanged: _save,
          maxLines: 2,
        ),
        _ProfileField(
          label: 'Personality',
          controller: _personalityCtrl,
          onChanged: _save,
          maxLines: 2,
        ),
        _ProfileField(
          label: 'Backstory',
          controller: _backstoryCtrl,
          onChanged: _save,
        ),
        _ProfileField(
          label: 'Goals & Motivation',
          controller: _goalsCtrl,
          onChanged: _save,
          maxLines: 2,
        ),
        _ProfileField(
          label: 'Flaws & Vulnerabilities',
          controller: _flawsCtrl,
          onChanged: _save,
          maxLines: 2,
        ),
        _ProfileField(
          label: 'Character Arc',
          controller: _arcCtrl,
          onChanged: _save,
          maxLines: 2,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Text(
              'Relationships',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _addRelationship,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Link character'),
            ),
          ],
        ),
        if (_detail.relationships.isEmpty)
          Text(
            'No character links yet.',
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (int i = 0; i < _detail.relationships.length; i++)
                InputChip(
                  label: Text(
                    '${_detail.relationships[i].targetName} · ${_detail.relationships[i].relationLabel}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () =>
                      widget.onOpenDocument(_detail.relationships[i].targetDocId),
                  onDeleted: () {
                    final next = List<CharacterRelationshipLink>.from(
                      _detail.relationships,
                    )..removeAt(i);
                    setState(
                      () => _detail = _detail.copyWith(relationships: next),
                    );
                    _save();
                  },
                ),
            ],
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text(
              'Custom Fields',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _addCustomField,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add field'),
            ),
          ],
        ),
        for (final entry in _detail.customFields.entries)
          ListTile(
            dense: true,
            title: Text(entry.key, style: const TextStyle(fontSize: 12.5)),
            subtitle: Text(entry.value, style: const TextStyle(fontSize: 12)),
            trailing: IconButton(
              icon: const Icon(Icons.close, size: 15),
              onPressed: () {
                final next = Map<String, String>.from(_detail.customFields)
                  ..remove(entry.key);
                setState(() => _detail = _detail.copyWith(customFields: next));
                _save();
              },
            ),
          ),
        const SizedBox(height: 12),
        _ProfileField(
          label: 'Free-form Character Notes',
          controller: _notesCtrl,
          onChanged: _save,
          maxLines: 5,
        ),
        const Divider(height: 24),
        Text(
          'Appears in (${appearances.length})',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        const SizedBox(height: 6),
        if (appearances.isEmpty)
          Text(
            'Mention @${widget.document.name} in any screenplay, novel, outline or note to link appearances automatically.',
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          )
        else
          for (final app in appearances)
            ListTile(
              dense: true,
              leading: const Icon(Icons.link_rounded, size: 16),
              title: Text(app.sourceDocName),
              subtitle: Text(app.excerpt, maxLines: 2),
              onTap: () => widget.onOpenDocument(app.sourceDocId),
            ),
      ],
    );
  }
}

class LocationDocEditor extends StatefulWidget {
  const LocationDocEditor({
    super.key,
    required this.project,
    required this.document,
    required this.onSaveProject,
    required this.onOpenDocument,
  });

  final WritingProject project;
  final ProjectDocument document;
  final ValueChanged<WritingProject> onSaveProject;
  final ValueChanged<String> onOpenDocument;

  @override
  State<LocationDocEditor> createState() => _LocationDocEditorState();
}

class _LocationDocEditorState extends State<LocationDocEditor> {
  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _subCtrl;
  late LocationProfileDetail _detail;

  @override
  void initState() {
    super.initState();
    _detail = widget.document.locationDetail ?? const LocationProfileDetail();
    _nameCtrl = TextEditingController(text: widget.document.name);
    _descCtrl = TextEditingController(text: _detail.description);
    _subCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _subCtrl.dispose();
    super.dispose();
  }

  void _save() {
    var updated = widget.project;
    if (_nameCtrl.text.trim() != widget.document.name.trim() &&
        _nameCtrl.text.trim().isNotEmpty) {
      updated = ProjectMentionLinker.renameWorldDocAndPropagate(
        project: updated,
        docId: widget.document.id,
        newName: _nameCtrl.text.trim(),
      );
    }
    final nextDetail = _detail.copyWith(description: _descCtrl.text);
    final docs = updated.documents
        .map(
          (d) => d.id == widget.document.id
              ? d.copyWith(
                  locationDetail: nextDetail,
                  contentText: _descCtrl.text,
                  updatedAtIso: DateTime.now().toIso8601String(),
                )
              : d,
        )
        .toList();
    widget.onSaveProject(updated.copyWith(documents: docs));
  }

  Future<void> _attachFile(bool asMap) async {
    final picked = await getIt<FilePickerService>().pickFiles();
    final path = picked?.files.firstOrNull?.path;
    if (path == null || path.isEmpty) return;
    setState(() {
      if (asMap) {
        _detail = _detail.copyWith(
          mapAttachments: [..._detail.mapAttachments, path],
        );
      } else {
        _detail = _detail.copyWith(imagePaths: [..._detail.imagePaths, path]);
      }
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final appearances = ProjectMentionLinker.findAppearances(
      project: widget.project,
      targetDoc: widget.document,
    );
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: _nameCtrl,
          onChanged: (_) => _save(),
          decoration: const InputDecoration(
            labelText: 'Location Name (renaming updates @mentions)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        _ProfileField(
          label: 'Description & Sensory Atmosphere',
          controller: _descCtrl,
          onChanged: _save,
          maxLines: 5,
        ),
        Row(
          children: [
            const Text(
              'Reference Images & Maps',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _attachFile(false),
              icon: const Icon(Icons.image_outlined, size: 16),
              label: const Text('Add image'),
            ),
            TextButton.icon(
              onPressed: () => _attachFile(true),
              icon: const Icon(Icons.map_outlined, size: 16),
              label: const Text('Attach map'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _detail.imagePaths)
              Chip(
                label: Text(p.split('/').last),
                onDeleted: () {
                  setState(
                    () => _detail = _detail.copyWith(
                      imagePaths:
                          _detail.imagePaths.where((x) => x != p).toList(),
                    ),
                  );
                  _save();
                },
              ),
            for (final m in _detail.mapAttachments)
              Chip(
                avatar: const Icon(Icons.map_outlined, size: 15),
                label: Text(m.split('/').last),
                onDeleted: () {
                  setState(
                    () => _detail = _detail.copyWith(
                      mapAttachments:
                          _detail.mapAttachments.where((x) => x != m).toList(),
                    ),
                  );
                  _save();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _subCtrl,
                decoration: const InputDecoration(
                  labelText: 'Add sub-location',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () {
                if (_subCtrl.text.trim().isEmpty) return;
                setState(() {
                  _detail = _detail.copyWith(
                    subLocations: [..._detail.subLocations, _subCtrl.text.trim()],
                  );
                  _subCtrl.clear();
                });
                _save();
              },
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            for (final s in _detail.subLocations)
              Chip(
                label: Text(s),
                onDeleted: () {
                  setState(
                    () => _detail = _detail.copyWith(
                      subLocations:
                          _detail.subLocations.where((x) => x != s).toList(),
                    ),
                  );
                  _save();
                },
              ),
          ],
        ),
        const Divider(height: 24),
        Text(
          'Appears in (${appearances.length})',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        for (final app in appearances)
          ListTile(
            dense: true,
            leading: const Icon(Icons.link_rounded, size: 16),
            title: Text(app.sourceDocName),
            subtitle: Text(app.excerpt, maxLines: 2),
            onTap: () => widget.onOpenDocument(app.sourceDocId),
          ),
      ],
    );
  }
}

class WorldDocEditor extends StatefulWidget {
  const WorldDocEditor({
    super.key,
    required this.project,
    required this.document,
    required this.onSaveProject,
  });

  final WritingProject project;
  final ProjectDocument document;
  final ValueChanged<WritingProject> onSaveProject;

  @override
  State<WorldDocEditor> createState() => _WorldDocEditorState();
}

class _WorldDocEditorState extends State<WorldDocEditor> {
  late TextEditingController _historyCtrl;
  late TextEditingController _magicCtrl;
  late TextEditingController _culturesCtrl;
  late TextEditingController _factionsCtrl;
  late TextEditingController _rulesCtrl;
  late TextEditingController _extraCtrl;

  @override
  void initState() {
    super.initState();
    final w = widget.document.worldDetail ?? WorldProfileDetail.starter();
    _historyCtrl = TextEditingController(text: w.history);
    _magicCtrl = TextEditingController(text: w.magicTech);
    _culturesCtrl = TextEditingController(text: w.cultures);
    _factionsCtrl = TextEditingController(text: w.factions);
    _rulesCtrl = TextEditingController(text: w.rules);
    _extraCtrl = TextEditingController(text: w.extraNotes);
  }

  @override
  void dispose() {
    _historyCtrl.dispose();
    _magicCtrl.dispose();
    _culturesCtrl.dispose();
    _factionsCtrl.dispose();
    _rulesCtrl.dispose();
    _extraCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final nextWorld = WorldProfileDetail(
      history: _historyCtrl.text,
      magicTech: _magicCtrl.text,
      cultures: _culturesCtrl.text,
      factions: _factionsCtrl.text,
      rules: _rulesCtrl.text,
      extraNotes: _extraCtrl.text,
    );
    final docs = widget.project.documents
        .map(
          (d) => d.id == widget.document.id
              ? d.copyWith(
                  worldDetail: nextWorld,
                  contentText:
                      '${nextWorld.history}\n\n${nextWorld.magicTech}\n\n${nextWorld.cultures}\n\n${nextWorld.factions}\n\n${nextWorld.rules}',
                  updatedAtIso: DateTime.now().toIso8601String(),
                )
              : d,
        )
        .toList();
    widget.onSaveProject(widget.project.copyWith(documents: docs));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _ProfileField(
          label: 'History & Timeline',
          controller: _historyCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
        _ProfileField(
          label: 'Magic / Technology System',
          controller: _magicCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
        _ProfileField(
          label: 'Cultures & Societies',
          controller: _culturesCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
        _ProfileField(
          label: 'Factions & Politics',
          controller: _factionsCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
        _ProfileField(
          label: 'Canon Rules & Constraints',
          controller: _rulesCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
        _ProfileField(
          label: 'Additional Worldbuilding Notes',
          controller: _extraCtrl,
          onChanged: _save,
          maxLines: 4,
        ),
      ],
    );
  }
}

class _ProfileField extends StatelessWidget {
  const _ProfileField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.maxLines = 3,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }
}
