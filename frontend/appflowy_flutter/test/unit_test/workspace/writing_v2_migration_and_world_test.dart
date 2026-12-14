import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/writing/world_docs_and_mentions.dart';
import 'package:appflowy/plugins/writing/writing_project_migration.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Item 24: backups legacy v1 projects and migrates losslessly to v2', () async {
    final legacyProjectJson = {
      'format': 'notely-writing-project/v1',
      'id': 'proj_legacy_1',
      'type': 'screenplay',
      'title': 'Midnight Harbor',
      'wordGoal': 22000,
      'dailyGoal': 500,
      'scenes': [
        {
          'id': 'sc_1',
          'chapterTitle': 'Act I',
          'title': 'INT. DOCK - NIGHT',
          'bodyText': 'INT. DOCK - NIGHT\n\nWaves slap the piling.\n\nALEX\nWe leave at dawn.',
          'viewId': 'existing_view_1',
        },
      ],
      'characters': [
        {'id': 'ch_1', 'name': 'Alex', 'role': 'Protagonist', 'bio': 'Smuggler'},
      ],
      'locations': [
        {'id': 'loc_1', 'name': 'Old Dock', 'description': 'Foggy pier'},
      ],
    };

    SharedPreferences.setMockInitialValues({
      WritingProjectMigration.projectsPrefsKey: jsonEncode([legacyProjectJson]),
    });

    final tmpBackupDir = await Directory.systemTemp.createTemp('notely_mig_');
    try {
      final report = await WritingProjectMigration.migrateStoredProjectsIfNeeded(
        backupDir: tmpBackupDir,
      );
      expect(report.backedUp, true);
      expect(report.projectsMigrated, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(WritingProjectMigration.backupPrefsKey), true);
      final backupFile =
          File('${tmpBackupDir.path}/writing_projects_v1_backup.json');
      expect(backupFile.existsSync(), true);

      final migratedRaw =
          prefs.getString(WritingProjectMigration.projectsPrefsKey)!;
      final migratedList = jsonDecode(migratedRaw) as List<dynamic>;
      final migrated = WritingProject.fromJson(
        migratedList.first as Map<String, dynamic>,
      );
      expect(migrated.schemaVersion, 2);
      expect(migrated.documents.length, 3); // script + char + location
      expect(migrated.documents.first.viewId, 'existing_view_1');
      expect(migrated.documents.first.screenplayLines, isNotEmpty);

      // Verify idempotency: running a second time changes 0 projects
      final report2 =
          await WritingProjectMigration.migrateStoredProjectsIfNeeded();
      expect(report2.projectsMigrated, 0);
    } finally {
      await tmpBackupDir.delete(recursive: true);
    }
  });

  test('Item 24: migrates standalone script_* and novel_* AppFlowy documents', () {
    final scriptDocJson = {
      'document': {
        'type': 'page',
        'children': [
          {
            'type': 'script_scene',
            'data': {
              'delta': [
                {'insert': 'EXT. ROOFTOP - NIGHT'},
              ],
            },
          },
          {
            'type': 'script_character',
            'data': {
              'delta': [
                {'insert': 'MAYA'},
              ],
            },
          },
          {
            'type': 'script_dialogue',
            'data': {
              'delta': [
                {'insert': 'Look at the skyline.'},
              ],
            },
          },
        ],
      },
    };

    final migratedScript = WritingProjectMigration.migrateStandaloneDocumentJson(
      viewId: 'doc_view_42',
      title: 'Rooftop Opening',
      documentJson: scriptDocJson,
    );
    expect(migratedScript, isNotNull);
    expect(migratedScript!.type, WritingProjectType.screenplay);
    expect(migratedScript.documents.first.viewId, 'doc_view_42');
    expect(
      migratedScript.documents.first.screenplayLines.map((e) => e.type),
      [
        ScreenplayElementType.scene,
        ScreenplayElementType.character,
        ScreenplayElementType.dialogue,
      ],
    );
  });

  test('Item 13: unified .zip bundle roundtrips project, docs & assets', () async {
    final tmpDir = await Directory.systemTemp.createTemp('notely_zip_');
    try {
      final imgFile = File('${tmpDir.path}/cover.png');
      await imgFile.writeAsBytes([1, 2, 3, 4, 5]);

      final project = WritingProject(
        id: 'proj_zip_1',
        type: WritingProjectType.novel,
        title: 'Starfall Archive',
        coverImage: imgFile.path,
        folders: const [ProjectFolder(id: 'f1', name: 'Part I')],
        documents: const [
          ProjectDocument(
            id: 'd1',
            type: ProjectDocumentType.novel,
            name: 'Chapter 1',
            folderId: 'f1',
            contentText: 'The archive opened.',
          ),
        ],
      );

      final zipBytes = WritingProjectZipCodec.exportZipBytes(project);
      final restoreAssetsDir = '${tmpDir.path}/restored_assets';
      final imported = WritingProjectZipCodec.importZipBytes(
        zipBytes,
        assetsTargetDirPath: restoreAssetsDir,
      );

      expect(imported.title, 'Starfall Archive');
      expect(imported.folders.length, 1);
      expect(imported.documents.length, 1);
      expect(imported.documents.first.contentText, 'The archive opened.');
      expect(File(imported.coverImage).existsSync(), true);
    } finally {
      await tmpDir.delete(recursive: true);
    }
  });

  test('Item 17: @mention scanner finds appearances and rename updates links', () {
    final project = WritingProject(
      id: 'proj_m1',
      type: WritingProjectType.novel,
      title: 'Link Test',
      documents: const [
        ProjectDocument(
          id: 'ch_maya',
          type: ProjectDocumentType.character,
          name: 'Maya',
          characterDetail: CharacterProfileDetail(role: 'Lead'),
        ),
        ProjectDocument(
          id: 'sc_intro',
          type: ProjectDocumentType.novel,
          name: 'Chapter 1',
          contentText: '@Maya stepped onto the platform beside @[Maya](ch_maya).',
        ),
        ProjectDocument(
          id: 'sc_script',
          type: ProjectDocumentType.screenplay,
          name: 'Teaser',
          screenplayLines: [
            ScreenplayBlockLine(
              id: 'l1',
              type: ScreenplayElementType.action,
              text: '@Maya checks her watch.',
            ),
          ],
        ),
      ],
    );

    final appearances = ProjectMentionLinker.findAppearances(
      project: project,
      targetDoc: project.documents.first,
    );
    expect(appearances.length, 2);

    final renamed = ProjectMentionLinker.renameWorldDocAndPropagate(
      project: project,
      docId: 'ch_maya',
      newName: 'Elena',
    );
    expect(renamed.documents.first.name, 'Elena');
    expect(
      renamed.documents[1].contentText,
      '@Elena stepped onto the platform beside @[Elena](ch_maya).',
    );
    expect(
      renamed.documents[2].screenplayLines.first.text,
      '@Elena checks her watch.',
    );
  });
}
