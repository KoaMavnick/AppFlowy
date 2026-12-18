import 'dart:async';

import 'package:appflowy/plugins/writing/add_document_dialog.dart';
import 'package:appflowy/plugins/writing/novel_studio_editor.dart';
import 'package:appflowy/plugins/writing/screenplay_studio_editor.dart';
import 'package:appflowy/plugins/writing/story_timeline_view.dart';
import 'package:appflowy/plugins/writing/world_docs_and_mentions.dart';
import 'package:appflowy/plugins/writing/writing_goals_panel.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_sections.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

class WritingProjectBlockComponentBuilder extends BlockComponentBuilder {
  WritingProjectBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return WritingProjectBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) => actionBuilder(
        blockComponentContext,
        state,
      ),
    );
  }
}

class WritingProjectBlockWidget extends BlockComponentStatefulWidget {
  const WritingProjectBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<WritingProjectBlockWidget> createState() =>
      _WritingProjectBlockWidgetState();
}

class _WritingProjectBlockWidgetState extends State<WritingProjectBlockWidget> {
  String get _projectId =>
      widget.node.attributes[WritingProjectBlockKeys.projectId] as String? ??
      '';
  String get _initialSection =>
      widget.node.attributes[WritingProjectBlockKeys.section] as String? ??
      'overview';

  late String _activeTab;
  String? _selectedSceneId;
  String _selectedDocId = '';
  bool _loading = true;
  WritingProject? _project;

  final TextEditingController _sceneTitleCtrl = TextEditingController();
  final TextEditingController _sceneChapterCtrl = TextEditingController();
  final TextEditingController _sceneSynopsisCtrl = TextEditingController();
  final TextEditingController _sceneBodyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _activeTab = _initialSection;
    WritingProjectStore.instance.projectsNotifier.addListener(_onStoreChanged);
    WritingProjectStore.instance.activeDocNotifier
        .addListener(_onFocusedDocChanged);
    _loadProject();
  }

  @override
  void dispose() {
    WritingProjectStore.instance.projectsNotifier
        .removeListener(_onStoreChanged);
    WritingProjectStore.instance.activeDocNotifier
        .removeListener(_onFocusedDocChanged);
    _sceneTitleCtrl.dispose();
    _sceneChapterCtrl.dispose();
    _sceneSynopsisCtrl.dispose();
    _sceneBodyCtrl.dispose();
    super.dispose();
  }

  void _onFocusedDocChanged() {
    final val = WritingProjectStore.instance.activeDocNotifier.value;
    if (val == null || val.projectId != _projectId || !mounted) return;
    setState(() {
      _selectedDocId = val.docId;
      _activeTab = 'doc_studio';
    });
  }

  Future<void> _loadProject() async {
    final p = await WritingProjectStore.instance.getById(_projectId);
    if (!mounted) return;
    setState(() {
      _project = p;
      _loading = false;
      if (p != null && p.scenes.isNotEmpty) {
        _selectScene(p.scenes.first, p);
      }
    });
  }

  void _onStoreChanged() {
    final latest = WritingProjectStore.instance.projectsNotifier.value[_projectId];
    if (latest == null || !mounted) return;
    setState(() {
      _project = latest;
    });
  }

  void _selectScene(WritingScene scene, [WritingProject? p]) {
    _selectedSceneId = scene.id;
    _sceneTitleCtrl.text = scene.title;
    _sceneChapterCtrl.text = scene.chapterTitle;
    _sceneSynopsisCtrl.text = scene.synopsis;
    if (_sceneBodyCtrl.text != scene.bodyText) {
      _sceneBodyCtrl.text = scene.bodyText;
    }
  }

  WritingScene? get _activeScene {
    final p = _project;
    if (p == null || p.scenes.isEmpty) return null;
    for (final s in p.scenes) {
      if (s.id == _selectedSceneId) return s;
    }
    return p.scenes.first;
  }

  Future<void> _saveProject(WritingProject next) async {
    final prev = _project;
    final updated = prev != null
        ? WritingProjectStore.instance.applyWordProgress(
            next,
            oldTotalWords: prev.totalWords,
            newTotalWords: next.totalWords,
          )
        : next;
    setState(() => _project = updated);
    await WritingProjectStore.instance.save(updated);
  }

  List<(String, String, IconData)> _tabsFor(WritingProject p) {
    if (p.type == WritingProjectType.screenplay) {
      return const [
        ('overview', 'Overview', Icons.dashboard_outlined),
        ('script', 'Script', Icons.movie_creation_outlined),
        ('doc_studio', 'Documents', Icons.folder_copy_outlined),
        ('outline', 'Outline & Beats', Icons.view_kanban_outlined),
        ('characters', 'Characters', Icons.people_outline),
        ('locations', 'Locations', Icons.place_outlined),
        ('goals', 'Goals & Stats', Icons.flag_outlined),
        ('notes', 'Notes', Icons.notes_outlined),
        ('revisions', 'Snapshots & Export', Icons.history_edu_outlined),
      ];
    }
    return const [
      ('overview', 'Overview', Icons.dashboard_outlined),
      ('manuscript', 'Manuscript', Icons.menu_book_outlined),
      ('doc_studio', 'Documents', Icons.folder_copy_outlined),
      ('outline', 'Outline', Icons.view_kanban_outlined),
      ('characters', 'Characters', Icons.people_outline),
      ('locations', 'Locations', Icons.place_outlined),
      ('worldbuilding', 'Worldbuilding', Icons.public_outlined),
      ('research', 'Research', Icons.science_outlined),
      ('timeline', 'Timeline', Icons.timeline_outlined),
      ('goals', 'Goals & Stats', Icons.flag_outlined),
      ('notes', 'Notes', Icons.notes_outlined),
      ('revisions', 'Snapshots & Export', Icons.history_edu_outlined),
    ];
  }

  Future<void> _showMobileSectionSheet(
    BuildContext context,
    List<(String, String, IconData)> sections,
    String activeTab,
  ) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (key, label, icon) in sections)
              ListTile(
                leading: Icon(icon, size: 19),
                title: Text(label),
                trailing: key == activeTab
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(key),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _activeTab = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final p = _project;
    if (p == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Writing project data not found locally. Create or import a project from the New menu.',
          style: TextStyle(fontSize: 13.5, color: theme.hintColor),
        ),
      );
    }

    final sections = _tabsFor(p);
    final activeSection =
        sections.any((t) => t.$1 == _activeTab) ? _activeTab : sections.first.$1;

    return Container(
      height: 760,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCompactNotionHeader(context, p, sections, activeSection),
          Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.45)),
          Expanded(child: _buildBody(context, p, activeSection)),
        ],
      ),
    );
  }

  Widget _buildCompactNotionHeader(
    BuildContext context,
    WritingProject p,
    List<(String, String, IconData)> sections,
    String activeKey,
  ) {
    final theme = Theme.of(context);
    final current = sections.firstWhere(
      (s) => s.$1 == activeKey,
      orElse: () => sections.first,
    );
    final progress = p.wordGoal > 0
        ? (p.totalWords / p.wordGoal).clamp(0.0, 1.0)
        : 0.0;

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Text(p.type.emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${p.totalWords} / ${p.wordGoal} words · ~${p.estimatedPages} pp (${(progress * 100).round()}%) · ${p.currentStreak}d streak',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isNarrow)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () =>
                      _showMobileSectionSheet(ctx, sections, activeKey),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(current.$3, size: 15),
                        const SizedBox(width: 6),
                        Text(
                          current.$2,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.keyboard_arrow_down, size: 16),
                      ],
                    ),
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: 'Switch project section',
                  onSelected: (key) => setState(() => _activeTab = key),
                  itemBuilder: (_) => [
                    for (final (key, label, icon) in sections)
                      PopupMenuItem(
                        value: key,
                        child: Row(
                          children: [
                            Icon(icon, size: 16),
                            const SizedBox(width: 10),
                            Expanded(child: Text(label)),
                            if (key == activeKey)
                              Icon(
                                Icons.check,
                                size: 15,
                                color: theme.colorScheme.primary,
                              ),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(current.$3, size: 15),
                        const SizedBox(width: 6),
                        Text(
                          current.$2,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.keyboard_arrow_down, size: 16),
                      ],
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                tooltip: 'Project actions',
                icon: const Icon(Icons.more_horiz, size: 20),
                onSelected: (action) {
                  if (action == 'add_doc') {
                    _addDocumentViaPicker(context, p);
                  } else if (action == 'focus') {
                    _openFocusMode(context, p);
                  } else if (action.startsWith('export:')) {
                    _handleExport(
                      context,
                      p,
                      action.substring('export:'.length),
                    );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'add_doc',
                    child: Row(
                      children: [
                        Icon(Icons.add, size: 16),
                        SizedBox(width: 10),
                        Text('Add document...'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'focus',
                    child: Row(
                      children: [
                        Icon(Icons.fullscreen_rounded, size: 16),
                        SizedBox(width: 10),
                        Text('Focus Mode'),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'export:pdf',
                    child: Text('Compile to PDF (.pdf)'),
                  ),
                  const PopupMenuItem(
                    value: 'export:docx',
                    child: Text('Compile to Word (.docx)'),
                  ),
                  const PopupMenuItem(
                    value: 'export:md',
                    child: Text('Compile to Markdown (.md)'),
                  ),
                  if (p.type == WritingProjectType.screenplay)
                    const PopupMenuItem(
                      value: 'export:fountain',
                      child: Text('Export Fountain (.fountain)'),
                    ),
                  const PopupMenuItem(
                    value: 'export:zip',
                    child: Text('Export Zip Bundle (.notelyproj.zip)'),
                  ),
                  const PopupMenuItem(
                    value: 'export:bundle',
                    child: Text('Export JSON Bundle (.notelyproj.json)'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, WritingProject p, String tab) {
    switch (tab) {
      case 'overview':
        return _buildOverview(context, p);
      case 'script':
        final scriptDoc = p.activeDocuments.firstWhere(
          (d) =>
              d.type == ProjectDocumentType.screenplay ||
              d.type.isScreenplayPreset,
          orElse: () => p.activeDocuments.isNotEmpty
              ? p.activeDocuments.first
              : const ProjectDocument(
                  id: 'script_fallback',
                  type: ProjectDocumentType.screenplay,
                  name: 'Main Script',
                ),
        );
        return ScreenplayStudioEditor(
          project: p,
          document: scriptDoc,
          onSaveProject: _saveProject,
          onSelectDocument: (docId) => setState(() {
            _selectedDocId = docId;
            _activeTab = 'doc_studio';
          }),
          onAddDocument: () => _addDocumentViaPicker(context, p),
        );
      case 'manuscript':
        return NovelStudioEditor(
          project: p,
          selectedDocId: _selectedDocId,
          onSaveProject: _saveProject,
          onSelectDocument: (docId) => setState(() => _selectedDocId = docId),
        );
      case 'doc_studio':
        return _buildDocumentStudioRouter(context, p);
      case 'goals':
        return WritingGoalsPanel(
          project: p,
          activeDocument: p.activeDocuments
              .where((d) => d.id == _selectedDocId)
              .firstOrNull,
          onUpdateProject: _saveProject,
        );
      case 'outline':
        return WritingOutlineSection(project: p, onChanged: _saveProject);
      case 'characters':
        return WritingCharactersSection(
          project: p,
          onChanged: _saveProject,
          onJumpToScene: (sceneId) {
            final match = p.scenes.where((s) => s.id == sceneId).firstOrNull;
            if (match != null) {
              _selectScene(match, p);
            }
            setState(() {
              _activeTab = p.type == WritingProjectType.screenplay
                  ? 'script'
                  : 'manuscript';
            });
          },
        );
      case 'locations':
        return WritingLocationsSection(project: p, onChanged: _saveProject);
      case 'worldbuilding':
      case 'research':
        return WritingWorldResearchTimelineSection(
          mode: tab,
          project: p,
          onChanged: _saveProject,
        );
      case 'timeline':
        return StoryTimelineView(
          project: p,
          onSaveProject: _saveProject,
          onOpenDocument: (docId) => setState(() {
            _selectedDocId = docId;
            _activeTab = 'doc_studio';
          }),
        );
      case 'revisions':
        return WritingRevisionsAndSnapshotsSection(
          project: p,
          activeScene: _activeScene,
          onChanged: _saveProject,
          onRestoreSnapshot: (sceneId, snapshot) {
            final updatedScenes = [
              for (final s in p.scenes)
                s.id == sceneId ? s.copyWith(bodyText: snapshot.contentText) : s,
            ];
            _sceneBodyCtrl.text = snapshot.contentText;
            _saveProject(p.copyWith(scenes: updatedScenes));
            showMessageToast('Restored snapshot: ${snapshot.label}');
          },
        );
      case 'notes':
      default:
        return Padding(
          padding: const EdgeInsets.all(16),
          child: TextFormField(
            key: ValueKey('${p.id}_notes'),
            initialValue: p.notesText,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(
              labelText: 'Project Scratchpad & Notes',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => _saveProject(p.copyWith(notesText: v)),
          ),
        );
    }
  }

  Widget _buildOverview(BuildContext context, WritingProject p) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      children: [
        Text(
          p.type.label,
          style: TextStyle(
            fontSize: 12,
            color: theme.hintColor,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${p.activeDocuments.length} docs · ${p.totalWords} words · ~${p.estimatedPages} pages · ${p.characters.length} characters · ${p.beats.length} beats · ${p.bestStreak}d best streak',
          style: TextStyle(fontSize: 12.5, color: theme.hintColor),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.35)),
        _notionPropertyRow(
          theme,
          icon: Icons.title,
          label: 'Title',
          child: TextFormField(
            key: ValueKey('${p.id}_title'),
            initialValue: p.title,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(title: v)),
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.person_outline,
          label: 'Author',
          child: TextFormField(
            key: ValueKey('${p.id}_author'),
            initialValue: p.author,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(author: v)),
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.category_outlined,
          label: 'Genre',
          child: TextFormField(
            key: ValueKey('${p.id}_genre'),
            initialValue: p.genre,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(genre: v)),
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.flag_outlined,
          label: 'Status',
          child: TextFormField(
            key: ValueKey('${p.id}_status'),
            initialValue: p.status,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(status: v)),
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.track_changes_outlined,
          label: 'Project Goal',
          child: TextFormField(
            key: ValueKey('${p.id}_wgoal'),
            initialValue: '${p.wordGoal}',
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              suffixText: 'words',
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) {
              final val = int.tryParse(v);
              if (val != null && val > 0) {
                _saveProject(p.copyWith(wordGoal: val));
              }
            },
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.today_outlined,
          label: 'Daily Goal',
          child: TextFormField(
            key: ValueKey('${p.id}_dgoal'),
            initialValue: '${p.dailyGoal}',
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              suffixText: 'words/day',
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) {
              final val = int.tryParse(v);
              if (val != null && val > 0) {
                _saveProject(p.copyWith(dailyGoal: val));
              }
            },
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.short_text_rounded,
          label: 'Logline',
          child: TextFormField(
            key: ValueKey('${p.id}_logline'),
            initialValue: p.logline,
            maxLines: 2,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: 'One-sentence premise...',
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(logline: v)),
          ),
        ),
        _notionPropertyRow(
          theme,
          icon: Icons.subject_rounded,
          label: 'Synopsis',
          alignTop: true,
          child: TextFormField(
            key: ValueKey('${p.id}_synopsis'),
            initialValue: p.synopsis,
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: 'Write full synopsis or treatment...',
              contentPadding: EdgeInsets.symmetric(vertical: 6),
            ),
            onChanged: (v) => _saveProject(p.copyWith(synopsis: v)),
          ),
        ),
      ],
    );
  }

  Widget _notionPropertyRow(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required Widget child,
    bool alignTop = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.2)),
        ),
      ),
      child: Row(
        crossAxisAlignment:
            alignTop ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 132,
            child: Padding(
              padding: EdgeInsets.only(top: alignTop ? 8 : 0),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: theme.hintColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: theme.hintColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  void _updateActiveScene(WritingProject p, WritingScene updated) {
    final next = p.copyWith(
      scenes: [
        for (final s in p.scenes) s.id == updated.id ? updated : s,
      ],
    );
    _saveProject(next);
  }

  Future<void> _openFocusMode(BuildContext context, WritingProject p) async {
    final active = _activeScene;
    if (active == null) return;
    final focusCtrl = TextEditingController(text: active.bodyText);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text('${p.title} — ${active.title} (Focus Mode)'),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: StatefulBuilder(
                    builder: (_, __) => Text(
                      '${countWords(focusCtrl.text)} words',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_fullscreen),
                label: const Text('Exit Focus'),
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: TextField(
                  controller: focusCtrl,
                  autofocus: true,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: TextStyle(
                    fontFamily: p.type == WritingProjectType.screenplay
                        ? 'Courier New'
                        : 'Georgia',
                    fontSize: 16,
                    height: 1.7,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Distraction-free writing...',
                  ),
                  onChanged: (v) {
                    _sceneBodyCtrl.text = v;
                    _updateActiveScene(p, active.copyWith(bodyText: v));
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleExport(
    BuildContext context,
    WritingProject p,
    String format,
  ) async {
    final slug =
        p.title.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_').toLowerCase();
    String? savedPath;
    if (format == 'pdf') {
      final bytes = await WritingExportService.exportPdfBytes(p);
      savedPath = await WritingProjectStore.instance.saveBytesToFile(
        bytes: bytes,
        dialogTitle: 'Export PDF',
        fileName: '$slug.pdf',
      );
    } else if (format == 'docx') {
      final bytes = WritingExportService.exportDocxBytes(p);
      savedPath = await WritingProjectStore.instance.saveBytesToFile(
        bytes: bytes,
        dialogTitle: 'Export DOCX',
        fileName: '$slug.docx',
      );
    } else if (format == 'md') {
      savedPath = await WritingProjectStore.instance.saveTextToFile(
        content: WritingExportService.exportMarkdown(p),
        dialogTitle: 'Export Markdown',
        fileName: '$slug.md',
      );
    } else if (format == 'fountain') {
      savedPath = await WritingProjectStore.instance.saveTextToFile(
        content: WritingExportService.exportFountain(p),
        dialogTitle: 'Export Fountain Screenplay',
        fileName: '$slug.fountain',
      );
    } else if (format == 'bundle') {
      savedPath = await WritingProjectStore.instance.exportProjectBundleFile(p);
    } else if (format == 'zip') {
      savedPath = await WritingProjectStore.instance.exportProjectZipFile(p);
    }

    if (savedPath != null && mounted) {
      showMessageToast('Exported to $savedPath');
    }
  }

  Future<void> _addDocumentViaPicker(
    BuildContext context,
    WritingProject p,
  ) async {
    final created = await showAddProjectDocumentDialog(
      context,
      folders: p.folders,
    );
    if (created == null) return;
    final next = p.copyWith(
      documents: [...p.documents, created.copyWith(order: p.documents.length)],
    );
    await _saveProject(next);
    if (mounted) {
      setState(() {
        _selectedDocId = created.id;
        _activeTab = 'doc_studio';
      });
    }
  }

  Widget _buildDocumentStudioRouter(BuildContext context, WritingProject p) {
    final docs = p.activeDocuments;
    if (docs.isEmpty) {
      return Center(
        child: FilledButton.icon(
          onPressed: () => _addDocumentViaPicker(context, p),
          icon: const Icon(Icons.add),
          label: const Text('Add First Document'),
        ),
      );
    }
    final active = docs.firstWhere(
      (d) => d.id == _selectedDocId,
      orElse: () => docs.first,
    );
    if (active.type == ProjectDocumentType.screenplay ||
        active.type.isScreenplayPreset) {
      return ScreenplayStudioEditor(
        project: p,
        document: active,
        onSaveProject: _saveProject,
        onSelectDocument: (docId) => setState(() => _selectedDocId = docId),
        onAddDocument: () => _addDocumentViaPicker(context, p),
      );
    }
    if (active.type == ProjectDocumentType.novel) {
      return NovelStudioEditor(
        project: p,
        selectedDocId: active.id,
        onSaveProject: _saveProject,
        onSelectDocument: (docId) => setState(() => _selectedDocId = docId),
      );
    }
    if (active.type == ProjectDocumentType.character) {
      return CharacterDocEditor(
        project: p,
        document: active,
        onSaveProject: _saveProject,
        onOpenDocument: (docId) => setState(() => _selectedDocId = docId),
      );
    }
    if (active.type == ProjectDocumentType.location) {
      return LocationDocEditor(
        project: p,
        document: active,
        onSaveProject: _saveProject,
        onOpenDocument: (docId) => setState(() => _selectedDocId = docId),
      );
    }
    if (active.type == ProjectDocumentType.world) {
      return WorldDocEditor(
        project: p,
        document: active,
        onSaveProject: _saveProject,
      );
    }
    if (active.type == ProjectDocumentType.timeline) {
      return StoryTimelineView(
        project: p,
        timelineDocument: active,
        onSaveProject: _saveProject,
        onOpenDocument: (docId) => setState(() => _selectedDocId = docId),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(iconForProjectDocumentType(active.type), size: 18),
              const SizedBox(width: 8),
              Text(
                '${active.name} (${active.type.label})',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              DropdownButton<String>(
                value: active.id,
                isDense: true,
                items: [
                  for (final d in docs)
                    DropdownMenuItem(value: d.id, child: Text(d.name)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _selectedDocId = v);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TextFormField(
              key: ValueKey('doc_txt_${active.id}'),
              initialValue: active.contentText,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                hintText: active.type.description,
                border: const OutlineInputBorder(),
              ),
              onChanged: (val) {
                final updatedDocs = p.documents
                    .map(
                      (d) => d.id == active.id
                          ? d.copyWith(contentText: val)
                          : d,
                    )
                    .toList();
                _saveProject(p.copyWith(documents: updatedDocs));
              },
            ),
          ),
          const SizedBox(height: 8),
          MentionPreviewStrip(
            project: p,
            text: active.contentText,
            onOpenDocument: (docId) => setState(() => _selectedDocId = docId),
          ),
        ],
      ),
    );
  }
}
