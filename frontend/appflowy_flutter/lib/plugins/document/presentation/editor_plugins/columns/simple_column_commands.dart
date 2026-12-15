import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_column_node_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/columns/simple_columns_block_component.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

({Selection selection, Node columnNode, Node columnsNode, Node focusedNode})?
    _columnEditContext(EditorState editorState) {
  final selection = editorState.selection;
  if (selection == null) return null;
  final startNode = editorState.getNodeAtPath(selection.start.path);
  final columnNode = startNode?.columnParent ??
      (startNode?.type == SimpleColumnBlockKeys.type ? startNode : null);
  final columnsNode = columnNode?.columnsParent;
  if (startNode == null || columnNode == null || columnsNode == null) {
    return null;
  }
  return (
    selection: selection,
    columnNode: columnNode,
    columnsNode: columnsNode,
    focusedNode: startNode,
  );
}

bool _spansAcrossColumns(EditorState editorState, Selection selection) {
  final startCol =
      editorState.getNodeAtPath(selection.start.path)?.columnParent;
  final endCol = editorState.getNodeAtPath(selection.end.path)?.columnParent;
  return startCol != endCol;
}

Node? _firstEditableNode(Node parent) {
  for (final child in parent.children) {
    if (child.delta != null) return child;
    final nested = _firstEditableNode(child);
    if (nested != null) return nested;
  }
  return parent.children.firstOrNull;
}

Node? _lastEditableNode(Node parent) {
  for (final child in parent.children.reversed) {
    final nested = _lastEditableNode(child);
    if (nested != null) return nested;
    if (child.delta != null) return child;
  }
  return parent.children.lastOrNull;
}

/// Deletes only within [selection] inside column scopes without ever merging
/// sibling columns or leaving any column with zero blocks.
Future<void> deleteSelectionPreservingColumns(
  EditorState editorState,
  Selection selection,
) async {
  final norm = selection.normalized;
  if (_spansAcrossColumns(editorState, norm)) {
    final nodes = editorState.getNodesInSelection(norm);
    final affectedColumns = <Node>{};
    final txn = editorState.transaction;
    for (final n in nodes) {
      final col = n.columnParent;
      if (col != null) affectedColumns.add(col);
      if (n.delta == null) continue;
      final len = n.delta!.length;
      final startOff =
          n.path.equals(norm.start.path) ? norm.start.offset.clamp(0, len) : 0;
      final endOff =
          n.path.equals(norm.end.path) ? norm.end.offset.clamp(0, len) : len;
      if (startOff == 0 && endOff == len && n.columnParent != null) {
        txn.deleteNode(n);
      } else if (endOff > startOff) {
        txn.deleteText(n, startOff, endOff - startOff);
      }
    }
    await editorState.apply(txn);

    // Ensure every affected column still has at least one paragraph.
    for (final col in affectedColumns) {
      final liveCol = editorState.document.nodeAtPath(col.path);
      if (liveCol != null && liveCol.children.isEmpty) {
        final fixTxn = editorState.transaction
          ..insertNode([...liveCol.path, 0], paragraphNode())
          ..afterSelection =
              Selection.collapsed(Position(path: [...liveCol.path, 0]));
        await editorState.apply(fixTxn);
      }
    }
    return;
  }

  final col = editorState.getNodeAtPath(norm.start.path)?.columnParent;
  if (col == null) return;
  await editorState.deleteSelection(norm);
  final liveCol = editorState.document.nodeAtPath(col.path);
  if (liveCol != null && liveCol.children.isEmpty) {
    final fixTxn = editorState.transaction
      ..insertNode([...liveCol.path, 0], paragraphNode())
      ..afterSelection =
          Selection.collapsed(Position(path: [...liveCol.path, 0]));
    await editorState.apply(fixTxn);
  }
}

/// Isolated Backspace handling inside `simple_column`:
/// - Never merges or deletes content from another column.
/// - Preserves an empty paragraph instead of collapsing/destroying the column.
final CommandShortcutEvent backspaceInColumnCommand = CommandShortcutEvent(
  key: 'Isolated Backspace inside Column',
  getDescription: () => 'Isolate Backspace inside the active column',
  command: 'backspace',
  handler: _backspaceInColumnHandler,
);

KeyEventResult _backspaceInColumnHandler(EditorState editorState) {
  final selection = editorState.selection;
  if (selection == null) return KeyEventResult.ignored;

  final startCol =
      editorState.getNodeAtPath(selection.start.path)?.columnParent;
  final endCol = editorState.getNodeAtPath(selection.end.path)?.columnParent;
  if (startCol == null && endCol == null) {
    return KeyEventResult.ignored;
  }

  if (!selection.isCollapsed) {
    deleteSelectionPreservingColumns(editorState, selection);
    return KeyEventResult.handled;
  }

  final ctx = _columnEditContext(editorState);
  if (ctx == null) return KeyEventResult.ignored;
  final node = ctx.focusedNode;
  final column = ctx.columnNode;
  final pos = selection.end;

  if (pos.offset > 0) {
    return KeyEventResult.ignored;
  }

  final firstDirectChild = column.children.firstOrNull;
  final isAtColumnTopStart = firstDirectChild != null &&
      pos.path.equals(firstDirectChild.path) &&
      pos.offset == 0;

  if (isAtColumnTopStart) {
    if (node.type != ParagraphBlockKeys.type) {
      final txn = editorState.transaction
        ..insertNode(
          node.path,
          paragraphNode(delta: node.delta),
        )
        ..deleteNode(node)
        ..afterSelection = Selection.collapsed(Position(path: node.path));
      editorState.apply(txn);
      return KeyEventResult.handled;
    }

    if ((node.delta?.isEmpty ?? true) && column.children.length > 1) {
      final txn = editorState.transaction
        ..deleteNode(node)
        ..afterSelection = Selection.collapsed(Position(path: node.path));
      editorState.apply(txn);
      return KeyEventResult.handled;
    }

    // At very start of the column's first paragraph: do NOT cross into sibling column.
    return KeyEventResult.handled;
  }

  // If node is nested inside column, check whether previous sibling stays inside the same column.
  final prev = node.previous;
  if (prev == null || prev.columnParent?.id != column.id) {
    if (node.parent?.id != column.id && node.parent != null) {
      outdentCommand.execute(editorState);
    }
    return KeyEventResult.handled;
  }

  return KeyEventResult.ignored;
}

/// Isolated Delete handling inside `simple_column`:
/// - Never pulls/merges blocks from a sibling column when at the end of a column.
final CommandShortcutEvent deleteInColumnCommand = CommandShortcutEvent(
  key: 'Isolated Delete inside Column',
  getDescription: () => 'Isolate forward Delete inside the active column',
  command: 'delete, shift+delete',
  handler: _deleteInColumnHandler,
);

KeyEventResult _deleteInColumnHandler(EditorState editorState) {
  final selection = editorState.selection;
  if (selection == null) return KeyEventResult.ignored;

  final startCol =
      editorState.getNodeAtPath(selection.start.path)?.columnParent;
  final endCol = editorState.getNodeAtPath(selection.end.path)?.columnParent;
  if (startCol == null && endCol == null) {
    return KeyEventResult.ignored;
  }

  if (!selection.isCollapsed) {
    deleteSelectionPreservingColumns(editorState, selection);
    return KeyEventResult.handled;
  }

  final ctx = _columnEditContext(editorState);
  if (ctx == null) return KeyEventResult.ignored;
  final node = ctx.focusedNode;
  final column = ctx.columnNode;
  final delta = node.delta;
  if (delta == null) return KeyEventResult.ignored;

  if (selection.end.offset == delta.length) {
    final nextInCol = node.findDownward(
      (el) => el.columnParent?.id != column.id || el.delta != null,
    );
    if (nextInCol == null || nextInCol.columnParent?.id != column.id) {
      // End of column: do NOT pull or merge anything from the next column.
      return KeyEventResult.handled;
    }
  }

  return KeyEventResult.ignored;
}

/// Isolated Tab inside `simple_column`: indents only under a sibling inside the same column.
final CommandShortcutEvent tabInColumnCommand = CommandShortcutEvent(
  key: 'Indent inside Column',
  getDescription: () => 'Indent block within the active column',
  command: 'tab',
  handler: (editorState) {
    final ctx = _columnEditContext(editorState);
    if (ctx == null) return KeyEventResult.ignored;

    final prev = ctx.focusedNode.previous;
    if (prev == null || prev.columnParent?.id != ctx.columnNode.id) {
      return KeyEventResult.handled;
    }
    return indentCommand.execute(editorState);
  },
);

/// Isolated Shift+Tab inside `simple_column`: outdents only while staying inside the column.
final CommandShortcutEvent shiftTabInColumnCommand = CommandShortcutEvent(
  key: 'Outdent inside Column',
  getDescription: () => 'Outdent block within the active column',
  command: 'shift+tab',
  handler: (editorState) {
    final ctx = _columnEditContext(editorState);
    if (ctx == null) return KeyEventResult.ignored;

    if (ctx.focusedNode.parent?.id == ctx.columnNode.id) {
      return KeyEventResult.handled;
    }
    return outdentCommand.execute(editorState);
  },
);

/// Isolated Select-All inside `simple_column`: selects only the active column's blocks.
final CommandShortcutEvent selectAllInColumnCommand = CommandShortcutEvent(
  key: 'Select all inside Column',
  getDescription: () => 'Select all content inside the active column',
  command: 'ctrl+a',
  macOSCommand: 'cmd+a',
  handler: (editorState) {
    final ctx = _columnEditContext(editorState);
    if (ctx == null) return KeyEventResult.ignored;

    final firstNode = _firstEditableNode(ctx.columnNode);
    final lastNode = _lastEditableNode(ctx.columnNode);
    if (firstNode == null || lastNode == null) {
      return KeyEventResult.handled;
    }

    editorState.selection = Selection(
      start: Position(path: firstNode.path),
      end: Position(
        path: lastNode.path,
        offset: lastNode.delta?.length ?? 0,
      ),
    );
    return KeyEventResult.handled;
  },
);

final List<CommandShortcutEvent> simpleColumnCommands = [
  backspaceInColumnCommand,
  deleteInColumnCommand,
  tabInColumnCommand,
  shiftTabInColumnCommand,
  selectAllInColumnCommand,
];
