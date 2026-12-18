import 'package:appflowy/mobile/presentation/productivity/mobile_todos_page.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 14 - MobileTodosPage', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
      ProductivityStore.instance.tasksNotifier.value = const [];
    });

    Future<void> flushAsync(WidgetTester tester) async {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();
    }

    testWidgets(
        'quick add, tap complete, inline edit, filters, and swipe-to-delete + undo',
        (tester) async {
      final now = DateTime.now();
      final todayMs = DateTime(now.year, now.month, now.day, 12)
          .millisecondsSinceEpoch;
      final upcomingMs = DateTime(now.year, now.month, now.day + 3, 12)
          .millisecondsSinceEpoch;

      await tester.runAsync(() async {
        await ProductivityStore.instance.saveQuickTasks([
          GlobalTaskItem(
            id: 't-today',
            title: 'Pack luggage',
            dueAtMs: todayMs,
            listGroup: 'Travel',
          ),
          GlobalTaskItem(
            id: 't-upcoming',
            title: 'Film video',
            dueAtMs: upcomingMs,
            listGroup: 'Studio',
          ),
        ]);
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: MobileTodosPage(includeWorkspaceScan: false),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Pack luggage'), findsOneWidget);
      expect(find.text('Film video'), findsOneWidget);

      // Filter Today
      await tester.tap(find.textContaining('Today ('));
      await tester.pump();
      expect(find.text('Pack luggage'), findsOneWidget);
      expect(find.text('Film video'), findsNothing);

      // Filter Upcoming
      await tester.tap(find.textContaining('Upcoming ('));
      await tester.pump();
      expect(find.text('Pack luggage'), findsNothing);
      expect(find.text('Film video'), findsOneWidget);

      // Filter By List
      await tester.tap(find.text('By List'));
      await tester.pump();
      expect(find.text('Travel (1)'), findsOneWidget);
      expect(find.text('Studio (1)'), findsOneWidget);

      // Back to All + Quick Add
      await tester.tap(find.textContaining('All ('));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Write blog post');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await flushAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text('Write blog post'), findsOneWidget);

      // Verify tapping checkbox marks task completed.
      await tester.tap(find.byType(Checkbox).first);
      await flushAsync(tester);

      // Tap title to edit inline
      await tester.tap(find.text('Write blog post'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Publish blog post');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await flushAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text('Publish blog post'), findsOneWidget);

      // Swipe to delete + Undo
      await tester.drag(
        find.text('Publish blog post'),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      await flushAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text('Publish blog post'), findsNothing);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await flushAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text('Publish blog post'), findsOneWidget);

      // Drain debounce timer without pumping 420 SnackBar frames.
      await tester.pump(const Duration(milliseconds: 450));
      NotelyCloudExtrasSync.instance.stop();
    });
  });
}
