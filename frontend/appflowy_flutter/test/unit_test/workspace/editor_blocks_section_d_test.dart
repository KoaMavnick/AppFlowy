import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/html_embed_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/mermaid_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_blocks.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/tabbed_block_component.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Section D (Items 23-28) - Editor Blocks & Slash Commands', () {
    test('TabbedBlock serialization & Mermaid diagram offline parser', () {
      final node = tabbedBlockNode();
      final decoded = TabbedBlockData.fromJsonString(
        node.attributes[TabbedBlockKeys.data] as String?,
      );
      expect(decoded.tabs.length, 2);
      expect(decoded.tabs.first.title, 'Overview');

      final flow = parseMermaidSource('''
flowchart LR
  A[Draft] --> B{Review}
  B -.->|fix| C(Polish)
''');
      expect(flow.kind, MermaidDiagramKind.flowchart);
      expect(flow.direction, 'LR');
      expect(flow.nodes.length, 3);
      expect(flow.nodes[1].shape, 'diamond');
      expect(flow.edges.last.dashed, isTrue);
      expect(flow.edges.last.label, 'fix');

      final seq = parseMermaidSource('''
sequenceDiagram
  participant User
  User->>App: Save Note
''');
      expect(seq.kind, MermaidDiagramKind.sequence);
      expect(seq.edges.first.label, 'Save Note');
    });

    test('Sandboxed HTML strips scripts, event handlers & javascript URIs', () {
      const dirty =
          '<h1>Hello</h1><script>alert(1)</script><p onclick="steal()">Safe</p><a href="javascript:void(0)">Link</a>';
      final clean = sanitizeSandboxedHtml(dirty);
      expect(clean, contains('<h1>Hello</h1>'));
      expect(clean.toLowerCase(), isNot(contains('<script')));
      expect(clean.toLowerCase(), isNot(contains('onclick')));
      expect(clean.toLowerCase(), isNot(contains('javascript:')));
    });

    test('Media/Bookmark/Chart node factories & ChartAggregator calculations', () {
      expect(audioBlockNode().type, AudioBlockKeys.type);
      expect(webBookmarkBlockNode().type, WebBookmarkBlockKeys.type);
      expect(mermaidBlockNode().type, MermaidBlockKeys.type);
      expect(htmlEmbedBlockNode().type, HtmlEmbedBlockKeys.type);
      expect(chartEmbedBlockNode().type, ChartEmbedBlockKeys.type);

      const sampleRows = [
        (group: 'Food', value: 25.0),
        (group: 'Food', value: 15.0),
        (group: 'Travel', value: 60.0),
      ];

      final sumRes = ChartAggregator.aggregateRows(
        rows: sampleRows,
        aggregation: ChartAggregation.sum,
      );
      expect(sumRes.kpiValue, 100.0);
      expect(sumRes.buckets.firstWhere((b) => b.label == 'Food').value, 40.0);

      final avgRes = ChartAggregator.aggregateRows(
        rows: sampleRows,
        aggregation: ChartAggregation.avg,
      );
      expect(avgRes.buckets.firstWhere((b) => b.label == 'Food').value, 20.0);
    });
  });
}
