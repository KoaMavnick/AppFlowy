import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_card_block.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
    NotelyCloudExtrasSync.instance.stop();
    await ProductivityStore.instance.saveCounters(const []);
    await ProductivityStore.instance.saveQuickTasks(const []);
  });

  tearDown(() {
    NotelyCloudExtrasSync.instance.stop();
  });

  testWidgets(
      'NotelyCard supports free W+H resize handles, double-tap reset, missing file state, and live counter/todo embeds',
      (tester) async {
    await tester.runAsync(() async {
      await ProductivityStore.instance.saveCounters([
        const NotelyCounterItem(
          id: 'card-ctr-1',
          label: 'Chapters',
          value: 5,
        ),
      ]);
      await ProductivityStore.instance.saveQuickTasks([
        const GlobalTaskItem(
          id: 'card-t-1',
          title: 'Edit scene 4',
        ),
      ]);
    });

    final counterCard = notelyCardNode(
      title: 'Writing Tally',
      targetId: 'card-ctr-1',
      embedMode: NotelyCardEmbedMode.counter,
    );
    final todoCard = notelyCardNode(
      title: 'Next Up',
      embedMode: NotelyCardEmbedMode.todoList,
    );
    final missingCard = notelyCardNode(
      title: 'Removed Spec',
      targetType: NotelyCardTargetType.file,
      targetId: '/tmp/definitely_missing_notely_card_file_12345.txt',
    );
    final doc = Document.blank()
      ..insert([0], [counterCard, todoCard, missingCard]);
    final editorState = EditorState(document: doc);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                NotelyCardBlockKeys.type: NotelyCardBlockComponentBuilder(),
                NotelyCardGroupBlockKeys.type:
                    NotelyCardGroupBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));

    // Missing file state
    expect(find.text('Missing'), findsOneWidget);
    expect(
      find.text('Target deleted or moved — click to re-link'),
      findsOneWidget,
    );

    // Live counter embed inside card
    expect(find.text('Chapters: 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Increment card counter'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Chapters: 6'), findsOneWidget);

    // Live todo toggle inside card
    await tester.tap(find.text('Edit scene 4'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 80));
    expect(ProductivityStore.instance.tasksNotifier.value.first.done, isTrue);

    // Free width + height drag resize on first card
    final wHandle = find.byTooltip('Resize card width (double-click to reset)').first;
    await tester.drag(wHandle, const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      (counterCard.attributes[NotelyCardBlockKeys.widthPx] as num?)?.toDouble(),
      isNotNull,
    );

    final hHandle = find.byTooltip('Resize card height (double-click to reset)').first;
    await tester.drag(hHandle, const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      (counterCard.attributes[NotelyCardBlockKeys.heightPx] as num?)?.toDouble(),
      isNotNull,
    );

    // Diagonal double-tap resets both W and H to null (auto)
    final cornerHandle = find.byTooltip('Resize card (double-click to reset)').first;
    await tester.tap(cornerHandle);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(cornerHandle);
    await tester.pump(const Duration(milliseconds: 120));
    expect(counterCard.attributes[NotelyCardBlockKeys.widthPx], isNull);
    expect(counterCard.attributes[NotelyCardBlockKeys.heightPx], isNull);

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  testWidgets('CardGroup wraps cleanly at narrow mobile width without overflow',
      (tester) async {
    final group = notelyCardGroupNode(
      columns: 4,
      cards: [
        notelyCardNode(title: 'Alpha Card'),
        notelyCardNode(title: 'Beta Card'),
        notelyCardNode(title: 'Gamma Card'),
      ],
    );
    final doc = Document.blank()..insert([0], [group]);
    final editorState = EditorState(document: doc);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                NotelyCardBlockKeys.type: NotelyCardBlockComponentBuilder(),
                NotelyCardGroupBlockKeys.type:
                    NotelyCardGroupBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('Alpha Card'), findsOneWidget);
    expect(find.text('Beta Card'), findsOneWidget);
    expect(find.text('Gamma Card'), findsOneWidget);

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  test('TemplateIdRemapper remaps notely_card target_id references', () {
    final bundle = TemplateBundle(
      id: 'tpl-card-test',
      name: 'Card Ref Bundle',
      description: 'Card ref bundle',
      rootRef: 'home',
      pages: [
        TemplatePageSpec(
          refId: 'home',
          title: 'Home',
          documentNodes: [
            notelyCardNode(
              title: 'Go Sub',
              targetType: NotelyCardTargetType.page,
              targetId: '@ref:sub_page',
            ).toJson(),
          ],
        ),
        const TemplatePageSpec(
          refId: 'sub_page',
          title: 'Sub',
          parentRef: 'home',
        ),
      ],
    );

    final remapper = TemplateIdRemapper.allocate(bundle);
    final remappedNodes = remapper.remapNodes(bundle.pages.first.documentNodes);
    final attrs = remappedNodes.first['data'] as Map<String, dynamic>? ??
        remappedNodes.first['attributes'] as Map<String, dynamic>;
    expect(attrs['target_id'], remapper.resolve('@ref:sub_page'));
    expect(attrs['target_id'], isNot('@ref:sub_page'));
  });
}
