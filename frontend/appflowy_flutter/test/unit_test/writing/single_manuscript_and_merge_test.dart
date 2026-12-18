import 'package:appflowy/plugins/writing/novel_studio_editor.dart';
import 'package:appflowy/plugins/writing/writing_project_migration.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 20 - Single Continuous Manuscript & Reversible Merge', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
    });

    test('new novel projects start with one continuous manuscript with headings',
        () {
      final project = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.novel,
        title: 'Harbor Lights',
      );
      final novelDocs = project.activeDocuments
          .where((d) => d.type == ProjectDocumentType.novel)
          .toList();

      expect(novelDocs.length, 1);
      final outline = ManuscriptHeadingParser.parseOutline(
        novelDocs.first.contentText,
      );
      expect(
        outline.any((e) => e.level == 1 && e.title.contains('Chapter 1')),
        isTrue,
      );
      expect(outline.any((e) => e.isSceneBreak), isTrue);
    });

    test('reorders top-level chapters in one continuous document', () {
      const text = '# Chapter 1\nFirst line.\n\n# Chapter 2\nSecond line.';
      final reordered = ManuscriptHeadingParser.reorderTopLevelChapters(
        text,
        0,
        2,
      );
      expect(reordered.startsWith('# Chapter 2'), isTrue);
      expect(reordered, contains('# Chapter 1\nFirst line.'));
    });

    test('optional reversible merge backs up split chapters and restores losslessly',
        () async {
      final splitProject = WritingProject(
        id: 'legacy_novel_1',
        type: WritingProjectType.novel,
        title: 'Split Trilogy',
        documents: const [
          ProjectDocument(
            id: 'd1',
            type: ProjectDocumentType.novel,
            name: 'Chapter 1',
            contentText: 'Opening text.',
          ),
          ProjectDocument(
            id: 'd2',
            type: ProjectDocumentType.novel,
            name: 'Chapter 2',
            order: 1,
            contentText: 'Middle text.',
          ),
        ],
      );

      final merged = await WritingProjectMigration.mergeNovelDocumentsIntoOne(
        splitProject,
      );
      final mergedNovels = merged.activeDocuments
          .where((d) => d.type == ProjectDocumentType.novel)
          .toList();

      expect(mergedNovels.length, 1);
      expect(mergedNovels.first.contentText, contains('# Chapter 1\n\nOpening text.'));
      expect(mergedNovels.first.contentText, contains('# Chapter 2\n\nMiddle text.'));
      expect(
        await WritingProjectMigration.hasMergeBackup('legacy_novel_1'),
        isTrue,
      );

      final restored =
          await WritingProjectMigration.restoreMergedManuscriptBackup(merged);
      expect(restored, isNotNull);
      final restoredNovels = restored!.activeDocuments
          .where((d) => d.type == ProjectDocumentType.novel)
          .toList();
      expect(restoredNovels.length, 2);
      expect(restoredNovels[0].contentText, 'Opening text.');
      expect(restoredNovels[1].contentText, 'Middle text.');
    });
  });
}
