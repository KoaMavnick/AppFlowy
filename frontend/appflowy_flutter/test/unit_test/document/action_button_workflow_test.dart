import 'package:appflowy/plugins/document/presentation/editor_plugins/action_button/action_button_block_component.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      'Legacy ActionButton loads safely and supports filled/plain variants, alignment & resize',
      (tester) async {
    // Legacy node missing variant/size/alignment/width_px
    final legacyNode = Node(
      type: ActionButtonBlockKeys.type,
      attributes: const {
        ActionButtonBlockKeys.label: 'Quick Add',
        ActionButtonBlockKeys.icon: '⚡',
        ActionButtonBlockKeys.style: 'primary',
        ActionButtonBlockKeys.stepsJson: '[]',
      },
    );
    final customNode = actionButtonBlockNode(
      label: 'Publish',
      icon: '🚀',
      variant: 'filled',
      size: 'large',
      alignment: 'center',
      widthPx: 220,
      steps: const [
        ActionButtonStep(
          type: ActionStepType.copyText,
          content: 'Copied!',
        ),
      ],
    );
    final doc = Document.blank()..insert([0], [legacyNode, customNode]);
    final editorState = EditorState(document: doc);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 520,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                ActionButtonBlockKeys.type: ActionButtonBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Quick Add'), findsOneWidget);
    expect(find.text('Publish'), findsOneWidget);

    // Drag resize handle on the first button right-ward, then double-tap to reset
    final handle = find.byTooltip('Drag to resize width (double-click to reset)').first;
    await tester.drag(handle, const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      (legacyNode.attributes[ActionButtonBlockKeys.widthPx] as num?)?.toDouble(),
      isNotNull,
    );

    // Double-tap resets width_px back to null
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 120));
    expect(legacyNode.attributes[ActionButtonBlockKeys.widthPx], isNull);

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  testWidgets(
      'ActionButton executes ordered multi-action workflow (counter, todo, insertBlocks, copy)',
      (tester) async {
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.runAsync(() async {
      await ProductivityStore.instance.saveCounters([
        const NotelyCounterItem(
          id: 'btn-ctr-1',
          label: 'Runs',
          value: 4,
        ),
      ]);
      await ProductivityStore.instance.saveQuickTasks([
        const GlobalTaskItem(
          id: 'btn-task-1',
          title: 'Deploy checklist',
        ),
      ]);
    });

    final btnNode = actionButtonBlockNode(
      label: 'Run Workflow',
      variant: 'plain',
      alignment: 'right',
      steps: const [
        ActionButtonStep(
          type: ActionStepType.incrementCounter,
          targetViewId: 'btn-ctr-1',
          content: '3',
        ),
        ActionButtonStep(
          type: ActionStepType.toggleTodo,
          targetViewId: 'btn-task-1',
        ),
        ActionButtonStep(
          type: ActionStepType.insertBlocks,
          content: '- [ ] Verified release',
        ),
        ActionButtonStep(
          type: ActionStepType.copyText,
          content: 'Workflow Complete',
        ),
      ],
    );

    final doc = Document.blank()..insert([0], [btnNode]);
    final editorState = EditorState(document: doc);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 520,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                ActionButtonBlockKeys.type: ActionButtonBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Run Workflow'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 450));

    expect(ProductivityStore.instance.countersNotifier.value.first.value, 7);
    expect(ProductivityStore.instance.tasksNotifier.value.first.done, isTrue);
    expect(doc.root.children.length, 2);
    expect(doc.root.children[1].delta?.toPlainText(), 'Verified release');
    expect(copiedText, 'Workflow Complete');

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });
}
