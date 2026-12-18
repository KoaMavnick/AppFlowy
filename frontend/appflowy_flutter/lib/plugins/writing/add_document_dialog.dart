import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

IconData iconForProjectDocumentType(ProjectDocumentType type) {
  return switch (type) {
    ProjectDocumentType.screenplay => Icons.movie_creation_outlined,
    ProjectDocumentType.novel => Icons.menu_book_outlined,
    ProjectDocumentType.comicBook => Icons.view_quilt_outlined,
    ProjectDocumentType.audioplay => Icons.mic_none_outlined,
    ProjectDocumentType.stageplay => Icons.theater_comedy_outlined,
    ProjectDocumentType.character => Icons.person_outline_rounded,
    ProjectDocumentType.location => Icons.place_outlined,
    ProjectDocumentType.world => Icons.public_outlined,
    ProjectDocumentType.outline => Icons.format_list_bulleted_rounded,
    ProjectDocumentType.beatSheet => Icons.view_column_outlined,
    ProjectDocumentType.indexCardsBoard => Icons.dashboard_outlined,
    ProjectDocumentType.researchNotes => Icons.biotech_outlined,
    ProjectDocumentType.timeline => Icons.timeline_rounded,
    ProjectDocumentType.whiteboard => Icons.draw_outlined,
    ProjectDocumentType.genericNote => Icons.description_outlined,
  };
}

/// "+ Add document" picker modeled on a clean two-pane dialog on desktop
/// and a full-screen two-step flow on narrow Android screens (Items 10, 11, 12, 41).
Future<ProjectDocument?> showAddProjectDocumentDialog(
  BuildContext context, {
  String initialFolderId = '',
  List<ProjectFolder> folders = const [],
}) {
  final isCompact = MediaQuery.of(context).size.width < 640;
  if (isCompact) {
    return Navigator.of(context).push<ProjectDocument>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _AddProjectDocumentView(
          initialFolderId: initialFolderId,
          folders: folders,
          isFullScreenMobile: true,
        ),
      ),
    );
  }
  return showDialog<ProjectDocument>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800, maxHeight: 560),
        child: _AddProjectDocumentView(
          initialFolderId: initialFolderId,
          folders: folders,
          isFullScreenMobile: false,
        ),
      ),
    ),
  );
}

class _AddProjectDocumentView extends StatefulWidget {
  const _AddProjectDocumentView({
    required this.initialFolderId,
    required this.folders,
    required this.isFullScreenMobile,
  });

  final String initialFolderId;
  final List<ProjectFolder> folders;
  final bool isFullScreenMobile;

  @override
  State<_AddProjectDocumentView> createState() =>
      _AddProjectDocumentViewState();
}

class _AddProjectDocumentViewState extends State<_AddProjectDocumentView> {
  ProjectDocumentType _selected = ProjectDocumentType.screenplay;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _episodeCtrl = TextEditingController(text: 'Episode 1');
  bool _splitIntoEpisodes = false;
  bool _useInWorldCalendar = true;
  late String _folderId = widget.initialFolderId;
  String _beatTemplate = 'Three-Act Structure';
  int _mobileStep = 0; // 0 = pick type, 1 = details

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = _selected.defaultName;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _episodeCtrl.dispose();
    super.dispose();
  }

  void _selectType(ProjectDocumentType type) {
    final prevDefault = _selected.defaultName;
    setState(() {
      _selected = type;
      if (_nameCtrl.text.trim().isEmpty || _nameCtrl.text.trim() == prevDefault) {
        _nameCtrl.text = type.defaultName;
      }
      if (widget.isFullScreenMobile) {
        _mobileStep = 1;
      }
    });
  }

  ProjectDocument _buildDocument() {
    final id = 'doc_${nanoid(10)}';
    final name = _nameCtrl.text.trim().isEmpty
        ? _selected.defaultName
        : _nameCtrl.text.trim();

    List<ScreenplayBlockLine> starterLines = const [];
    String starterContent = '';
    CharacterProfileDetail? charDetail;
    LocationProfileDetail? locDetail;
    WorldProfileDetail? worldDetail;
    List<StoryTimelineItem> timelineItems = const [];

    switch (_selected) {
      case ProjectDocumentType.screenplay:
        starterLines = [
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.scene,
            text: 'INT. OPENING LOCATION - DAY',
            sceneNumber: '1',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.action,
            text: 'Establish the setting and protagonist.',
          ),
        ];
        starterContent = starterLines.map((l) => l.text).join('\n\n');
        break;
      case ProjectDocumentType.comicBook:
        starterLines = [
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.outline,
            text: 'PAGE 1 (FIVE PANELS)',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.shot,
            text: 'PANEL 1: Wide establishing shot.',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.note,
            text: 'CAPTION: Setting the scene.',
          ),
        ];
        starterContent = starterLines.map((l) => l.text).join('\n\n');
        break;
      case ProjectDocumentType.audioplay:
        starterLines = [
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.scene,
            text: 'SCENE 1 - STUDIO ROOM AMBIENCE',
            sceneNumber: '1',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.shot,
            text: 'SFX: Rain against a glass window.',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.character,
            text: 'NARRATOR',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.dialogue,
            text: 'Listen closely before the tape ends.',
          ),
        ];
        starterContent = starterLines.map((l) => l.text).join('\n\n');
        break;
      case ProjectDocumentType.stageplay:
        starterLines = [
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.newAct,
            text: 'ACT I',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.scene,
            text: 'SCENE 1 — A dimly lit parlor.',
            sceneNumber: '1',
          ),
          ScreenplayBlockLine(
            id: 'ln_${nanoid(6)}',
            type: ScreenplayElementType.action,
            text: 'Stage lights rise slowly on an empty wooden chair.',
          ),
        ];
        starterContent = starterLines.map((l) => l.text).join('\n\n');
        break;
      case ProjectDocumentType.novel:
        starterContent = 'Begin your chapter here...';
        break;
      case ProjectDocumentType.character:
        charDetail = const CharacterProfileDetail();
        break;
      case ProjectDocumentType.location:
        locDetail = const LocationProfileDetail();
        break;
      case ProjectDocumentType.world:
        worldDetail = WorldProfileDetail.starter();
        break;
      case ProjectDocumentType.beatSheet:
        starterContent = StoryStructureTemplates.build(_beatTemplate)
            .map((b) => '${b.act}: ${b.title} — ${b.summary}')
            .join('\n\n');
        break;
      case ProjectDocumentType.timeline:
        timelineItems = [
          StoryTimelineItem(
            id: 'tl_${nanoid(6)}',
            title: 'Opening Incident',
            summary: 'Key story turning point.',
          ),
        ];
        break;
      default:
        starterContent = '';
    }

    return ProjectDocument(
      id: id,
      type: _selected,
      name: name,
      folderId: _folderId,
      splitIntoEpisodes: _selected == ProjectDocumentType.screenplay && _splitIntoEpisodes,
      episodeLabel: _splitIntoEpisodes ? _episodeCtrl.text.trim() : '',
      contentText: starterContent,
      screenplayLines: starterLines,
      characterDetail: charDetail,
      locationDetail: locDetail,
      worldDetail: worldDetail,
      storyTimelineItems: timelineItems,
      useInWorldCalendar: _useInWorldCalendar,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
  }

  Widget _buildLeftGrid(BuildContext context) {
    final theme = Theme.of(context);
    final q = _searchCtrl.text.trim().toLowerCase();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search, size: 18),
              hintText: 'Filter document types...',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              for (final cat in ProjectDocumentCategory.values) ...[
                Builder(
                  builder: (_) {
                    final items = ProjectDocumentType.values
                        .where((t) => t.category == cat)
                        .where(
                          (t) =>
                              q.isEmpty ||
                              t.label.toLowerCase().contains(q) ||
                              t.description.toLowerCase().contains(q),
                        )
                        .toList();
                    if (items.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 8),
                          child: Text(
                            cat.label.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final type in items)
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _selectType(type),
                                child: Container(
                                  width: widget.isFullScreenMobile ? 148 : 138,
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    color: _selected == type
                                        ? theme.colorScheme.surfaceContainerHighest
                                            .withValues(alpha: 0.45)
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: _selected == type
                                          ? theme.colorScheme.primary
                                          : theme.dividerColor
                                              .withValues(alpha: 0.45),
                                      width: _selected == type ? 1.25 : 0.8,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        iconForProjectDocumentType(type),
                                        size: 19,
                                        color: _selected == type
                                            ? theme.colorScheme.primary
                                            : theme.colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(height: 7),
                                      Text(
                                        type.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      if (type.isScreenplayPreset)
                                        Text(
                                          'Preset format',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: theme.hintColor,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightDetails(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  iconForProjectDocumentType(_selected),
                  size: 22,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selected.label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _selected.category.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _selected.description,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_selected.isScreenplayPreset) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.45),
              ),
              child: const Text(
                'Scope note: Implemented as a dedicated formatting preset on the screenplay engine with its own element labels and layout.',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Document name',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          if (widget.folders.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              value: _folderId,
              decoration: const InputDecoration(
                labelText: 'Folder',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('Project Root')),
                for (final f in widget.folders)
                  DropdownMenuItem(value: f.id, child: Text(f.name)),
              ],
              onChanged: (v) => setState(() => _folderId = v ?? ''),
            ),
            const SizedBox(height: 12),
          ],
          if (_selected == ProjectDocumentType.screenplay) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _splitIntoEpisodes,
              onChanged: (v) =>
                  setState(() => _splitIntoEpisodes = v ?? false),
              title: const Text(
                'Split into episodes',
                style: TextStyle(fontSize: 13.5),
              ),
              subtitle: const Text(
                'Organize episodic scripts by episode number/title.',
                style: TextStyle(fontSize: 11.5),
              ),
            ),
            if (_splitIntoEpisodes)
              TextField(
                controller: _episodeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Initial episode label',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
          ],
          if (_selected == ProjectDocumentType.beatSheet)
            DropdownButtonFormField<String>(
              value: _beatTemplate,
              decoration: const InputDecoration(
                labelText: 'Story structure template',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final n in StoryStructureTemplates.names)
                  DropdownMenuItem(value: n, child: Text(n)),
              ],
              onChanged: (v) =>
                  setState(() => _beatTemplate = v ?? 'Three-Act Structure'),
            ),
          if (_selected == ProjectDocumentType.timeline)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _useInWorldCalendar,
              onChanged: (v) => setState(() => _useInWorldCalendar = v),
              title: const Text(
                'Enable in-world fictional dates',
                style: TextStyle(fontSize: 13.5),
              ),
            ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (widget.isFullScreenMobile)
                TextButton(
                  onPressed: () => setState(() => _mobileStep = 0),
                  child: const Text('Back'),
                )
              else
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(_buildDocument()),
                child: const Text('Create'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.isFullScreenMobile) {
      return Scaffold(
        appBar: AppBar(
          title: Text(_mobileStep == 0 ? 'Add Document' : _selected.label),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: _mobileStep == 0
            ? _buildLeftGrid(context)
            : _buildRightDetails(context),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
          child: Row(
            children: [
              const Text(
                'Add Document to Project',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              Expanded(flex: 6, child: _buildLeftGrid(context)),
              VerticalDivider(
                width: 1,
                color: theme.dividerColor.withValues(alpha: 0.6),
              ),
              Expanded(flex: 4, child: _buildRightDetails(context)),
            ],
          ),
        ),
      ],
    );
  }
}
