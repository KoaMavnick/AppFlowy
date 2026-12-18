import 'dart:math' as math;

import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';

enum SheetValueKind {
  empty,
  number,
  text,
  boolean,
  date,
  error,
}

class SheetCellValue {
  const SheetCellValue._({
    required this.kind,
    this.numVal,
    this.strVal = '',
    this.boolVal = false,
    this.dateVal,
  });

  const SheetCellValue.empty()
      : this._(kind: SheetValueKind.empty, strVal: '');

  const SheetCellValue.number(double n)
      : this._(kind: SheetValueKind.number, numVal: n);

  const SheetCellValue.text(String s)
      : this._(kind: SheetValueKind.text, strVal: s);

  const SheetCellValue.boolean(bool b)
      : this._(kind: SheetValueKind.boolean, boolVal: b);

  const SheetCellValue.date(DateTime d)
      : this._(kind: SheetValueKind.date, dateVal: d);

  const SheetCellValue.error(String errCode)
      : this._(kind: SheetValueKind.error, strVal: errCode);

  final SheetValueKind kind;
  final double? numVal;
  final String strVal;
  final bool boolVal;
  final DateTime? dateVal;

  bool get isError => kind == SheetValueKind.error;
  bool get isEmpty => kind == SheetValueKind.empty;

  double? get asNumber {
    switch (kind) {
      case SheetValueKind.number:
        return numVal;
      case SheetValueKind.boolean:
        return boolVal ? 1.0 : 0.0;
      case SheetValueKind.date:
        return dateVal?.millisecondsSinceEpoch.toDouble();
      case SheetValueKind.text:
        return double.tryParse(strVal.trim());
      case SheetValueKind.empty:
      case SheetValueKind.error:
        return null;
    }
  }

  bool get asBool {
    switch (kind) {
      case SheetValueKind.boolean:
        return boolVal;
      case SheetValueKind.number:
        return (numVal ?? 0) != 0;
      case SheetValueKind.text:
        final up = strVal.trim().toUpperCase();
        if (up == 'TRUE') return true;
        if (up == 'FALSE' || up.isEmpty) return false;
        return true;
      case SheetValueKind.date:
        return true;
      case SheetValueKind.empty:
      case SheetValueKind.error:
        return false;
    }
  }

  String asPlainString() {
    switch (kind) {
      case SheetValueKind.empty:
        return '';
      case SheetValueKind.error:
        return strVal;
      case SheetValueKind.boolean:
        return boolVal ? 'TRUE' : 'FALSE';
      case SheetValueKind.number:
        final v = numVal ?? 0;
        if (v == v.roundToDouble() && v.abs() < 1e15) {
          return v.toInt().toString();
        }
        return double.parse(v.toStringAsPrecision(10)).toString();
      case SheetValueKind.date:
        final d = dateVal!;
        return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      case SheetValueKind.text:
        return strVal;
    }
  }
}

class SpreadsheetFormulaEngine {
  const SpreadsheetFormulaEngine._();

  static final RegExp _formulaRefRegex = RegExp(
    r"""(?:'([^']+)'!|([A-Za-z0-9_]+)!)?(\$?[A-Za-z]{1,3}\$?\d+)(?::(\$?[A-Za-z]{1,3}\$?\d+))?""",
  );

  /// Shifts relative cell coordinates inside [raw] by [(dRow, dCol)] while
  /// keeping any `$`-anchored column or row fixed (used by Fill-Down & Copy/Paste).
  static String shiftFormula(String raw, int dRow, int dCol) {
    if (!raw.trimLeft().startsWith('=')) return raw;
    if (dRow == 0 && dCol == 0) return raw;
    return raw.replaceAllMapped(_formulaRefRegex, (m) {
      final quotedTab = m.group(1);
      final plainTab = m.group(2);
      final tabPrefix = quotedTab != null
          ? "'$quotedTab'!"
          : (plainTab != null ? '$plainTab!' : '');

      String shiftSingle(String token) {
        final coord = SheetCellCoord.tryParseA1(token);
        if (coord == null) return token;
        final nextRow = coord.absRow ? coord.row : math.max(0, coord.row + dRow);
        final nextCol = coord.absCol ? coord.col : math.max(0, coord.col + dCol);
        return SheetCellCoord(
          row: nextRow,
          col: nextCol,
          absRow: coord.absRow,
          absCol: coord.absCol,
        ).toA1(includeAbs: true);
      }

      final first = shiftSingle(m.group(3)!);
      final second = m.group(4) != null ? ':${shiftSingle(m.group(4)!)}' : '';
      return '$tabPrefix$first$second';
    });
  }

  static String formatDisplayValue(
    SheetCellValue value,
    NotelySheetCell cell,
  ) {
    if (value.isEmpty) return '';
    if (value.isError) return value.strVal;

    switch (cell.format) {
      case SheetCellFormat.text:
        return value.asPlainString();
      case SheetCellFormat.number:
        final n = value.asNumber;
        if (n == null) return value.asPlainString();
        return n.toStringAsFixed(cell.decimals.clamp(0, 8));
      case SheetCellFormat.currency:
        final n = value.asNumber;
        if (n == null) return value.asPlainString();
        final neg = n < 0;
        final formatted = n.abs().toStringAsFixed(cell.decimals.clamp(0, 4));
        return '${neg ? '-' : ''}${cell.currencySymbol}$formatted';
      case SheetCellFormat.percent:
        final n = value.asNumber;
        if (n == null) return value.asPlainString();
        return '${(n * 100).toStringAsFixed(1)}%';
      case SheetCellFormat.date:
        if (value.kind == SheetValueKind.date && value.dateVal != null) {
          final d = value.dateVal!;
          return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        }
        final dt = DateTime.tryParse(value.asPlainString());
        if (dt != null) {
          return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        }
        return value.asPlainString();
      case SheetCellFormat.auto:
        return value.asPlainString();
    }
  }

  static Map<String, SheetCellValue> evaluateTab(
    NotelySheetDocument doc,
    String tabId,
  ) {
    final tab = doc.tabs.where((t) => t.id == tabId).firstOrNull ?? doc.activeTab;
    final ctx = _EvalContext(doc);
    final result = <String, SheetCellValue>{};
    for (final entry in tab.cells.entries) {
      final parts = entry.key.split(',');
      if (parts.length != 2) continue;
      final r = int.tryParse(parts[0]);
      final c = int.tryParse(parts[1]);
      if (r == null || c == null) continue;
      result[entry.key] = ctx.evalCell(tab, r, c);
    }
    return result;
  }

  static SheetCellValue evaluateSingleCell(
    NotelySheetDocument doc,
    String tabId,
    int row,
    int col,
  ) {
    final tab = doc.tabs.where((t) => t.id == tabId).firstOrNull ?? doc.activeTab;
    return _EvalContext(doc).evalCell(tab, row, col);
  }

  /// Extracts `(labels, seriesList)` from a range reference like `'Sheet1!A1:C5'`
  /// or `'A1:B5'` for `NotelyChartBlock`.
  /// Assumes column 0 of range holds labels (or row indices if single numeric column),
  /// and subsequent columns hold numeric series.
  static ({
    List<String> labels,
    List<({String name, List<double> values})> series,
  }) extractRangeSeries(
    NotelySheetDocument doc,
    String rangeSpec,
  ) {
    var targetTab = doc.activeTab;
    var rangePart = rangeSpec.trim();
    if (rangePart.contains('!')) {
      final bangIdx = rangePart.indexOf('!');
      var tabToken = rangePart.substring(0, bangIdx).trim();
      if (tabToken.startsWith("'") && tabToken.endsWith("'")) {
        tabToken = tabToken.substring(1, tabToken.length - 1);
      }
      targetTab = doc.tabByNameOrId(tabToken) ?? targetTab;
      rangePart = rangePart.substring(bangIdx + 1).trim();
    }

    final parsedRange = SheetCellRange.tryParse(rangePart) ??
        SheetCellRange(
          startRow: 0,
          startCol: 0,
          endRow: math.min(targetTab.rowCount - 1, 15),
          endCol: math.min(targetTab.colCount - 1, 3),
        );

    final ctx = _EvalContext(doc);
    final cols = parsedRange.endCol - parsedRange.startCol + 1;
    final rows = parsedRange.endRow - parsedRange.startRow + 1;
    if (rows <= 0 || cols <= 0) {
      return (labels: const [], series: const []);
    }

    // Detect if top row is a text header row when rows >= 2 and col>=1 is non-numeric
    bool firstRowIsHeader = false;
    if (rows >= 2 && cols >= 2) {
      final topVal =
          ctx.evalCell(targetTab, parsedRange.startRow, parsedRange.startCol + 1);
      final belowVal = ctx.evalCell(
        targetTab,
        parsedRange.startRow + 1,
        parsedRange.startCol + 1,
      );
      if (topVal.kind == SheetValueKind.text && belowVal.asNumber != null) {
        firstRowIsHeader = true;
      }
    }

    final dataStartRow =
        firstRowIsHeader ? parsedRange.startRow + 1 : parsedRange.startRow;
    final labelCol = parsedRange.startCol;
    final firstSeriesCol = cols > 1 ? parsedRange.startCol + 1 : parsedRange.startCol;

    final labels = <String>[];
    for (int r = dataStartRow; r <= parsedRange.endRow; r++) {
      if (cols == 1) {
        labels.add('Row ${r + 1}');
      } else {
        final lblVal = ctx.evalCell(targetTab, r, labelCol);
        labels.add(lblVal.isEmpty ? 'Row ${r + 1}' : lblVal.asPlainString());
      }
    }

    final series = <({String name, List<double> values})>[];
    for (int c = firstSeriesCol; c <= parsedRange.endCol; c++) {
      final seriesName = firstRowIsHeader
          ? ctx.evalCell(targetTab, parsedRange.startRow, c).asPlainString()
          : 'Column ${SheetCellCoord.colIndexToLetters(c)}';
      final vals = <double>[];
      for (int r = dataStartRow; r <= parsedRange.endRow; r++) {
        final v = ctx.evalCell(targetTab, r, c);
        vals.add(v.asNumber ?? 0.0);
      }
      series.add((
        name: seriesName.isEmpty
            ? SheetCellCoord.colIndexToLetters(c)
            : seriesName,
        values: vals,
      ),);
    }

    return (labels: labels, series: series);
  }
}

class _EvalContext {
  _EvalContext(this.doc);

  final NotelySheetDocument doc;
  final Map<String, SheetCellValue> _cache = {};
  final Set<String> _visiting = {};

  SheetCellValue evalCell(NotelySheetTab tab, int row, int col) {
    final fullKey = '${tab.id}:$row,$col';
    final cached = _cache[fullKey];
    if (cached != null) return cached;
    if (_visiting.contains(fullKey)) {
      return const SheetCellValue.error('#CYCLE!');
    }

    final cell = tab.cellAt(row, col);
    if (cell.raw.isEmpty) {
      return const SheetCellValue.empty();
    }

    _visiting.add(fullKey);
    late SheetCellValue evaluated;
    try {
      evaluated = _evaluateRaw(tab, cell);
    } catch (_) {
      evaluated = const SheetCellValue.error('#ERROR!');
    } finally {
      _visiting.remove(fullKey);
    }
    _cache[fullKey] = evaluated;
    return evaluated;
  }

  SheetCellValue _evaluateRaw(NotelySheetTab tab, NotelySheetCell cell) {
    final raw = cell.raw;
    if (cell.format == SheetCellFormat.text) {
      return SheetCellValue.text(raw);
    }
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const SheetCellValue.empty();
    if (!trimmed.startsWith('=')) {
      final upper = trimmed.toUpperCase();
      if (upper == 'TRUE') return const SheetCellValue.boolean(true);
      if (upper == 'FALSE') return const SheetCellValue.boolean(false);
      // Clean numeric with optional trailing % or leading currency $
      final cleanNum = trimmed.replaceAll(',', '');
      final numVal = double.tryParse(cleanNum);
      if (numVal != null) return SheetCellValue.number(numVal);
      if (trimmed.endsWith('%')) {
        final pct =
            double.tryParse(trimmed.substring(0, trimmed.length - 1).trim());
        if (pct != null) return SheetCellValue.number(pct / 100.0);
      }
      if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(trimmed)) {
        final dt = DateTime.tryParse(trimmed);
        if (dt != null) return SheetCellValue.date(dt);
      }
      return SheetCellValue.text(raw);
    }

    final expr = trimmed.substring(1).trim();
    if (expr.isEmpty) return const SheetCellValue.empty();
    final tokens = _tokenize(expr);
    final parser = _FormulaParser(tokens, this, tab);
    final val = parser.parse();
    return val;
  }

  List<List<SheetCellValue>> evalRangeGrid(
    NotelySheetTab defaultTab,
    _RangeArg range,
  ) {
    final targetTab =
        range.tabName != null ? (doc.tabByNameOrId(range.tabName!) ?? defaultTab) : defaultTab;
    final norm = SheetCellRange.fromCoords(range.start, range.end);
    final grid = <List<SheetCellValue>>[];
    for (int r = norm.startRow; r <= norm.endRow; r++) {
      final rowVals = <SheetCellValue>[];
      for (int c = norm.startCol; c <= norm.endCol; c++) {
        rowVals.add(evalCell(targetTab, r, c));
      }
      grid.add(rowVals);
    }
    return grid;
  }
}

enum _TokKind {
  number,
  string,
  ident,
  op,
  lparen,
  rparen,
  comma,
  colon,
  bang,
  eof,
}

class _Tok {
  const _Tok(this.kind, this.text);
  final _TokKind kind;
  final String text;
}

class _RangeArg {
  const _RangeArg({
    this.tabName,
    required this.start,
    required this.end,
  });

  final String? tabName;
  final SheetCellCoord start;
  final SheetCellCoord end;
}

List<_Tok> _tokenize(String input) {
  final tokens = <_Tok>[];
  int i = 0;
  final n = input.length;

  while (i < n) {
    final ch = input[i];
    if (ch == ' ' || ch == '\t' || ch == '\n') {
      i++;
      continue;
    }
    if (ch == '"') {
      i++;
      final sb = StringBuffer();
      while (i < n) {
        if (input[i] == '"' && i + 1 < n && input[i + 1] == '"') {
          sb.write('"');
          i += 2;
        } else if (input[i] == '"') {
          i++;
          break;
        } else {
          sb.write(input[i]);
          i++;
        }
      }
      tokens.add(_Tok(_TokKind.string, sb.toString()));
      continue;
    }
    if (ch == "'") {
      // Quoted sheet tab name e.g. 'Budget 2026'
      i++;
      final sb = StringBuffer();
      while (i < n && input[i] != "'") {
        sb.write(input[i]);
        i++;
      }
      if (i < n && input[i] == "'") i++;
      tokens.add(_Tok(_TokKind.ident, sb.toString()));
      continue;
    }
    if ((ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) ||
        (ch == '.' &&
            i + 1 < n &&
            input[i + 1].codeUnitAt(0) >= 48 &&
            input[i + 1].codeUnitAt(0) <= 57)) {
      final start = i;
      while (i < n &&
          ((input[i].codeUnitAt(0) >= 48 && input[i].codeUnitAt(0) <= 57) ||
              input[i] == '.')) {
        i++;
      }
      tokens.add(_Tok(_TokKind.number, input.substring(start, i)));
      continue;
    }
    if (ch == '(') {
      tokens.add(const _Tok(_TokKind.lparen, '('));
      i++;
      continue;
    }
    if (ch == ')') {
      tokens.add(const _Tok(_TokKind.rparen, ')'));
      i++;
      continue;
    }
    if (ch == ',') {
      tokens.add(const _Tok(_TokKind.comma, ','));
      i++;
      continue;
    }
    if (ch == ':') {
      tokens.add(const _Tok(_TokKind.colon, ':'));
      i++;
      continue;
    }
    if (ch == '!') {
      if (i + 1 < n && input[i + 1] == '=') {
        tokens.add(const _Tok(_TokKind.op, '!='));
        i += 2;
      } else {
        tokens.add(const _Tok(_TokKind.bang, '!'));
        i++;
      }
      continue;
    }
    if (i + 1 < n) {
      final two = input.substring(i, i + 2);
      if (two == '<>' || two == '<=' || two == '>=') {
        tokens.add(_Tok(_TokKind.op, two));
        i += 2;
        continue;
      }
    }
    if ('+-*/^=&<>'.contains(ch)) {
      tokens.add(_Tok(_TokKind.op, ch));
      i++;
      continue;
    }
    if (RegExp(r'[\$A-Za-z_]').hasMatch(ch)) {
      final start = i;
      while (i < n && RegExp(r'[\$A-Za-z0-9_]').hasMatch(input[i])) {
        i++;
      }
      tokens.add(_Tok(_TokKind.ident, input.substring(start, i)));
      continue;
    }
    throw FormatException('Unexpected token char: $ch');
  }

  tokens.add(const _Tok(_TokKind.eof, ''));
  return tokens;
}

class _FormulaParser {
  _FormulaParser(this.tokens, this.ctx, this.currentTab);

  final List<_Tok> tokens;
  final _EvalContext ctx;
  final NotelySheetTab currentTab;
  int _pos = 0;

  _Tok get _cur => tokens[_pos];
  _Tok _peek(int offset) =>
      _pos + offset < tokens.length ? tokens[_pos + offset] : tokens.last;

  SheetCellValue parse() {
    final v = _parseComparison();
    if (_cur.kind != _TokKind.eof) {
      return const SheetCellValue.error('#ERROR!');
    }
    return v;
  }

  SheetCellValue _parseComparison() {
    var left = _parseConcat();
    while (_cur.kind == _TokKind.op &&
        const ['=', '<>', '!=', '<', '<=', '>', '>='].contains(_cur.text)) {
      final op = _cur.text;
      _pos++;
      final right = _parseConcat();
      if (left.isError) return left;
      if (right.isError) return right;
      left = SheetCellValue.boolean(_compareValues(left, right, op));
    }
    return left;
  }

  bool _compareValues(SheetCellValue a, SheetCellValue b, String op) {
    final na = a.asNumber;
    final nb = b.asNumber;
    final cmp = (na != null && nb != null)
        ? na.compareTo(nb)
        : a.asPlainString().toLowerCase().compareTo(
              b.asPlainString().toLowerCase(),
            );
    return switch (op) {
      '=' => cmp == 0,
      '<>' || '!=' => cmp != 0,
      '<' => cmp < 0,
      '<=' => cmp <= 0,
      '>' => cmp > 0,
      '>=' => cmp >= 0,
      _ => false,
    };
  }

  SheetCellValue _parseConcat() {
    var left = _parseAddSub();
    while (_cur.kind == _TokKind.op && _cur.text == '&') {
      _pos++;
      final right = _parseAddSub();
      if (left.isError) return left;
      if (right.isError) return right;
      left = SheetCellValue.text(left.asPlainString() + right.asPlainString());
    }
    return left;
  }

  SheetCellValue _parseAddSub() {
    var left = _parseMulDiv();
    while (_cur.kind == _TokKind.op && (_cur.text == '+' || _cur.text == '-')) {
      final op = _cur.text;
      _pos++;
      final right = _parseMulDiv();
      if (left.isError) return left;
      if (right.isError) return right;
      final a = left.asNumber ?? 0.0;
      final b = right.asNumber ?? 0.0;
      left = SheetCellValue.number(op == '+' ? a + b : a - b);
    }
    return left;
  }

  SheetCellValue _parseMulDiv() {
    var left = _parsePow();
    while (_cur.kind == _TokKind.op && (_cur.text == '*' || _cur.text == '/')) {
      final op = _cur.text;
      _pos++;
      final right = _parsePow();
      if (left.isError) return left;
      if (right.isError) return right;
      final a = left.asNumber ?? 0.0;
      final b = right.asNumber ?? 0.0;
      if (op == '/') {
        if (b == 0) return const SheetCellValue.error('#DIV/0!');
        left = SheetCellValue.number(a / b);
      } else {
        left = SheetCellValue.number(a * b);
      }
    }
    return left;
  }

  SheetCellValue _parsePow() {
    var left = _parseUnary();
    while (_cur.kind == _TokKind.op && _cur.text == '^') {
      _pos++;
      final right = _parseUnary();
      if (left.isError) return left;
      if (right.isError) return right;
      left = SheetCellValue.number(
        math.pow(left.asNumber ?? 0.0, right.asNumber ?? 1.0).toDouble(),
      );
    }
    return left;
  }

  SheetCellValue _parseUnary() {
    if (_cur.kind == _TokKind.op && (_cur.text == '-' || _cur.text == '+')) {
      final op = _cur.text;
      _pos++;
      final v = _parseUnary();
      if (v.isError) return v;
      final n = v.asNumber ?? 0.0;
      return SheetCellValue.number(op == '-' ? -n : n);
    }
    return _parsePrimary();
  }

  SheetCellValue _parsePrimary() {
    if (_cur.kind == _TokKind.number) {
      final v = double.parse(_cur.text);
      _pos++;
      return SheetCellValue.number(v);
    }
    if (_cur.kind == _TokKind.string) {
      final s = _cur.text;
      _pos++;
      return SheetCellValue.text(s);
    }
    if (_cur.kind == _TokKind.lparen) {
      _pos++;
      final v = _parseComparison();
      if (_cur.kind == _TokKind.rparen) _pos++;
      return v;
    }
    if (_cur.kind == _TokKind.ident) {
      // Check function call: IDENT '('
      if (_peek(1).kind == _TokKind.lparen) {
        final fnName = _cur.text.toUpperCase();
        _pos += 2; // skip IDENT + '('
        return _evalFunction(fnName);
      }

      // Check boolean literals
      final upper = _cur.text.toUpperCase();
      if (upper == 'TRUE') {
        _pos++;
        return const SheetCellValue.boolean(true);
      }
      if (upper == 'FALSE') {
        _pos++;
        return const SheetCellValue.boolean(false);
      }

      // Cell or Tab!Cell reference
      final ref = _tryConsumeCellRef();
      if (ref != null) {
        final tab = ref.tabName != null
            ? ctx.doc.tabByNameOrId(ref.tabName!)
            : currentTab;
        if (tab == null) return const SheetCellValue.error('#REF!');
        return ctx.evalCell(tab, ref.coord.row, ref.coord.col);
      }

      // Unrecognized identifier
      _pos++;
      return const SheetCellValue.error('#NAME?');
    }
    return const SheetCellValue.error('#ERROR!');
  }

  ({String? tabName, SheetCellCoord coord})? _tryConsumeCellRef() {
    if (_cur.kind != _TokKind.ident) return null;
    if (_peek(1).kind == _TokKind.bang && _peek(2).kind == _TokKind.ident) {
      final tabName = _cur.text;
      final coord = SheetCellCoord.tryParseA1(_peek(2).text);
      if (coord != null) {
        _pos += 3;
        return (tabName: tabName, coord: coord);
      }
      return null;
    }
    final coord = SheetCellCoord.tryParseA1(_cur.text);
    if (coord != null) {
      _pos++;
      return (tabName: null, coord: coord);
    }
    return null;
  }

  _RangeArg? _tryConsumeRangeArg() {
    final saved = _pos;
    final first = _tryConsumeCellRef();
    if (first == null) {
      _pos = saved;
      return null;
    }
    if (_cur.kind == _TokKind.colon && _peek(1).kind == _TokKind.ident) {
      final endCoord = SheetCellCoord.tryParseA1(_peek(1).text);
      if (endCoord != null &&
          (_peek(2).kind == _TokKind.comma ||
              _peek(2).kind == _TokKind.rparen)) {
        _pos += 2;
        return _RangeArg(
          tabName: first.tabName,
          start: first.coord,
          end: endCoord,
        );
      }
    }
    _pos = saved;
    return null;
  }

  List<_FnArg> _parseArgList() {
    final args = <_FnArg>[];
    if (_cur.kind == _TokKind.rparen) {
      _pos++;
      return args;
    }
    while (_cur.kind != _TokKind.eof) {
      final range = _tryConsumeRangeArg();
      if (range != null) {
        args.add(_FnArg.range(range));
      } else {
        args.add(_FnArg.value(_parseComparison()));
      }
      if (_cur.kind == _TokKind.comma) {
        _pos++;
        continue;
      }
      if (_cur.kind == _TokKind.rparen) {
        _pos++;
        break;
      }
      break;
    }
    return args;
  }

  List<SheetCellValue> _flattenValues(List<_FnArg> args) {
    final out = <SheetCellValue>[];
    for (final a in args) {
      if (a.range != null) {
        for (final row in ctx.evalRangeGrid(currentTab, a.range!)) {
          out.addAll(row);
        }
      } else if (a.value != null) {
        out.add(a.value!);
      }
    }
    return out;
  }

  List<SheetCellValue> _argToFlatList(_FnArg arg) {
    if (arg.range != null) {
      return [for (final row in ctx.evalRangeGrid(currentTab, arg.range!)) ...row];
    }
    return arg.value == null ? const [] : [arg.value!];
  }

  List<List<SheetCellValue>> _argToGrid(_FnArg arg) {
    if (arg.range != null) return ctx.evalRangeGrid(currentTab, arg.range!);
    return arg.value == null
        ? const []
        : [
            [arg.value!],
          ];
  }

  bool _matchesCriteria(SheetCellValue val, SheetCellValue criteria) {
    final rawCrit = criteria.asPlainString().trim();
    if (rawCrit.startsWith('>=')) {
      final n = double.tryParse(rawCrit.substring(2).trim());
      return n != null && (val.asNumber ?? double.nan) >= n;
    }
    if (rawCrit.startsWith('<=')) {
      final n = double.tryParse(rawCrit.substring(2).trim());
      return n != null && (val.asNumber ?? double.nan) <= n;
    }
    if (rawCrit.startsWith('<>') || rawCrit.startsWith('!=')) {
      final target = rawCrit.substring(2).trim();
      return val.asPlainString().toLowerCase() != target.toLowerCase();
    }
    if (rawCrit.startsWith('>')) {
      final n = double.tryParse(rawCrit.substring(1).trim());
      return n != null && (val.asNumber ?? double.nan) > n;
    }
    if (rawCrit.startsWith('<')) {
      final n = double.tryParse(rawCrit.substring(1).trim());
      return n != null && (val.asNumber ?? double.nan) < n;
    }
    final cleanCrit =
        rawCrit.startsWith('=') ? rawCrit.substring(1).trim() : rawCrit;
    final critNum = double.tryParse(cleanCrit);
    final valNum = val.asNumber;
    if (critNum != null && valNum != null) {
      return (valNum - critNum).abs() < 1e-9;
    }
    return val.asPlainString().trim().toLowerCase() == cleanCrit.toLowerCase();
  }

  SheetCellValue _evalFunction(String fn) {
    final args = _parseArgList();
    switch (fn) {
      case 'SUM':
        var sum = 0.0;
        for (final v in _flattenValues(args)) {
          if (v.isError) return v;
          sum += v.asNumber ?? 0.0;
        }
        return SheetCellValue.number(sum);

      case 'AVERAGE':
      case 'AVG':
        final nums = <double>[];
        for (final v in _flattenValues(args)) {
          if (v.isError) return v;
          if (v.kind == SheetValueKind.number ||
              (v.kind == SheetValueKind.boolean)) {
            nums.add(v.asNumber!);
          }
        }
        if (nums.isEmpty) return const SheetCellValue.error('#DIV/0!');
        return SheetCellValue.number(
          nums.reduce((a, b) => a + b) / nums.length,
        );

      case 'MIN':
        final nums = <double>[];
        for (final v in _flattenValues(args)) {
          if (v.isError) return v;
          final n = v.asNumber;
          if (n != null) nums.add(n);
        }
        return nums.isEmpty
            ? const SheetCellValue.number(0)
            : SheetCellValue.number(nums.reduce(math.min));

      case 'MAX':
        final nums = <double>[];
        for (final v in _flattenValues(args)) {
          if (v.isError) return v;
          final n = v.asNumber;
          if (n != null) nums.add(n);
        }
        return nums.isEmpty
            ? const SheetCellValue.number(0)
            : SheetCellValue.number(nums.reduce(math.max));

      case 'COUNT':
        int count = 0;
        for (final v in _flattenValues(args)) {
          if (v.kind == SheetValueKind.number || v.kind == SheetValueKind.date) {
            count++;
          }
        }
        return SheetCellValue.number(count.toDouble());

      case 'COUNTA':
        int count = 0;
        for (final v in _flattenValues(args)) {
          if (!v.isEmpty && v.asPlainString().trim().isNotEmpty) count++;
        }
        return SheetCellValue.number(count.toDouble());

      case 'IF':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final cond = args[0].value ?? const SheetCellValue.boolean(false);
        if (cond.isError) return cond;
        if (cond.asBool) {
          return args[1].value ?? const SheetCellValue.empty();
        }
        return args.length >= 3
            ? (args[2].value ?? const SheetCellValue.empty())
            : const SheetCellValue.boolean(false);

      case 'AND':
        for (final v in _flattenValues(args)) {
          if (!v.asBool) return const SheetCellValue.boolean(false);
        }
        return const SheetCellValue.boolean(true);

      case 'OR':
        for (final v in _flattenValues(args)) {
          if (v.asBool) return const SheetCellValue.boolean(true);
        }
        return const SheetCellValue.boolean(false);

      case 'NOT':
        if (args.isEmpty) return const SheetCellValue.error('#VALUE!');
        return SheetCellValue.boolean(!(args[0].value?.asBool ?? false));

      case 'ROUND':
        if (args.isEmpty) return const SheetCellValue.error('#VALUE!');
        final n = args[0].value?.asNumber ?? 0.0;
        final digits = args.length > 1 ? (args[1].value?.asNumber?.toInt() ?? 0) : 0;
        final fac = math.pow(10, digits).toDouble();
        return SheetCellValue.number((n * fac).round() / fac);

      case 'ABS':
        return SheetCellValue.number((args.firstOrNull?.value?.asNumber ?? 0).abs());

      case 'SQRT':
        final n = args.firstOrNull?.value?.asNumber ?? 0;
        if (n < 0) return const SheetCellValue.error('#NUM!');
        return SheetCellValue.number(math.sqrt(n));

      case 'MOD':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final a = args[0].value?.asNumber ?? 0;
        final b = args[1].value?.asNumber ?? 0;
        if (b == 0) return const SheetCellValue.error('#DIV/0!');
        return SheetCellValue.number(a % b);

      case 'SUMIF':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final critVals = _argToFlatList(args[0]);
        final criteria = args[1].value ?? const SheetCellValue.text('');
        final sumVals =
            args.length >= 3 ? _argToFlatList(args[2]) : critVals;
        var sum = 0.0;
        for (int i = 0; i < critVals.length && i < sumVals.length; i++) {
          if (_matchesCriteria(critVals[i], criteria)) {
            sum += sumVals[i].asNumber ?? 0.0;
          }
        }
        return SheetCellValue.number(sum);

      case 'COUNTIF':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final critVals = _argToFlatList(args[0]);
        final criteria = args[1].value ?? const SheetCellValue.text('');
        int matches = 0;
        for (final v in critVals) {
          if (_matchesCriteria(v, criteria)) matches++;
        }
        return SheetCellValue.number(matches.toDouble());

      case 'AVERAGEIF':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final critVals = _argToFlatList(args[0]);
        final criteria = args[1].value ?? const SheetCellValue.text('');
        final avgVals =
            args.length >= 3 ? _argToFlatList(args[2]) : critVals;
        var sum = 0.0;
        int cnt = 0;
        for (int i = 0; i < critVals.length && i < avgVals.length; i++) {
          if (_matchesCriteria(critVals[i], criteria)) {
            final n = avgVals[i].asNumber;
            if (n != null) {
              sum += n;
              cnt++;
            }
          }
        }
        return cnt == 0
            ? const SheetCellValue.error('#DIV/0!')
            : SheetCellValue.number(sum / cnt);

      case 'VLOOKUP':
        if (args.length < 3) return const SheetCellValue.error('#VALUE!');
        final key = args[0].value ?? const SheetCellValue.empty();
        final grid = _argToGrid(args[1]);
        final colIndex = (args[2].value?.asNumber?.toInt() ?? 1) - 1;
        if (grid.isEmpty || colIndex < 0 || colIndex >= grid.first.length) {
          return const SheetCellValue.error('#REF!');
        }
        for (final row in grid) {
          if (row.isEmpty) continue;
          if (_compareValues(row[0], key, '=')) {
            return row[colIndex];
          }
        }
        return const SheetCellValue.error('#N/A');

      case 'HLOOKUP':
        if (args.length < 3) return const SheetCellValue.error('#VALUE!');
        final key = args[0].value ?? const SheetCellValue.empty();
        final grid = _argToGrid(args[1]);
        final rowIndex = (args[2].value?.asNumber?.toInt() ?? 1) - 1;
        if (grid.isEmpty || rowIndex < 0 || rowIndex >= grid.length) {
          return const SheetCellValue.error('#REF!');
        }
        for (int c = 0; c < grid[0].length; c++) {
          if (_compareValues(grid[0][c], key, '=')) {
            return grid[rowIndex][c];
          }
        }
        return const SheetCellValue.error('#N/A');

      case 'XLOOKUP':
        if (args.length < 3) return const SheetCellValue.error('#VALUE!');
        final key = args[0].value ?? const SheetCellValue.empty();
        final lookupList = _argToFlatList(args[1]);
        final returnList = _argToFlatList(args[2]);
        for (int i = 0; i < lookupList.length && i < returnList.length; i++) {
          if (_compareValues(lookupList[i], key, '=')) {
            return returnList[i];
          }
        }
        return args.length >= 4
            ? (args[3].value ?? const SheetCellValue.error('#N/A'))
            : const SheetCellValue.error('#N/A');

      case 'INDEX':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final grid = _argToGrid(args[0]);
        final r = (args[1].value?.asNumber?.toInt() ?? 1) - 1;
        final c = args.length >= 3 ? (args[2].value?.asNumber?.toInt() ?? 1) - 1 : 0;
        if (r < 0 || r >= grid.length || c < 0 || c >= grid[r].length) {
          return const SheetCellValue.error('#REF!');
        }
        return grid[r][c];

      case 'MATCH':
        if (args.length < 2) return const SheetCellValue.error('#VALUE!');
        final key = args[0].value ?? const SheetCellValue.empty();
        final list = _argToFlatList(args[1]);
        for (int i = 0; i < list.length; i++) {
          if (_compareValues(list[i], key, '=')) {
            return SheetCellValue.number((i + 1).toDouble());
          }
        }
        return const SheetCellValue.error('#N/A');

      case 'CONCAT':
      case 'CONCATENATE':
        return SheetCellValue.text(
          _flattenValues(args).map((v) => v.asPlainString()).join(),
        );

      case 'LEN':
        return SheetCellValue.number(
          (args.firstOrNull?.value?.asPlainString().length ?? 0).toDouble(),
        );

      case 'LOWER':
        return SheetCellValue.text(
          (args.firstOrNull?.value?.asPlainString() ?? '').toLowerCase(),
        );

      case 'UPPER':
        return SheetCellValue.text(
          (args.firstOrNull?.value?.asPlainString() ?? '').toUpperCase(),
        );

      case 'TRIM':
        return SheetCellValue.text(
          (args.firstOrNull?.value?.asPlainString() ?? '').trim(),
        );

      case 'LEFT':
        final s = args.firstOrNull?.value?.asPlainString() ?? '';
        final cnt = args.length > 1 ? (args[1].value?.asNumber?.toInt() ?? 1) : 1;
        return SheetCellValue.text(
          cnt <= 0 ? '' : (cnt >= s.length ? s : s.substring(0, cnt)),
        );

      case 'RIGHT':
        final s = args.firstOrNull?.value?.asPlainString() ?? '';
        final cnt = args.length > 1 ? (args[1].value?.asNumber?.toInt() ?? 1) : 1;
        return SheetCellValue.text(
          cnt <= 0 ? '' : (cnt >= s.length ? s : s.substring(s.length - cnt)),
        );

      case 'MID':
        if (args.length < 3) return const SheetCellValue.error('#VALUE!');
        final s = args[0].value?.asPlainString() ?? '';
        final startOne = (args[1].value?.asNumber?.toInt() ?? 1) - 1;
        final len = args[2].value?.asNumber?.toInt() ?? 0;
        if (startOne < 0 || startOne >= s.length || len <= 0) {
          return const SheetCellValue.text('');
        }
        final end = math.min(s.length, startOne + len);
        return SheetCellValue.text(s.substring(startOne, end));

      case 'TODAY':
        final now = DateTime.now();
        return SheetCellValue.date(DateTime(now.year, now.month, now.day));

      case 'NOW':
        return SheetCellValue.date(DateTime.now());

      case 'DATE':
        if (args.length < 3) return const SheetCellValue.error('#VALUE!');
        final y = args[0].value?.asNumber?.toInt() ?? 2026;
        final m = args[1].value?.asNumber?.toInt() ?? 1;
        final d = args[2].value?.asNumber?.toInt() ?? 1;
        return SheetCellValue.date(DateTime(y, m, d));

      case 'YEAR':
        final dt = _coerceDate(args.firstOrNull?.value);
        return dt == null
            ? const SheetCellValue.error('#VALUE!')
            : SheetCellValue.number(dt.year.toDouble());

      case 'MONTH':
        final dt = _coerceDate(args.firstOrNull?.value);
        return dt == null
            ? const SheetCellValue.error('#VALUE!')
            : SheetCellValue.number(dt.month.toDouble());

      case 'DAY':
        final dt = _coerceDate(args.firstOrNull?.value);
        return dt == null
            ? const SheetCellValue.error('#VALUE!')
            : SheetCellValue.number(dt.day.toDouble());

      default:
        return const SheetCellValue.error('#NAME?');
    }
  }

  DateTime? _coerceDate(SheetCellValue? val) {
    if (val == null) return null;
    if (val.dateVal != null) return val.dateVal;
    return DateTime.tryParse(val.asPlainString());
  }
}

class _FnArg {
  const _FnArg.value(this.value) : range = null;
  const _FnArg.range(this.range) : value = null;

  final SheetCellValue? value;
  final _RangeArg? range;
}
