import 'dart:convert';

import 'package:appflowy/plugins/document/presentation/editor_plugins/plugins.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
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

  test('BuiltInTemplateBundles includes financeSpreadsheet and remaps sheet + chart IDs consistently',
      () {
    final bundle = BuiltInTemplateBundles.byId('finance_spreadsheet');
    expect(bundle, isNotNull);

    // JSON export/import round-trip preserves formulas and chart bindings
    final reparsed = TemplateBundle.tryParseJson(bundle!.toPrettyJson());
    expect(reparsed, isNotNull);
    expect(reparsed!.id, 'finance_spreadsheet');

    final remapperA = TemplateIdRemapper.allocate(reparsed);
    final remapperB = TemplateIdRemapper.allocate(reparsed);

    final nodesA = remapperA.remapNodes(reparsed.pages.first.documentNodes);
    final nodesB = remapperB.remapNodes(reparsed.pages.first.documentNodes);

    String? findSheetId(List<Map<String, dynamic>> nodes) {
      for (final n in nodes) {
        if (n['type'] == SheetBlockKeys.type) {
          final attrs = (n['data'] ?? n['attributes']) as Map<String, dynamic>;
          final decoded = jsonDecode(attrs['data'] as String) as Map;
          return decoded['id']?.toString();
        }
      }
      return null;
    }

    List<String> findChartSheetIds(List<Map<String, dynamic>> nodes) {
      final out = <String>[];
      void visit(Map<String, dynamic> n) {
        if (n['type'] == ChartEmbedBlockKeys.type) {
          final attrs = (n['data'] ?? n['attributes']) as Map<String, dynamic>;
          final cfg = jsonDecode(attrs['data'] as String) as Map;
          if (cfg['sheetId'] != null) out.add(cfg['sheetId'].toString());
        }
        final children = n['children'];
        if (children is List) {
          for (final c in children.whereType<Map<String, dynamic>>()) {
            visit(c);
          }
        }
      }
      nodes.forEach(visit);
      return out;
    }

    final sheetIdA = findSheetId(nodesA);
    final sheetIdB = findSheetId(nodesB);
    expect(sheetIdA, isNotNull);
    expect(sheetIdA, isNot('@ref:fin_sheet_main'));
    expect(sheetIdA, isNot(sheetIdB));

    final chartRefsA = findChartSheetIds(nodesA);
    expect(chartRefsA, hasLength(2));
    expect(chartRefsA.every((id) => id == sheetIdA), isTrue);

    // Instantiated sheet is published live into NotelySheetRegistry
    expect(NotelySheetRegistry.instance.sheetsNotifier.value[sheetIdA], isNotNull);
  });

  testWidgets('financeSpreadsheet applies cleanly and renders bound charts + sheet',
      (tester) async {
    final bundle = BuiltInTemplateBundles.financeSpreadsheet;
    final remapper = TemplateIdRemapper.allocate(bundle);
    final remappedNodes = remapper.remapNodes(bundle.pages.first.documentNodes);

    final editorState = EditorState.blank();
    await TemplateEngineService.instance.applyRootNodesInPlace(
      editorState: editorState,
      resolvedNodes: remappedNodes,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 1400,
            child: AppFlowyEditor(
              editorState: editorState,
              blockComponentBuilders: {
                ...standardBlockComponentBuilderMap,
                SimpleColumnsBlockKeys.type:
                    SimpleColumnsBlockComponentBuilder(),
                SimpleColumnBlockKeys.type:
                    SimpleColumnBlockComponentBuilder(),
                BreadcrumbsBlockKeys.type: BreadcrumbsBlockComponentBuilder(),
                ChartEmbedBlockKeys.type: ChartEmbedBlockComponentBuilder(),
                SheetBlockKeys.type: SheetBlockComponentBuilder(),
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Budget vs Actual'), findsOneWidget);
    expect(find.text('Actual Spend Share'), findsOneWidget);
    expect(find.text('Housing'), findsOneWidget);
    expect(find.text(r'$2890.00'), findsOneWidget); // =SUM(B2:B5)

    editorState.dispose();
  });
}
