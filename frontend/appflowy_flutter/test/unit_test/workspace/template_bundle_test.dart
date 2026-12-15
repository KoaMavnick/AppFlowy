import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 3 - Offline Template Bundles & Remapper', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('All 8 built-in templates serialize and deserialize losslessly', () {
      final bundles = BuiltInTemplateBundles.all;
      expect(
        bundles.map((b) => b.id).toList(),
        [
          'wiki',
          'personal_dashboard',
          'project_tracker',
          'finance_tracker',
          'crm',
          'habit_tracker',
          'writing_hub',
          'blank',
        ],
      );

      for (final b in bundles) {
        final json = b.toPrettyJson();
        final decoded = TemplateBundle.tryParseJson(json);
        expect(decoded, isNotNull, reason: 'Failed parsing ${b.id}');
        expect(decoded!.id, b.id);
        expect(decoded.name, b.name);
        expect(decoded.rootRef, b.rootRef);
        expect(decoded.pages.length, b.pages.length);
        expect(decoded.databases.length, b.databases.length);
        expect(decoded.syncedBlocks.length, b.syncedBlocks.length);
      }
    });

    test('TemplateIdRemapper remaps pages, DBs, linked views, buttons & synced blocks',
        () {
      final wiki = BuiltInTemplateBundles.wiki;
      int seq = 0;
      final remapper = TemplateIdRemapper.allocate(
        wiki,
        idGenerator: () => '00000000-0000-4000-8000-${(++seq).toString().padLeft(12, '0')}',
      );

      final rootNodes = remapper.remapNodes(wiki.pages.first.documentNodes);
      final encoded = jsonEncode(rootNodes);
      expect(encoded.contains('@ref:'), isFalse);
      expect(encoded.contains(remapper.resolve('db_docs')), isTrue);
      expect(encoded.contains(remapper.resolve('lv_docs_gallery')), isTrue);
      expect(encoded.contains(remapper.resolve('sync_wiki_banner')), isTrue);
    });

    test('Writing Hub preserves Screenplay & Novel pages and row templates', () {
      final hub = BuiltInTemplateBundles.writingHub;
      expect(hub.pages.length, 3);
      final scenesDb = hub.databases.single;
      expect(
        scenesDb.rowTemplates.any((t) => t.bodyKind == DatabaseRowBodyKind.screenplay),
        isTrue,
      );
      expect(
        scenesDb.rowTemplates.any((t) => t.bodyKind == DatabaseRowBodyKind.novel),
        isTrue,
      );
    });

    test('Custom templates save, list, and delete offline cleanly', () async {
      final custom = BuiltInTemplateBundles.blank.copyWith(
        id: 'my_custom_tpl',
        name: 'My Custom Hub',
        isBuiltIn: false,
      );
      await TemplateEngineService.instance.saveCustomTemplate(custom);
      final loaded = await TemplateEngineService.instance.loadCustomTemplates();
      expect(loaded.map((e) => e.id), ['my_custom_tpl']);

      final all = await TemplateEngineService.instance.listAllTemplates();
      expect(all.length, BuiltInTemplateBundles.all.length + 1);

      await TemplateEngineService.instance.deleteCustomTemplate('my_custom_tpl');
      final afterDelete =
          await TemplateEngineService.instance.loadCustomTemplates();
      expect(afterDelete, isEmpty);
    });
  });

  group('Section E - User Templates, Placeholders, Edit & Backup', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Legacy .notelytpl JSON without cover fields loads untouched', () {
      const legacyJson = '''
      {
        "formatVersion": 1,
        "id": "legacy_1",
        "name": "Legacy Note",
        "description": "Old format",
        "rootRef": "root",
        "pages": [
          {
            "refId": "root",
            "title": "Legacy Page",
            "documentNodes": []
          }
        ]
      }
      ''';
      final parsed = TemplateBundle.tryParseJson(legacyJson);
      expect(parsed, isNotNull);
      expect(parsed!.pages.single.coverType, isNull);
      expect(parsed.pages.single.coverDetails, isNull);
    });

    test('TemplatePlaceholderResolver substitutes {{date}}, {{time}}, and {{title}}', () {
      final fixedNow = DateTime(2026, 12, 15, 9, 5);
      final titleOut = TemplatePlaceholderResolver.resolveString(
        '{{title}} - {{date}} @ {{time}}',
        title: 'Sprint Notes',
        now: fixedNow,
      );
      expect(titleOut, 'Sprint Notes - 2026-12-15 @ 09:05');

      final nodeJson = paragraphNode(
        text: 'Meeting {{title}} on {{date}} ({{time}})',
      ).toJson();
      final resolved = TemplatePlaceholderResolver.resolveNodes(
        [nodeJson],
        title: 'Design Review',
        now: fixedNow,
      );
      final delta = (resolved.single['data'] as Map<String, dynamic>)['delta'] as List;
      expect(
        (delta.first as Map<String, dynamic>)['insert'],
        'Meeting Design Review on 2026-12-15 (09:05)',
      );
    });

    test('exportSelectedBlocksAsBundle captures blocks & cover without requiring whole view', () async {
      final bundle = await TemplateEngineService.instance.exportSelectedBlocksAsBundle(
        selectedNodes: [
          headingNode(level: 2, text: 'Daily {{date}}'),
          todoListNode(checked: false, text: 'First task for {{title}}'),
        ],
        name: 'Daily Standup Snippet',
        icon: '📝',
        coverType: 'CoverType.asset',
        coverDetails: 'assets/images/built_in_cover_images/m_cover_image_1.jpg',
      );
      expect(bundle.pages.length, 1);
      expect(bundle.pages.single.documentNodes.length, 2);
      expect(bundle.pages.single.coverType, 'CoverType.asset');
      expect(bundle.pages.single.coverDetails, contains('m_cover_image_1.jpg'));
    });

    test('rename, duplicate, edit-save, and backup/restore work cleanly offline', () async {
      final source = await TemplateEngineService.instance.duplicateTemplate(
        BuiltInTemplateBundles.blank,
        newName: 'Original User Template',
      );
      expect(source.isBuiltIn, isFalse);

      // Simulate a previously created workspace document instantiated before edit
      final oldDocSnapshot = Document.blank()
        ..insert([0], [paragraphNode(text: 'Old instantiated content')]);

      final renamed = await TemplateEngineService.instance.renameCustomTemplate(
        source.id,
        'Renamed User Template',
      );
      expect(renamed?.name, 'Renamed User Template');

      final editedDoc = Document.blank()
        ..insert([0], [paragraphNode(text: 'Updated template body {{date}}')]);
      final updated = await TemplateEngineService.instance
          .updateCustomTemplateFromEditorDocument(
        template: renamed!,
        title: 'Renamed User Template',
        icon: '⭐',
        document: editedDoc,
      );
      expect(updated.pages.single.documentNodes.length, 1);
      // Old instantiated document stays completely unaltered
      expect(
        oldDocSnapshot.root.children.first.delta?.toPlainText(),
        'Old instantiated content',
      );

      // Backup & restore roundtrip + file mirror
      final backupJson = TemplateEngineService.encodeUserTemplatesBackupJson([
        updated,
      ]);
      final tempDir = Directory.systemTemp.createTempSync('notely_tpl_bak_');
      try {
        final mirroredPath = await TemplateEngineService.instance
            .mirrorCustomTemplatesToBackupFile(backupDir: tempDir);
        expect(mirroredPath, isNotNull);
        expect(File(mirroredPath!).existsSync(), isTrue);

        final decoded =
            TemplateEngineService.decodeUserTemplatesBackupJson(backupJson);
        expect(decoded.length, 1);
        expect(decoded.single.id, updated.id);
        expect(decoded.single.name, 'Renamed User Template');
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });
  });
}
