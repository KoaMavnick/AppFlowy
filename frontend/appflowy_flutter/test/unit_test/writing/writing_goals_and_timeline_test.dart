import 'package:appflowy/plugins/writing/writing_goals_panel.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 21 - Net-New Progress, Goals & Timeline UI', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
    });

    tearDown(() {
      NotelyCloudExtrasSync.instance.stop();
    });

    test('tracks net-new word & screenplay page credit without negative credit',
        () async {
      final script = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.screenplay,
        title: 'Pilot',
      );
      final doc = script.activeDocuments.first;
      final day1 = DateTime(2026, 12, 14);

      final updated1 = await WritingProjectStore.instance.recordDocumentWordProgress(
        project: script,
        docId: doc.id,
        newWordCount: 160,
        nowOverride: day1,
      );
      expect(updated1.wordsWrittenToday, 160);
      expect(updated1.currentStreak, 1);

      // Deleting words never subtracts from today's net credit.
      final updated2 = await WritingProjectStore.instance.recordDocumentWordProgress(
        project: updated1,
        docId: doc.id,
        newWordCount: 90,
        nowOverride: day1,
      );
      expect(updated2.wordsWrittenToday, 160);
    });

    testWidgets('WritingGoalsPanel defaults screenplay to pages with zero PRO badges',
        (tester) async {
      final script = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.screenplay,
        title: 'Feature Film',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WritingGoalsPanel(
              project: script,
              activeDocument: script.activeDocuments.first,
              onUpdateProject: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Set Goal'), findsOneWidget);
      expect(find.text('PRO'), findsNothing);
    });
  });
}
