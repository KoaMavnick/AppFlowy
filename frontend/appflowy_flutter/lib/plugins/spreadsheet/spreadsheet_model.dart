import 'dart:convert';

import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SheetCellFormat {
  auto('auto', 'Auto'),
  number('number', 'Number'),
  currency('currency', 'Currency'),
  percent('percent', 'Percent'),
  date('date', 'Date'),
  text('text', 'Text');

  const SheetCellFormat(this.key, this.label);
  final String key;
  final String label;

  static SheetCellFormat fromKey(String? raw) {
    return SheetCellFormat.values.firstWhere(
      (f) => f.key == raw,
      orElse: () => SheetCellFormat.auto,
    );
  }
}

class SheetCellCoord {
  const SheetCellCoord({
    required this.row,
    required this.col,
    this.absRow = false,
    this.absCol = false,
  });

  final int row;
  final int col;
  final bool absRow;
  final bool absCol;

  String get cellKey => '$row,$col';

  String toA1({bool includeAbs = false}) {
    final cStr = '${includeAbs && absCol ? r'$' : ''}${colIndexToLetters(col)}';
    final rStr = '${includeAbs && absRow ? r'$' : ''}${row + 1}';
    return '$cStr$rStr';
  }

  static String colIndexToLetters(int col) {
    var n = col;
    final buf = StringBuffer();
    while (n >= 0) {
      buf.writeCharCode(65 + (n % 26));
      n = (n ~/ 26) - 1;
    }
    return buf.toString().split('').reversed.join();
  }

  static int? lettersToColIndex(String letters) {
    if (letters.isEmpty) return null;
    final upper = letters.toUpperCase();
    var result = 0;
    for (int i = 0; i < upper.length; i++) {
      final code = upper.codeUnitAt(i);
      if (code < 65 || code > 90) return null;
      result = result * 26 + (code - 64);
    }
    return result - 1;
  }

  static final RegExp _a1Regex = RegExp(r'^(\$?)([A-Za-z]+)(\$?)(\d+)$');

  static SheetCellCoord? tryParseA1(String raw) {
    final m = _a1Regex.firstMatch(raw.trim());
    if (m == null) return null;
    final absCol = m.group(1) == r'$';
    final col = lettersToColIndex(m.group(2)!);
    final absRow = m.group(3) == r'$';
    final rowOneBased = int.tryParse(m.group(4)!);
    if (col == null || rowOneBased == null || rowOneBased < 1) return null;
    return SheetCellCoord(
      row: rowOneBased - 1,
      col: col,
      absRow: absRow,
      absCol: absCol,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SheetCellCoord && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(row, col);
}

class SheetCellRange {
  const SheetCellRange({
    required this.startRow,
    required this.startCol,
    required this.endRow,
    required this.endCol,
  });

  factory SheetCellRange.fromCoords(SheetCellCoord a, SheetCellCoord b) {
    return SheetCellRange(
      startRow: a.row < b.row ? a.row : b.row,
      startCol: a.col < b.col ? a.col : b.col,
      endRow: a.row > b.row ? a.row : b.row,
      endCol: a.col > b.col ? a.col : b.col,
    );
  }

  static SheetCellRange? tryParse(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.contains(':')) {
      final single = SheetCellCoord.tryParseA1(trimmed);
      if (single == null) return null;
      return SheetCellRange.fromCoords(single, single);
    }
    final parts = trimmed.split(':');
    if (parts.length != 2) return null;
    final a = SheetCellCoord.tryParseA1(parts[0]);
    final b = SheetCellCoord.tryParseA1(parts[1]);
    if (a == null || b == null) return null;
    return SheetCellRange.fromCoords(a, b);
  }

  final int startRow;
  final int startCol;
  final int endRow;
  final int endCol;

  bool contains(int r, int c) =>
      r >= startRow && r <= endRow && c >= startCol && c <= endCol;

  String toA1Range() {
    final s = SheetCellCoord(row: startRow, col: startCol).toA1();
    if (startRow == endRow && startCol == endCol) return s;
    final e = SheetCellCoord(row: endRow, col: endCol).toA1();
    return '$s:$e';
  }
}

class NotelySheetCell {
  const NotelySheetCell({
    this.raw = '',
    this.format = SheetCellFormat.auto,
    this.currencySymbol = r'$',
    this.decimals = 2,
  });

  factory NotelySheetCell.fromJson(Map<String, dynamic> json) {
    return NotelySheetCell(
      raw: json['raw']?.toString() ?? '',
      format: SheetCellFormat.fromKey(json['format']?.toString()),
      currencySymbol: json['currencySymbol']?.toString() ?? r'$',
      decimals: (json['decimals'] as num?)?.toInt() ?? 2,
    );
  }

  final String raw;
  final SheetCellFormat format;
  final String currencySymbol;
  final int decimals;

  bool get isEmpty => raw.isEmpty && format == SheetCellFormat.auto;
  bool get isFormula => raw.trimLeft().startsWith('=');

  NotelySheetCell copyWith({
    String? raw,
    SheetCellFormat? format,
    String? currencySymbol,
    int? decimals,
  }) {
    return NotelySheetCell(
      raw: raw ?? this.raw,
      format: format ?? this.format,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      decimals: decimals ?? this.decimals,
    );
  }

  Map<String, dynamic> toJson() => {
        'raw': raw,
        if (format != SheetCellFormat.auto) 'format': format.key,
        if (currencySymbol != r'$') 'currencySymbol': currencySymbol,
        if (decimals != 2) 'decimals': decimals,
      };
}

class NotelySheetTab {
  const NotelySheetTab({
    required this.id,
    required this.name,
    this.rowCount = 30,
    this.colCount = 12,
    this.frozenRows = 0,
    this.frozenCols = 0,
    this.colWidths = const {},
    this.rowHeights = const {},
    this.cells = const {},
    this.sortCol,
    this.sortAsc = true,
    this.filterCol,
    this.filterQuery = '',
  });

  factory NotelySheetTab.fromJson(Map<String, dynamic> json) {
    final rawCells = json['cells'] as Map<String, dynamic>? ?? const {};
    final parsedCells = <String, NotelySheetCell>{};
    for (final entry in rawCells.entries) {
      if (entry.value is Map<String, dynamic>) {
        parsedCells[entry.key] =
            NotelySheetCell.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    final rawColW = json['colWidths'] as Map<String, dynamic>? ?? const {};
    final parsedColW = <int, double>{};
    for (final e in rawColW.entries) {
      final k = int.tryParse(e.key);
      if (k != null && e.value is num) {
        parsedColW[k] = (e.value as num).toDouble();
      }
    }
    final rawRowH = json['rowHeights'] as Map<String, dynamic>? ?? const {};
    final parsedRowH = <int, double>{};
    for (final e in rawRowH.entries) {
      final k = int.tryParse(e.key);
      if (k != null && e.value is num) {
        parsedRowH[k] = (e.value as num).toDouble();
      }
    }

    return NotelySheetTab(
      id: json['id']?.toString() ?? 'tab_${nanoid(6)}',
      name: json['name']?.toString() ?? 'Sheet1',
      rowCount: ((json['rowCount'] as num?)?.toInt() ?? 30).clamp(1, 5000),
      colCount: ((json['colCount'] as num?)?.toInt() ?? 12).clamp(1, 200),
      frozenRows: ((json['frozenRows'] as num?)?.toInt() ?? 0).clamp(0, 10),
      frozenCols: ((json['frozenCols'] as num?)?.toInt() ?? 0).clamp(0, 10),
      colWidths: parsedColW,
      rowHeights: parsedRowH,
      cells: parsedCells,
      sortCol: (json['sortCol'] as num?)?.toInt(),
      sortAsc: json['sortAsc'] as bool? ?? true,
      filterCol: (json['filterCol'] as num?)?.toInt(),
      filterQuery: json['filterQuery']?.toString() ?? '',
    );
  }

  final String id;
  final String name;
  final int rowCount;
  final int colCount;
  final int frozenRows;
  final int frozenCols;
  final Map<int, double> colWidths;
  final Map<int, double> rowHeights;
  final Map<String, NotelySheetCell> cells;
  final int? sortCol;
  final bool sortAsc;
  final int? filterCol;
  final String filterQuery;

  NotelySheetCell cellAt(int row, int col) =>
      cells['$row,$col'] ?? const NotelySheetCell();

  double colWidth(int col) => colWidths[col] ?? 112.0;
  double rowHeight(int row, {bool mobile = false}) =>
      rowHeights[row] ?? (mobile ? 44.0 : 32.0);

  NotelySheetTab setCell(int row, int col, NotelySheetCell cell) {
    final next = Map<String, NotelySheetCell>.from(cells);
    final key = '$row,$col';
    if (cell.isEmpty) {
      next.remove(key);
    } else {
      next[key] = cell;
    }
    return copyWith(
      cells: next,
      rowCount: row + 1 > rowCount ? row + 1 : rowCount,
      colCount: col + 1 > colCount ? col + 1 : colCount,
    );
  }

  NotelySheetTab copyWith({
    String? id,
    String? name,
    int? rowCount,
    int? colCount,
    int? frozenRows,
    int? frozenCols,
    Map<int, double>? colWidths,
    Map<int, double>? rowHeights,
    Map<String, NotelySheetCell>? cells,
    int? sortCol,
    bool clearSort = false,
    bool? sortAsc,
    int? filterCol,
    bool clearFilter = false,
    String? filterQuery,
  }) {
    return NotelySheetTab(
      id: id ?? this.id,
      name: name ?? this.name,
      rowCount: rowCount ?? this.rowCount,
      colCount: colCount ?? this.colCount,
      frozenRows: frozenRows ?? this.frozenRows,
      frozenCols: frozenCols ?? this.frozenCols,
      colWidths: colWidths ?? this.colWidths,
      rowHeights: rowHeights ?? this.rowHeights,
      cells: cells ?? this.cells,
      sortCol: clearSort ? null : (sortCol ?? this.sortCol),
      sortAsc: sortAsc ?? this.sortAsc,
      filterCol: clearFilter ? null : (filterCol ?? this.filterCol),
      filterQuery: clearFilter ? '' : (filterQuery ?? this.filterQuery),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'rowCount': rowCount,
        'colCount': colCount,
        'frozenRows': frozenRows,
        'frozenCols': frozenCols,
        if (colWidths.isNotEmpty)
          'colWidths': colWidths.map((k, v) => MapEntry('$k', v)),
        if (rowHeights.isNotEmpty)
          'rowHeights': rowHeights.map((k, v) => MapEntry('$k', v)),
        'cells': cells.map((k, v) => MapEntry(k, v.toJson())),
        if (sortCol != null) 'sortCol': sortCol,
        if (!sortAsc) 'sortAsc': sortAsc,
        if (filterCol != null) 'filterCol': filterCol,
        if (filterQuery.isNotEmpty) 'filterQuery': filterQuery,
      };
}

class NotelySheetDocument {
  const NotelySheetDocument({
    required this.id,
    this.title = 'Untitled Sheet',
    required this.tabs,
    required this.activeTabId,
  });

  factory NotelySheetDocument.starter({
    String? id,
    String title = 'Untitled Sheet',
  }) {
    final tab = NotelySheetTab(
      id: 'tab_${nanoid(6)}',
      name: 'Sheet1',
      rowCount: 25,
      colCount: 10,
      frozenRows: 1,
      cells: const {
        '0,0': NotelySheetCell(raw: 'Item'),
        '0,1': NotelySheetCell(raw: 'Amount'),
        '0,2': NotelySheetCell(raw: 'Share'),
        '1,0': NotelySheetCell(raw: 'Design'),
        '1,1': NotelySheetCell(raw: '1200', format: SheetCellFormat.currency),
        '1,2': NotelySheetCell(
          raw: '=B2/\$B\$4',
          format: SheetCellFormat.percent,
        ),
        '2,0': NotelySheetCell(raw: 'Engineering'),
        '2,1': NotelySheetCell(raw: '2800', format: SheetCellFormat.currency),
        '2,2': NotelySheetCell(
          raw: '=B3/\$B\$4',
          format: SheetCellFormat.percent,
        ),
        '3,0': NotelySheetCell(raw: 'Total'),
        '3,1': NotelySheetCell(
          raw: '=SUM(B2:B3)',
          format: SheetCellFormat.currency,
        ),
        '3,2': NotelySheetCell(
          raw: '=SUM(C2:C3)',
          format: SheetCellFormat.percent,
        ),
      },
    );
    return NotelySheetDocument(
      id: id ?? 'sheet_${nanoid(8)}',
      title: title,
      tabs: [tab],
      activeTabId: tab.id,
    );
  }

  factory NotelySheetDocument.fromJson(Map<String, dynamic> json) {
    final rawTabs = (json['tabs'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NotelySheetTab.fromJson)
        .toList();
    final tabs = rawTabs.isEmpty
        ? [NotelySheetTab(id: 'tab_${nanoid(6)}', name: 'Sheet1')]
        : rawTabs;
    final activeId = json['activeTabId']?.toString() ?? tabs.first.id;
    final validActive =
        tabs.any((t) => t.id == activeId) ? activeId : tabs.first.id;
    return NotelySheetDocument(
      id: json['id']?.toString() ?? 'sheet_${nanoid(8)}',
      title: json['title']?.toString() ?? 'Untitled Sheet',
      tabs: tabs,
      activeTabId: validActive,
    );
  }

  static NotelySheetDocument decodeOrStarter(String? raw) {
    if (raw == null || raw.isEmpty) return NotelySheetDocument.starter();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return NotelySheetDocument.fromJson(decoded);
      }
    } catch (_) {}
    return NotelySheetDocument.starter();
  }

  final String id;
  final String title;
  final List<NotelySheetTab> tabs;
  final String activeTabId;

  NotelySheetTab get activeTab =>
      tabs.where((t) => t.id == activeTabId).firstOrNull ?? tabs.first;

  NotelySheetTab? tabByNameOrId(String nameOrId) {
    final q = nameOrId.trim().toLowerCase();
    return tabs
        .where((t) => t.id == nameOrId || t.name.trim().toLowerCase() == q)
        .firstOrNull;
  }

  NotelySheetDocument replaceTab(NotelySheetTab updated) {
    return copyWith(
      tabs: tabs.map((t) => t.id == updated.id ? updated : t).toList(),
    );
  }

  NotelySheetDocument copyWith({
    String? id,
    String? title,
    List<NotelySheetTab>? tabs,
    String? activeTabId,
  }) {
    return NotelySheetDocument(
      id: id ?? this.id,
      title: title ?? this.title,
      tabs: tabs ?? this.tabs,
      activeTabId: activeTabId ?? this.activeTabId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'activeTabId': activeTabId,
        'tabs': tabs.map((t) => t.toJson()).toList(),
      };

  String encode() => jsonEncode(toJson());
}

/// Shared registry so Charts (`NotelyChartBlock`) and templates can read live
/// sheet values and react automatically when cells change.
class NotelySheetRegistry {
  NotelySheetRegistry._();

  static final NotelySheetRegistry instance = NotelySheetRegistry._();
  static const String prefsKey = 'notely_sheets_index_v1';

  final ValueNotifier<Map<String, NotelySheetDocument>> sheetsNotifier =
      ValueNotifier<Map<String, NotelySheetDocument>>({});

  void publishInMemory(NotelySheetDocument doc) {
    final next = Map<String, NotelySheetDocument>.from(sheetsNotifier.value)
      ..[doc.id] = doc;
    sheetsNotifier.value = next;
  }

  Future<void> saveToIndex(NotelySheetDocument doc) async {
    publishInMemory(doc);
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = sheetsNotifier.value
          .map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(prefsKey, jsonEncode(payload));
      NotelyCloudExtrasSync.instance.notifyLocalChange();
    } catch (_) {}
  }

  Future<void> reloadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) {
        sheetsNotifier.value = {};
        return;
      }
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final reloaded = <String, NotelySheetDocument>{};
      for (final e in decoded.entries) {
        if (e.value is Map<String, dynamic>) {
          reloaded[e.key] =
              NotelySheetDocument.fromJson(e.value as Map<String, dynamic>);
        }
      }
      sheetsNotifier.value = reloaded;
    } catch (_) {}
  }

  Future<Map<String, NotelySheetDocument>> loadIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) return sheetsNotifier.value;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final merged = Map<String, NotelySheetDocument>.from(sheetsNotifier.value);
      for (final e in decoded.entries) {
        if (e.value is Map<String, dynamic>) {
          merged.putIfAbsent(
            e.key,
            () => NotelySheetDocument.fromJson(e.value as Map<String, dynamic>),
          );
        }
      }
      sheetsNotifier.value = merged;
      return merged;
    } catch (_) {
      return sheetsNotifier.value;
    }
  }

  void clearForTest() {
    sheetsNotifier.value = {};
  }
}
