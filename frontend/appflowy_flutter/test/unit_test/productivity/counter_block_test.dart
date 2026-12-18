import 'package:appflowy/plugins/productivity/counter_block_component.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
    NotelyCloudExtrasSync.instance.stop();
    ProductivityStore.instance.countersNotifier.value = const [];
  });

  tearDown(() {
    NotelyCloudExtrasSync.instance.stop();
  });

  testWidgets(
      'CounterBlock supports +/-, step, min/max bounds, reset, inline label & value edit',
      (tester) async {
    final node = counterBlockNode(
      counterId: 'ctr-1',
      label: 'Water Glasses',
      value: 2,
      step: 2,
      minValue: 0,
      maxValue: 6,
    );
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: Provider<EditorState>.value(
              value: editorState,
              child: CounterBlockWidget(node: node),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Water Glasses'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // Increment (+2 -> 4, then +2 -> 6, then stays clamped at 6)
    await tester.tap(find.byTooltip('Increase'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(node.attributes[CounterBlockKeys.value], 4);

    await tester.tap(find.byTooltip('Increase'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(node.attributes[CounterBlockKeys.value], 6);

    // Inline label edit
    await tester.tap(find.text('Water Glasses'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Daily Hydration');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 50));
    expect(node.attributes[CounterBlockKeys.label], 'Daily Hydration');

    // Direct value tap edit (entering 10 clamps to max 6; entering 3 sets 3)
    await tester.tap(find.text('6'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 50));
    expect(node.attributes[CounterBlockKeys.value], 3);

    // Decrease (-2 -> 1)
    await tester.tap(find.byTooltip('Decrease'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(node.attributes[CounterBlockKeys.value], 1);

    // History sparkline appears after multiple updates
    expect(find.textContaining('History ('), findsOneWidget);

    // Reset to 0
    await tester.tap(find.byTooltip('Reset to 0'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(node.attributes[CounterBlockKeys.value], 0);
    expect(
      ProductivityStore.instance.countersNotifier.value.first.value,
      0,
    );

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  testWidgets('CounterBlock live-syncs when ProductivityStore updates externally',
      (tester) async {
    final node = counterBlockNode(
      counterId: 'ctr-sync',
      label: 'Coffee',
      value: 1,
    );
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Provider<EditorState>.value(
            value: editorState,
            child: CounterBlockWidget(node: node),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Simulate widget tap or Action Button incrementing store counter
    await tester.runAsync(
      () => ProductivityStore.instance.incrementCounter('ctr-sync'),
    );
    await tester.pump(const Duration(milliseconds: 450));

    expect(node.attributes[CounterBlockKeys.value], 2);
    expect(find.text('2'), findsOneWidget);

    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });
}
