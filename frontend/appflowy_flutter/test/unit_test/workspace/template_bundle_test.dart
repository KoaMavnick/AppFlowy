import 'dart:convert';

import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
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
}
