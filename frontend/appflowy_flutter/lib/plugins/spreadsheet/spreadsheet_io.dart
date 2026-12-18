import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:appflowy/plugins/spreadsheet/spreadsheet_formula_engine.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:archive/archive.dart';
import 'package:nanoid/nanoid.dart';
import 'package:xml/xml.dart';

class SpreadsheetIo {
  const SpreadsheetIo._();

  /// Parses CSV (or TSV when [delimiter] == '\t') into 2D raw cell strings
  /// handling quoted strings, doubled quotes (`""`), and CRLF/LF newlines.
  static List<List<String>> parseDelimited(
    String input, {
    String delimiter = ',',
  }) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final cellBuf = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cellBuf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cellBuf.write(ch);
        }
        continue;
      }

      if (ch == '"' && cellBuf.isEmpty) {
        inQuotes = true;
      } else if (ch == delimiter) {
        currentRow.add(cellBuf.toString());
        cellBuf.clear();
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
          i++;
        }
        currentRow.add(cellBuf.toString());
        cellBuf.clear();
        rows.add(currentRow);
        currentRow = <String>[];
      } else {
        cellBuf.write(ch);
      }
    }

    if (cellBuf.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(cellBuf.toString());
      rows.add(currentRow);
    }
    return rows;
  }

  static String serializeDelimited(
    NotelySheetDocument doc,
    NotelySheetTab tab, {
    SheetCellRange? range,
    String delimiter = ',',
    bool evaluateFormulas = true,
  }) {
    final eval = evaluateFormulas
        ? SpreadsheetFormulaEngine.evaluateTab(doc, tab.id)
        : const <String, SheetCellValue>{};
    final used = _usedBounds(tab);
    final effectiveRange = range ??
        SheetCellRange(
          startRow: 0,
          startCol: 0,
          endRow: used.maxRow,
          endCol: used.maxCol,
        );
    final lines = <String>[];
    for (int r = effectiveRange.startRow; r <= effectiveRange.endRow; r++) {
      final rowStrs = <String>[];
      for (int c = effectiveRange.startCol; c <= effectiveRange.endCol; c++) {
        final cell = tab.cellAt(r, c);
        final val = evaluateFormulas && cell.isFormula
            ? SpreadsheetFormulaEngine.formatDisplayValue(
                eval['$r,$c'] ?? const SheetCellValue.empty(),
                cell,
              )
            : cell.raw;
        rowStrs.add(_escapeDelimitedField(val, delimiter));
      }
      lines.add(rowStrs.join(delimiter));
    }
    return lines.join('\n');
  }

  static String _escapeDelimitedField(String raw, String delimiter) {
    if (raw.contains(delimiter) ||
        raw.contains('"') ||
        raw.contains('\n') ||
        raw.contains('\r')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }

  static NotelySheetTab importDelimitedIntoTab({
    required NotelySheetTab tab,
    required String content,
    String delimiter = ',',
    int startRow = 0,
    int startCol = 0,
  }) {
    final parsed = parseDelimited(content, delimiter: delimiter);
    final nextCells = Map<String, NotelySheetCell>.from(tab.cells);
    var maxR = tab.rowCount;
    var maxC = tab.colCount;
    for (int r = 0; r < parsed.length; r++) {
      final rowList = parsed[r];
      final targetR = startRow + r;
      if (targetR + 1 > maxR) maxR = targetR + 1;
      for (int c = 0; c < rowList.length; c++) {
        final targetC = startCol + c;
        if (targetC + 1 > maxC) maxC = targetC + 1;
        final raw = rowList[c];
        if (raw.isEmpty) {
          nextCells.remove('$targetR,$targetC');
        } else {
          nextCells['$targetR,$targetC'] = NotelySheetCell(raw: raw);
        }
      }
    }
    return tab.copyWith(
      cells: nextCells,
      rowCount: maxR,
      colCount: maxC,
    );
  }

  static ({int maxRow, int maxCol}) _usedBounds(NotelySheetTab tab) {
    int maxR = 0;
    int maxC = 0;
    for (final entry in tab.cells.entries) {
      if (entry.value.raw.isEmpty) continue;
      final parts = entry.key.split(',');
      if (parts.length != 2) continue;
      final r = int.tryParse(parts[0]) ?? 0;
      final c = int.tryParse(parts[1]) ?? 0;
      if (r > maxR) maxR = r;
      if (c > maxC) maxC = c;
    }
    return (maxRow: maxR, maxCol: maxC);
  }

  /// Exports all tabs of [doc] into an OpenXML `.xlsx` ZIP archive compatible
  /// with Excel, LibreOffice Calc, and Google Sheets (preserves raw formulas,
  /// numeric values, and shared strings).
  static Uint8List exportXlsxBytes(NotelySheetDocument doc) {
    final archive = Archive();

    final sharedStrings = <String>[];
    final sharedStringIndex = <String, int>{};
    int internString(String s) {
      return sharedStringIndex.putIfAbsent(s, () {
        sharedStrings.add(s);
        return sharedStrings.length - 1;
      });
    }

    // 1. Build worksheet XML per tab
    final sheetFiles = <String>[];
    for (int idx = 0; idx < doc.tabs.length; idx++) {
      final tab = doc.tabs[idx];
      final eval = SpreadsheetFormulaEngine.evaluateTab(doc, tab.id);
      final bounds = _usedBounds(tab);
      final sb = StringBuffer()
        ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..write(
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
        )
        ..write('<sheetData>');

      for (int r = 0; r <= bounds.maxRow; r++) {
        final rowBuf = StringBuffer();
        bool rowHasCells = false;
        for (int c = 0; c <= bounds.maxCol; c++) {
          final cell = tab.cellAt(r, c);
          if (cell.raw.isEmpty) continue;
          rowHasCells = true;
          final ref = SheetCellCoord(row: r, col: c).toA1();
          if (cell.isFormula) {
            final formulaExpr = _xmlEscape(cell.raw.trimLeft().substring(1));
            final evaluated = eval['$r,$c'];
            final numVal = evaluated?.asNumber;
            if (numVal != null && !numVal.isNaN) {
              rowBuf.write('<c r="$ref"><f>$formulaExpr</f><v>$numVal</v></c>');
            } else {
              rowBuf.write(
                '<c r="$ref" t="str"><f>$formulaExpr</f><v>${_xmlEscape(evaluated?.asPlainString() ?? '')}</v></c>',
              );
            }
          } else {
            final parsedNum = cell.format == SheetCellFormat.text
                ? null
                : double.tryParse(cell.raw.trim());
            if (parsedNum != null && !parsedNum.isNaN) {
              rowBuf.write('<c r="$ref"><v>$parsedNum</v></c>');
            } else {
              final sIdx = internString(cell.raw);
              rowBuf.write('<c r="$ref" t="s"><v>$sIdx</v></c>');
            }
          }
        }
        if (rowHasCells) {
          sb.write('<row r="${r + 1}">${rowBuf.toString()}</row>');
        }
      }

      sb.write('</sheetData></worksheet>');
      final path = 'xl/worksheets/sheet${idx + 1}.xml';
      sheetFiles.add(path);
      final bytes = utf8.encode(sb.toString());
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    // 2. sharedStrings.xml
    final ssBuf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${sharedStrings.length}" uniqueCount="${sharedStrings.length}">',
      );
    for (final s in sharedStrings) {
      ssBuf.write('<si><t xml:space="preserve">${_xmlEscape(s)}</t></si>');
    }
    ssBuf.write('</sst>');
    final ssBytes = utf8.encode(ssBuf.toString());
    archive.addFile(ArchiveFile('xl/sharedStrings.xml', ssBytes.length, ssBytes));

    // 3. xl/workbook.xml & xl/_rels/workbook.xml.rels
    final wbBuf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>',
      );
    final wbRelBuf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
      );
    for (int i = 0; i < doc.tabs.length; i++) {
      final rId = 'rId${i + 1}';
      wbBuf.write(
        '<sheet name="${_xmlEscape(doc.tabs[i].name)}" sheetId="${i + 1}" r:id="$rId"/>',
      );
      wbRelBuf.write(
        '<Relationship Id="$rId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>',
      );
    }
    wbRelBuf.write(
      '<Relationship Id="rId${doc.tabs.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>',
    );
    wbBuf.write('</sheets></workbook>');
    wbRelBuf.write('</Relationships>');

    final wbBytes = utf8.encode(wbBuf.toString());
    archive.addFile(ArchiveFile('xl/workbook.xml', wbBytes.length, wbBytes));
    final wbRelBytes = utf8.encode(wbRelBuf.toString());
    archive.addFile(
      ArchiveFile('xl/_rels/workbook.xml.rels', wbRelBytes.length, wbRelBytes),
    );

    // 4. Root _rels/.rels & [Content_Types].xml
    const rootRels =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';
    final rootRelsBytes = utf8.encode(rootRels);
    archive.addFile(
      ArchiveFile('_rels/.rels', rootRelsBytes.length, rootRelsBytes),
    );

    final ctBuf = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
      )
      ..write(
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
      )
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write(
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
      )
      ..write(
        '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>',
      );
    for (int i = 0; i < sheetFiles.length; i++) {
      ctBuf.write(
        '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    ctBuf.write('</Types>');
    final ctBytes = utf8.encode(ctBuf.toString());
    archive.addFile(ArchiveFile('[Content_Types].xml', ctBytes.length, ctBytes));

    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }

  /// Imports `.xlsx` bytes into a [NotelySheetDocument], preserving multi-sheets,
  /// raw formulas (`<f>`), shared strings, inline strings, booleans, and numbers.
  static NotelySheetDocument importXlsxBytes(
    Uint8List bytes, {
    String fallbackTitle = 'Imported Workbook',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? findEntry(String path) {
      final norm = path.replaceFirst(RegExp('^/'), '');
      for (final f in archive.files) {
        if (f.name == norm) return f;
      }
      return null;
    }

    // 1. Parse sharedStrings.xml if present
    final sharedStrings = <String>[];
    final ssEntry = findEntry('xl/sharedStrings.xml');
    if (ssEntry != null) {
      final ssDoc = XmlDocument.parse(
        utf8.decode(ssEntry.content as List<int>, allowMalformed: true),
      );
      for (final si in ssDoc.findAllElements('si')) {
        sharedStrings.add(
          si.findAllElements('t').map((t) => t.innerText).join(),
        );
      }
    }

    // 2. Map workbook sheet names -> relationship targets
    final relTargets = <String, String>{};
    final relsEntry = findEntry('xl/_rels/workbook.xml.rels');
    if (relsEntry != null) {
      final relsDoc = XmlDocument.parse(
        utf8.decode(relsEntry.content as List<int>, allowMalformed: true),
      );
      for (final rel in relsDoc.findAllElements('Relationship')) {
        final id = rel.getAttribute('Id') ?? '';
        final target = rel.getAttribute('Target') ?? '';
        if (id.isNotEmpty && target.isNotEmpty) {
          relTargets[id] = target.startsWith('xl/') ? target : 'xl/$target';
        }
      }
    }

    final sheetSpecs = <({String name, String path})>[];
    final wbEntry = findEntry('xl/workbook.xml');
    if (wbEntry != null) {
      final wbDoc = XmlDocument.parse(
        utf8.decode(wbEntry.content as List<int>, allowMalformed: true),
      );
      int idx = 1;
      for (final sheetEl in wbDoc.findAllElements('sheet')) {
        final name = sheetEl.getAttribute('name') ?? 'Sheet$idx';
        final rId = sheetEl.getAttribute('r:id') ?? '';
        final target = relTargets[rId] ?? 'xl/worksheets/sheet$idx.xml';
        sheetSpecs.add((name: name, path: target));
        idx++;
      }
    }
    if (sheetSpecs.isEmpty) {
      for (final f in archive.files) {
        if (f.name.startsWith('xl/worksheets/') && f.name.endsWith('.xml')) {
          sheetSpecs.add((name: 'Sheet${sheetSpecs.length + 1}', path: f.name));
        }
      }
    }

    final tabs = <NotelySheetTab>[];
    for (final spec in sheetSpecs) {
      final entry = findEntry(spec.path);
      if (entry == null) continue;
      final wsDoc = XmlDocument.parse(
        utf8.decode(entry.content as List<int>, allowMalformed: true),
      );
      final cells = <String, NotelySheetCell>{};
      int maxR = 25;
      int maxC = 10;

      for (final cEl in wsDoc.findAllElements('c')) {
        final ref = cEl.getAttribute('r') ?? '';
        final coord = SheetCellCoord.tryParseA1(ref);
        if (coord == null) continue;
        maxR = math.max(maxR, coord.row + 1);
        maxC = math.max(maxC, coord.col + 1);

        final fEl = cEl.getElement('f');
        if (fEl != null && fEl.innerText.trim().isNotEmpty) {
          cells[coord.cellKey] = NotelySheetCell(
            raw: '=${fEl.innerText.trim()}',
          );
          continue;
        }

        final cellType = cEl.getAttribute('t') ?? '';
        if (cellType == 'inlineStr') {
          final text = cEl.findAllElements('t').map((t) => t.innerText).join();
          if (text.isNotEmpty) cells[coord.cellKey] = NotelySheetCell(raw: text);
          continue;
        }

        final vText = cEl.getElement('v')?.innerText ?? '';
        if (vText.isEmpty) continue;
        if (cellType == 's') {
          final sIdx = int.tryParse(vText);
          final resolved =
              (sIdx != null && sIdx >= 0 && sIdx < sharedStrings.length)
                  ? sharedStrings[sIdx]
                  : vText;
          cells[coord.cellKey] = NotelySheetCell(raw: resolved);
        } else if (cellType == 'b') {
          cells[coord.cellKey] =
              NotelySheetCell(raw: vText == '1' ? 'TRUE' : 'FALSE');
        } else {
          cells[coord.cellKey] = NotelySheetCell(raw: vText);
        }
      }

      tabs.add(
        NotelySheetTab(
          id: 'tab_${nanoid(6)}',
          name: spec.name,
          rowCount: maxR,
          colCount: maxC,
          cells: cells,
        ),
      );
    }

    if (tabs.isEmpty) {
      return NotelySheetDocument.starter(title: fallbackTitle);
    }
    return NotelySheetDocument(
      id: 'sheet_${nanoid(8)}',
      title: fallbackTitle,
      tabs: tabs,
      activeTabId: tabs.first.id,
    );
  }

  static String _xmlEscape(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
