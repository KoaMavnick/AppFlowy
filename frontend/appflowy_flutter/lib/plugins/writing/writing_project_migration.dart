import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:appflowy_backend/log.dart';
import 'package:nanoid/nanoid.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Backup + idempotent storage migration from Writing v1 -> v2 (Item 24).
///
/// Guarantees:
/// 1. Verbatim backup of existing `notely_writing_projects_v1` JSON to both
///    `SharedPreferences` (`notely_writing_projects_v1_backup`) and an optional
///    local backup directory before any v2 schema write happens.
/// 2. Preserves every existing v1 `scenes`, `characters`, `locations`,
///    `worldbuilding`, `beats`, and `timeline` record AND populates structured
///    v2 `ProjectDocument` entries losslessly.
/// 3. Converts any standalone Notely `script_*` (Screenplay) or `novel_*`
///    (Manuscript) editor documents into migrated v2 projects/documents while
///    retaining their original `viewId` so existing sidebar pages survive intact.
class WritingProjectMigration {
  const WritingProjectMigration._();

  static const String projectsPrefsKey = 'notely_writing_projects_v1';
  static const String backupPrefsKey = 'notely_writing_projects_v1_backup';
  static const String migratedFlagKey = 'notely_writing_v2_migrated_flag';

  /// Runs backup + v1->v2 schema migration idempotently on [SharedPreferences].
  static Future<MigrationReport> migrateStoredProjectsIfNeeded({
    Directory? backupDir,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(projectsPrefsKey);
    if (raw == null || raw.trim().isEmpty) {
      await prefs.setBool(migratedFlagKey, true);
      return const MigrationReport(
        backedUp: false,
        projectsMigrated: 0,
        documentsCreated: 0,
      );
    }

    bool createdBackup = false;
    if (!prefs.containsKey(backupPrefsKey)) {
      await prefs.setString(backupPrefsKey, raw);
      createdBackup = true;
    }

    if (backupDir != null) {
      try {
        if (!await backupDir.exists()) {
          await backupDir.create(recursive: true);
        }
        final backupFile = File(
          p.join(backupDir.path, 'writing_projects_v1_backup.json'),
        );
        if (!await backupFile.exists()) {
          await backupFile.writeAsString(raw);
          createdBackup = true;
        }
      } catch (e) {
        Log.warn('[WritingMigration] File backup skipped: $e');
      }
    }

    final list = jsonDecode(raw) as List<dynamic>;
    int migratedCount = 0;
    int docsCreated = 0;
    final upgradedList = <Map<String, dynamic>>[];

    for (final entry in list.whereType<Map<String, dynamic>>()) {
      final project = WritingProject.fromJson(entry);
      if (project.schemaVersion >= 2 && project.documents.isNotEmpty) {
        upgradedList.add(project.toJson());
        continue;
      }
      final upgraded = upgradeProjectToV2(project);
      migratedCount++;
      docsCreated += upgraded.documents.length;
      upgradedList.add(upgraded.toJson());
    }

    if (migratedCount > 0) {
      await prefs.setString(projectsPrefsKey, jsonEncode(upgradedList));
    }
    await prefs.setBool(migratedFlagKey, true);

    return MigrationReport(
      backedUp: createdBackup,
      projectsMigrated: migratedCount,
      documentsCreated: docsCreated,
    );
  }

  /// Losslessly converts a v1 [WritingProject] into v2 with typed [ProjectDocument]s
  /// and goal defaults while retaining all v1 lists for backward compatibility.
  static WritingProject upgradeProjectToV2(WritingProject legacy) {
    final docs = <ProjectDocument>[...legacy.documents];
    final existingIds = docs.map((d) => d.id).toSet();
    final isScript = legacy.type == WritingProjectType.screenplay;
    int order = docs.length;

    for (final scene in legacy.scenes) {
      final docId = scene.id.isNotEmpty ? scene.id : 'doc_${nanoid(8)}';
      if (existingIds.contains(docId)) continue;
      existingIds.add(docId);
      final parsedLines = isScript
          ? parseRawTextToScreenplayLines(scene.bodyText)
          : const <ScreenplayBlockLine>[];
      docs.add(
        ProjectDocument(
          id: docId,
          type: isScript
              ? ProjectDocumentType.screenplay
              : ProjectDocumentType.novel,
          name: scene.title.isEmpty ? 'Untitled Scene' : scene.title,
          order: order++,
          status: scene.status.id,
          synopsis: scene.synopsis,
          contentText: scene.bodyText,
          screenplayLines: parsedLines,
          viewId: scene.viewId,
        ),
      );
    }

    for (final ch in legacy.characters) {
      final docId = ch.id.isNotEmpty ? ch.id : 'char_${nanoid(8)}';
      if (existingIds.contains(docId)) continue;
      existingIds.add(docId);
      docs.add(
        ProjectDocument(
          id: docId,
          type: ProjectDocumentType.character,
          name: ch.name.isEmpty ? 'Unnamed Character' : ch.name,
          order: order++,
          characterDetail: CharacterProfileDetail(
            role: ch.role,
            appearance: ch.archetype,
            backstory: ch.bio,
            imagePath: ch.imageUrl,
            customFields: ch.customFields,
            relationships: ch.relationships
                .map(
                  (r) => CharacterRelationshipLink(
                    targetDocId: r.targetCharacterId,
                    targetName: r.targetName,
                    relationLabel: r.relation,
                  ),
                )
                .toList(),
          ),
        ),
      );
    }

    for (final loc in legacy.locations) {
      final docId = loc.id.isNotEmpty ? loc.id : 'loc_${nanoid(8)}';
      if (existingIds.contains(docId)) continue;
      existingIds.add(docId);
      docs.add(
        ProjectDocument(
          id: docId,
          type: ProjectDocumentType.location,
          name: loc.name.isEmpty ? 'Unnamed Location' : loc.name,
          order: order++,
          locationDetail: LocationProfileDetail(
            description: loc.description,
            customFields: {
              if (loc.category.isNotEmpty) 'Category': loc.category,
              if (loc.atmosphere.isNotEmpty) 'Atmosphere': loc.atmosphere,
            },
          ),
        ),
      );
    }

    if (legacy.worldbuilding.isNotEmpty &&
        !docs.any((d) => d.type == ProjectDocumentType.world)) {
      docs.add(
        ProjectDocument(
          id: 'world_${nanoid(8)}',
          type: ProjectDocumentType.world,
          name: 'World Bible',
          order: order++,
          worldDetail: WorldProfileDetail(
            rules: legacy.worldbuilding
                .map((w) => '${w.title}: ${w.content}')
                .join('\n\n'),
          ),
        ),
      );
    }

    if (legacy.timeline.isNotEmpty &&
        !docs.any((d) => d.type == ProjectDocumentType.timeline)) {
      docs.add(
        ProjectDocument(
          id: 'tl_doc_${nanoid(8)}',
          type: ProjectDocumentType.timeline,
          name: 'Story Timeline',
          order: order++,
          useInWorldCalendar: true,
          storyTimelineItems: legacy.timeline
              .asMap()
              .entries
              .map(
                (entry) => StoryTimelineItem(
                  id: entry.value.id,
                  title: entry.value.title,
                  inWorldDate: entry.value.timeLabel,
                  sequenceOrder: entry.key + 1,
                  track: entry.value.track,
                  summary: entry.value.summary,
                  linkedSceneDocId: entry.value.linkedSceneId,
                ),
              )
              .toList(),
        ),
      );
    }

    final goalSpec = WritingGoalSpec(
      targetCount: legacy.dailyGoal,
      unit: isScript ? GoalUnit.pages : GoalUnit.words,
      deadlineTarget: legacy.wordGoal,
    );

    return legacy.copyWith(
      schemaVersion: 2,
      documents: docs,
      goalSpec: goalSpec,
    );
  }

  /// Extracts a structured [ProjectDocument] + [WritingProject] from a standalone
  /// Notely editor JSON document containing `script_*` or `novel_*` nodes.
  /// Never removes or overwrites the original document's `viewId`.
  static WritingProject? migrateStandaloneDocumentJson({
    required String viewId,
    required String title,
    required Map<String, dynamic> documentJson,
    List<WritingProject> existingProjects = const [],
  }) {
    if (viewId.isEmpty) return null;
    for (final p in existingProjects) {
      if (p.scenes.any((s) => s.viewId == viewId) ||
          p.documents.any((d) => d.viewId == viewId)) {
        return null; // Already linked in a project
      }
    }

    final docObj = documentJson['document'];
    if (docObj is! Map<String, dynamic>) return null;
    final children =
        (docObj['children'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    if (children.isEmpty) return null;

    int scriptNodeCount = 0;
    int novelNodeCount = 0;
    final lines = <ScreenplayBlockLine>[];
    final novelParagraphs = <String>[];

    for (final node in children) {
      final type = (node['type'] ?? '').toString();
      final text = _extractNodePlainText(node);
      if (type.startsWith('script_')) {
        scriptNodeCount++;
        lines.add(
          ScreenplayBlockLine(
            id: 'line_${nanoid(6)}',
            type: _mapScriptNodeType(type),
            text: text,
          ),
        );
      } else if (type.startsWith('novel_')) {
        novelNodeCount++;
        if (type == 'novel_break') {
          novelParagraphs.add('* * *');
        } else {
          novelParagraphs.add(text);
        }
      } else if (text.isNotEmpty) {
        novelParagraphs.add(text);
        lines.add(
          ScreenplayBlockLine(
            id: 'line_${nanoid(6)}',
            type: ScreenplayElementType.action,
            text: text,
          ),
        );
      }
    }

    if (scriptNodeCount == 0 && novelNodeCount == 0) {
      return null; // Ordinary generic note, leave untouched
    }

    final isScript = scriptNodeCount >= novelNodeCount;
    final cleanTitle =
        title.trim().isEmpty ? (isScript ? 'Migrated Script' : 'Migrated Novel') : title.trim();
    final plainText = isScript
        ? lines.map((l) => l.text).join('\n')
        : novelParagraphs.join('\n\n');

    final scene = WritingScene(
      id: 'scene_${nanoid(8)}',
      chapterTitle: isScript ? 'Act I' : 'Chapter 1',
      title: cleanTitle,
      viewId: viewId,
      bodyText: plainText,
    );

    final doc = ProjectDocument(
      id: scene.id,
      type: isScript
          ? ProjectDocumentType.screenplay
          : ProjectDocumentType.novel,
      name: cleanTitle,
      contentText: plainText,
      screenplayLines: isScript ? lines : const [],
      viewId: viewId,
    );

    return WritingProject(
      id: 'proj_migrated_${nanoid(8)}',
      type: isScript
          ? WritingProjectType.screenplay
          : WritingProjectType.novel,
      title: cleanTitle,
      rootViewId: viewId,
      scenes: [scene],
      documents: [doc],
      goalSpec: WritingGoalSpec(
        targetCount: isScript ? 3 : 500,
        unit: isScript ? GoalUnit.pages : GoalUnit.words,
      ),
    );
  }

  static List<ScreenplayBlockLine> parseRawTextToScreenplayLines(String text) {
    if (text.trim().isEmpty) return const [];
    final rawLines = text.split('\n');
    final out = <ScreenplayBlockLine>[];
    for (final raw in rawLines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) continue;
      final upper = line.trim().toUpperCase();
      ScreenplayElementType type = ScreenplayElementType.action;
      if (upper.startsWith('INT.') ||
          upper.startsWith('EXT.') ||
          upper.startsWith('INT/EXT')) {
        type = ScreenplayElementType.scene;
      } else if (upper.endsWith('TO:') || upper.startsWith('FADE ')) {
        type = ScreenplayElementType.transition;
      } else if (line.trim().startsWith('(') && line.trim().endsWith(')')) {
        type = ScreenplayElementType.parenthetical;
      } else if (line.trim() == upper &&
          line.trim().length <= 36 &&
          RegExp(r'^[A-Z0-9 .\-()]+$').hasMatch(line.trim())) {
        type = ScreenplayElementType.character;
      } else if (out.isNotEmpty &&
          (out.last.type == ScreenplayElementType.character ||
              out.last.type == ScreenplayElementType.parenthetical)) {
        type = ScreenplayElementType.dialogue;
      }
      out.add(
        ScreenplayBlockLine(
          id: 'line_${nanoid(6)}',
          type: type,
          text: line.trim(),
        ),
      );
    }
    return out;
  }

  static ScreenplayElementType _mapScriptNodeType(String nodeType) {
    switch (nodeType) {
      case 'script_scene':
        return ScreenplayElementType.scene;
      case 'script_character':
        return ScreenplayElementType.character;
      case 'script_parenthetical':
        return ScreenplayElementType.parenthetical;
      case 'script_dialogue':
        return ScreenplayElementType.dialogue;
      case 'script_transition':
        return ScreenplayElementType.transition;
      case 'script_title':
        return ScreenplayElementType.text;
      default:
        return ScreenplayElementType.action;
    }
  }

  static const String mergeBackupPrefix = 'notely_manuscript_merge_bak_';

  static Future<bool> hasMergeBackup(String projectId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$mergeBackupPrefix$projectId');
    return raw != null && raw.isNotEmpty;
  }

  /// Optional, reversible merge combining legacy split novel documents into ONE
  /// continuous manuscript document after writing a timestamped backup of the
  /// original documents list.
  static Future<WritingProject> mergeNovelDocumentsIntoOne(
    WritingProject project, {
    Directory? backupDir,
  }) async {
    final novelDocs = project.activeDocuments
        .where((d) => d.type == ProjectDocumentType.novel)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    if (novelDocs.length <= 1) return project;

    final prefs = await SharedPreferences.getInstance();
    final backupPayload = jsonEncode({
      'projectId': project.id,
      'backedUpAtIso': DateTime.now().toIso8601String(),
      'documents': project.documents.map((d) => d.toJson()).toList(),
    });
    await prefs.setString('$mergeBackupPrefix${project.id}', backupPayload);

    if (backupDir != null) {
      try {
        if (!await backupDir.exists()) {
          await backupDir.create(recursive: true);
        }
        final ts = DateTime.now().millisecondsSinceEpoch;
        await File(
          p.join(backupDir.path, 'manuscript_merge_${project.id}_$ts.json'),
        ).writeAsString(backupPayload);
      } catch (e) {
        Log.warn('[WritingMigration] Merge file backup skipped: $e');
      }
    }

    final buffer = StringBuffer();
    for (int i = 0; i < novelDocs.length; i++) {
      final d = novelDocs[i];
      if (i > 0) buffer.write('\n\n* * *\n\n');
      final body = d.contentText.trim();
      final headingPrefix = body.startsWith('#') ? '' : '# ${d.name}\n\n';
      buffer.write('$headingPrefix$body');
    }

    final combined = ProjectDocument(
      id: 'manuscript_${project.id}',
      type: ProjectDocumentType.novel,
      name: 'Manuscript',
      status: novelDocs.first.status,
      synopsis: novelDocs
          .map((d) => d.synopsis)
          .where((s) => s.trim().isNotEmpty)
          .join('\n'),
      contentText: buffer.toString(),
      updatedAtIso: DateTime.now().toIso8601String(),
    );

    final nonNovel = project.documents
        .where((d) => d.type != ProjectDocumentType.novel)
        .toList();

    return project.copyWith(documents: [combined, ...nonNovel]);
  }

  /// Restores the pre-merge split novel documents from local backup.
  static Future<WritingProject?> restoreMergedManuscriptBackup(
    WritingProject currentProject,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$mergeBackupPrefix${currentProject.id}');
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final docsRaw = map['documents'] as List<dynamic>? ?? const [];
      final restoredDocs = docsRaw
          .whereType<Map<String, dynamic>>()
          .map(ProjectDocument.fromJson)
          .toList();
      if (restoredDocs.isEmpty) return null;
      return currentProject.copyWith(documents: restoredDocs);
    } catch (_) {
      return null;
    }
  }

  static String _extractNodePlainText(Map<String, dynamic> node) {
    final data = node['data'];
    if (data is Map<String, dynamic>) {
      final delta = data['delta'];
      if (delta is List) {
        return delta
            .whereType<Map<String, dynamic>>()
            .map((op) => op['insert']?.toString() ?? '')
            .join();
      }
    }
    return '';
  }
}

class MigrationReport {
  const MigrationReport({
    required this.backedUp,
    required this.projectsMigrated,
    required this.documentsCreated,
  });

  final bool backedUp;
  final int projectsMigrated;
  final int documentsCreated;
}
