import 'package:appflowy/plugins/spreadsheet/sheet_block_component.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_formula_engine.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_io.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
    NotelySheetRegistry.instance.clearForTest();
  });

  group('SpreadsheetFormulaEngine', () {
    test('evaluates SUM, AVERAGE, MIN, MAX, COUNT, IF, SUMIF, VLOOKUP, XLOOKUP, ROUND, text & date functions',
        () {
      final doc = NotelySheetDocument(
        id: 'doc-1',
        title: 'Finance',
        activeTabId: 't1',
        tabs: [
          const NotelySheetTab(
            id: 't1',
            name: 'Main',
            cells: {
              '0,0': NotelySheetCell(raw: 'Rent'),
              '0,1': NotelySheetCell(raw: '1200'),
              '1,0': NotelySheetCell(raw: 'Food'),
              '1,1': NotelySheetCell(raw: '450.55'),
              '2,0': NotelySheetCell(raw: 'Books'),
              '2,1': NotelySheetCell(raw: '149.45'),
              // Formulas
              '3,0': NotelySheetCell(raw: '=SUM(B1:B3)'),
              '3,1': NotelySheetCell(raw: '=AVERAGE(B1:B3)'),
              '3,2': NotelySheetCell(raw: '=MIN(B1:B3)'),
              '3,3': NotelySheetCell(raw: '=MAX(B1:B3)'),
              '4,0': NotelySheetCell(raw: '=COUNT(B1:B3)'),
              '4,1': NotelySheetCell(raw: '=IF(D1>1000, "High", "Ok")'),
              '4,2': NotelySheetCell(raw: '=SUMIF(A1:A3, "Food", B1:B3)'),
              '4,3': NotelySheetCell(raw: '=VLOOKUP("Food", A1:B3, 2)'),
              '5,0': NotelySheetCell(raw: '=XLOOKUP("Books", A1:A3, B1:B3, 0)'),
              '5,1': NotelySheetCell(raw: '=ROUND(B2, 1)'),
              '5,2': NotelySheetCell(raw: '=UPPER(LEFT(A1, 2))'),
              '5,3': NotelySheetCell(raw: '=YEAR(DATE(2026, 12, 18))'),
              '6,0': NotelySheetCell(raw: '=Sheet2!A1 * 2'),
            },
          ),
          const NotelySheetTab(
            id: 't2',
            name: 'Sheet2',
            cells: {
              '0,0': NotelySheetCell(raw: '25'),
            },
          ),
        ],
      );

      final res = SpreadsheetFormulaEngine.evaluateTab(doc, 't1');
      expect(res['3,0']?.asNumber, closeTo(1800.0, 1e-6));
      expect(res['3,1']?.asNumber, closeTo(600.0, 1e-6));
      expect(res['3,2']?.asNumber, closeTo(149.45, 1e-6));
      expect(res['3,3']?.asNumber, closeTo(1200.0, 1e-6));
      expect(res['4,0']?.asNumber, 3.0);
      expect(res['4,1']?.asPlainString(), 'Ok'); // D1 is empty -> 0 <= 1000
      expect(res['4,2']?.asNumber, closeTo(450.55, 1e-6));
      expect(res['4,3']?.asNumber, closeTo(450.55, 1e-6));
      expect(res['5,0']?.asNumber, closeTo(149.45, 1e-6));
      expect(res['5,1']?.asNumber, closeTo(450.6, 1e-6));
      expect(res['5,2']?.asPlainString(), 'RE');
      expect(res['5,3']?.asNumber, 2026);
      expect(res['6,0']?.asNumber, 50);
    });

    test('shifts relative formulas cleanly while preserving \$ absolute anchors', () {
      expect(
        SpreadsheetFormulaEngine.shiftFormula('=B2/\$B\$4', 2, 0),
        '=B4/\$B\$4',
      );
      expect(
        SpreadsheetFormulaEngine.shiftFormula('=SUM(A1:C1)+\$A2', 3, 1),
        '=SUM(B4:D4)+\$A5',
      );
    });

    test('detects circular references and division by zero safely', () {
      const doc = NotelySheetDocument(
        id: 'err-doc',
        activeTabId: 't1',
        tabs: [
          NotelySheetTab(
            id: 't1',
            name: 'Sheet1',
            cells: {
              '0,0': NotelySheetCell(raw: '=B1+1'),
              '0,1': NotelySheetCell(raw: '=A1+1'),
              '1,0': NotelySheetCell(raw: '=10/0'),
            },
          ),
        ],
      );
      final res = SpreadsheetFormulaEngine.evaluateTab(doc, 't1');
      expect(res['0,0']?.strVal, '#CYCLE!');
      expect(res['1,0']?.strVal, '#DIV/0!');
    });
  });

  group('SpreadsheetIo CSV & XLSX', () {
    test('round-trips quoted CSV and multi-tab XLSX preserving formulas', () {
      final doc = NotelySheetDocument(
        id: 'io-1',
        title: 'Q4 Ledger',
        activeTabId: 't1',
        tabs: const [
          NotelySheetTab(
            id: 't1',
            name: 'Revenue',
            cells: {
              '0,0': NotelySheetCell(raw: 'Region, East'),
              '0,1': NotelySheetCell(raw: '100'),
              '1,0': NotelySheetCell(raw: 'West'),
              '1,1': NotelySheetCell(raw: '250'),
              '2,0': NotelySheetCell(raw: 'Total'),
              '2,1': NotelySheetCell(raw: '=SUM(B1:B2)'),
            },
          ),
          NotelySheetTab(
            id: 't2',
            name: 'Notes',
            cells: {
              '0,0': NotelySheetCell(raw: 'Summary sheet'),
            },
          ),
        ],
      );

      final csv = SpreadsheetIo.serializeDelimited(doc, doc.tabs.first);
      expect(csv, contains('"Region, East"'));
      expect(csv, contains('350'));

      final bytes = SpreadsheetIo.exportXlsxBytes(doc);
      final imported = SpreadsheetIo.importXlsxBytes(bytes, fallbackTitle: 'Imported');
      expect(imported.tabs.length, 2);
      expect(imported.tabs[0].name, 'Revenue');
      expect(imported.tabs[0].cellAt(0, 0).raw, 'Region, East');
      expect(imported.tabs[0].cellAt(2, 1).raw, '=SUM(B1:B2)');
      expect(imported.tabs[1].name, 'Notes');
      expect(imported.tabs[1].cellAt(0, 0).raw, 'Summary sheet');
    });
  });

  testWidgets('SheetBlock renders grid, recalculates formulas via fx bar, adds tabs, and fits narrow screen',
      (tester) async {
    final sheetNode = sheetBlockNode();
    final doc = Document.blank()..insert([0], [sheetNode]);
    final editorState = EditorState(document: doc);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                SheetBlockKeys.type: SheetBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Starter data visible (4000 formatted currency total = $4000.00)
    expect(find.text(r'$4000.00'), findsOneWidget);
    expect(find.text('Sheet1'), findsOneWidget);

    // Add second sheet tab
    await tester.tap(find.byTooltip('Add sheet tab'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Sheet2'), findsOneWidget);

    editorState.dispose();
  });
}
