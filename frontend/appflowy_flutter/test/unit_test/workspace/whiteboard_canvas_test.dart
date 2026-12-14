import 'dart:convert';

import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Section C (Items 15-22) - Whiteboard Canvas Rewrite & Extensions', () {
    test('Whiteboard starter & backwards-compatible legacy Mind Map deserialization', () {
      final starter = InfiniteCanvasData.starter();
      expect(starter.title, 'Whiteboard');
      expect(starter.nodes.any((n) => n.kind == CanvasCardKind.sticky), isTrue);
      expect(starter.nodes.any((n) => n.kind == CanvasCardKind.shape), isTrue);

      final legacyJson = jsonEncode({
        'title': 'Legacy Map',
        'nodes': [
          {'id': 'n1', 'text': 'Topic A', 'x': 400.0, 'y': 300.0},
          {'id': 'n2', 'text': 'Topic B', 'x': 600.0, 'y': 300.0},
        ],
        'edges': [
          {'id': 'e1', 'fromId': 'n1', 'toId': 'n2', 'label': 'links'},
        ],
      });
      final migrated = InfiniteCanvasData.fromJsonString(legacyJson);
      expect(migrated.nodes.length, 2);
      expect(migrated.nodes.first.title, 'Topic A');
      expect(migrated.edges.first.label, 'links');
    });

    test('Shapes, embeds (audio/video/bookmark), highlighter, routing & snap guides', () {
      final shapeNode = CanvasNodeItem(
        id: 's1',
        kind: CanvasCardKind.shape,
        shapeType: CanvasShapeType.star,
        title: 'Star Goal',
        x: 100,
        y: 100,
        rotationRad: 0.25,
        opacity: 0.85,
        cornerRadius: 16,
        locked: true,
        groupId: 'grp1',
        zIndex: 5,
      );
      final bookmarkNode = CanvasNodeItem(
        id: 'b1',
        kind: CanvasCardKind.bookmark,
        title: 'Reference Spec',
        mediaUrl: 'https://example.com/spec',
        bookmarkDescription: 'Design guide',
        x: 103, // within 8px snap threshold of s1.x = 100
        y: 300,
      );
      final audioNode = CanvasNodeItem(
        id: 'a1',
        kind: CanvasCardKind.audio,
        title: 'Voice Memo',
        mediaUrl: 'https://example.com/memo.mp3',
        x: 400,
        y: 100,
      );

      final data = InfiniteCanvasData(
        title: 'Whiteboard Test',
        nodes: [shapeNode, bookmarkNode, audioNode],
        edges: [
          CanvasEdgeItem(
            id: 'e1',
            fromId: 's1',
            toId: 'a1',
            routing: CanvasEdgeRouting.elbow,
            arrowStyle: CanvasConnectorArrow.bidirectional,
            label: 'audio link',
          ),
        ],
        strokes: [
          CanvasStrokeItem(
            id: 'st1',
            points: const [CanvasPoint(0, 0), CanvasPoint(50, 50)],
            isHighlighter: true,
          ),
        ],
      );

      final snap = data.computeSnapAndGuides(bookmarkNode);
      expect(snap.x, 100.0);
      expect(snap.verticalGuides, contains(100.0));

      final roundTrip = InfiniteCanvasData.fromJsonString(jsonEncode(data.toJson()));
      expect(roundTrip.nodes.first.shapeType, CanvasShapeType.star);
      expect(roundTrip.nodes.first.locked, isTrue);
      expect(roundTrip.nodes.first.groupId, 'grp1');
      expect(roundTrip.nodes[1].bookmarkDescription, 'Design guide');
      expect(roundTrip.edges.first.routing, CanvasEdgeRouting.elbow);
      expect(roundTrip.strokes.first.isHighlighter, isTrue);
    });
  });
}
