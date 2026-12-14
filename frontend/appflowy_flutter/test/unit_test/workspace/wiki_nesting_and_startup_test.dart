import 'package:appflowy/workspace/application/settings/startup_page_service.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Item 8 - Wiki page storage & template nesting', () {
    test('Built-in Wiki subpages, databases, and linked views nest under Wiki root', () {
      final wiki = BuiltInTemplateBundles.wiki;
      final rootPage = wiki.pages.firstWhere((p) => p.refId == wiki.rootRef);
      expect(rootPage.parentRef, isNull);

      for (final page in wiki.pages.where((p) => p.refId != wiki.rootRef)) {
        final parentId = TemplateEngineService.resolveTemplatePageParentId(
          page: page,
          rootRef: wiki.rootRef,
          rootParentViewId: 'space_root',
          resolveRef: (ref) => 'real_$ref',
        );
        expect(parentId, isNot('space_root'));
      }

      for (final db in wiki.databases) {
        expect(db.parentPageRef, isNotEmpty);
        for (final lv in db.linkedViews) {
          expect(lv.parentPageRef, isNotEmpty);
        }
      }
    });

    test('resolveTemplatePageParentId prevents missing-parentRef subpages from leaking to space root',
        () {
      final orphanSubpage = TemplatePageSpec(
        refId: 'subpage_1',
        title: 'Child Without Explicit Parent',
      );

      final resolved = TemplateEngineService.resolveTemplatePageParentId(
        page: orphanSubpage,
        rootRef: 'wiki_home',
        rootParentViewId: 'space_root',
        resolveRef: (ref) => 'real_$ref',
      );
      expect(resolved, equals('real_wiki_home'));
    });
  });

  group('Item 8b - Startup page setting persistence & resolution', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('saves and loads specific startup page preference and resolves target view',
        () async {
      final prefs = StartupPagePreferenceService.instance;
      const desired = StartupPageSettings(
        mode: StartupPageMode.specificPage,
        specificViewId: 'view_dashboard',
        specificViewName: 'Personal Dashboard',
      );
      await prefs.save(desired);

      final loaded = await prefs.load();
      expect(loaded.mode, StartupPageMode.specificPage);
      expect(loaded.specificViewId, 'view_dashboard');

      final views = [
        ViewPB(id: 'view_notes', name: 'Quick Notes', layout: ViewLayoutPB.Document),
        ViewPB(id: 'view_dashboard', name: 'Personal Dashboard', layout: ViewLayoutPB.Document),
      ];
      final chosen = prefs.resolveStartupView(
        settings: loaded,
        views: views,
        fallbackLatestView: views.first,
      );
      expect(chosen?.id, 'view_dashboard');
    });

    test('falls back to latestView if configured specific page was deleted', () {
      final prefs = StartupPagePreferenceService.instance;
      const missing = StartupPageSettings(
        mode: StartupPageMode.specificPage,
        specificViewId: 'deleted_view',
      );
      final latest = ViewPB(id: 'fallback_1', name: 'Latest');
      final chosen = prefs.resolveStartupView(
        settings: missing,
        views: [latest],
        fallbackLatestView: latest,
      );
      expect(chosen?.id, 'fallback_1');
    });
  });
}
