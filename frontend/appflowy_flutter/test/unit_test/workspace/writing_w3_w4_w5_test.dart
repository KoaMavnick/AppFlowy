import 'dart:convert';

import 'package:appflowy/plugins/writing/novel_studio_editor.dart';
import 'package:appflowy/plugins/writing/screenplay_analysis_and_export.dart';
import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('W3 Screenplay pagination injects (CONT\'D) and (MORE) across page breaks', () {
    final lines = <ScreenplayBlockLine>[
      const ScreenplayBlockLine(
        id: 's1',
        type: ScreenplayElementType.scene,
        text: 'INT. LAB - NIGHT',
        sceneNumber: '1',
      ),
      const ScreenplayBlockLine(
        id: 'c1',
        type: ScreenplayElementType.character,
        text: 'ALEX',
      ),
      const ScreenplayBlockLine(
        id: 'd1',
        type: ScreenplayElementType.dialogue,
        text: 'Check the gauges.',
      ),
      const ScreenplayBlockLine(
        id: 'a1',
        type: ScreenplayElementType.action,
        text: 'Sparks fly across the bench.',
      ),
      const ScreenplayBlockLine(
        id: 'c2',
        type: ScreenplayElementType.character,
        text: 'ALEX',
      ),
      for (int i = 0; i < 60; i++)
        ScreenplayBlockLine(
          id: 'pad_$i',
          type: ScreenplayElementType.dialogue,
          text: 'Line $i of sustained speech.',
        ),
    ];

    final pages = ScreenplayAnalyzer.paginate(lines);
    expect(pages.length, 2);
    expect(pages.first.last.showMoreAfter, true);
    final secondAlex = pages.first.firstWhere((p) => p.line.id == 'c2');
    expect(secondAlex.showContdSuffix, true);
  });

  test('W3 Scene reorder, diagnostics, Fountain & basic FDX export', () {
    const lines = [
      ScreenplayBlockLine(
        id: 'sc1',
        type: ScreenplayElementType.scene,
        text: 'INT. CAFE - DAY',
        sceneNumber: '1',
      ),
      ScreenplayBlockLine(
        id: 'ac1',
        type: ScreenplayElementType.action,
        text: 'The the waiter pours coffee.',
      ),
      ScreenplayBlockLine(
        id: 'sc2',
        type: ScreenplayElementType.scene,
        text: 'EXT. STREET - NIGHT',
        sceneNumber: '2',
      ),
      ScreenplayBlockLine(
        id: 'ch_orphan',
        type: ScreenplayElementType.character,
        text: 'MAYA',
      ),
    ];

    final reordered = ScreenplayAnalyzer.reorderScenes(
      lines: lines,
      oldSceneIndex: 1,
      newSceneIndex: 0,
    );
    expect(reordered.first.id, 'sc2');

    final fmtIssues = ScreenplayAnalyzer.checkFormatting(lines);
    expect(fmtIssues.any((i) => i.lineId == 'ch_orphan'), true);

    final spellIssues = ScreenplayAnalyzer.checkOfflineSpelling(lines);
    expect(spellIssues, isNotEmpty);

    const doc = ProjectDocument(
      id: 'd_script',
      type: ProjectDocumentType.screenplay,
      name: 'Harbor',
      screenplayLines: lines,
    );
    expect(ScreenplayAnalyzer.toFountainText(doc), contains('INT. CAFE - DAY #1#'));
    expect(
      ScreenplayAnalyzer.toBasicFinalDraftFdx(doc),
      contains('<FinalDraft DocumentType="Script"'),
    );
  });

  test('W4 EpubBookCompiler writes valid mimetype, OPF, nav, and chapter XHTML', () {
    const project = WritingProject(
      id: 'p_epub',
      type: WritingProjectType.novel,
      title: 'Sea of Glass',
      author: 'J. Writer',
    );
    const chapters = [
      ProjectDocument(
        id: 'c1',
        type: ProjectDocumentType.novel,
        name: 'Chapter 1',
        contentText: 'First paragraph.\n\n* * *\n\nSecond scene.',
      ),
    ];

    final bytes = EpubBookCompiler.compileEpubBytes(project, chapters: chapters);
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toSet();
    expect(names.contains('mimetype'), true);
    expect(names.contains('META-INF/container.xml'), true);
    expect(names.contains('OEBPS/content.opf'), true);
    expect(names.contains('OEBPS/nav.xhtml'), true);
    expect(names.contains('OEBPS/chapter_1.xhtml'), true);

    final opfFile =
        archive.files.firstWhere((f) => f.name == 'OEBPS/content.opf');
    expect(utf8.decode(opfFile.content as List<int>), contains('Sea of Glass'));
  });

  test('W5 Net-New Writing Rule, deadline skip-days, and history streak log', () async {
    SharedPreferences.setMockInitialValues({});

    // Net-new rule: forward growth counts; deletion never gives negative credit
    final r1 = NetNewWritingCalculator.computeDelta(
      currentWordCount: 200,
      previousWatermark: 0,
    );
    expect(r1.netCredit, 200);
    expect(r1.updatedWatermark, 200);

    final rDel = NetNewWritingCalculator.computeDelta(
      currentWordCount: 120,
      previousWatermark: 200,
    );
    expect(rDel.netCredit, 0);
    expect(rDel.updatedWatermark, 200);

    final rRecover = NetNewWritingCalculator.computeDelta(
      currentWordCount: 250,
      previousWatermark: 200,
    );
    expect(rRecover.netCredit, 50);
    expect(rRecover.updatedWatermark, 250);

    // Deadline calculation skipping weekends (6, 7)
    const spec = WritingGoalSpec(
      deadlineTarget: 1000,
      deadlineDateIso: '2026-12-20',
      skipWeekdays: [6, 7],
    );
    // Mon Dec 14..Fri Dec 18 = 5 active days (Sat 19 & Sun 20 skipped)
    final daily = spec.requiredDailyForDeadline(
      currentCompleted: 0,
      nowOverride: DateTime(2026, 12, 14),
    );
    expect(daily, 200);

    const project = WritingProject(
      id: 'p_goals',
      type: WritingProjectType.novel,
      title: 'Goals Novel',
      documents: [
        ProjectDocument(
          id: 'doc_1',
          type: ProjectDocumentType.novel,
          name: 'Ch 1',
        ),
      ],
    );
    final updated = await WritingProjectStore.instance.recordDocumentWordProgress(
      project: project,
      docId: 'doc_1',
      newWordCount: 350,
      nowOverride: DateTime(2026, 12, 14),
    );
    expect(updated.wordsWrittenToday, 350);
    expect(updated.currentStreak, 1);
    expect(updated.writingHistory.single.netNewWords, 350);
  });
}
