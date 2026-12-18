import 'dart:convert';

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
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

  testWidgets(
      'NotelyChartCard renders bar/line/area/donut/scatter/kpi across light & dark and narrow mobile widths',
      (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final kind in NotelyChartKind.values) {
        final node = chartEmbedBlockNode(
          config: ChartWidgetConfig(
            id: 'c_${kind.id}',
            title: kind.label,
            chartKind: kind,
            aggregation: ChartAggregation.sum,
          ),
        );
        final editorState = EditorState(
          document: Document.blank()..insert([0], [node]),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: SizedBox(
                width: 340,
                child: AppFlowyEditor(
                  editorState: editorState,
                  shrinkWrap: true,
                  blockComponentBuilders: {
                    ...standardBlockComponentBuilderMap,
                    ChartEmbedBlockKeys.type:
                        ChartEmbedBlockComponentBuilder(),
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text(kind.label), findsOneWidget);
        if (kind == NotelyChartKind.kpi) {
          expect(find.text('140'), findsOneWidget);
        }
        editorState.dispose();
      }
    }
  });

  testWidgets(
      'Chart live-binds to Spreadsheet range and updates immediately when sheet edits happen',
      (tester) async {
    const sheet = NotelySheetDocument(
      id: 'sheet_live_1',
      title: 'Sales Sheet',
      activeTabId: 't1',
      tabs: [
        NotelySheetTab(
          id: 't1',
          name: 'Q1',
          cells: {
            '0,0': NotelySheetCell(raw: 'Month'),
            '0,1': NotelySheetCell(raw: 'Revenue'),
            '0,2': NotelySheetCell(raw: 'Target'),
            '1,0': NotelySheetCell(raw: 'Jan'),
            '1,1': NotelySheetCell(raw: '100'),
            '1,2': NotelySheetCell(raw: '90'),
            '2,0': NotelySheetCell(raw: 'Feb'),
            '2,1': NotelySheetCell(raw: '250'),
            '2,2': NotelySheetCell(raw: '200'),
          },
        ),
      ],
    );
    NotelySheetRegistry.instance.publishInMemory(sheet);

    final node = chartEmbedBlockNode(
      config: const ChartWidgetConfig(
        id: 'chart_sheet_kpi',
        title: 'Revenue KPI',
        chartKind: NotelyChartKind.kpi,
        aggregation: ChartAggregation.sum,
        dataSource: ChartDataSource.sheet,
        sheetId: 'sheet_live_1',
        sheetRange: 'Q1!A1:B3',
      ),
    );
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 520,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                ChartEmbedBlockKeys.type: ChartEmbedBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));

    // Initial KPI sum: 100 + 250 = 350
    expect(find.text('350'), findsOneWidget);

    // Mutate cell in NotelySheetRegistry -> live listener updates KPI cleanly!
    final updatedSheet = sheet.replaceTab(
      sheet.activeTab.setCell(2, 1, const NotelySheetCell(raw: '400')),
    );
    NotelySheetRegistry.instance.publishInMemory(updatedSheet);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('500'), findsOneWidget);

    editorState.dispose();
  });

  testWidgets(
      'Chart supports free W+H drag resize, aspect lock, and double-tap reset',
      (tester) async {
    final node = chartEmbedBlockNode(
      config: const ChartWidgetConfig(
        id: 'chart_resize',
        title: 'Resizable Area Chart',
        chartKind: NotelyChartKind.area,
        lockAspectRatio: true,
      ),
    );
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            child: AppFlowyEditor(
              editorState: editorState,
              shrinkWrap: true,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                ChartEmbedBlockKeys.type: ChartEmbedBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 60));

    final wHandle = find.byTooltip('Resize width (double-click to reset)');
    await tester.drag(wHandle, const Offset(-100, 0));
    await tester.pump(const Duration(milliseconds: 80));

    final resizedCfg = ChartWidgetConfig.fromJson(
      jsonDecode(node.attributes[ChartEmbedBlockKeys.data] as String)
          as Map<String, dynamic>,
    );
    expect(resizedCfg.widthPx, isNotNull);
    expect(resizedCfg.height, lessThan(240)); // aspect lock scaled H down too!

    // Double-tap resets widthPx to null & height to 240
    await tester.tap(wHandle);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(wHandle);
    await tester.pump(const Duration(milliseconds: 120));

    final resetCfg = ChartWidgetConfig.fromJson(
      jsonDecode(node.attributes[ChartEmbedBlockKeys.data] as String)
          as Map<String, dynamic>,
    );
    expect(resetCfg.widthPx, isNull);
    expect(resetCfg.height, 240);

    editorState.dispose();
  });
}
