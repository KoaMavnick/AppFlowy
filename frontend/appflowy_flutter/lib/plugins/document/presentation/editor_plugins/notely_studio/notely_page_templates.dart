import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_block.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/mind_map_canvas_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_writing_formats.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/visual_wiki_board_block.dart';
import 'package:appflowy/plugins/spreadsheet/sheet_block_component.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The kinds of ready-made pages a user can create from the sidebar.
enum NotelyPageKind {
  blank('Blank note', Icons.note_add_outlined),
  mindMap('Whiteboard', Icons.draw_outlined),
  visualWiki('Visual Wiki Board', Icons.dashboard_customize_rounded),
  screenplay('Screenplay', Icons.movie_creation_outlined),
  novel('Novel / Fiction manuscript', Icons.menu_book_rounded),
  sheet('Spreadsheet', Icons.grid_on_rounded),
  calendar('Calendar & Meetings', Icons.event_note_rounded);

  const NotelyPageKind(this.label, this.icon);

  final String label;
  final IconData icon;

  String get defaultName {
    switch (this) {
      case NotelyPageKind.blank:
        return '';
      case NotelyPageKind.mindMap:
        return 'Untitled Whiteboard';
      case NotelyPageKind.visualWiki:
        return 'Untitled Wiki';
      case NotelyPageKind.screenplay:
        return 'Untitled Screenplay';
      case NotelyPageKind.novel:
        return 'Untitled Novel';
      case NotelyPageKind.sheet:
        return 'Untitled Sheet';
      case NotelyPageKind.calendar:
        return 'Calendar & Meetings';
    }
  }
}

class NotelyPageTemplates {
  const NotelyPageTemplates._();

  static Document documentFor(NotelyPageKind kind) {
    final doc = Document.blank();
    switch (kind) {
      case NotelyPageKind.blank:
        break;
      case NotelyPageKind.mindMap:
        // A "Mind Map" note: the canvas fills the whole page.
        doc.insert([0], [mindMapCanvasNode(standalone: true)]);
      case NotelyPageKind.visualWiki:
        doc.insert(
          [0],
          [
            Node(
              type: VisualWikiBoardBlockKeys.type,
              attributes: {
                VisualWikiBoardBlockKeys.data:
                    visualWikiBoardNode().attributes[VisualWikiBoardBlockKeys.data],
                VisualWikiBoardBlockKeys.standalone: true,
              },
            ),
          ],
        );
      case NotelyPageKind.screenplay:
        doc.insert([0], NotelyWritingFormats.screenplayTemplate());
      case NotelyPageKind.novel:
        doc.insert([0], NotelyWritingFormats.novelTemplate());
      case NotelyPageKind.sheet:
        doc.insert([0], [sheetBlockNode(standalone: true)]);
      case NotelyPageKind.calendar:
        doc.insert([0], [calendarMeetingsBlockNode()]);
    }
    return doc;
  }

  /// Creates a new top-level page of [kind] and opens it.
  static Future<void> createPage(
    BuildContext context,
    NotelyPageKind kind,
  ) async {
    final workspaceId =
        context.read<UserWorkspaceBloc>().state.currentWorkspace?.workspaceId;
    if (workspaceId == null || workspaceId.isEmpty) return;

    final bytes = DocumentDataPBFromTo.fromDocument(documentFor(kind))
        ?.writeToBuffer();

    await ViewBackendService.createView(
      layoutType: ViewLayoutPB.Document,
      parentViewId: workspaceId,
      name: kind.defaultName,
      openAfterCreate: true,
      initialDataBytes: bytes,
    );
  }

  /// Replaces the opened empty document's body in place with [kind] so no
  /// duplicate page is spawned from the new-page starter bar.
  static Future<void> applyKindInPlace({
    required EditorState editorState,
    required NotelyPageKind kind,
    String? targetViewId,
  }) async {
    final nodes = documentFor(kind)
        .root
        .children
        .map((n) => Node.fromJson(n.toJson()))
        .toList();
    final replacement = nodes.isEmpty ? [paragraphNode()] : nodes;
    final existing = List<Node>.from(editorState.document.root.children);
    final txn = editorState.transaction..insertNodes([0], replacement);
    for (final old in existing) {
      txn.deleteNode(old);
    }
    await editorState.apply(txn);
    if (targetViewId != null &&
        targetViewId.isNotEmpty &&
        kind.defaultName.isNotEmpty) {
      try {
        await ViewBackendService.updateView(
          viewId: targetViewId,
          name: kind.defaultName,
        );
      } catch (_) {}
    }
  }
}
