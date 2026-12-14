import 'dart:convert';

import 'package:appflowy/plugins/writing/writing_v2_models.dart';

class ScreenplayStats {
  const ScreenplayStats({
    required this.pages,
    required this.words,
    required this.scenes,
    required this.characters,
    required this.dialogueLines,
    required this.actionLines,
    required this.estimatedMinutes,
  });

  final int pages;
  final int words;
  final int scenes;
  final List<String> characters;
  final int dialogueLines;
  final int actionLines;
  final int estimatedMinutes;

  double get dialogueRatio {
    final total = dialogueLines + actionLines;
    return total == 0 ? 0.5 : dialogueLines / total;
  }
}

class ScreenplayDiagnosticIssue {
  const ScreenplayDiagnosticIssue({
    required this.lineId,
    required this.lineIndex,
    required this.kind,
    required this.message,
  });

  final String lineId;
  final int lineIndex;
  final String kind; // 'formatting' | 'spelling'
  final String message;
}

class ScreenplaySceneSlice {
  const ScreenplaySceneSlice({
    required this.index,
    required this.headingLineId,
    required this.heading,
    required this.sceneNumber,
    required this.startLineIndex,
    required this.endLineIndexExclusive,
    required this.preview,
  });

  final int index;
  final String headingLineId;
  final String heading;
  final String sceneNumber;
  final int startLineIndex;
  final int endLineIndexExclusive;
  final String preview;
}

/// Paginated line entry with optional automatic `(MORE)` / `(CONT'D)` annotations.
class PaginatedScreenplayLine {
  const PaginatedScreenplayLine({
    required this.line,
    required this.originalIndex,
    this.showMoreAfter = false,
    this.showContdSuffix = false,
  });

  final ScreenplayBlockLine line;
  final int originalIndex;
  final bool showMoreAfter;
  final bool showContdSuffix;
}

class ScreenplayAnalyzer {
  const ScreenplayAnalyzer._();

  static const int linesPerPaperPage = 55;

  static const Map<String, String> _commonTypos = {
    'teh': 'the',
    'recieve': 'receive',
    'seperate': 'separate',
    'occured': 'occurred',
    'untill': 'until',
    'wich': 'which',
    'definately': 'definitely',
    'accomodate': 'accommodate',
    'beleive': 'believe',
    'occurence': 'occurrence',
    'tommorrow': 'tomorrow',
    'calender': 'calendar',
    'dialouge': 'dialogue',
    'scence': 'scene',
  };

  static ScreenplayStats computeStats(List<ScreenplayBlockLine> lines) {
    final pages = (lines.length / linesPerPaperPage).ceil().clamp(1, 9999);
    int words = 0;
    int scenes = 0;
    int dialogueLines = 0;
    int actionLines = 0;
    final speakers = <String>{};

    for (final l in lines) {
      final combined = '${l.text} ${l.secondDialogue}'.trim();
      if (combined.isNotEmpty) {
        words += combined.split(RegExp(r'\s+')).length;
      }
      if (l.type == ScreenplayElementType.scene) scenes++;
      if (l.type == ScreenplayElementType.character && l.text.trim().isNotEmpty) {
        speakers.add(_cleanSpeakerName(l.text));
      }
      if (l.type == ScreenplayElementType.dialogue ||
          l.type == ScreenplayElementType.dualDialogue) {
        dialogueLines++;
      } else if (l.type == ScreenplayElementType.action) {
        actionLines++;
      }
    }

    return ScreenplayStats(
      pages: pages,
      words: words,
      scenes: scenes,
      characters: speakers.toList()..sort(),
      dialogueLines: dialogueLines,
      actionLines: actionLines,
      estimatedMinutes: pages, // standard 1 page ~= 1 minute runtime
    );
  }

  /// Splits [lines] into US Letter paper pages (~55 lines/page) and injects
  /// `(CONT'D)` when a character resumes after non-dialogue lines and `(MORE)`
  /// when dialogue splits across a page break.
  static List<List<PaginatedScreenplayLine>> paginate(
    List<ScreenplayBlockLine> lines,
  ) {
    if (lines.isEmpty) {
      return [const <PaginatedScreenplayLine>[]];
    }
    final pages = <List<PaginatedScreenplayLine>>[];
    String? lastSpeaker;
    bool interruptedSinceLastSpeaker = false;

    var currentPage = <PaginatedScreenplayLine>[];
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      bool addContd = false;
      if (line.type == ScreenplayElementType.character) {
        final speaker = _cleanSpeakerName(line.text);
        if (speaker.isNotEmpty &&
            lastSpeaker == speaker &&
            interruptedSinceLastSpeaker &&
            !line.text.toUpperCase().contains("CONT'D")) {
          addContd = true;
        }
        lastSpeaker = speaker;
        interruptedSinceLastSpeaker = false;
      } else if (line.type == ScreenplayElementType.scene ||
          line.type == ScreenplayElementType.action ||
          line.type == ScreenplayElementType.transition ||
          line.type == ScreenplayElementType.shot) {
        if (lastSpeaker != null) interruptedSinceLastSpeaker = true;
      }

      final nextIsDialogue = i + 1 < lines.length &&
          lines[i + 1].type == ScreenplayElementType.dialogue;
      final isPageBreakAfter =
          currentPage.length + 1 >= linesPerPaperPage && i + 1 < lines.length;
      final showMore = isPageBreakAfter &&
          (line.type == ScreenplayElementType.dialogue ||
              line.type == ScreenplayElementType.character) &&
          nextIsDialogue;

      currentPage.add(
        PaginatedScreenplayLine(
          line: line,
          originalIndex: i,
          showMoreAfter: showMore,
          showContdSuffix: addContd,
        ),
      );

      if (isPageBreakAfter) {
        pages.add(currentPage);
        currentPage = <PaginatedScreenplayLine>[];
      }
    }
    if (currentPage.isNotEmpty) pages.add(currentPage);
    return pages;
  }

  static List<ScreenplaySceneSlice> extractScenes(
    List<ScreenplayBlockLine> lines,
  ) {
    final slices = <ScreenplaySceneSlice>[];
    int? currentStart;
    String heading = 'OPENING';
    String id = '';
    String num = '1';

    void flush(int endExclusive) {
      final start = currentStart;
      if (start == null) return;
      final preview = lines
          .sublist(start, endExclusive)
          .where((l) => l.type != ScreenplayElementType.scene)
          .map((l) => l.text.trim())
          .where((t) => t.isNotEmpty)
          .take(2)
          .join(' · ');
      slices.add(
        ScreenplaySceneSlice(
          index: slices.length,
          headingLineId: id,
          heading: heading,
          sceneNumber: num.isEmpty ? '${slices.length + 1}' : num,
          startLineIndex: start,
          endLineIndexExclusive: endExclusive,
          preview: preview,
        ),
      );
    }

    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l.type == ScreenplayElementType.scene) {
        flush(i);
        currentStart = i;
        heading = l.text.trim().isEmpty ? 'INT./EXT. SCENE' : l.text.trim();
        id = l.id;
        num = l.sceneNumber;
      } else if (currentStart == null && i == 0) {
        currentStart = 0;
        id = l.id;
      }
    }
    flush(lines.length);
    return slices;
  }

  /// Moves scene at [oldSceneIndex] to [newSceneIndex] by relocating its exact
  /// contiguous line slice (`Drag to reorder scenes`).
  static List<ScreenplayBlockLine> reorderScenes({
    required List<ScreenplayBlockLine> lines,
    required int oldSceneIndex,
    required int newSceneIndex,
  }) {
    final slices = extractScenes(lines);
    if (oldSceneIndex < 0 ||
        oldSceneIndex >= slices.length ||
        newSceneIndex < 0 ||
        newSceneIndex > slices.length) {
      return lines;
    }
    int target = newSceneIndex;
    if (target > oldSceneIndex) target--;
    final sliceBlocks = <List<ScreenplayBlockLine>>[
      for (final s in slices)
        lines.sublist(s.startLineIndex, s.endLineIndexExclusive),
    ];
    final moved = sliceBlocks.removeAt(oldSceneIndex);
    sliceBlocks.insert(target, moved);
    return [for (final block in sliceBlocks) ...block];
  }

  static List<ScreenplayDiagnosticIssue> checkFormatting(
    List<ScreenplayBlockLine> lines,
  ) {
    final issues = <ScreenplayDiagnosticIssue>[];
    if (lines.isNotEmpty &&
        !lines.any((l) => l.type == ScreenplayElementType.scene)) {
      issues.add(
        ScreenplayDiagnosticIssue(
          lineId: lines.first.id,
          lineIndex: 0,
          kind: 'formatting',
          message: 'Script has no Scene Heading (INT./EXT.).',
        ),
      );
    }
    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l.text.trim().isEmpty && l.type != ScreenplayElementType.image) {
        issues.add(
          ScreenplayDiagnosticIssue(
            lineId: l.id,
            lineIndex: i,
            kind: 'formatting',
            message: 'Empty ${l.type.label} line at #${i + 1}.',
          ),
        );
      }
      if (l.type == ScreenplayElementType.character) {
        final next = i + 1 < lines.length ? lines[i + 1] : null;
        if (next == null ||
            (next.type != ScreenplayElementType.dialogue &&
                next.type != ScreenplayElementType.parenthetical)) {
          issues.add(
            ScreenplayDiagnosticIssue(
              lineId: l.id,
              lineIndex: i,
              kind: 'formatting',
              message:
                  'Orphaned character cue "${l.text.trim()}" with no following dialogue.',
            ),
          );
        }
      }
    }
    return issues;
  }

  static List<ScreenplayDiagnosticIssue> checkOfflineSpelling(
    List<ScreenplayBlockLine> lines,
  ) {
    final issues = <ScreenplayDiagnosticIssue>[];
    final repeatedWord = RegExp(r'\b([A-Za-z]+)\s+\1\b', caseSensitive: false);
    for (int i = 0; i < lines.length; i++) {
      final t = lines[i].text;
      if (t.trim().isEmpty) continue;
      final rep = repeatedWord.firstMatch(t);
      if (rep != null) {
        issues.add(
          ScreenplayDiagnosticIssue(
            lineId: lines[i].id,
            lineIndex: i,
            kind: 'spelling',
            message: 'Repeated word "${rep.group(1)}" on line #${i + 1}.',
          ),
        );
      }
      for (final rawWord in t.split(RegExp('[^A-Za-z]+'))) {
        final lower = rawWord.toLowerCase();
        final fix = _commonTypos[lower];
        if (fix != null) {
          issues.add(
            ScreenplayDiagnosticIssue(
              lineId: lines[i].id,
              lineIndex: i,
              kind: 'spelling',
              message: 'Line #${i + 1}: "$rawWord" -> did you mean "$fix"?',
            ),
          );
        }
      }
    }
    return issues;
  }

  static String toFountainText(
    ProjectDocument doc, {
    bool includeTitlePage = true,
  }) {
    final sb = StringBuffer();
    if (includeTitlePage) {
      sb.writeln('Title: ${doc.name}');
      if (doc.titlePageAuthor.trim().isNotEmpty) {
        sb.writeln('Author: ${doc.titlePageAuthor.trim()}');
      }
      if (doc.titlePageContact.trim().isNotEmpty) {
        sb.writeln('Contact: ${doc.titlePageContact.trim()}');
      }
      sb.writeln();
    }
    for (final line in doc.screenplayLines) {
      switch (line.type) {
        case ScreenplayElementType.scene:
          final numSuffix = line.sceneNumber.isNotEmpty ? ' #${line.sceneNumber}#' : '';
          sb.writeln('${line.text.toUpperCase()}$numSuffix');
          sb.writeln();
          break;
        case ScreenplayElementType.character:
          sb.writeln(line.text.toUpperCase());
          break;
        case ScreenplayElementType.parenthetical:
          final t = line.text.trim();
          sb.writeln(t.startsWith('(') ? t : '($t)');
          break;
        case ScreenplayElementType.dialogue:
          sb.writeln(line.text);
          sb.writeln();
          break;
        case ScreenplayElementType.dualDialogue:
          sb.writeln(line.text.toUpperCase());
          sb.writeln(line.secondCharacter.toUpperCase());
          sb.writeln(line.secondDialogue);
          sb.writeln();
          break;
        case ScreenplayElementType.transition:
          sb.writeln('> ${line.text.toUpperCase()}');
          sb.writeln();
          break;
        case ScreenplayElementType.note:
          sb.writeln('[[${line.text}]]');
          break;
        case ScreenplayElementType.outline:
          sb.writeln('# ${line.text}');
          break;
        case ScreenplayElementType.lyrics:
          sb.writeln('~ ${line.text}');
          break;
        default:
          sb.writeln(line.text);
          sb.writeln();
          break;
      }
    }
    return sb.toString().trimRight();
  }

  /// Generates valid basic Final Draft `.fdx` XML (honestly standard elements;
  /// custom dual-dialogue side-by-side styling maps sequentially).
  static String toBasicFinalDraftFdx(ProjectDocument doc) {
    final esc = const HtmlEscape();
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="no" ?>')
      ..writeln('<FinalDraft DocumentType="Script" Template="No" Version="5">')
      ..writeln('  <Content>');
    for (final line in doc.screenplayLines) {
      final fdxType = switch (line.type) {
        ScreenplayElementType.scene => 'Scene Heading',
        ScreenplayElementType.character => 'Character',
        ScreenplayElementType.parenthetical => 'Parenthetical',
        ScreenplayElementType.dialogue => 'Dialogue',
        ScreenplayElementType.transition => 'Transition',
        ScreenplayElementType.shot => 'Shot',
        _ => 'Action',
      };
      final numAttr = line.type == ScreenplayElementType.scene &&
              line.sceneNumber.isNotEmpty
          ? ' Number="${esc.convert(line.sceneNumber)}"'
          : '';
      sb.writeln('    <Paragraph Type="$fdxType"$numAttr>');
      sb.writeln('      <Text>${esc.convert(line.text)}</Text>');
      sb.writeln('    </Paragraph>');
    }
    sb
      ..writeln('  </Content>')
      ..writeln('</FinalDraft>');
    return sb.toString();
  }

  static String _cleanSpeakerName(String raw) {
    return raw
        .trim()
        .replaceAll(RegExp(r"\s*\([^)]*\)\s*$"), '')
        .toUpperCase();
  }
}
