import 'dart:async';

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_sections.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';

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
  bool _showOutlineSidebar = true;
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
    _loadProject();
  }

  @override
  void dispose() {
    WritingProjectStore.instance.projectsNotifier
        .removeListener(_onStoreChanged);
    _sceneTitleCtrl.dispose();
    _sceneChapterCtrl.dispose();
    _sceneSynopsisCtrl.dispose();
    _sceneBodyCtrl.dispose();
    super.dispose();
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
        ('outline', 'Beat Board', Icons.view_kanban_outlined),
        ('characters', 'Characters', Icons.people_outline),
        ('locations', 'Locations', Icons.place_outlined),
        ('notes', 'Notes', Icons.notes_outlined),
        ('revisions', 'Snapshots & Revisions', Icons.history_edu_outlined),
      ];
    }
    return const [
      ('overview', 'Overview', Icons.dashboard_outlined),
      ('manuscript', 'Manuscript', Icons.menu_book_outlined),
      ('outline', 'Outline', Icons.view_kanban_outlined),
      ('characters', 'Characters', Icons.people_outline),
      ('locations', 'Locations', Icons.place_outlined),
      ('worldbuilding', 'Worldbuilding', Icons.public_outlined),
      ('research', 'Research', Icons.science_outlined),
      ('timeline', 'Timeline', Icons.timeline_outlined),
      ('notes', 'Notes', Icons.notes_outlined),
      ('revisions', 'Snapshots & Revisions', Icons.history_edu_outlined),
    ];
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
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: const Text(
          'Writing project data not found locally. Create or import a project from the New menu.',
        ),
      );
    }

    final tabs = _tabsFor(p);
    final activeTab =
        tabs.any((t) => t.$1 == _activeTab) ? _activeTab : tabs.first.$1;

    return Container(
      height: 760,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context, p),
          Container(
            color: theme.cardColor,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (key, label, icon) in tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: Icon(icon, size: 15),
                        label: Text(label, style: const TextStyle(fontSize: 12)),
                        selected: activeTab == key,
                        onSelected: (_) => setState(() => _activeTab = key),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _buildBody(context, p, activeTab)),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, WritingProject p) {
    final theme = Theme.of(context);
    final progress = p.wordGoal > 0
        ? (p.totalWords / p.wordGoal).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      color: theme.cardColor,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(p.type.emoji, style: const TextStyle(fontSize: 20)),
          Text(
            p.title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Text(
              p.type.label,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            '${p.totalWords} / ${p.wordGoal} words · ~${p.estimatedPages} pp (${(progress * 100).round()}%)',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            'Streak: ${p.currentStreak}d (${p.wordsWrittenToday}/${p.dailyGoal} today)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _openFocusMode(context, p),
            icon: const Icon(Icons.fullscreen_rounded, size: 16),
            label: const Text('Focus Mode'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => _handleExport(context, p, v),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'pdf',
                child: Text('Compile to PDF (.pdf)'),
              ),
              const PopupMenuItem(
                value: 'docx',
                child: Text('Compile to Word (.docx)'),
              ),
              const PopupMenuItem(
                value: 'md',
                child: Text('Compile to Markdown (.md)'),
              ),
              if (p.type == WritingProjectType.screenplay)
                const PopupMenuItem(
                  value: 'fountain',
                  child: Text('Export Fountain (.fountain)'),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'bundle',
                child: Text('Export Entire Project (.notelyproj.json)'),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: theme.dividerColor),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.ios_share_rounded, size: 15),
                  SizedBox(width: 6),
                  Text('Compile / Export', style: TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, WritingProject p, String tab) {
    switch (tab) {
      case 'overview':
        return _buildOverview(context, p);
      case 'manuscript':
      case 'script':
        return _buildManuscriptOrScript(context, p);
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
      case 'timeline':
        return WritingWorldResearchTimelineSection(
          mode: tab,
          project: p,
          onChanged: _saveProject,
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
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextFormField(
                key: ValueKey('${p.id}_title'),
                initialValue: p.title,
                decoration: const InputDecoration(
                  labelText: 'Project Title',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _saveProject(p.copyWith(title: v)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                key: ValueKey('${p.id}_author'),
                initialValue: p.author,
                decoration: const InputDecoration(
                  labelText: 'Author',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _saveProject(p.copyWith(author: v)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                key: ValueKey('${p.id}_genre'),
                initialValue: p.genre,
                decoration: const InputDecoration(
                  labelText: 'Genre',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _saveProject(p.copyWith(genre: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: ValueKey('${p.id}_status'),
                initialValue: p.status,
                decoration: const InputDecoration(
                  labelText: 'Draft Status',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => _saveProject(p.copyWith(status: v)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                key: ValueKey('${p.id}_wgoal'),
                initialValue: '${p.wordGoal}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Word Count Goal',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  final val = int.tryParse(v);
                  if (val != null && val > 0) {
                    _saveProject(p.copyWith(wordGoal: val));
                  }
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                key: ValueKey('${p.id}_dgoal'),
                initialValue: '${p.dailyGoal}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Daily Word Goal',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  final val = int.tryParse(v);
                  if (val != null && val > 0) {
                    _saveProject(p.copyWith(dailyGoal: val));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('${p.id}_logline'),
          initialValue: p.logline,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Logline (1-sentence pitch)',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => _saveProject(p.copyWith(logline: v)),
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('${p.id}_synopsis'),
          initialValue: p.synopsis,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(
            labelText: 'Full Synopsis / Treatment',
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => _saveProject(p.copyWith(synopsis: v)),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _statBox(theme, 'Scenes / Chapters', '${p.scenes.length}'),
            _statBox(theme, 'Total Words', '${p.totalWords}'),
            _statBox(theme, 'Est. Pages', '~${p.estimatedPages}'),
            _statBox(theme, 'Beats', '${p.beats.length}'),
            _statBox(theme, 'Characters', '${p.characters.length}'),
            _statBox(theme, 'Best Streak', '${p.bestStreak} days'),
          ],
        ),
      ],
    );
  }

  Widget _statBox(ThemeData theme, String label, String value) {
    return Container(
      width: 150,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildManuscriptOrScript(BuildContext context, WritingProject p) {
    final theme = Theme.of(context);
    final active = _activeScene;
    final isScript = p.type == WritingProjectType.screenplay;

    return Row(
      children: [
        if (_showOutlineSidebar)
          Container(
            width: 250,
            decoration: BoxDecoration(
              color: theme.cardColor,
              border: Border(right: BorderSide(color: theme.dividerColor)),
            ),
            child: Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        isScript ? 'Scene Navigator' : 'Chapters & Scenes',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Add scene',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add, size: 18),
                        onPressed: () {
                          final nextIdx = p.scenes.length + 1;
                          final newScene = WritingScene(
                            id: 'scene_${nanoid(6)}',
                            chapterTitle: active?.chapterTitle ?? 'Act I',
                            title: isScript
                                ? 'INT. NEW SCENE - DAY'
                                : 'Scene $nextIdx',
                            sceneNumber: '$nextIdx',
                            order: p.scenes.length,
                          );
                          final updated = p.copyWith(
                            scenes: [...p.scenes, newScene],
                          );
                          _selectScene(newScene, updated);
                          _saveProject(updated);
                        },
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ReorderableListView.builder(
                    itemCount: p.scenes.length,
                    onReorder: (oldIndex, newIndex) {
                      if (newIndex > oldIndex) newIndex--;
                      final list = List<WritingScene>.from(p.scenes);
                      final moved = list.removeAt(oldIndex);
                      list.insert(newIndex, moved);
                      _saveProject(
                        p.copyWith(
                          scenes: [
                            for (var i = 0; i < list.length; i++)
                              list[i].copyWith(order: i),
                          ],
                        ),
                      );
                    },
                    itemBuilder: (_, i) {
                      final sc = p.scenes[i];
                      final isSelected = active?.id == sc.id;
                      final numBadge = p.autoNumberScenes
                          ? '${sc.sceneNumber.isNotEmpty ? sc.sceneNumber : i + 1}. '
                          : '';
                      return ListTile(
                        key: ValueKey(sc.id),
                        dense: true,
                        selected: isSelected,
                        onTap: () => setState(() => _selectScene(sc, p)),
                        leading: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Color(sc.revisionColor.argb),
                            shape: BoxShape.circle,
                            border: Border.all(color: theme.dividerColor),
                          ),
                        ),
                        title: Text(
                          '$numBadge${sc.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        subtitle: Text(
                          '${sc.chapterTitle} · ${sc.wordCount}w · ${sc.status.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: active == null
              ? const Center(child: Text('Add a scene to begin writing.'))
              : Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: theme.dividerColor),
                        ),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Toggle Outline Navigator',
                              icon: Icon(
                                _showOutlineSidebar
                                    ? Icons.menu_open
                                    : Icons.menu,
                                size: 18,
                              ),
                              onPressed: () => setState(
                                () => _showOutlineSidebar = !_showOutlineSidebar,
                              ),
                            ),
                            SizedBox(
                              width: 140,
                              child: TextField(
                                controller: _sceneChapterCtrl,
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Chapter / Act',
                                  border: OutlineInputBorder(),
                                ),
                                style: const TextStyle(fontSize: 12),
                                onChanged: (v) => _updateActiveScene(
                                  p,
                                  active.copyWith(chapterTitle: v),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 190,
                              child: TextField(
                                controller: _sceneTitleCtrl,
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Scene Title / Slugline',
                                  border: OutlineInputBorder(),
                                ),
                                style: const TextStyle(fontSize: 12),
                                onChanged: (v) => _updateActiveScene(
                                  p,
                                  active.copyWith(title: v),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            DropdownButton<SceneStatus>(
                              value: active.status,
                              items: [
                                for (final st in SceneStatus.values)
                                  DropdownMenuItem(
                                    value: st,
                                    child: Text(
                                      st.label,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                              ],
                              onChanged: (st) {
                                if (st != null) {
                                  _updateActiveScene(
                                    p,
                                    active.copyWith(status: st),
                                  );
                                }
                              },
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              onPressed: () => _splitSceneAtCursor(p, active),
                              icon: const Icon(Icons.call_split, size: 15),
                              label: const Text('Split'),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              onPressed: p.scenes.indexOf(active) + 1 <
                                      p.scenes.length
                                  ? () {
                                      final merged = mergeWithNextScene(
                                        p.scenes,
                                        sceneId: active.id,
                                      );
                                      final nextProj =
                                          p.copyWith(scenes: merged);
                                      _selectScene(
                                        merged.firstWhere(
                                          (s) => s.id == active.id,
                                        ),
                                      );
                                      _saveProject(nextProj);
                                    }
                                  : null,
                              icon: const Icon(Icons.call_merge, size: 15),
                              label: const Text('Merge Next'),
                            ),
                            if (active.viewId.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              OutlinedButton.icon(
                                onPressed: () => _openScenePage(active.viewId),
                                icon: const Icon(Icons.open_in_new, size: 15),
                                label: const Text('Rich Editor'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (p.characters.isNotEmpty || isScript)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        color: theme.cardColor.withValues(alpha: 0.6),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              if (isScript) ...[
                                for (final (label, snippet) in const [
                                  ('Scene', '\nINT. LOCATION - DAY\n'),
                                  ('Action', '\nAction beat...\n'),
                                  ('Character', '\nCHARACTER\n'),
                                  ('Paren', '\n(beat)\n'),
                                  ('Transition', '\nCUT TO:\n'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        '+ $label',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      onPressed: () =>
                                          _insertSnippet(p, active, snippet),
                                    ),
                                  ),
                              ],
                              for (final ch in p.characters)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      '@${ch.name}',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    onPressed: () => _insertSnippet(
                                      p,
                                      active,
                                      isScript
                                          ? '\n${ch.name.toUpperCase()}\n'
                                          : ' @${ch.name}',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: TextField(
                          controller: _sceneBodyCtrl,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          style: TextStyle(
                            fontFamily: isScript ? 'Courier New' : 'Georgia',
                            fontSize: isScript ? 13.5 : 15,
                            height: isScript ? 1.35 : 1.65,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: isScript
                                ? 'INT. LOCATION - NIGHT\n\nDescribe action...'
                                : 'Begin writing this chapter scene...',
                          ),
                          onChanged: (v) => _updateActiveScene(
                            p,
                            active.copyWith(bodyText: v),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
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

  void _splitSceneAtCursor(WritingProject p, WritingScene active) {
    final offset = _sceneBodyCtrl.selection.isValid
        ? _sceneBodyCtrl.selection.baseOffset
        : (active.bodyText.length ~/ 2);
    final split = splitSceneInProject(
      p.scenes,
      sceneId: active.id,
      splitOffset: offset,
      secondSceneId: 'scene_${nanoid(6)}',
    );
    final updated = p.copyWith(scenes: split);
    final refreshed = split.firstWhere((s) => s.id == active.id);
    _selectScene(refreshed, updated);
    _saveProject(updated);
    showMessageToast('Scene split into 2 scenes');
  }

  void _insertSnippet(
    WritingProject p,
    WritingScene active,
    String snippet,
  ) {
    final text = _sceneBodyCtrl.text;
    final sel = _sceneBodyCtrl.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, snippet);
    _sceneBodyCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _updateActiveScene(p, active.copyWith(bodyText: nextText));
  }

  Future<void> _openScenePage(String viewId) async {
    final res = await ViewBackendService.getView(viewId);
    res.fold(
      (view) => getIt<TabsBloc>().openPlugin(view),
      (_) {},
    );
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
    }

    if (savedPath != null && mounted) {
      showMessageToast('Exported to $savedPath');
    }
  }
}
