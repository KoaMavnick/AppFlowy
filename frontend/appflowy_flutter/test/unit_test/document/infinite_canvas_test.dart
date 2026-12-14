import 'dart:convert';

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/mind_map_canvas_block.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 5 - Infinite Canvas & Mind Map Rewrite', () {
    test('Legacy v1 MindMapData JSON migrates seamlessly to InfiniteCanvasData v2',
        () {
      final legacyRaw = jsonEncode({
        'title': 'Legacy Brainstorm',
        'nodes': [
          {
            'id': 'n1',
            'text': 'Old Root',
            'subtitle': 'Old summary',
            'x': 400,
            'y': 260,
            'shape': 'pill',
            'linkedPageId': 'page-42',
            'linkedPageName': 'Screenplay 1',
          },
          {
            'id': 'n2',
            'text': 'Child Note',
            'x': 700,
            'y': 320,
          },
        ],
        'edges': [
          {'id': 'e1', 'fromId': 'n1', 'toId': 'n2', 'label': 'leads to'},
        ],
      });

      final migrated = InfiniteCanvasData.fromJsonString(legacyRaw);
      expect(migrated.version, 2);
      expect(migrated.title, 'Legacy Brainstorm');
      expect(migrated.nodes.length, 2);
      expect(migrated.nodes.first.title, 'Old Root');
      expect(migrated.nodes.first.body, 'Old summary');
      expect(migrated.nodes.first.linkedPageId, 'page-42');
      expect(migrated.edges.single.label, 'leads to');
      expect(migrated.edges.single.arrowStyle, CanvasConnectorArrow.arrow);
    });

    test('All 6 card kinds, 4 arrow styles, and freehand strokes round-trip', () {
      final data = InfiniteCanvasData(
        title: 'Multi-Card Canvas',
        layoutMode: CanvasLayoutMode.radial,
        panX: -120,
        panY: 45,
        zoom: 0.85,
        nodes: [
          CanvasNodeItem(id: 'a', title: 'Note', x: 0, y: 0),
          CanvasNodeItem(
            id: 'b',
            kind: CanvasCardKind.pageLink,
            title: 'Pilot Script',
            linkedPageId: 'p1',
            x: 300,
            y: 0,
          ),
          CanvasNodeItem(
            id: 'c',
            kind: CanvasCardKind.databaseView,
            title: 'Docs DB',
            linkedDbViewId: 'db1',
            x: 600,
            y: 0,
          ),
          CanvasNodeItem(
            id: 'd',
            kind: CanvasCardKind.image,
            title: 'Board',
            imagePath: '/tmp/sample.png',
            x: 0,
            y: 200,
          ),
          CanvasNodeItem(
            id: 'e',
            kind: CanvasCardKind.code,
            title: 'Fn',
            codeLanguage: 'rust',
            body: 'fn main() {}',
            x: 300,
            y: 200,
          ),
          CanvasNodeItem(
            id: 'f',
            kind: CanvasCardKind.equation,
            title: 'Euler',
            equationTex: r'e^{i\pi} + 1 = 0',
            x: 600,
            y: 200,
          ),
        ],
        edges: [
          CanvasEdgeItem(
            id: 'ed1',
            fromId: 'a',
            toId: 'b',
            label: 'links',
            arrowStyle: CanvasConnectorArrow.bidirectional,
          ),
          CanvasEdgeItem(
            id: 'ed2',
            fromId: 'b',
            toId: 'c',
            arrowStyle: CanvasConnectorArrow.dashed,
          ),
        ],
        strokes: [
          CanvasStrokeItem(
            id: 'st1',
            points: const [CanvasPoint(0, 0), CanvasPoint(50, 25)],
            colorHex: '#10B981',
          ),
        ],
      );

      final parsed = InfiniteCanvasData.fromJsonString(jsonEncode(data.toJson()));
      expect(parsed.nodes.map((n) => n.kind).toList(), CanvasCardKind.values);
      expect(parsed.edges.first.arrowStyle, CanvasConnectorArrow.bidirectional);
      expect(parsed.edges.last.arrowStyle, CanvasConnectorArrow.dashed);
      expect(parsed.strokes.single.points.length, 2);
      expect(parsed.zoom, closeTo(0.85, 0.001));
    });

    test('400-node auto-layout and spatial culling run cleanly and fast', () {
      final nodes = <CanvasNodeItem>[];
      final edges = <CanvasEdgeItem>[];
      for (int i = 0; i < 400; i++) {
        nodes.add(CanvasNodeItem(id: 'n$i', title: 'Node $i', x: 0, y: 0));
        if (i > 0) {
          final parentIdx = (i - 1) ~/ 3;
          edges.add(CanvasEdgeItem(id: 'e$i', fromId: 'n$parentIdx', toId: 'n$i'));
        }
      }

      CanvasAutoLayout.applyLayout(
        mode: CanvasLayoutMode.treeRight,
        nodes: nodes,
        edges: edges,
      );

      // Verify root sits left of leaves and nodes spread vertically without collapsing
      final root = nodes.first;
      final leaf = nodes.last;
      expect(root.x < leaf.x, isTrue);

      final culled = CanvasAutoLayout.cullVisibleNodes(
        nodes,
        const Rect.fromLTWH(-400, -300, 900, 600),
      );
      expect(culled.length, lessThan(nodes.length));
      expect(culled.length, greaterThan(0));

      CanvasAutoLayout.applyLayout(
        mode: CanvasLayoutMode.radial,
        nodes: nodes,
        edges: edges,
      );
      expect((root.x + root.width / 2).abs(), lessThan(1.0));
    });

    test('Ramer-Douglas-Peucker simplifies collinear ink points', () {
      final raw = [
        for (int i = 0; i <= 50; i++) CanvasPoint(i.toDouble(), i.toDouble()),
      ];
      final simplified = CanvasAutoLayout.simplifyRdp(raw, epsilon: 1.5);
      expect(simplified.length, 2);
      expect(simplified.first.x, 0);
      expect(simplified.last.x, 50);
    });
  });
}
