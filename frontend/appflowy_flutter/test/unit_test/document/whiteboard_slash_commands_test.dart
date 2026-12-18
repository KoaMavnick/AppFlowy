import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_cards.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/infinite_canvas/infinite_canvas_model.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 17 - Whiteboard Shapes & Cards Slash Commands', () {
    testWidgets('shape edits text in place and applies / command menu items',
        (tester) async {
      final shape = CanvasNodeItem(
        id: 'shape_1',
        x: 0,
        y: 0,
        kind: CanvasCardKind.shape,
        title: '',
        width: 220,
        height: 140,
      );
      final editorState = EditorState.blank();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CanvasNodeCard(
                node: shape,
                selected: true,
                connectSource: false,
                editorState: editorState,
                onTap: () {},
                onOpenPopup: () {},
                onNodeChanged: () {},
                onDragDelta: (_) {},
                onDragEnd: () {},
                onResizeDelta: (_, __) {},
                onRotateRad: (_) {},
                onAddChildInDirection: (_) {},
                onStartConnect: () {},
                onToggleLock: () {},
                onBringToFront: () {},
                onDelete: () {},
              ),
            ),
          ),
        ),
      );

      // Verify full catalog is available.
      expect(
        kWhiteboardSlashCommands.map((e) => e.cmd),
        containsAll([
          'h1',
          'todo',
          'callout',
          'toggle',
          'columns',
          'code',
          'mermaid',
          'math',
          'counter',
          'button',
          'audio',
          'video',
          'bookmark',
        ]),
      );

      // Typing /cal inside the shape shows Callout without any popup dialog.
      await tester.enterText(find.byType(TextField).first, '/cal');
      await tester.pump();
      expect(find.text('Callout'), findsOneWidget);

      await tester.tap(find.text('Callout'));
      await tester.pump();
      expect(shape.title, '💡 Callout: ');
    });

    testWidgets('note card edits in place and inserts /mermaid command',
        (tester) async {
      final card = CanvasNodeItem(
        id: 'card_1',
        x: 0,
        y: 0,
        title: 'Flow',
        height: 180,
      );
      final editorState = EditorState.blank();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CanvasNodeCard(
                node: card,
                selected: true,
                connectSource: false,
                editorState: editorState,
                onTap: () {},
                onOpenPopup: () {},
                onNodeChanged: () {},
                onDragDelta: (_) {},
                onDragEnd: () {},
                onResizeDelta: (_, __) {},
                onRotateRad: (_) {},
                onAddChildInDirection: (_) {},
                onStartConnect: () {},
                onToggleLock: () {},
                onBringToFront: () {},
                onDelete: () {},
              ),
            ),
          ),
        ),
      );

      // Second TextField is the card body.
      await tester.enterText(find.byType(TextField).at(1), '/mer');
      await tester.pump();
      expect(find.text('Mermaid Diagram'), findsOneWidget);

      await tester.tap(find.text('Mermaid Diagram'));
      await tester.pump();
      expect(card.body, contains('```mermaid'));
    });
  });
}
