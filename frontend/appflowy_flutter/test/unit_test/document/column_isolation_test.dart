import 'package:appflowy/plugins/document/application/document_rules.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/shortcuts/command_shortcuts.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

EditorState _buildTwoColumnEditor({
  List<Node>? col0Children,
  List<Node>? col1Children,
}) {
  final doc = Document.blank()
    ..insert(
      [0],
      [
        simpleColumnsNode(
          children: [
            simpleColumnNode(
              ratio: 0.5,
              children: col0Children ??
                  [
                    paragraphNode(text: 'Left one'),
                    paragraphNode(text: 'Left two'),
                  ],
            ),
            simpleColumnNode(
              ratio: 0.5,
              children: col1Children ??
                  [
                    paragraphNode(text: 'Right one'),
                    paragraphNode(text: 'Right two'),
                  ],
            ),
          ],
        ),
      ],
    );
  final state = EditorState(document: doc);
  final rules = DocumentRules(editorState: state);
  state.transactionStream.listen((value) {
    rules.applyRules(value: value);
  });
  return state;
}

CommandShortcutEvent? _findCommand(String command) {
  for (final c in commandShortcutEvents) {
    final parts = c.command.split(',').map((s) => s.trim().toLowerCase());
    if (parts.contains(command.toLowerCase())) {
      return c;
    }
  }
  return null;
}

KeyEventResult _runCommand(EditorState state, String command) {
  for (final c in commandShortcutEvents) {
    final parts = c.command.split(',').map((s) => s.trim().toLowerCase());
    if (parts.contains(command.toLowerCase())) {
      final res = c.handler(state);
      if (res != KeyEventResult.ignored) {
        return res;
      }
    }
  }
  return KeyEventResult.ignored;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 10 - Column Editing Isolation', () {
    test('Backspace at start of column 2 does NOT merge or modify column 1',
        () async {
      final state = _buildTwoColumnEditor();
      state.selection = Selection.collapsed(
        Position(path: [0, 1, 0], offset: 0),
      );

      _runCommand(state, 'backspace');
      await Future<void>.delayed(Duration.zero);

      final cols = state.document.nodeAtPath([0])!;
      expect(cols.children.length, 2);
      expect(cols.children[0].children.length, 2);
      expect(cols.children[0].children[1].delta?.toPlainText(), 'Left two');
      expect(cols.children[1].children[0].delta?.toPlainText(), 'Right one');
    });

    test('Delete at end of column 1 does NOT pull or merge column 2',
        () async {
      final state = _buildTwoColumnEditor();
      state.selection = Selection.collapsed(
        Position(path: [0, 0, 1], offset: 'Left two'.length),
      );

      _runCommand(state, 'delete');
      await Future<void>.delayed(Duration.zero);

      final cols = state.document.nodeAtPath([0])!;
      expect(cols.children.length, 2);
      expect(cols.children[0].children[1].delta?.toPlainText(), 'Left two');
      expect(cols.children[1].children[0].delta?.toPlainText(), 'Right one');
    });

    test('Tab/Shift+Tab stays strictly inside active column', () async {
      final state = _buildTwoColumnEditor();
      // Cursor on first block of column 2 cannot indent into column 1
      state.selection = Selection.collapsed(
        Position(path: [0, 1, 0], offset: 0),
      );
      _runCommand(state, 'tab');
      await Future<void>.delayed(Duration.zero);

      final cols = state.document.nodeAtPath([0])!;
      expect(cols.children.length, 2);
      expect(cols.children[0].children.length, 2);
      expect(cols.children[1].children.length, 2);

      // Cursor on second block of column 2 indents ONLY inside column 2
      state.selection = Selection.collapsed(
        Position(path: [0, 1, 1], offset: 0),
      );
      _runCommand(state, 'tab');
      await Future<void>.delayed(Duration.zero);

      expect(cols.children[0].children.length, 2);
      expect(cols.children[1].children.length, 1);
      expect(cols.children[1].children[0].children.length, 1);

      // Shift+Tab outdents inside column 2 only
      state.selection = Selection.collapsed(
        Position(path: [0, 1, 0, 0], offset: 0),
      );
      _runCommand(state, 'shift+tab');
      await Future<void>.delayed(Duration.zero);

      expect(cols.children[1].children.length, 2);
    });

    test('Ctrl+A inside a column selects ONLY that column content', () {
      final state = _buildTwoColumnEditor();
      state.selection = Selection.collapsed(
        Position(path: [0, 1, 0], offset: 2),
      );

      _runCommand(state, 'ctrl+a');

      final sel = state.selection!;
      expect(sel.start, Position(path: [0, 1, 0], offset: 0));
      expect(sel.end, Position(path: [0, 1, 1], offset: 'Right two'.length));
    });

    test('Deleting the last block in a column leaves an empty paragraph',
        () async {
      final state = _buildTwoColumnEditor(
        col1Children: [paragraphNode(text: 'Only line')],
      );
      state.selection = Selection(
        start: Position(path: [0, 1, 0], offset: 0),
        end: Position(path: [0, 1, 0], offset: 'Only line'.length),
      );

      _runCommand(state, 'backspace');
      await Future<void>.delayed(Duration.zero);
      // Even if a second backspace happens at empty first paragraph:
      _runCommand(state, 'backspace');
      await Future<void>.delayed(Duration.zero);

      final cols = state.document.nodeAtPath([0])!;
      expect(cols.children.length, 2);
      expect(cols.children[1].children.length, 1);
      expect(cols.children[1].children.first.type, ParagraphBlockKeys.type);
      expect(cols.children[1].children.first.delta?.toPlainText(), '');
    });

    test('Cross-column selection delete only clears selected content without merging',
        () async {
      final state = _buildTwoColumnEditor();
      state.selection = Selection(
        start: Position(path: [0, 0, 1], offset: 5), // 'Left |two'
        end: Position(path: [0, 1, 0], offset: 6), // 'Right |one'
      );

      _runCommand(state, 'delete');
      await Future<void>.delayed(Duration.zero);

      final cols = state.document.nodeAtPath([0])!;
      expect(cols.children.length, 2);
      expect(cols.children[0].children[1].delta?.toPlainText(), 'Left ');
      expect(cols.children[1].children[0].delta?.toPlainText(), 'one');
    });

    test('Undo/Redo reverts only the edit in that column', () async {
      final state = _buildTwoColumnEditor();
      final txn = state.transaction
        ..insertText(
          state.document.nodeAtPath([0, 1, 0])!,
          0,
          'Added ',
        );
      await state.apply(txn);
      expect(
        state.document.nodeAtPath([0, 1, 0])!.delta?.toPlainText(),
        'Added Right one',
      );
      expect(
        state.document.nodeAtPath([0, 0, 0])!.delta?.toPlainText(),
        'Left one',
      );

      state.undoManager.undo();
      await Future<void>.delayed(Duration.zero);
      expect(
        state.document.nodeAtPath([0, 1, 0])!.delta?.toPlainText(),
        'Right one',
      );
      expect(
        state.document.nodeAtPath([0, 0, 0])!.delta?.toPlainText(),
        'Left one',
      );

      state.undoManager.redo();
      await Future<void>.delayed(Duration.zero);
      expect(
        state.document.nodeAtPath([0, 1, 0])!.delta?.toPlainText(),
        'Added Right one',
      );
    });

    test('Shortcut lookup finds column isolation commands cleanly', () {
      expect(_findCommand('ctrl+a'), isNotNull);
    });

    test('Legacy columns without size limit default to null; max height & reset width work',
        () async {
      final state = _buildTwoColumnEditor(
        col0Children: [paragraphNode(text: 'Legacy col 0')],
        col1Children: [paragraphNode(text: 'Legacy col 1')],
      );
      final cols = state.document.nodeAtPath([0])!;
      expect(resolveColumnMaxHeightPx(cols.children[0].attributes), isNull);
      expect(resolveColumnMaxHeightPx(cols.children[1].attributes), isNull);

      expect(
        resolveColumnMaxHeightPx({SimpleColumnBlockKeys.maxHeightPreset: 'small'}),
        220.0,
      );
      expect(
        resolveColumnMaxHeightPx({
          SimpleColumnBlockKeys.maxHeightPreset: 'custom',
          SimpleColumnBlockKeys.maxHeightPx: 410,
        }),
        410.0,
      );

      // Unequal widths -> reset to equal
      final t = state.transaction
        ..updateNode(cols.children[0], {SimpleColumnBlockKeys.ratio: 0.7})
        ..updateNode(cols.children[1], {SimpleColumnBlockKeys.ratio: 0.3});
      await state.apply(t);
      await resetColumnsToEqualWidth(state, state.document.nodeAtPath([0]));
      final updated = state.document.nodeAtPath([0])!;
      expect(updated.children[0].attributes[SimpleColumnBlockKeys.ratio], 0.5);
      expect(updated.children[1].attributes[SimpleColumnBlockKeys.ratio], 0.5);

      // Add column after + explicit delete column
      await insertColumnAfter(state, updated.children[0]);
      expect(state.document.nodeAtPath([0])!.children.length, 3);
      await deleteColumnExplicitly(
        state,
        state.document.nodeAtPath([0])!.children[1],
      );
      expect(state.document.nodeAtPath([0])!.children.length, 2);
    });
  });

  group('Items 6 & 7 - Deterministic Column Height & Bottom Resize Handle', () {
    test('resolveColumnHeightSpec distinguishes auto vs deterministic fixed px',
        () {
      expect(resolveColumnHeightSpec({}).isFixed, isFalse);
      expect(resolveColumnHeightSpec({}).heightPx, isNull);

      final fixed = resolveColumnHeightSpec({
        SimpleColumnBlockKeys.heightMode: 'fixed',
        SimpleColumnBlockKeys.heightPx: 280.0,
      });
      expect(fixed.isFixed, isTrue);
      expect(fixed.heightPx, 280.0);

      final clampedMin = resolveColumnHeightSpec({
        SimpleColumnBlockKeys.heightMode: 'fixed',
        SimpleColumnBlockKeys.heightPx: 24.0,
      });
      expect(clampedMin.heightPx, kMinColumnHeightPx);

      final clampedMax = resolveColumnHeightSpec({
        SimpleColumnBlockKeys.heightMode: 'fixed',
        SimpleColumnBlockKeys.heightPx: 5000.0,
      });
      expect(clampedMax.heightPx, kMaxColumnHeightPx);

      final legacyPreset = resolveColumnHeightSpec({
        SimpleColumnBlockKeys.maxHeightPreset: 'medium',
      });
      expect(legacyPreset.isFixed, isTrue);
      expect(legacyPreset.heightPx, 360.0);
    });

    testWidgets(
      'fixed-height column maintains identical height across narrow and wide viewports',
      (tester) async {
        final colNode = Node(
          type: SimpleColumnBlockKeys.type,
          attributes: {
            SimpleColumnBlockKeys.ratio: 1.0,
            SimpleColumnBlockKeys.heightMode: 'fixed',
            SimpleColumnBlockKeys.heightPx: 260.0,
          },
          children: [
            paragraphNode(
              text:
                  'This is a long wrapped paragraph inside a Notely column that would normally reflow height drastically between narrow mobile widths and wide desktop widths.',
            ),
          ],
        );
        final doc = Document.blank()
          ..insert([0], [simpleColumnsNode(children: [colNode])]);
        final state = EditorState(document: doc);
        final builders = {
          ...standardBlockComponentBuilderMap,
          SimpleColumnsBlockKeys.type: SimpleColumnsBlockComponentBuilder(),
          SimpleColumnBlockKeys.type: SimpleColumnBlockComponentBuilder(),
        };

        Future<double> measureAtWidth(double width) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: AppFlowyEditor(
                      key: ValueKey('editor-$width'),
                      editorState: state,
                      shrinkWrap: true,
                      blockComponentBuilders: builders,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          return tester.getSize(find.byType(SimpleColumnBlockComponent)).height;
        }

        final narrowHeight = await measureAtWidth(320);
        final wideHeight = await measureAtWidth(1200);
        expect(narrowHeight, equals(wideHeight));
        expect(narrowHeight, greaterThanOrEqualTo(260.0));
      },
    );

    testWidgets(
      'bottom-edge resizer exposes resizeUpDown cursor, drags height, and double-tap resets to auto',
      (tester) async {
        final colNode = Node(
          type: SimpleColumnBlockKeys.type,
          attributes: {
            SimpleColumnBlockKeys.ratio: 1.0,
            SimpleColumnBlockKeys.heightMode: 'fixed',
            SimpleColumnBlockKeys.heightPx: 240.0,
          },
          children: [paragraphNode(text: 'Resizable column body')],
        );
        final doc = Document.blank()
          ..insert([0], [simpleColumnsNode(children: [colNode])]);
        final state = EditorState(document: doc);
        final builders = {
          ...standardBlockComponentBuilderMap,
          SimpleColumnsBlockKeys.type: SimpleColumnsBlockComponentBuilder(),
          SimpleColumnBlockKeys.type: SimpleColumnBlockComponentBuilder(),
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 480,
                child: AppFlowyEditor(
                  editorState: state,
                  shrinkWrap: true,
                  blockComponentBuilders: builders,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final handleFinder =
            find.byKey(ValueKey('column-height-resizer-${colNode.id}'));
        expect(handleFinder, findsOneWidget);

        final mouseRegion = tester.widget<MouseRegion>(
          find.ancestor(
            of: handleFinder,
            matching: find.byType(MouseRegion),
          ).first,
        );
        expect(mouseRegion.cursor, SystemMouseCursors.resizeUpDown);

        // Drag down +70px
        await tester.drag(handleFinder, const Offset(0, 70));
        await tester.pumpAndSettle();

        final dragged = state.document.nodeAtPath([0, 0])!;
        expect(dragged.attributes[SimpleColumnBlockKeys.heightMode], 'fixed');
        final draggedHeight =
            (dragged.attributes[SimpleColumnBlockKeys.heightPx] as num)
                .toDouble();
        expect(draggedHeight, greaterThan(240.0));

        // Double-tap on the updated handle position resets back to auto
        final resetCenter = tester.getCenter(handleFinder);
        await tester.tapAt(resetCenter);
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tapAt(resetCenter);
        await tester.pumpAndSettle();

        final reset = state.document.nodeAtPath([0, 0])!;
        expect(reset.attributes[SimpleColumnBlockKeys.heightMode], 'auto');
        expect(reset.attributes[SimpleColumnBlockKeys.heightPx], isNull);

        // Touch long-press drag increases height cleanly
        final touchCenter = tester.getCenter(handleFinder);
        final lp = await tester.startGesture(touchCenter);
        await tester.pump(const Duration(milliseconds: 600));
        await lp.moveBy(const Offset(0, 90));
        await lp.up();
        await tester.pumpAndSettle();

        final touched = state.document.nodeAtPath([0, 0])!;
        expect(touched.attributes[SimpleColumnBlockKeys.heightMode], 'fixed');
        expect(
          (touched.attributes[SimpleColumnBlockKeys.heightPx] as num)
              .toDouble(),
          greaterThanOrEqualTo(kMinColumnHeightPx),
        );
      },
    );
  });

  group('Item 5 - Responsive Column Stacking & Side-by-Side Toggle', () {
    testWidgets(
      'stacks columns vertically on narrow screens unless keep_side_by_side is enabled',
      (tester) async {
        final col0 = simpleColumnNode(
          ratio: 0.5,
          children: [paragraphNode(text: 'Col A')],
        );
        final col1 = simpleColumnNode(
          ratio: 0.5,
          children: [paragraphNode(text: 'Col B')],
        );
        final cols = simpleColumnsNode(children: [col0, col1]);
        final doc = Document.blank()..insert([0], [cols]);
        final state = EditorState(document: doc);
        final builders = {
          ...standardBlockComponentBuilderMap,
          SimpleColumnsBlockKeys.type: SimpleColumnsBlockComponentBuilder(),
          SimpleColumnBlockKeys.type: SimpleColumnBlockComponentBuilder(),
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                child: AppFlowyEditor(
                  editorState: state,
                  shrinkWrap: true,
                  blockComponentBuilders: builders,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final colWidgets = find.byType(SimpleColumnBlockComponent);
        expect(colWidgets, findsNWidgets(2));
        final top0 = tester.getTopLeft(colWidgets.at(0));
        final top1 = tester.getTopLeft(colWidgets.at(1));
        expect(top1.dy, greaterThan(top0.dy));

        // Now enable keep_side_by_side on the parent columns node
        final txn = state.transaction
          ..updateNode(state.document.nodeAtPath([0])!, {
            SimpleColumnsBlockKeys.keepSideBySide: true,
          });
        await state.apply(txn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final colWidgetsSide = find.byType(SimpleColumnBlockComponent);
        final side0 = tester.getTopLeft(colWidgetsSide.at(0));
        final side1 = tester.getTopLeft(colWidgetsSide.at(1));
        expect(side1.dx, greaterThan(side0.dx));
      },
    );
  });
}
