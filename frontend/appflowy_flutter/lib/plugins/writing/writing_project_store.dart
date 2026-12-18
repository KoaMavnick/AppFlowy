import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_writing_formats.dart';
import 'package:appflowy/plugins/productivity/notely_notifications_scheduler.dart';
import 'package:appflowy/plugins/writing/writing_project_migration.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/foundation.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WritingProjectBlockKeys {
  const WritingProjectBlockKeys._();

  static const String type = 'writing_project';
  static const String projectId = 'project_id';
  static const String section = 'section';
}

Node writingProjectBlockNode({
  required String projectId,
  String section = 'overview',
}) {
  return Node(
    type: WritingProjectBlockKeys.type,
    attributes: {
      WritingProjectBlockKeys.projectId: projectId,
      WritingProjectBlockKeys.section: section,
    },
  );
}

class WritingProjectStore {
  WritingProjectStore._();

  static final WritingProjectStore instance = WritingProjectStore._();

  static const String _prefsKey = 'notely_writing_projects_v1';

  final ValueNotifier<Map<String, WritingProject>> projectsNotifier =
      ValueNotifier<Map<String, WritingProject>>({});
  final ValueNotifier<({String projectId, String docId})?> activeDocNotifier =
      ValueNotifier<({String projectId, String docId})?>(null);

  void focusDocument(String projectId, String docId) {
    activeDocNotifier.value = (projectId: projectId, docId: docId);
  }

  bool _loaded = false;

  Future<Map<String, WritingProject>> loadAll() async {
    if (_loaded && projectsNotifier.value.isNotEmpty) {
      return projectsNotifier.value;
    }
    await WritingProjectMigration.migrateStoredProjectsIfNeeded();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) {
      _loaded = true;
      return projectsNotifier.value;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final map = <String, WritingProject>{};
      for (final item in list.whereType<Map<String, dynamic>>()) {
        var p = WritingProject.fromJson(item);
        if (p.schemaVersion < 2) {
          p = WritingProjectMigration.upgradeProjectToV2(p);
        }
        if (p.id.isNotEmpty) map[p.id] = p;
      }
      _loaded = true;
      projectsNotifier.value = map;
      return map;
    } catch (_) {
      _loaded = true;
      return projectsNotifier.value;
    }
  }

  Future<void> reloadFromPrefs() async {
    _loaded = false;
    await loadAll();
  }

  Future<WritingProject?> getById(String projectId) async {
    final all = await loadAll();
    return all[projectId];
  }

  Future<void> save(WritingProject project) async {
    final all = Map<String, WritingProject>.from(await loadAll());
    all[project.id] = project;
    projectsNotifier.value = all;
    await _persist(all);
  }

  /// Records NET NEW writing delta for [docId] inside [project] using the
  /// strictly monotonic high-watermark rule (`NetNewWritingCalculator`):
  /// deleting words never gives negative credit; reaching today's goal fires a
  /// local notification when running on Desktop/Android.
  Future<WritingProject> recordDocumentWordProgress({
    required WritingProject project,
    required String docId,
    required int newWordCount,
    DateTime? nowOverride,
    int minutesAdded = 0,
  }) async {
    final prevWatermark = project.documentWatermarks[docId] ?? 0;
    final res = NetNewWritingCalculator.computeDelta(
      currentWordCount: newWordCount,
      previousWatermark: prevWatermark,
    );

    final updatedWatermarks = Map<String, int>.from(project.documentWatermarks);
    updatedWatermarks[docId] = res.updatedWatermark;

    var updated = project.copyWith(documentWatermarks: updatedWatermarks);
    if (res.netCredit <= 0 && minutesAdded <= 0) {
      await save(updated);
      return updated;
    }

    final now = nowOverride ?? DateTime.now();
    final today = _dateStr(now);
    final yesterday = _dateStr(now.subtract(const Duration(days: 1)));

    final history = List<DailyWritingLog>.from(updated.writingHistory);
    final idx = history.indexWhere((h) => h.dateKey == today);
    final isScript = updated.type == WritingProjectType.screenplay;
    final pagesCredit =
        res.netCredit > 0 ? ((res.netCredit / (isScript ? 150 : 250)).ceil()) : 0;

    if (idx >= 0) {
      history[idx] = history[idx].add(
        words: res.netCredit,
        pages: pagesCredit,
        minutes: minutesAdded,
      );
    } else {
      history.add(
        DailyWritingLog(
          dateKey: today,
          netNewWords: res.netCredit,
          netNewPages: pagesCredit,
          minutesActive: minutesAdded,
        ),
      );
    }

    final prevTodayWords =
        updated.lastWrittenDate == today ? updated.wordsWrittenToday : 0;
    final nextTodayWords = prevTodayWords + res.netCredit;

    int streak = updated.currentStreak;
    int best = updated.bestStreak;
    if (updated.lastWrittenDate != today) {
      if (updated.lastWrittenDate == yesterday) {
        streak = (streak <= 0 ? 1 : streak + 1);
      } else {
        streak = 1;
      }
      if (streak > best) best = streak;
    }

    updated = updated.copyWith(
      lastWrittenDate: today,
      wordsWrittenToday: nextTodayWords,
      currentStreak: streak,
      bestStreak: best,
      writingHistory: history,
    );
    await save(updated);

    final goalThreshold = updated.goalSpec.unit == GoalUnit.pages
        ? updated.goalSpec.targetCount * 150
        : updated.goalSpec.targetCount;
    if (goalThreshold > 0 &&
        prevTodayWords < goalThreshold &&
        nextTodayWords >= goalThreshold) {
      unawaited(
        NotelyNotificationsScheduler.instance.fireImmediateNotification(
          title: 'Writing Goal Reached!',
          body:
              'You hit your daily goal of ${updated.goalSpec.targetCount} ${updated.goalSpec.unit.label} in "${updated.title}".',
          id: 'goal_${updated.id}_$today',
        ),
      );
    }

    return updated;
  }

  /// Moves [docId] from [sourceProjectId] to [targetProjectId] cleanly.
  Future<void> moveDocumentBetweenProjects({
    required String sourceProjectId,
    required String targetProjectId,
    required String docId,
  }) async {
    if (sourceProjectId == targetProjectId) return;
    final all = Map<String, WritingProject>.from(await loadAll());
    final src = all[sourceProjectId];
    final dst = all[targetProjectId];
    if (src == null || dst == null) return;
    final idx = src.documents.indexWhere((d) => d.id == docId);
    if (idx < 0) return;

    final movedDoc = src.documents[idx].copyWith(
      folderId: '',
      order: dst.documents.length,
      inRecycleBin: false,
      deletedAtIso: '',
    );
    final srcDocs = List<ProjectDocument>.from(src.documents)..removeAt(idx);
    final dstDocs = List<ProjectDocument>.from(dst.documents)..add(movedDoc);
    all[sourceProjectId] = src.copyWith(documents: srcDocs);
    all[targetProjectId] = dst.copyWith(documents: dstDocs);
    projectsNotifier.value = all;
    await _persist(all);
  }

  Future<String?> exportProjectZipFile(WritingProject project) async {
    final safeName =
        project.title.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_').toLowerCase();
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: 'Export Notely Writing Project (.zip)',
      fileName: '$safeName.notelyproj.zip',
    );
    if (path == null || path.isEmpty) return null;
    final bytes = WritingProjectZipCodec.exportZipBytes(project);
    await File(path).writeAsBytes(bytes);
    return path;
  }

  Future<void> delete(String projectId) async {
    final all = Map<String, WritingProject>.from(await loadAll());
    all.remove(projectId);
    projectsNotifier.value = all;
    await _persist(all);
    await NotelyCloudExtrasSync.instance.recordLocalDeletion(
      itemId: projectId,
      itemType: SyncItemType.writingProject,
    );
  }

  Future<void> _persist(Map<String, WritingProject> all) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(all.values.map((p) => p.toJson()).toList()),
    );
    NotelyCloudExtrasSync.instance.notifyLocalChange();
  }

  /// Updates today's word count and consecutive daily streak when scene words grow.
  WritingProject applyWordProgress(
    WritingProject project, {
    required int oldTotalWords,
    required int newTotalWords,
    DateTime? nowOverride,
  }) {
    final delta = newTotalWords - oldTotalWords;
    if (delta <= 0) return project;

    final now = nowOverride ?? DateTime.now();
    final today = _dateStr(now);
    final yesterday = _dateStr(now.subtract(const Duration(days: 1)));

    int todayWords = project.wordsWrittenToday;
    int streak = project.currentStreak;
    int best = project.bestStreak;

    if (project.lastWrittenDate == today) {
      todayWords += delta;
    } else {
      todayWords = delta;
      if (project.lastWrittenDate == yesterday) {
        streak = (streak <= 0 ? 1 : streak + 1);
      } else {
        streak = 1;
      }
      if (streak > best) best = streak;
    }

    return project.copyWith(
      lastWrittenDate: today,
      wordsWrittenToday: todayWords,
      currentStreak: streak,
      bestStreak: best,
    );
  }

  static String _dateStr(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String serializeBundleJson(WritingProject project) =>
      const JsonEncoder.withIndent('  ').convert(project.toJson());

  WritingProject parseBundleJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    return WritingProject.fromJson(decoded);
  }

  Future<String?> exportProjectBundleFile(WritingProject project) async {
    final safeName =
        project.title.replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_').toLowerCase();
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: 'Export Notely Writing Project',
      fileName: '$safeName.notelyproj.json',
    );
    if (path == null || path.isEmpty) return null;
    await File(path).writeAsString(serializeBundleJson(project));
    return path;
  }

  Future<String?> saveBytesToFile({
    required Uint8List bytes,
    required String dialogTitle,
    required String fileName,
  }) async {
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
    );
    if (path == null || path.isEmpty) return null;
    await File(path).writeAsBytes(bytes);
    return path;
  }

  Future<String?> saveTextToFile({
    required String content,
    required String dialogTitle,
    required String fileName,
  }) async {
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
    );
    if (path == null || path.isEmpty) return null;
    await File(path).writeAsString(content);
    return path;
  }
}

/// Coordinates creating expandable folder-style Novel & Screenplay projects
/// in the sidebar alongside nested section pages and rich editor scenes.
class WritingProjectCoordinator {
  const WritingProjectCoordinator._();

  static WritingProject buildStarterProject({
    required WritingProjectType type,
    required String title,
    String genre = 'Drama',
    String logline = '',
    String author = 'Author',
    int wordGoal = 50000,
    int dailyGoal = 500,
    String beatTemplate = 'Three-Act Structure',
  }) {
    final id = 'proj_${nanoid(10)}';
    final isScript = type == WritingProjectType.screenplay;
    final scenes = isScript
        ? [
            const WritingScene(
              id: 'scene_1',
              chapterTitle: 'Act I',
              title: 'INT. STUDIO - NIGHT',
              sceneNumber: '1',
              synopsis: 'Opening hook establishing the protagonist and central tension.',
              bodyText:
                  'INT. STUDIO - NIGHT\n\nRain streaks across the tall windowpane.\n\nALEX (30s) stares at the blinking cursor.\n\nALEX\n(quietly)\nWe start at the end.\n\nCUT TO:',
            ),
          ]
        : [
            const WritingScene(
              id: 'manuscript_1',
              chapterTitle: 'Manuscript',
              title: 'Manuscript',
              synopsis: 'Continuous single manuscript document.',
              bodyText:
                  '# Chapter 1: Beginnings\n\n## Scene 1: Arrival\n\nThe morning train pulled into the fog-shrouded platform twenty minutes late. Maya tightened her grip on the leather satchel and stepped into the cold air.\n\n* * *\n\n## Scene 2\n\n',
            ),
          ];

    final starter = WritingProject(
      id: id,
      type: type,
      title: title.trim().isEmpty
          ? (isScript ? 'Untitled Screenplay' : 'Untitled Novel')
          : title.trim(),
      genre: genre,
      logline: logline,
      author: author,
      wordGoal: isScript && wordGoal == 50000 ? 22000 : wordGoal,
      dailyGoal: dailyGoal,
      scenes: scenes,
      beats: StoryStructureTemplates.build(
        isScript && beatTemplate == 'Three-Act Structure'
            ? 'Save the Cat'
            : beatTemplate,
      ),
      characters: [
        WritingCharacter(
          id: 'char_1',
          name: isScript ? 'Alex' : 'Maya',
          role: 'Protagonist',
          archetype: 'Reluctant Seeker',
          bio: 'Driven by an unanswered question that propels the plot forward.',
        ),
      ],
      locations: [
        WritingLocation(
          id: 'loc_1',
          name: isScript ? 'Studio' : 'Old Station Platform',
          category: isScript ? 'Interior' : 'Exterior',
          description: 'Primary setting for the opening sequence.',
          atmosphere: 'Quiet, atmospheric, rain-lit',
        ),
      ],
      worldbuilding: isScript
          ? const []
          : const [
              WritingWorldEntry(
                id: 'wb_1',
                category: 'Rules & Tone',
                title: 'Story Ground Rules',
                content: 'Document key rules, history, and continuity details here.',
              ),
            ],
      timeline: [
        WritingTimelineEvent(
          id: 'tl_1',
          title: isScript ? 'Opening Hook' : 'Chapter 1 Arrival',
          timeLabel: 'Day 1 · Night',
          linkedSceneId: 'scene_1',
        ),
      ],
    );
    return WritingProjectMigration.upgradeProjectToV2(starter);
  }

  /// Instantiates [project] as a collapsible folder-style tree in the sidebar
  /// under [spaceId] with nested section pages and opens its root workspace.
  static Future<ViewPB?> createProjectInWorkspace({
    required WritingProject project,
    required String parentViewId,
    bool openAfterCreate = true,
  }) async {
    Uint8List? docBytesForNodes(List<Node> nodes) {
      final doc = Document.fromJson({
        'document': {
          'type': 'page',
          'children': nodes.map((n) => n.toJson()).toList(),
        },
      });
      return DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
    }

    final rootRes = await ViewBackendService.createView(
      layoutType: ViewLayoutPB.Document,
      parentViewId: parentViewId,
      name: project.title,
      initialDataBytes: docBytesForNodes([
        writingProjectBlockNode(projectId: project.id),
      ]),
    );
    final rootView = rootRes.fold<ViewPB?>((v) => v, (_) => null);
    if (rootView == null) return null;

    await ViewBackendService.updateViewIcon(
      view: rootView,
      viewIcon: EmojiIconData.emoji(project.type.emoji),
    );

    final sections = project.type == WritingProjectType.screenplay
        ? const [
            ('overview', 'Overview', '📋'),
            ('script', 'Script', '🎬'),
            ('outline', 'Beat Board & Outline', '🗂️'),
            ('characters', 'Characters', '🎭'),
            ('locations', 'Locations', '📍'),
            ('notes', 'Notes', '🗒️'),
          ]
        : const [
            ('overview', 'Overview', '📋'),
            ('manuscript', 'Manuscript', '📖'),
            ('outline', 'Outline & Beat Sheet', '🗂️'),
            ('characters', 'Characters', '🧑'),
            ('locations', 'Locations', '📍'),
            ('worldbuilding', 'Worldbuilding', '🌍'),
            ('research', 'Research', '🔬'),
            ('timeline', 'Timeline', '⏳'),
            ('notes', 'Notes', '🗒️'),
          ];

    final sectionViewIds = <String, String>{};
    final updatedScenes = <WritingScene>[];

    for (final (sectionKey, label, icon) in sections) {
      final nodes = <Node>[
        writingProjectBlockNode(projectId: project.id, section: sectionKey),
      ];
      final res = await ViewBackendService.createView(
        layoutType: ViewLayoutPB.Document,
        parentViewId: rootView.id,
        name: label,
        initialDataBytes: docBytesForNodes(nodes),
      );
      final secView = res.fold<ViewPB?>((v) => v, (_) => null);
      if (secView != null) {
        sectionViewIds[sectionKey] = secView.id;
        await ViewBackendService.updateViewIcon(
          view: secView,
          viewIcon: EmojiIconData.emoji(icon),
        );

        // Populate sub-scene views in sidebar only if project intentionally has multiple split docs.
        if ((sectionKey == 'manuscript' || sectionKey == 'script') &&
            project.scenes.length > 1) {
          for (final scene in project.scenes) {
            final sceneNodes = project.type == WritingProjectType.screenplay
                ? NotelyWritingFormats.screenplayTemplate()
                : NotelyWritingFormats.novelTemplate();
            final sceneRes = await ViewBackendService.createView(
              layoutType: ViewLayoutPB.Document,
              parentViewId: secView.id,
              name: scene.title,
              initialDataBytes: docBytesForNodes(sceneNodes),
            );
            final sceneView = sceneRes.fold<ViewPB?>((v) => v, (_) => null);
            if (sceneView != null) {
              updatedScenes.add(scene.copyWith(viewId: sceneView.id));
            } else {
              updatedScenes.add(scene);
            }
          }
        }
      }
    }

    final savedProject = project.copyWith(
      rootViewId: rootView.id,
      sectionViewIds: sectionViewIds,
      scenes: updatedScenes.isNotEmpty ? updatedScenes : project.scenes,
    );
    await WritingProjectStore.instance.save(savedProject);

    if (openAfterCreate) {
      getIt<TabsBloc>().openPlugin(rootView);
    }
    return rootView;
  }
}
