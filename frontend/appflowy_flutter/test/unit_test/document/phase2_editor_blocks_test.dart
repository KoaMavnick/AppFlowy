import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/document/application/page_appearance_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/action_button/action_button_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/breadcrumbs/breadcrumbs_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_store.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2 - Per-page appearance & offline layout blocks', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PageAppearanceService.instance.clearMemoryCache();
      SyncedBlockStore.instance.clearMemoryCache();
    });

    test('PageAppearanceService persists fullWidth, smallText, and fontStyle',
        () async {
      const viewId = 'view-page-1';
      await PageAppearanceService.instance.setFullWidth(viewId, true);
      await PageAppearanceService.instance.setSmallText(viewId, true);
      await PageAppearanceService.instance
          .setFontStyle(viewId, PageFontStyle.serif);

      expect(PageAppearanceService.instance.getSync(viewId).fullWidth, isTrue);
      expect(PageAppearanceService.instance.getSync(viewId).smallText, isTrue);
      expect(
        PageAppearanceService.instance.getSync(viewId).fontStyle,
        PageFontStyle.serif,
      );

      // Simulate restart by clearing memory cache and reloading from prefs.
      PageAppearanceService.instance.clearMemoryCache();
      final reloaded = await PageAppearanceService.instance.load(viewId);
      expect(reloaded.fullWidth, isTrue);
      expect(reloaded.smallText, isTrue);
      expect(reloaded.fontStyle, PageFontStyle.serif);
    });

    test('SyncedBlockStore persists revisions and broadcasts updates',
        () async {
      const syncId = 'sync-abc-123';
      final received = <SyncedBlockRecord>[];
      final sub = SyncedBlockStore.instance.streamFor(syncId).listen(received.add);

      final childNodes = [
        headingNode(level: 2, text: 'Workspace Banner'),
        paragraphNode(text: 'Synced across pages offline.'),
      ].map((n) => n.toJson()).toList();

      final saved = await SyncedBlockStore.instance.save(
        syncId: syncId,
        childrenJson: childNodes,
        originToken: 'instance-1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(saved.revision, 1);
      expect(received, hasLength(1));
      expect(received.first.childrenJson, hasLength(2));

      SyncedBlockStore.instance.clearMemoryCache();
      final reloaded = await SyncedBlockStore.instance.load(syncId);
      expect(reloaded, isNotNull);
      expect(reloaded!.revision, 1);
      expect(reloaded.childrenJson.length, 2);

      await sub.cancel();
    });

    test('ActionButtonBlock & Breadcrumbs & markdown helper round-trip cleanly',
        () {
      final buttonNode = actionButtonBlockNode(
        label: 'Add Scene',
        icon: '🎬',
        style: 'green',
        steps: const [
          ActionButtonStep(
            type: ActionStepType.createSubpage,
            title: 'Scene 2',
            pageKind: 'screenplay',
            openAfter: true,
          ),
          ActionButtonStep(
            type: ActionStepType.insertBlocks,
            content: '## Notes\n- [ ] Review dialogue',
          ),
        ],
      );
      expect(buttonNode.type, ActionButtonBlockKeys.type);
      expect(buttonNode.attributes[ActionButtonBlockKeys.label], 'Add Scene');

      final parsedNodes = DatabaseRowTemplateService.parseMarkdownLinesToNodes(
        '# Title\n- [ ] Todo item\n- Bullet\nPlain',
      );
      expect(parsedNodes.map((n) => n.type).toList(), [
        HeadingBlockKeys.type,
        TodoListBlockKeys.type,
        BulletedListBlockKeys.type,
        ParagraphBlockKeys.type,
      ]);

      final crumbs = breadcrumbsBlockNode();
      expect(crumbs.type, BreadcrumbsBlockKeys.type);

      final synced = syncedBlockNode(syncId: 'sb-1');
      expect(synced.type, SyncedBlockKeys.type);
      expect(synced.children, isNotEmpty);
    });

    test('Screenplay and Novel starter documents remain intact', () {
      final screenplay = NotelyPageTemplates.documentFor(
        NotelyPageKind.screenplay,
      );
      final novel = NotelyPageTemplates.documentFor(NotelyPageKind.novel);
      expect(screenplay.root.children, isNotEmpty);
      expect(novel.root.children, isNotEmpty);
    });

    testWidgets(
      'New Wiki Doc action button renders cleanly without step badge pill',
      (tester) async {
        final node = actionButtonBlockNode(label: 'New Wiki Doc');
        final doc = Document.blank()..insert([0], [node]);
        final state = EditorState(document: doc);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 480,
                child: AppFlowyEditor(
                  editorState: state,
                  shrinkWrap: true,
                  blockComponentBuilders: {
                    ...standardBlockComponentBuilderMap,
                    ActionButtonBlockKeys.type:
                        ActionButtonBlockComponentBuilder(),
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('New Wiki Doc'), findsOneWidget);
        expect(find.textContaining('step'), findsNothing);
      },
    );
  });
}
