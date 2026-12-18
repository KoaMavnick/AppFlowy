import 'package:appflowy/plugins/writing/add_document_dialog.dart';
import 'package:appflowy/plugins/writing/writing_project_block.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 19 - Notion-like WritingProjectBlockWidget UI', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
    });

    tearDown(() {
      NotelyCloudExtrasSync.instance.stop();
    });

    testWidgets('replaces ChoiceChip pills with clean section menu & "..." actions',
        (tester) async {
      final project = WritingProjectCoordinator.buildStarterProject(
        title: 'Midnight Signal',
        type: WritingProjectType.novel,
      );
      await tester.runAsync(() => WritingProjectStore.instance.save(project));

      final node = writingProjectBlockNode(projectId: project.id);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WritingProjectBlockWidget(node: node),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // Zero ChoiceChip pill buttons should remain.
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Midnight Signal'), findsWidgets);
      expect(find.text('Overview'), findsOneWidget);

      // Overview renders Notion-like property labels cleanly.
      expect(find.text('Logline'), findsOneWidget);
      expect(find.text('Synopsis'), findsOneWidget);

      // Switch section via clean section menu dropdown.
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notes').last);
      await tester.pump();
      expect(find.text('Project Scratchpad & Notes'), findsOneWidget);

      // "..." actions menu contains Add document, Focus Mode, Compile PDF.
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text('Add document...'), findsOneWidget);
      expect(find.text('Focus Mode'), findsOneWidget);
      expect(find.text('Compile to PDF (.pdf)'), findsOneWidget);

      // Drain cloud sync debounce timer.
      await tester.pump(const Duration(milliseconds: 450));
    });

    testWidgets('document picker dialog renders unified Notion-style layout',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showAddProjectDocumentDialog(ctx),
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      expect(find.text('Add Document to Project'), findsOneWidget);
      expect(find.text('Filter document types...'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
    });
  });
}
