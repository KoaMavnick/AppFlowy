import 'dart:convert';
import 'dart:typed_data';

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Section B (Items 9-14) - Project-Based Writing (Novel & Screenplay)', () {
    test('buildStarterProject creates Novel & Screenplay with beats, scenes, chars & locations',
        () {
      final novel = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.novel,
        title: 'The Quiet Tide',
      );
      expect(novel.type, WritingProjectType.novel);
      expect(novel.beats.length, 8);
      expect(novel.characters, isNotEmpty);
      expect(novel.locations, isNotEmpty);
      expect(novel.worldbuilding, isNotEmpty);

      final script = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.screenplay,
        title: 'Midnight Signal',
      );
      expect(script.type, WritingProjectType.screenplay);
      expect(script.beats.length, 15); // Save the Cat
      expect(script.scenes.first.sceneNumber, '1');
    });

    test('split, merge, character @mention appearance scan, and daily streak tracking', () {
      var proj = WritingProjectCoordinator.buildStarterProject(
        type: WritingProjectType.novel,
        title: 'Harbor',
      );
      proj = proj.copyWith(
        scenes: [
          const WritingScene(
            id: 's1',
            chapterTitle: 'Ch 1',
            title: 'Opening',
            bodyText: 'First half with @Maya walking.\n\nSecond half arrives.',
          ),
        ],
      );

      final appearances = analyzeCharacterAppearances(proj);
      expect(appearances['char_1']?.length, 1);

      final split = splitSceneInProject(
        proj.scenes,
        sceneId: 's1',
        splitOffset: 32,
        secondSceneId: 's2',
      );
      expect(split.length, 2);
      expect(split[0].bodyText, contains('First half'));
      expect(split[1].bodyText, contains('Second half'));

      final merged = mergeWithNextScene(split, sceneId: 's1');
      expect(merged.length, 1);
      expect(merged.first.bodyText, contains('First half'));
      expect(merged.first.bodyText, contains('Second half'));

      final day1 = DateTime(2026, 6, 1, 10);
      final day2 = DateTime(2026, 6, 2, 10);
      final p1 = WritingProjectStore.instance.applyWordProgress(
        proj,
        oldTotalWords: 0,
        newTotalWords: 120,
        nowOverride: day1,
      );
      expect(p1.currentStreak, 1);
      expect(p1.wordsWrittenToday, 120);

      final p2 = WritingProjectStore.instance.applyWordProgress(
        p1,
        oldTotalWords: 120,
        newTotalWords: 260,
        nowOverride: day2,
      );
      expect(p2.currentStreak, 2);
      expect(p2.wordsWrittenToday, 140);
      expect(p2.bestStreak, 2);
    });

    test('Fountain import/export, DOCX zip archive, PDF output & single-unit bundle round-trip',
        () async {
      const sampleFountain = '''
Title: Night Train
Author: Koa

INT. TRAIN CAR - NIGHT

Rain taps the glass.

ELENA
(whispering)
We're not alone.

CUT TO:

EXT. STATION - DAWN

The engine slows to a halt.
''';
      final parsed = FountainCodec.parse(
        sampleFountain,
        projectId: 'proj_fountain',
      );
      expect(parsed.title, 'Night Train');
      expect(parsed.author, 'Koa');
      expect(parsed.scenes.length, 2);

      final exportedFountain = WritingExportService.exportFountain(parsed);
      expect(exportedFountain, contains('Title: Night Train'));
      expect(exportedFountain, contains('INT. TRAIN CAR - NIGHT'));
      expect(exportedFountain, contains('ELENA'));

      final md = WritingExportService.exportMarkdown(parsed);
      expect(md, contains('# Night Train'));

      final docxBytes = WritingExportService.exportDocxBytes(parsed);
      final zip = ZipDecoder().decodeBytes(docxBytes);
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['[Content_Types].xml', '_rels/.rels', 'word/document.xml']));
      final docXml = utf8.decode(
        zip.files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>,
      );
      expect(docXml, contains('Night Train'));

      final pdfBytes = await WritingExportService.exportPdfBytes(parsed);
      expect(Uint8List.fromList(pdfBytes.take(4).toList()), equals(utf8.encode('%PDF')));

      final withSnapshot = parsed.copyWith(
        scenes: [
          parsed.scenes.first.copyWith(
            revisionColor: RevisionColor.blue,
            snapshots: const [
              SceneSnapshot(
                id: 'snap1',
                sceneId: 'scene_1',
                label: 'Blue Draft',
                createdAtIso: '2026-06-01T12:00:00Z',
                contentText: 'Old line\nRain taps the glass.',
                wordCount: 5,
                revisionColor: RevisionColor.blue,
              ),
            ],
          ),
          ...parsed.scenes.skip(1),
        ],
        revisionLog: const [
          LocalRevisionChange(
            changeId: 'c1',
            sceneId: 'scene_1',
            actorId: 'local_author',
            authorName: 'Koa',
            timestampIso: '2026-06-01T12:00:00Z',
            revisionColor: RevisionColor.blue,
            summary: 'Blue revision pass',
          ),
        ],
      );

      final bundleJson = WritingProjectStore.instance.serializeBundleJson(withSnapshot);
      final restored = WritingProjectStore.instance.parseBundleJson(bundleJson);
      expect(restored.scenes.first.snapshots.length, 1);
      expect(restored.scenes.first.revisionColor, RevisionColor.blue);
      expect(restored.revisionLog.first.actorId, 'local_author');

      final diff = computeLineDiff(
        restored.scenes.first.snapshots.first.contentText,
        restored.scenes.first.bodyText,
      );
      expect(diff.any((d) => d.prefix == '-'), isTrue);
    });
  });
}
