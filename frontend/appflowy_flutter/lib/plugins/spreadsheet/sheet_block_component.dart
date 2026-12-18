import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:appflowy/plugins/spreadsheet/spreadsheet_formula_engine.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_io.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

class SheetBlockKeys {
  const SheetBlockKeys._();

  static const String type = 'notely_sheet';
  static const String data = 'data';
  static const String standalone = 'standalone';
  static const String heightPx = 'height_px';
}

Node sheetBlockNode({
  NotelySheetDocument? initialData,
  bool standalone = false,
  double heightPx = 440,
}) {
  final doc = initialData ?? NotelySheetDocument.starter();
  return Node(
    type: SheetBlockKeys.type,
    attributes: {
      SheetBlockKeys.data: doc.encode(),
      if (standalone) SheetBlockKeys.standalone: true,
      SheetBlockKeys.heightPx: heightPx,
    },
  );
}

final SelectionMenuItem sheetSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Spreadsheet / Sheet',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.grid_on_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const [
    'sheet',
    'spreadsheet',
    'excel',
    'xlsx',
    'csv',
    'formula',
    'grid',
    'calc',
  ],
  nodeBuilder: (_, __) => sheetBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class SheetBlockComponentBuilder extends BlockComponentBuilder {
  SheetBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return SheetBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class SheetBlockWidget extends BlockComponentStatefulWidget {
  const SheetBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<SheetBlockWidget> createState() => _SheetBlockWidgetState();
}

class _SheetBlockWidgetState extends State<SheetBlockWidget> {
  late EditorState _editorState;
  late NotelySheetDocument _doc;
  late Map<String, SheetCellValue> _evalCache;

  SheetCellCoord _anchor = const SheetCellCoord(row: 0, col: 0);
  SheetCellCoord _focus = const SheetCellCoord(row: 0, col: 0);
  SheetCellCoord? _editingCoord;

  final TextEditingController _formulaBarCtrl = TextEditingController();
  final TextEditingController _inlineEditCtrl = TextEditingController();
  final FocusNode _formulaFocus = FocusNode();
  final FocusNode _inlineFocus = FocusNode();
  final FocusNode _gridKeyFocus = FocusNode();

  final ScrollController _hBodyCtrl = ScrollController();
  final ScrollController _hHeaderCtrl = ScrollController();
  final ScrollController _vBodyCtrl = ScrollController();
  final ScrollController _vHeaderCtrl = ScrollController();
  bool _syncingH = false;
  bool _syncingV = false;

  bool get _isStandalone =>
      widget.node.attributes[SheetBlockKeys.standalone] == true;
  double get _heightPx =>
      ((widget.node.attributes[SheetBlockKeys.heightPx] as num?)?.toDouble() ??
              440.0)
          .clamp(220.0, 960.0);

  SheetCellRange get _selectionRange =>
      SheetCellRange.fromCoords(_anchor, _focus);

  @override
  void initState() {
    super.initState();
    _doc = NotelySheetDocument.decodeOrStarter(
      widget.node.attributes[SheetBlockKeys.data]?.toString(),
    );
    _recomputeEval();
    _syncFormulaBarToAnchor();
    NotelySheetRegistry.instance.publishInMemory(_doc);

    _hBodyCtrl.addListener(() {
      if (_syncingH || !_hHeaderCtrl.hasClients) return;
      _syncingH = true;
      _hHeaderCtrl.jumpTo(_hBodyCtrl.offset);
      _syncingH = false;
    });
    _vBodyCtrl.addListener(() {
      if (_syncingV || !_vHeaderCtrl.hasClients) return;
      _syncingV = true;
      _vHeaderCtrl.jumpTo(_vBodyCtrl.offset);
      _syncingV = false;
    });
    _inlineFocus.addListener(() {
      if (!_inlineFocus.hasFocus && _editingCoord != null) {
        _commitInlineEdit(moveRow: 0, moveCol: 0);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  void didUpdateWidget(covariant SheetBlockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final raw = widget.node.attributes[SheetBlockKeys.data]?.toString();
    if (raw != null && raw != _doc.encode()) {
      _doc = NotelySheetDocument.decodeOrStarter(raw);
      _recomputeEval();
      if (_editingCoord == null && !_formulaFocus.hasFocus) {
        _syncFormulaBarToAnchor();
      }
    }
  }

  @override
  void dispose() {
    _formulaBarCtrl.dispose();
    _inlineEditCtrl.dispose();
    _formulaFocus.dispose();
    _inlineFocus.dispose();
    _gridKeyFocus.dispose();
    _hBodyCtrl.dispose();
    _hHeaderCtrl.dispose();
    _vBodyCtrl.dispose();
    _vHeaderCtrl.dispose();
    super.dispose();
  }

  void _recomputeEval() {
    _evalCache = SpreadsheetFormulaEngine.evaluateTab(_doc, _doc.activeTab.id);
  }

  void _syncFormulaBarToAnchor() {
    final cell = _doc.activeTab.cellAt(_anchor.row, _anchor.col);
    _formulaBarCtrl.text = cell.raw;
  }

  Future<void> _persistDoc(NotelySheetDocument nextDoc) async {
    setState(() {
      _doc = nextDoc;
      _recomputeEval();
    });
    unawaited(NotelySheetRegistry.instance.saveToIndex(nextDoc));
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        SheetBlockKeys.data: nextDoc.encode(),
      });
    await _editorState.apply(txn);
  }

  void _selectCell(SheetCellCoord coord, {bool extend = false}) {
    if (_editingCoord != null && _editingCoord != coord) {
      _commitInlineEdit(moveRow: 0, moveCol: 0);
    }
    setState(() {
      if (extend) {
        _focus = coord;
      } else {
        _anchor = coord;
        _focus = coord;
      }
      _syncFormulaBarToAnchor();
    });
  }

  void _beginInlineEdit(SheetCellCoord coord, {String? seedText}) {
    final cell = _doc.activeTab.cellAt(coord.row, coord.col);
    setState(() {
      _anchor = coord;
      _focus = coord;
      _editingCoord = coord;
      _inlineEditCtrl.text = seedText ?? cell.raw;
      _inlineEditCtrl.selection = TextSelection.collapsed(
        offset: _inlineEditCtrl.text.length,
      );
      _formulaBarCtrl.text = _inlineEditCtrl.text;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineFocus.requestFocus();
    });
  }

  Future<void> _commitCellRaw(SheetCellCoord coord, String raw) async {
    final tab = _doc.activeTab;
    final prev = tab.cellAt(coord.row, coord.col);
    final updatedTab = tab.setCell(coord.row, coord.col, prev.copyWith(raw: raw));
    await _persistDoc(_doc.replaceTab(updatedTab));
    if (mounted) _syncFormulaBarToAnchor();
  }

  void _commitInlineEdit({required int moveRow, required int moveCol}) {
    final coord = _editingCoord;
    if (coord == null) return;
    final raw = _inlineEditCtrl.text;
    setState(() => _editingCoord = null);
    unawaited(_commitCellRaw(coord, raw));
    if (moveRow != 0 || moveCol != 0) {
      final tab = _doc.activeTab;
      final nr = (coord.row + moveRow).clamp(0, tab.rowCount - 1);
      final nc = (coord.col + moveCol).clamp(0, tab.colCount - 1);
      _selectCell(SheetCellCoord(row: nr, col: nc));
    }
  }

  Future<void> _applyFormatToSelection(SheetCellFormat fmt) async {
    final tab = _doc.activeTab;
    final r = _selectionRange;
    final nextCells = Map<String, NotelySheetCell>.from(tab.cells);
    for (int row = r.startRow; row <= r.endRow; row++) {
      for (int col = r.startCol; col <= r.endCol; col++) {
        final cur = tab.cellAt(row, col);
        nextCells['$row,$col'] = cur.copyWith(format: fmt);
      }
    }
    await _persistDoc(_doc.replaceTab(tab.copyWith(cells: nextCells)));
  }

  Future<void> _fillDownSelection() async {
    final tab = _doc.activeTab;
    final r = _selectionRange;
    if (r.endRow <= r.startRow) return;
    final nextCells = Map<String, NotelySheetCell>.from(tab.cells);
    for (int col = r.startCol; col <= r.endCol; col++) {
      final source = tab.cellAt(r.startRow, col);
      for (int row = r.startRow + 1; row <= r.endRow; row++) {
        final shiftedRaw = SpreadsheetFormulaEngine.shiftFormula(
          source.raw,
          row - r.startRow,
          0,
        );
        final nextCell = source.copyWith(raw: shiftedRaw);
        if (nextCell.isEmpty) {
          nextCells.remove('$row,$col');
        } else {
          nextCells['$row,$col'] = nextCell;
        }
      }
    }
    await _persistDoc(_doc.replaceTab(tab.copyWith(cells: nextCells)));
  }

  Future<void> _copySelectionTsv() async {
    final tsv = SpreadsheetIo.serializeDelimited(
      _doc,
      _doc.activeTab,
      range: _selectionRange,
      delimiter: '\t',
      evaluateFormulas: false,
    );
    await Clipboard.setData(ClipboardData(text: tsv));
    if (mounted) {
      try {
        showToastNotification(
          message: 'Copied ${_selectionRange.toA1Range()}',
        );
      } catch (_) {}
    }
  }

  Future<void> _pasteTsvAtAnchor() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final rawText = data?.text;
    if (rawText == null || rawText.isEmpty) return;
    final delimiter = rawText.contains('\t') ? '\t' : ',';
    final nextTab = SpreadsheetIo.importDelimitedIntoTab(
      tab: _doc.activeTab,
      content: rawText,
      delimiter: delimiter,
      startRow: _anchor.row,
      startCol: _anchor.col,
    );
    await _persistDoc(_doc.replaceTab(nextTab));
    if (mounted) _syncFormulaBarToAnchor();
  }

  Future<void> _sortByColumn(int col, {required bool ascending}) async {
    final tab = _doc.activeTab;
    final startRow = tab.frozenRows > 0 ? tab.frozenRows : 0;
    final eval = SpreadsheetFormulaEngine.evaluateTab(_doc, tab.id);

    // Find last non-empty row in sheet
    int maxUsedRow = startRow - 1;
    for (final e in tab.cells.entries) {
      if (e.value.raw.isEmpty) continue;
      final r = int.tryParse(e.key.split(',').first) ?? 0;
      if (r > maxUsedRow) maxUsedRow = r;
    }
    if (maxUsedRow <= startRow) return;

    final rowIndices =
        List<int>.generate(maxUsedRow - startRow + 1, (i) => startRow + i);
    rowIndices.sort((a, b) {
      final va = eval['$a,$col'] ?? const SheetCellValue.empty();
      final vb = eval['$b,$col'] ?? const SheetCellValue.empty();
      if (va.isEmpty && vb.isEmpty) return 0;
      if (va.isEmpty) return 1;
      if (vb.isEmpty) return -1;
      final na = va.asNumber;
      final nb = vb.asNumber;
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : va
              .asPlainString()
              .toLowerCase()
              .compareTo(vb.asPlainString().toLowerCase());
      return ascending ? cmp : -cmp;
    });

    final nextCells = Map<String, NotelySheetCell>.from(tab.cells);
    for (int r = startRow; r <= maxUsedRow; r++) {
      for (int c = 0; c < tab.colCount; c++) {
        nextCells.remove('$r,$c');
      }
    }
    for (int i = 0; i < rowIndices.length; i++) {
      final srcRow = rowIndices[i];
      final dstRow = startRow + i;
      for (int c = 0; c < tab.colCount; c++) {
        final cell = tab.cells['$srcRow,$c'];
        if (cell != null && !cell.isEmpty) {
          nextCells['$dstRow,$c'] = cell;
        }
      }
    }
    await _persistDoc(
      _doc.replaceTab(
        tab.copyWith(cells: nextCells, sortCol: col, sortAsc: ascending),
      ),
    );
  }

  Future<void> _showFilterDialog() async {
    final tab = _doc.activeTab;
    final col = _anchor.col;
    final ctrl = TextEditingController(
      text: tab.filterCol == col ? tab.filterQuery : '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Filter Column ${SheetCellCoord.colIndexToLetters(col)}',
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Contains text (leave blank to clear)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Clear Filter'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null) return;
    final q = result.trim();
    await _persistDoc(
      _doc.replaceTab(
        q.isEmpty
            ? tab.copyWith(clearFilter: true)
            : tab.copyWith(filterCol: col, filterQuery: q),
      ),
    );
  }

  Future<void> _importCsvOrXlsx() async {
    final picked = await getIt<FilePickerService>().pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'tsv', 'xlsx'],
    );
    final filePath = picked?.files.firstOrNull?.path;
    if (filePath == null) return;
    final file = File(filePath);
    if (!await file.exists()) return;
    final ext = p.extension(filePath).toLowerCase();
    if (ext == '.xlsx') {
      final bytes = await file.readAsBytes();
      final imported = SpreadsheetIo.importXlsxBytes(
        bytes,
        fallbackTitle: p.basenameWithoutExtension(filePath),
      ).copyWith(id: _doc.id);
      await _persistDoc(imported);
    } else {
      final raw = await file.readAsString();
      final delimiter = ext == '.tsv' ? '\t' : ',';
      final nextTab = SpreadsheetIo.importDelimitedIntoTab(
        tab: _doc.activeTab,
        content: raw,
        delimiter: delimiter,
      );
      await _persistDoc(_doc.replaceTab(nextTab));
    }
  }

  Future<void> _exportFile({required bool xlsx}) async {
    Directory dir;
    try {
      dir = await getApplicationDocumentsDirectory();
    } catch (_) {
      dir = Directory.systemTemp;
    }
    final safeName = _doc.title
        .replaceAll(RegExp('[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final baseName = safeName.isEmpty ? 'sheet' : safeName;
    final ext = xlsx ? 'xlsx' : 'csv';
    final outPath = p.join(
      dir.path,
      '${baseName}_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    final file = File(outPath);
    if (xlsx) {
      await file.writeAsBytes(SpreadsheetIo.exportXlsxBytes(_doc));
    } else {
      final csv = SpreadsheetIo.serializeDelimited(_doc, _doc.activeTab);
      await file.writeAsString(csv);
    }
    if (mounted) {
      try {
        showToastNotification(message: 'Exported to $outPath');
      } catch (_) {}
    }
  }

  Future<void> _addTab() async {
    final newTab = NotelySheetTab(
      id: 'tab_${nanoid(6)}',
      name: 'Sheet${_doc.tabs.length + 1}',
    );
    await _persistDoc(
      _doc.copyWith(
        tabs: [..._doc.tabs, newTab],
        activeTabId: newTab.id,
      ),
    );
    _selectCell(const SheetCellCoord(row: 0, col: 0));
  }

  Future<void> _renameTab(NotelySheetTab tab) async {
    final ctrl = TextEditingController(text: tab.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Sheet Tab'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tab name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nextName == null || nextName.isEmpty) return;
    await _persistDoc(_doc.replaceTab(tab.copyWith(name: nextName)));
  }

  List<int> _visibleRowIndices(NotelySheetTab tab) {
    final query = tab.filterQuery.trim().toLowerCase();
    final fCol = tab.filterCol;
    final indices = <int>[];
    for (int r = 0; r < tab.rowCount; r++) {
      if (r < tab.frozenRows || fCol == null || query.isEmpty) {
        indices.add(r);
        continue;
      }
      final val =
          (_evalCache['$r,$fCol'] ?? const SheetCellValue.empty()).asPlainString();
      if (val.toLowerCase().contains(query)) {
        indices.add(r);
      }
    }
    return indices;
  }

  KeyEventResult _handleGridKeyEvent(FocusNode _, KeyEvent ev) {
    if (ev is! KeyDownEvent || _editingCoord != null || _formulaFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final tab = _doc.activeTab;

    if (ctrl && ev.logicalKey == LogicalKeyboardKey.keyD) {
      _fillDownSelection();
      return KeyEventResult.handled;
    }
    if (ctrl && ev.logicalKey == LogicalKeyboardKey.keyC) {
      _copySelectionTsv();
      return KeyEventResult.handled;
    }
    if (ctrl && ev.logicalKey == LogicalKeyboardKey.keyV) {
      _pasteTsvAtAnchor();
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.enter ||
        ev.logicalKey == LogicalKeyboardKey.f2) {
      _beginInlineEdit(_anchor);
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.delete ||
        ev.logicalKey == LogicalKeyboardKey.backspace) {
      final r = _selectionRange;
      final nextCells = Map<String, NotelySheetCell>.from(tab.cells);
      for (int row = r.startRow; row <= r.endRow; row++) {
        for (int col = r.startCol; col <= r.endCol; col++) {
          nextCells.remove('$row,$col');
        }
      }
      _persistDoc(_doc.replaceTab(tab.copyWith(cells: nextCells)));
      return KeyEventResult.handled;
    }

    int dr = 0;
    int dc = 0;
    if (ev.logicalKey == LogicalKeyboardKey.arrowDown) dr = 1;
    if (ev.logicalKey == LogicalKeyboardKey.arrowUp) dr = -1;
    if (ev.logicalKey == LogicalKeyboardKey.arrowRight ||
        ev.logicalKey == LogicalKeyboardKey.tab) {
      dc = 1;
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) dc = -1;
    if (dr != 0 || dc != 0) {
      final base = shift ? _focus : _anchor;
      final next = SheetCellCoord(
        row: (base.row + dr).clamp(0, tab.rowCount - 1),
        col: (base.col + dc).clamp(0, tab.colCount - 1),
      );
      _selectCell(next, extend: shift);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMobile = UniversalPlatform.isMobile;
    final tab = _doc.activeTab;
    final selRange = _selectionRange;
    final activeCell = tab.cellAt(_anchor.row, _anchor.col);
    final visibleRows = _visibleRowIndices(tab);
    final rowHeaderW = 46.0;
    final colHeaderH = isMobile ? 34.0 : 28.0;
    final int frozenRowsCount = tab.frozenRows
        .clamp(0, math.max<int>(0, visibleRows.length - 1))
        .toInt();
    final int frozenColsCount = tab.frozenCols
        .clamp(0, math.max<int>(0, tab.colCount - 1))
        .toInt();

    final frozenRowIndices = visibleRows.take(frozenRowsCount).toList();
    final scrollRowIndices = visibleRows.skip(frozenRowsCount).toList();

    final frozenColIndices = List<int>.generate(frozenColsCount, (i) => i);
    final scrollColIndices = List<int>.generate(
      tab.colCount - frozenColsCount,
      (i) => i + frozenColsCount,
    );

    final effectiveHeight = _isStandalone
        ? math.max(420.0, MediaQuery.sizeOf(context).height - 200.0)
        : _heightPx;

    Widget sheetSurface = Focus(
      focusNode: _gridKeyFocus,
      onKeyEvent: _handleGridKeyEvent,
      child: Container(
        height: effectiveHeight,
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.dividerColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            // Toolbar
            Container(
              height: isMobile ? 44 : 38,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    DropdownButton<SheetCellFormat>(
                      value: activeCell.format,
                      underline: const SizedBox.shrink(),
                      isDense: true,
                      items: SheetCellFormat.values
                          .map(
                            (f) => DropdownMenuItem(
                              value: f,
                              child: Text(
                                f.label,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (f) {
                        if (f != null) _applyFormatToSelection(f);
                      },
                    ),
                    const VerticalDivider(width: 14),
                    IconButton(
                      tooltip: 'Sort ascending (A-Z / low-high)',
                      icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                      onPressed: () =>
                          _sortByColumn(_anchor.col, ascending: true),
                    ),
                    IconButton(
                      tooltip: 'Sort descending (Z-A / high-low)',
                      icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                      onPressed: () =>
                          _sortByColumn(_anchor.col, ascending: false),
                    ),
                    IconButton(
                      tooltip: 'Filter column',
                      icon: Icon(
                        Icons.filter_alt_outlined,
                        size: 16,
                        color: tab.filterQuery.isNotEmpty
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: _showFilterDialog,
                    ),
                    IconButton(
                      tooltip: tab.frozenRows > 0
                          ? 'Unfreeze header row'
                          : 'Freeze top row',
                      icon: Icon(
                        Icons.view_headline_rounded,
                        size: 16,
                        color: tab.frozenRows > 0
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: () => _persistDoc(
                        _doc.replaceTab(
                          tab.copyWith(frozenRows: tab.frozenRows > 0 ? 0 : 1),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tab.frozenCols > 0
                          ? 'Unfreeze first column'
                          : 'Freeze first column',
                      icon: Icon(
                        Icons.view_column_outlined,
                        size: 16,
                        color: tab.frozenCols > 0
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: () => _persistDoc(
                        _doc.replaceTab(
                          tab.copyWith(frozenCols: tab.frozenCols > 0 ? 0 : 1),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 14),
                    IconButton(
                      tooltip: 'Fill down (Ctrl+D)',
                      icon: const Icon(
                        Icons.vertical_align_bottom_rounded,
                        size: 16,
                      ),
                      onPressed: _fillDownSelection,
                    ),
                    IconButton(
                      tooltip: 'Copy range (Ctrl+C)',
                      icon: const Icon(Icons.copy_outlined, size: 15),
                      onPressed: _copySelectionTsv,
                    ),
                    IconButton(
                      tooltip: 'Paste (Ctrl+V)',
                      icon: const Icon(Icons.paste_outlined, size: 15),
                      onPressed: _pasteTsvAtAnchor,
                    ),
                    const VerticalDivider(width: 14),
                    TextButton(
                      onPressed: () => _persistDoc(
                        _doc.replaceTab(tab.copyWith(rowCount: tab.rowCount + 5)),
                      ),
                      child: const Text('+5 Rows', style: TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: () => _persistDoc(
                        _doc.replaceTab(tab.copyWith(colCount: tab.colCount + 2)),
                      ),
                      child: const Text('+2 Cols', style: TextStyle(fontSize: 12)),
                    ),
                    const VerticalDivider(width: 14),
                    TextButton.icon(
                      onPressed: _importCsvOrXlsx,
                      icon: const Icon(Icons.file_upload_outlined, size: 15),
                      label: const Text('Import', style: TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: () => _exportFile(xlsx: false),
                      child:
                          const Text('Export CSV', style: TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: () => _exportFile(xlsx: true),
                      child: const Text(
                        'Export XLSX',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Formula bar (fx)
            Container(
              height: isMobile ? 42 : 34,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Text(
                      selRange.toA1Range(),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'fx',
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w600,
                      color: theme.hintColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _formulaBarCtrl,
                      focusNode: _formulaFocus,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Value or formula (e.g. =SUM(B2:B4))',
                      ),
                      onSubmitted: (val) async {
                        await _commitCellRaw(_anchor, val);
                        _gridKeyFocus.requestFocus();
                      },
                    ),
                  ),
                ],
              ),
            ),

            // Grid viewport (frozen top/left headers + scrollable body)
            Expanded(
              child: Column(
                children: [
                  // Column header bar
                  SizedBox(
                    height: colHeaderH,
                    child: Row(
                      children: [
                        Container(
                          width: rowHeaderW,
                          decoration: BoxDecoration(
                            color: theme.scaffoldBackgroundColor,
                            border: Border(
                              right: BorderSide(color: theme.dividerColor),
                              bottom: BorderSide(color: theme.dividerColor),
                            ),
                          ),
                          child: const Center(
                            child: Text('#', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                        for (final c in frozenColIndices)
                          _buildColHeaderCell(theme, tab, c, colHeaderH),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _hHeaderCtrl,
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final c in scrollColIndices)
                                  _buildColHeaderCell(theme, tab, c, colHeaderH),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Frozen rows band (when frozenRows > 0)
                  for (final r in frozenRowIndices)
                    SizedBox(
                      height: tab.rowHeight(r, mobile: isMobile),
                      child: Row(
                        children: [
                          _buildRowHeaderCell(
                            theme,
                            tab,
                            r,
                            rowHeaderW,
                            isMobile,
                            frozen: true,
                          ),
                          for (final c in frozenColIndices)
                            _buildGridCell(theme, tab, r, c, isMobile, frozen: true),
                          Expanded(
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              physics: const NeverScrollableScrollPhysics(),
                              children: [
                                for (final c in scrollColIndices)
                                  _buildGridCell(
                                    theme,
                                    tab,
                                    r,
                                    c,
                                    isMobile,
                                    frozen: true,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Scrollable data rows + frozen left columns
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(
                          width: rowHeaderW +
                              frozenColIndices.fold<double>(
                                0.0,
                                (sum, c) => sum + tab.colWidth(c),
                              ),
                          child: ListView.builder(
                            controller: _vHeaderCtrl,
                            itemCount: scrollRowIndices.length,
                            itemBuilder: (context, idx) {
                              final r = scrollRowIndices[idx];
                              return Row(
                                children: [
                                  _buildRowHeaderCell(
                                    theme,
                                    tab,
                                    r,
                                    rowHeaderW,
                                    isMobile,
                                  ),
                                  for (final c in frozenColIndices)
                                    _buildGridCell(
                                      theme,
                                      tab,
                                      r,
                                      c,
                                      isMobile,
                                      frozen: true,
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _hBodyCtrl,
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: scrollColIndices.fold<double>(
                                0.0,
                                (s, c) => s + tab.colWidth(c),
                              ),
                              child: ListView.builder(
                                controller: _vBodyCtrl,
                                itemCount: scrollRowIndices.length,
                                itemBuilder: (context, idx) {
                                  final r = scrollRowIndices[idx];
                                  return Row(
                                    children: [
                                      for (final c in scrollColIndices)
                                        _buildGridCell(theme, tab, r, c, isMobile),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom Sheet Tabs bar
            Container(
              height: isMobile ? 42 : 34,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _doc.tabs.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 4),
                      itemBuilder: (context, i) {
                        final t = _doc.tabs[i];
                        final active = t.id == _doc.activeTab.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () {
                            _persistDoc(_doc.copyWith(activeTabId: t.id));
                            _selectCell(const SheetCellCoord(row: 0, col: 0));
                          },
                          onDoubleTap: () => _renameTab(t),
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: active
                                  ? theme.colorScheme.primary
                                      .withValues(alpha: 0.12)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: active
                                    ? theme.colorScheme.primary
                                        .withValues(alpha: 0.5)
                                    : theme.dividerColor.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  t.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                                if (_doc.tabs.length > 1 && active) ...[
                                  const SizedBox(width: 4),
                                  InkWell(
                                    onTap: () {
                                      final remaining = _doc.tabs
                                          .where((x) => x.id != t.id)
                                          .toList();
                                      _persistDoc(
                                        _doc.copyWith(
                                          tabs: remaining,
                                          activeTabId: remaining.first.id,
                                        ),
                                      );
                                    },
                                    child: const Icon(Icons.close, size: 13),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'Add sheet tab',
                    icon: const Icon(Icons.add_rounded, size: 17),
                    onPressed: _addTab,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      sheetSurface = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: sheetSurface,
      );
    }
    return sheetSurface;
  }

  Widget _buildColHeaderCell(
    ThemeData theme,
    NotelySheetTab tab,
    int col,
    double height,
  ) {
    final w = tab.colWidth(col);
    final selected = _selectionRange.startCol <= col &&
        col <= _selectionRange.endCol;
    final letter = SheetCellCoord.colIndexToLetters(col);
    return Container(
      width: w,
      height: height,
      decoration: BoxDecoration(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.1)
            : theme.scaffoldBackgroundColor,
        border: Border(
          right: BorderSide(color: theme.dividerColor),
          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: InkWell(
              onTap: () => _selectCell(SheetCellCoord(row: 0, col: col)),
              child: Text(
                tab.sortCol == col
                    ? '$letter ${tab.sortAsc ? '↑' : '↓'}'
                    : letter,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) {
                  final nextWidths = Map<int, double>.from(tab.colWidths);
                  nextWidths[col] = (tab.colWidth(col) + d.delta.dx)
                      .clamp(52.0, 420.0);
                  _persistDoc(_doc.replaceTab(tab.copyWith(colWidths: nextWidths)));
                },
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRowHeaderCell(
    ThemeData theme,
    NotelySheetTab tab,
    int row,
    double width,
    bool isMobile, {
    bool frozen = false,
  }) {
    final h = tab.rowHeight(row, mobile: isMobile);
    final selected =
        _selectionRange.startRow <= row && row <= _selectionRange.endRow;
    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.1)
            : (frozen
                ? theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35)
                : theme.scaffoldBackgroundColor),
        border: Border(
          right: BorderSide(color: theme.dividerColor),
          bottom: BorderSide(color: theme.dividerColor),
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Text(
              '${row + 1}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 6,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeRow,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragUpdate: (d) {
                  final nextHeights = Map<int, double>.from(tab.rowHeights);
                  nextHeights[row] = (h + d.delta.dy).clamp(24.0, 180.0);
                  _persistDoc(
                    _doc.replaceTab(tab.copyWith(rowHeights: nextHeights)),
                  );
                },
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridCell(
    ThemeData theme,
    NotelySheetTab tab,
    int row,
    int col,
    bool isMobile, {
    bool frozen = false,
  }) {
    final w = tab.colWidth(col);
    final h = tab.rowHeight(row, mobile: isMobile);
    final coord = SheetCellCoord(row: row, col: col);
    final isAnchor = _anchor == coord;
    final inRange = _selectionRange.contains(row, col);
    final isEditing = _editingCoord == coord;
    final cell = tab.cellAt(row, col);
    final evalVal = _evalCache['$row,$col'] ?? const SheetCellValue.empty();
    final display = SpreadsheetFormulaEngine.formatDisplayValue(evalVal, cell);

    final bgColor = isAnchor
        ? theme.cardColor
        : inRange
            ? theme.colorScheme.primary.withValues(alpha: 0.08)
            : (frozen
                ? theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.25)
                : theme.cardColor);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final shift = HardwareKeyboard.instance.isShiftPressed;
        if (isAnchor && !shift) {
          _beginInlineEdit(coord);
        } else {
          _selectCell(coord, extend: shift);
          _gridKeyFocus.requestFocus();
        }
      },
      onDoubleTap: () => _beginInlineEdit(coord),
      onLongPress: () => _selectCell(coord, extend: true),
      child: Container(
        width: w,
        height: h,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: bgColor,
          border: isAnchor
              ? Border.all(color: theme.colorScheme.primary, width: 1.5)
              : Border(
                  right: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.5),
                  ),
                  bottom: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.5),
                  ),
                ),
        ),
        alignment: evalVal.kind == SheetValueKind.number
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: isEditing
            ? Focus(
                onKeyEvent: (_, ev) {
                  if (ev is KeyDownEvent) {
                    if (ev.logicalKey == LogicalKeyboardKey.escape) {
                      setState(() => _editingCoord = null);
                      _gridKeyFocus.requestFocus();
                      return KeyEventResult.handled;
                    }
                    if (ev.logicalKey == LogicalKeyboardKey.tab) {
                      _commitInlineEdit(moveRow: 0, moveCol: 1);
                      _gridKeyFocus.requestFocus();
                      return KeyEventResult.handled;
                    }
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: _inlineEditCtrl,
                  focusNode: _inlineFocus,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                  ),
                  onSubmitted: (_) {
                    _commitInlineEdit(moveRow: 1, moveCol: 0);
                    _gridKeyFocus.requestFocus();
                  },
                ),
              )
            : Text(
                display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      frozen || row == 0 ? FontWeight.w600 : FontWeight.w400,
                  color: evalVal.isError
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurface,
                  fontFeatures: evalVal.kind == SheetValueKind.number
                      ? const [FontFeature.tabularFigures()]
                      : null,
                ),
              ),
      ),
    );
  }
}
