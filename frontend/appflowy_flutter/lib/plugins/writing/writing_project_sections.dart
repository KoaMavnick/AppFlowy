import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

/// Outline Beat Sheet & Plot Card Board section.
class WritingOutlineSection extends StatelessWidget {
  const WritingOutlineSection({
    super.key,
    required this.project,
    required this.onChanged,
  });

  final WritingProject project;
  final ValueChanged<WritingProject> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final acts = <String>{for (final b in project.beats) b.act}.toList();
    if (acts.isEmpty) acts.add('Act I');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Beat Sheet Template:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              for (final tpl in StoryStructureTemplates.names)
                ChoiceChip(
                  label: Text(tpl, style: const TextStyle(fontSize: 12)),
                  selected: project.beats.isNotEmpty &&
                      project.beats.first.templateName == tpl,
                  onSelected: (_) {
                    onChanged(
                      project.copyWith(
                        beats: StoryStructureTemplates.build(tpl),
                      ),
                    );
                  },
                ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () {
                  final next = [
                    ...project.beats,
                    WritingBeat(
                      id: 'beat_${nanoid(6)}',
                      act: acts.last,
                      title: 'New Plot Card',
                      order: project.beats.length,
                    ),
                  ];
                  onChanged(project.copyWith(beats: next));
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Beat Card'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: project.beats.length,
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex--;
              final list = List<WritingBeat>.from(project.beats);
              final moved = list.removeAt(oldIndex);
              list.insert(newIndex, moved);
              onChanged(
                project.copyWith(
                  beats: [
                    for (var i = 0; i < list.length; i++)
                      list[i].copyWith(order: i),
                  ],
                ),
              );
            },
            itemBuilder: (context, index) {
              final beat = project.beats[index];
              return Card(
                key: ValueKey(beat.id),
                margin: const EdgeInsets.only(bottom: 10),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              beat.act,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${beat.id}_title'),
                              initialValue: beat.title,
                              decoration: const InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: 'Beat title',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                              onChanged: (v) => _replaceBeat(
                                beat.copyWith(title: v),
                              ),
                            ),
                          ),
                          DropdownButton<SceneStatus>(
                            value: beat.status,
                            underline: const SizedBox.shrink(),
                            style: theme.textTheme.bodySmall,
                            items: [
                              for (final s in SceneStatus.values)
                                DropdownMenuItem(value: s, child: Text(s.label)),
                            ],
                            onChanged: (s) {
                              if (s != null) {
                                _replaceBeat(beat.copyWith(status: s));
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Delete beat',
                            icon: const Icon(Icons.delete_outline, size: 17),
                            onPressed: () {
                              final list = project.beats
                                  .where((b) => b.id != beat.id)
                                  .toList();
                              onChanged(project.copyWith(beats: list));
                            },
                          ),
                          const SizedBox(width: 18),
                        ],
                      ),
                      const SizedBox(height: 4),
                      TextFormField(
                        key: ValueKey('${beat.id}_sum'),
                        initialValue: beat.summary,
                        maxLines: 2,
                        minLines: 1,
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: 'Beat summary / dramatic turn...',
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        onChanged: (v) =>
                            _replaceBeat(beat.copyWith(summary: v)),
                      ),
                      if (project.scenes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        DropdownButton<String>(
                          value: project.scenes.any((s) => s.id == beat.linkedSceneId)
                              ? beat.linkedSceneId
                              : '',
                          isDense: true,
                          underline: const SizedBox.shrink(),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text(
                                'Unlinked scene',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                            for (final s in project.scenes)
                              DropdownMenuItem(
                                value: s.id,
                                child: Text(
                                  'Scene: ${s.title}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                          ],
                          onChanged: (val) => _replaceBeat(
                            beat.copyWith(linkedSceneId: val ?? ''),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _replaceBeat(WritingBeat updated) {
    onChanged(
      project.copyWith(
        beats: [
          for (final b in project.beats) b.id == updated.id ? updated : b,
        ],
      ),
    );
  }
}

/// Characters section with profile cards, custom attributes, relationships,
/// and live `@Character` / name appearance links back into scenes.
class WritingCharactersSection extends StatelessWidget {
  const WritingCharactersSection({
    super.key,
    required this.project,
    required this.onChanged,
    required this.onJumpToScene,
  });

  final WritingProject project;
  final ValueChanged<WritingProject> onChanged;
  final ValueChanged<String> onJumpToScene;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appearances = analyzeCharacterAppearances(project);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                '${project.characters.length} Characters · Use @Name inside scenes to link appearances automatically',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {
                  final next = [
                    ...project.characters,
                    WritingCharacter(
                      id: 'char_${nanoid(6)}',
                      name: 'New Character',
                    ),
                  ];
                  onChanged(project.copyWith(characters: next));
                },
                icon: const Icon(Icons.person_add_alt_1, size: 16),
                label: const Text('Add Character'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: project.characters.length,
            itemBuilder: (context, index) {
              final ch = project.characters[index];
              final scenesWithChar = appearances[ch.id] ?? const [];
              return Card(
                key: ValueKey(ch.id),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: theme.colorScheme.primary
                                .withValues(alpha: 0.14),
                            child: Text(
                              ch.name.isEmpty ? '?' : ch.name[0].toUpperCase(),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${ch.id}_name'),
                              initialValue: ch.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: 'Character name',
                              ),
                              onChanged: (v) => _replace(ch.copyWith(name: v)),
                            ),
                          ),
                          SizedBox(
                            width: 140,
                            child: TextFormField(
                              key: ValueKey('${ch.id}_role'),
                              initialValue: ch.role,
                              style: const TextStyle(fontSize: 12.5),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Role',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _replace(ch.copyWith(role: v)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Remove character',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () {
                              onChanged(
                                project.copyWith(
                                  characters: project.characters
                                      .where((c) => c.id != ch.id)
                                      .toList(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${ch.id}_arch'),
                              initialValue: ch.archetype,
                              style: const TextStyle(fontSize: 12.5),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Archetype / Want / Flaw',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  _replace(ch.copyWith(archetype: v)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${ch.id}_img'),
                              initialValue: ch.imageUrl,
                              style: const TextStyle(fontSize: 12.5),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Reference image URL / path',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  _replace(ch.copyWith(imageUrl: v)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: ValueKey('${ch.id}_bio'),
                        initialValue: ch.bio,
                        minLines: 2,
                        maxLines: 5,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Backstory, voice & arc notes',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => _replace(ch.copyWith(bio: v)),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Appears in (${scenesWithChar.length}):',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (scenesWithChar.isEmpty)
                            Text(
                              'Not mentioned yet (@${ch.name})',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            )
                          else
                            for (final sc in scenesWithChar)
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  sc.title,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onPressed: () => onJumpToScene(sc.id),
                              ),
                          OutlinedButton.icon(
                            onPressed: () => _addCustomField(context, ch),
                            icon: const Icon(Icons.tune, size: 14),
                            label: const Text(
                              'Add Field',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _addRelationship(context, ch),
                            icon: const Icon(Icons.group_outlined, size: 14),
                            label: const Text(
                              'Add Relation',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                      if (ch.customFields.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in ch.customFields.entries)
                              Chip(
                                label: Text(
                                  '${entry.key}: ${entry.value}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onDeleted: () {
                                  final copy =
                                      Map<String, String>.from(ch.customFields)
                                        ..remove(entry.key);
                                  _replace(ch.copyWith(customFields: copy));
                                },
                              ),
                          ],
                        ),
                      ],
                      if (ch.relationships.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final rel in ch.relationships)
                              Chip(
                                label: Text(
                                  '${rel.relation} → ${rel.targetName}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onDeleted: () {
                                  final copy = ch.relationships
                                      .where((r) => r != rel)
                                      .toList();
                                  _replace(ch.copyWith(relationships: copy));
                                },
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _replace(WritingCharacter updated) {
    onChanged(
      project.copyWith(
        characters: [
          for (final c in project.characters) c.id == updated.id ? updated : c,
        ],
      ),
    );
  }

  Future<void> _addCustomField(
    BuildContext context,
    WritingCharacter ch,
  ) async {
    final kCtrl = TextEditingController();
    final vCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add attribute for ${ch.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: kCtrl,
              decoration: const InputDecoration(labelText: 'Trait (e.g. Age, Goal)'),
            ),
            TextField(
              controller: vCtrl,
              decoration: const InputDecoration(labelText: 'Value'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && kCtrl.text.trim().isNotEmpty) {
      final copy = Map<String, String>.from(ch.customFields);
      copy[kCtrl.text.trim()] = vCtrl.text.trim();
      _replace(ch.copyWith(customFields: copy));
    }
  }

  Future<void> _addRelationship(
    BuildContext context,
    WritingCharacter ch,
  ) async {
    final others = project.characters.where((c) => c.id != ch.id).toList();
    final nameCtrl = TextEditingController(
      text: others.isNotEmpty ? others.first.name : '',
    );
    final relCtrl = TextEditingController(text: 'Ally');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add relationship from ${ch.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: relCtrl,
              decoration: const InputDecoration(
                labelText: 'Relationship (e.g. Sibling, Mentor, Rival)',
              ),
            ),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Other character'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      final target = others.where(
        (o) => o.name.toLowerCase() == nameCtrl.text.trim().toLowerCase(),
      );
      _replace(
        ch.copyWith(
          relationships: [
            ...ch.relationships,
            CharacterRelation(
              targetCharacterId: target.isNotEmpty ? target.first.id : '',
              targetName: nameCtrl.text.trim(),
              relation: relCtrl.text.trim(),
            ),
          ],
        ),
      );
    }
  }
}

/// Locations section.
class WritingLocationsSection extends StatelessWidget {
  const WritingLocationsSection({
    super.key,
    required this.project,
    required this.onChanged,
  });

  final WritingProject project;
  final ValueChanged<WritingProject> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                '${project.locations.length} Locations',
                style: TextStyle(
                  fontSize: 12.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {
                  onChanged(
                    project.copyWith(
                      locations: [
                        ...project.locations,
                        WritingLocation(
                          id: 'loc_${nanoid(6)}',
                          name: 'New Location',
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                label: const Text('Add Location'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: project.locations.length,
            itemBuilder: (context, index) {
              final loc = project.locations[index];
              return Card(
                key: ValueKey(loc.id),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${loc.id}_name'),
                              initialValue: loc.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              decoration: const InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: 'Location name',
                              ),
                              onChanged: (v) => _replace(
                                WritingLocation(
                                  id: loc.id,
                                  name: v,
                                  category: loc.category,
                                  description: loc.description,
                                  atmosphere: loc.atmosphere,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 130,
                            child: TextFormField(
                              key: ValueKey('${loc.id}_cat'),
                              initialValue: loc.category,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Type',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _replace(
                                WritingLocation(
                                  id: loc.id,
                                  name: loc.name,
                                  category: v,
                                  description: loc.description,
                                  atmosphere: loc.atmosphere,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 17),
                            onPressed: () => onChanged(
                              project.copyWith(
                                locations: project.locations
                                    .where((l) => l.id != loc.id)
                                    .toList(),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: ValueKey('${loc.id}_atmo'),
                        initialValue: loc.atmosphere,
                        style: const TextStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Atmosphere / lighting / sensory notes',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => _replace(
                          WritingLocation(
                            id: loc.id,
                            name: loc.name,
                            category: loc.category,
                            description: loc.description,
                            atmosphere: v,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: ValueKey('${loc.id}_desc'),
                        initialValue: loc.description,
                        minLines: 2,
                        maxLines: 4,
                        style: const TextStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Description & continuity notes',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => _replace(
                          WritingLocation(
                            id: loc.id,
                            name: loc.name,
                            category: loc.category,
                            description: v,
                            atmosphere: loc.atmosphere,
                          ),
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
  }

  void _replace(WritingLocation updated) {
    onChanged(
      project.copyWith(
        locations: [
          for (final l in project.locations) l.id == updated.id ? updated : l,
        ],
      ),
    );
  }
}

/// Novel Worldbuilding + Research + Story Timeline combined helpers.
class WritingWorldResearchTimelineSection extends StatelessWidget {
  const WritingWorldResearchTimelineSection({
    super.key,
    required this.mode,
    required this.project,
    required this.onChanged,
  });

  final String mode; // 'worldbuilding' | 'research' | 'timeline'
  final WritingProject project;
  final ValueChanged<WritingProject> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (mode == 'worldbuilding') {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Text(
                  '${project.worldbuilding.length} Worldbuilding Entries',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () {
                    onChanged(
                      project.copyWith(
                        worldbuilding: [
                          ...project.worldbuilding,
                          WritingWorldEntry(
                            id: 'wb_${nanoid(6)}',
                            category: 'Lore',
                            title: 'New Entry',
                          ),
                        ],
                      ),
                    );
                  },
                  icon: const Icon(Icons.public, size: 16),
                  label: const Text('Add World Entry'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: project.worldbuilding.length,
              itemBuilder: (_, i) {
                final entry = project.worldbuilding[i];
                return Card(
                  key: ValueKey(entry.id),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 130,
                              child: TextFormField(
                                key: ValueKey('${entry.id}_cat'),
                                initialValue: entry.category,
                                style: const TextStyle(fontSize: 12),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Category',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) => _replaceWorld(
                                  WritingWorldEntry(
                                    id: entry.id,
                                    category: v,
                                    title: entry.title,
                                    content: entry.content,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('${entry.id}_t'),
                                initialValue: entry.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Title',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) => _replaceWorld(
                                  WritingWorldEntry(
                                    id: entry.id,
                                    category: entry.category,
                                    title: v,
                                    content: entry.content,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 17),
                              onPressed: () => onChanged(
                                project.copyWith(
                                  worldbuilding: project.worldbuilding
                                      .where((w) => w.id != entry.id)
                                      .toList(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          key: ValueKey('${entry.id}_c'),
                          initialValue: entry.content,
                          minLines: 2,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Lore, systems & notes',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => _replaceWorld(
                            WritingWorldEntry(
                              id: entry.id,
                              category: entry.category,
                              title: entry.title,
                              content: v,
                            ),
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
    }

    if (mode == 'research') {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Text(
                  '${project.research.length} Research Items',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await getIt<FilePickerService>().pickFiles();
                    if (picked != null && picked.files.isNotEmpty) {
                      final f = picked.files.first;
                      onChanged(
                        project.copyWith(
                          research: [
                            ...project.research,
                            WritingResearchItem(
                              id: 'res_${nanoid(6)}',
                              title: f.name,
                              filePath: f.path ?? '',
                            ),
                          ],
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.attach_file, size: 16),
                  label: const Text('Attach File / Image'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () {
                    onChanged(
                      project.copyWith(
                        research: [
                          ...project.research,
                          WritingResearchItem(
                            id: 'res_${nanoid(6)}',
                            title: 'Reference Note',
                          ),
                        ],
                      ),
                    );
                  },
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Reference'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: project.research.length,
              itemBuilder: (_, i) {
                final item = project.research[i];
                return Card(
                  key: ValueKey(item.id),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('${item.id}_t'),
                                initialValue: item.title,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Source title',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) => _replaceResearch(
                                  WritingResearchItem(
                                    id: item.id,
                                    title: v,
                                    url: item.url,
                                    filePath: item.filePath,
                                    note: item.note,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('${item.id}_u'),
                                initialValue: item.url.isNotEmpty
                                    ? item.url
                                    : item.filePath,
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'URL or local file',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) => _replaceResearch(
                                  WritingResearchItem(
                                    id: item.id,
                                    title: item.title,
                                    url: v,
                                    filePath: item.filePath,
                                    note: item.note,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 17),
                              onPressed: () => onChanged(
                                project.copyWith(
                                  research: project.research
                                      .where((r) => r.id != item.id)
                                      .toList(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          key: ValueKey('${item.id}_n'),
                          initialValue: item.note,
                          minLines: 2,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Excerpts & research notes',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => _replaceResearch(
                            WritingResearchItem(
                              id: item.id,
                              title: item.title,
                              url: item.url,
                              filePath: item.filePath,
                              note: v,
                            ),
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
    }

    // Story timeline
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                '${project.timeline.length} Story Timeline Events',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {
                  onChanged(
                    project.copyWith(
                      timeline: [
                        ...project.timeline,
                        WritingTimelineEvent(
                          id: 'tl_${nanoid(6)}',
                          title: 'Story Event',
                          timeLabel: 'Day ${project.timeline.length + 1}',
                          order: project.timeline.length,
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.timeline, size: 16),
                label: const Text('Add Event'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: project.timeline.length,
            onReorder: (oldIndex, newIndex) {
              if (newIndex > oldIndex) newIndex--;
              final list = List<WritingTimelineEvent>.from(project.timeline);
              final moved = list.removeAt(oldIndex);
              list.insert(newIndex, moved);
              onChanged(
                project.copyWith(
                  timeline: [
                    for (var i = 0; i < list.length; i++)
                      WritingTimelineEvent(
                        id: list[i].id,
                        title: list[i].title,
                        timeLabel: list[i].timeLabel,
                        track: list[i].track,
                        summary: list[i].summary,
                        linkedSceneId: list[i].linkedSceneId,
                        order: i,
                      ),
                  ],
                ),
              );
            },
            itemBuilder: (_, i) {
              final ev = project.timeline[i];
              return Card(
                key: ValueKey(ev.id),
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 120,
                            child: TextFormField(
                              key: ValueKey('${ev.id}_lbl'),
                              initialValue: ev.timeLabel,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Date / Time',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _replaceTimeline(
                                WritingTimelineEvent(
                                  id: ev.id,
                                  title: ev.title,
                                  timeLabel: v,
                                  track: ev.track,
                                  summary: ev.summary,
                                  linkedSceneId: ev.linkedSceneId,
                                  order: ev.order,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 120,
                            child: TextFormField(
                              key: ValueKey('${ev.id}_trk'),
                              initialValue: ev.track,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Plot Track',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _replaceTimeline(
                                WritingTimelineEvent(
                                  id: ev.id,
                                  title: ev.title,
                                  timeLabel: ev.timeLabel,
                                  track: v,
                                  summary: ev.summary,
                                  linkedSceneId: ev.linkedSceneId,
                                  order: ev.order,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              key: ValueKey('${ev.id}_t'),
                              initialValue: ev.title,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Event',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _replaceTimeline(
                                WritingTimelineEvent(
                                  id: ev.id,
                                  title: v,
                                  timeLabel: ev.timeLabel,
                                  track: ev.track,
                                  summary: ev.summary,
                                  linkedSceneId: ev.linkedSceneId,
                                  order: ev.order,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 17),
                            onPressed: () => onChanged(
                              project.copyWith(
                                timeline: project.timeline
                                    .where((t) => t.id != ev.id)
                                    .toList(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 18),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        key: ValueKey('${ev.id}_s'),
                        initialValue: ev.summary,
                        style: const TextStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'What happens & character impact',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => _replaceTimeline(
                          WritingTimelineEvent(
                            id: ev.id,
                            title: ev.title,
                            timeLabel: ev.timeLabel,
                            track: ev.track,
                            summary: v,
                            linkedSceneId: ev.linkedSceneId,
                            order: ev.order,
                          ),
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
  }

  void _replaceWorld(WritingWorldEntry updated) {
    onChanged(
      project.copyWith(
        worldbuilding: [
          for (final w in project.worldbuilding)
            w.id == updated.id ? updated : w,
        ],
      ),
    );
  }

  void _replaceResearch(WritingResearchItem updated) {
    onChanged(
      project.copyWith(
        research: [
          for (final r in project.research) r.id == updated.id ? updated : r,
        ],
      ),
    );
  }

  void _replaceTimeline(WritingTimelineEvent updated) {
    onChanged(
      project.copyWith(
        timeline: [
          for (final t in project.timeline) t.id == updated.id ? updated : t,
        ],
      ),
    );
  }
}

/// Snapshots, Line Diffs, Revision Marks, Scene Numbering & Local-First Change Log.
class WritingRevisionsAndSnapshotsSection extends StatefulWidget {
  const WritingRevisionsAndSnapshotsSection({
    super.key,
    required this.project,
    required this.activeScene,
    required this.onChanged,
    required this.onRestoreSnapshot,
  });

  final WritingProject project;
  final WritingScene? activeScene;
  final ValueChanged<WritingProject> onChanged;
  final void Function(String sceneId, SceneSnapshot snapshot) onRestoreSnapshot;

  @override
  State<WritingRevisionsAndSnapshotsSection> createState() =>
      _WritingRevisionsAndSnapshotsSectionState();
}

class _WritingRevisionsAndSnapshotsSectionState
    extends State<WritingRevisionsAndSnapshotsSection> {
  String? _selectedSnapshotId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scene = widget.activeScene ??
        (widget.project.scenes.isNotEmpty ? widget.project.scenes.first : null);
    final snapshots = scene?.snapshots ?? const [];
    final selected = snapshots.where((s) => s.id == _selectedSnapshotId).firstOrNull ??
        (snapshots.isNotEmpty ? snapshots.last : null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: theme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WriterDuet-Style Revision Marks & Scene Numbering (Local-First)',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'All revision marks, scene numbers, and change attribution logs are stored locally inside the project bundle.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-number scenes in Script & Exports'),
                  value: widget.project.autoNumberScenes,
                  onChanged: (v) => widget.onChanged(
                    widget.project.copyWith(autoNumberScenes: v),
                  ),
                ),
                if (scene != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text('Active scene revision color: '),
                      const SizedBox(width: 8),
                      DropdownButton<RevisionColor>(
                        value: scene.revisionColor,
                        items: [
                          for (final c in RevisionColor.values)
                            DropdownMenuItem(
                              value: c,
                              child: Row(
                                children: [
                                  Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: Color(c.argb),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: theme.dividerColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(c.label),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (c) {
                          if (c == null) return;
                          final updatedScenes = [
                            for (final s in widget.project.scenes)
                              s.id == scene.id
                                  ? s.copyWith(revisionColor: c)
                                  : s,
                          ];
                          final change = LocalRevisionChange(
                            changeId: 'chg_${nanoid(8)}',
                            sceneId: scene.id,
                            actorId: 'local_author',
                            authorName: widget.project.author,
                            timestampIso: DateTime.now().toIso8601String(),
                            revisionColor: c,
                            summary:
                                'Marked "${scene.title}" as ${c.label}',
                          );
                          widget.onChanged(
                            widget.project.copyWith(
                              scenes: updatedScenes,
                              revisionLog: [change, ...widget.project.revisionLog],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (scene != null) ...[
          Row(
            children: [
              Text(
                'Snapshots for "${scene.title}" (${snapshots.length})',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {
                  final snap = SceneSnapshot(
                    id: 'snap_${nanoid(6)}',
                    sceneId: scene.id,
                    label:
                        'Snapshot #${snapshots.length + 1} (${scene.revisionColor.label})',
                    createdAtIso: DateTime.now().toIso8601String(),
                    contentText: scene.bodyText,
                    wordCount: scene.wordCount,
                    revisionColor: scene.revisionColor,
                  );
                  final updatedScenes = [
                    for (final s in widget.project.scenes)
                      s.id == scene.id
                          ? s.copyWith(snapshots: [...s.snapshots, snap])
                          : s,
                  ];
                  widget.onChanged(
                    widget.project.copyWith(scenes: updatedScenes),
                  );
                  setState(() => _selectedSnapshotId = snap.id);
                },
                icon: const Icon(Icons.camera_alt_outlined, size: 16),
                label: const Text('Take Snapshot'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (snapshots.isEmpty)
            Text(
              'No snapshots saved for this scene yet.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            )
          else ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final snap in snapshots)
                  ChoiceChip(
                    label: Text('${snap.label} (${snap.wordCount}w)'),
                    selected: selected?.id == snap.id,
                    onSelected: (_) =>
                        setState(() => _selectedSnapshotId = snap.id),
                  ),
              ],
            ),
            if (selected != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Diff vs Current (${selected.createdAtIso.split('T').first})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () =>
                        widget.onRestoreSnapshot(scene.id, selected),
                    icon: const Icon(Icons.restore, size: 15),
                    label: const Text('Restore This Version'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in computeLineDiff(
                      selected.contentText,
                      scene.bodyText,
                    ))
                      Text(
                        '${line.prefix} ${line.text}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: line.prefix == '+'
                              ? const Color(0xFF1B7A43)
                              : line.prefix == '-'
                                  ? const Color(0xFFC43838)
                                  : theme.colorScheme.onSurface,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
        if (widget.project.revisionLog.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Local Revision Attribution Log',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final log in widget.project.revisionLog.take(20))
            ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 6,
                backgroundColor: Color(log.revisionColor.argb),
              ),
              title: Text(log.summary, style: const TextStyle(fontSize: 12.5)),
              subtitle: Text(
                '${log.authorName} (${log.actorId}) · ${log.timestampIso}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
        ],
      ],
    );
  }
}
