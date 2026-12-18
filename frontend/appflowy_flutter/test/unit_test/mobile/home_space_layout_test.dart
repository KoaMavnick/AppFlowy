import 'package:appflowy/mobile/presentation/home/home_space/home_space.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 13 - Mobile Spaces Home Sections', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await WritingProjectStore.instance.reloadFromPrefs();
    });

    testWidgets(
        'renders Favorites, collapsible Projects dropdown, and Browse templates',
        (tester) async {
      await WritingProjectStore.instance.save(
        const WritingProject(
          id: 'p-1',
          title: 'Starship Noir',
          type: WritingProjectType.novel,
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  NotelyMobileFavoritesSection(),
                  NotelyMobileProjectsDropdown(),
                  NotelyBrowseTemplatesRow(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('Browse templates'), findsOneWidget);

      // Projects dropdown starts collapsed and expands on tap
      expect(find.text('Starship Noir'), findsNothing);
      await tester.tap(find.text('Projects'));
      await tester.pump();
      expect(find.text('Starship Noir'), findsOneWidget);
      // Drain NotelyCloudExtrasSync debounce timer triggered by WritingProjectStore.save.
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
