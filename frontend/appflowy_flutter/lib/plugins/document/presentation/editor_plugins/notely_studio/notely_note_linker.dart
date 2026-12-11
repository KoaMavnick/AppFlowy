import 'dart:convert';

import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/mention/mention_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/mention/mention_page_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/sub_page/sub_page_block_component.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

class NotelyLinkEdge {
  const NotelyLinkEdge({
    required this.fromId,
    required this.toId,
    required this.sourceKind,
  });

  final String fromId;
  final String toId;

  /// 'wiki-link' | 'subpage' | 'mindmap' | 'visual-wiki'
  final String sourceKind;
}

class NotelyGraphData {
  const NotelyGraphData({
    required this.viewsById,
    required this.edges,
    required this.incomingToCurrent,
    required this.outgoingFromCurrent,
  });

  final Map<String, ViewPB> viewsById;
  final List<NotelyLinkEdge> edges;
  final List<ViewPB> incomingToCurrent;
  final List<ViewPB> outgoingFromCurrent;
}

class NotelyNoteLinker {
  const NotelyNoteLinker._();

  static const String mindMapBlockType = 'notely_mind_map';
  static const String visualWikiBlockType = 'notely_visual_wiki';

  /// Opens a linked workspace note on both Desktop and Mobile.
  static Future<void> openLinkedNote(
    BuildContext context,
    EditorState editorState,
    String pageId,
  ) async {
    if (pageId.isEmpty) return;
    final view = (await ViewBackendService.getView(pageId)).toNullable();
    if (view == null || !context.mounted) return;
    await handleMentionBlockTap(context, editorState, view);
  }

  /// Shows an Obsidian-style quick search + "Create & Link New Note" picker.
  static Future<ViewPB?> showNotePickerDialog(
    BuildContext context, {
    required String currentViewId,
    String dialogTitle = 'Link or Create Note',
  }) async {
    final allViews =
        (await ViewBackendService.getAllViews()).toNullable()?.items ??
            <ViewPB>[];
    final docViews = allViews
        .where(
          (v) =>
              v.layout == ViewLayoutPB.Document &&
              v.name.trim().isNotEmpty &&
              v.id != currentViewId,
        )
        .toList();

    if (!context.mounted) return null;

    return showDialog<ViewPB>(
      context: context,
      builder: (dialogContext) => _NotePickerDialog(
        title: dialogTitle,
        currentViewId: currentViewId,
        views: docViews,
      ),
    );
  }

  /// Inserts an inline `[[Note]]` page reference at the current cursor (or a new line).
  static Future<void> insertInlineWikiLink(
    BuildContext context,
    EditorState editorState,
    String currentViewId,
  ) async {
    final targetView = await showNotePickerDialog(
      context,
      currentViewId: currentViewId,
      dialogTitle: 'Insert [[Wiki-Link]] to Note',
    );
    if (targetView == null) return;

    pageMemorizer[targetView.id] = targetView;
    final mentionAttrs = MentionBlockKeys.buildMentionPageAttributes(
      mentionType: MentionType.page,
      pageId: targetView.id,
      blockId: null,
    );

    final selection = editorState.selection;
    if (selection != null && selection.isCollapsed) {
      final node = editorState.getNodeAtPath(selection.start.path);
      if (node != null && node.delta != null) {
        final txn = editorState.transaction
          ..insertText(
            node,
            selection.start.offset,
            MentionBlockKeys.mentionChar,
            attributes: mentionAttrs,
          )
          ..insertText(
            node,
            selection.start.offset + MentionBlockKeys.mentionChar.length,
            ' ',
          );
        await editorState.apply(txn);
        return;
      }
    }

    // Fallback: append a paragraph containing the link
    final children = editorState.document.root.children;
    final insertPath = [children.length];
    final linkParagraph = paragraphNode(
      delta: Delta(
        operations: [
          TextInsert(
            MentionBlockKeys.mentionChar,
            attributes: mentionAttrs,
          ),
          TextInsert(' '),
        ],
      ),
    );
    final txn = editorState.transaction..insertNode(insertPath, linkParagraph);
    await editorState.apply(txn);
  }

  /// Scans all Document views in the workspace to build backlinks & graph edges.
  static Future<NotelyGraphData> buildKnowledgeGraph(
    String currentViewId,
  ) async {
    final allViews =
        (await ViewBackendService.getAllViews()).toNullable()?.items ??
            <ViewPB>[];
    final docViews =
        allViews.where((v) => v.layout == ViewLayoutPB.Document).toList();
    final viewsById = <String, ViewPB>{
      for (final v in docViews) v.id: v,
    };

    final edgeSet = <String>{};
    final edges = <NotelyLinkEdge>[];

    void addEdge(String fromId, String toId, String kind) {
      if (fromId.isEmpty ||
          toId.isEmpty ||
          fromId == toId ||
          !viewsById.containsKey(fromId) ||
          !viewsById.containsKey(toId)) {
        return;
      }
      final key = '$fromId->$toId';
      if (edgeSet.add(key)) {
        edges.add(
          NotelyLinkEdge(fromId: fromId, toId: toId, sourceKind: kind),
        );
      }
    }

    final docService = DocumentService();
    for (final view in docViews) {
      for (final child in view.childViews) {
        addEdge(view.id, child.id, 'subpage');
      }

      final docRes = await docService.getDocument(documentId: view.id);
      final docPb = docRes.fold((d) => d, (_) => null);
      final doc = docPb?.toDocument();
      if (doc == null) continue;

      void visitNode(Node node) {
        if (node.type == SubPageBlockKeys.type) {
          final subId = node.attributes[SubPageBlockKeys.viewId] as String?;
          if (subId != null) {
            addEdge(view.id, subId, 'subpage');
          }
        } else if (node.type == mindMapBlockType) {
          final raw = node.attributes['data'] as String?;
          if (raw != null && raw.isNotEmpty) {
            try {
              final map = jsonDecode(raw) as Map<String, dynamic>;
              final nodes = (map['nodes'] as List<dynamic>?) ?? const [];
              for (final item in nodes) {
                if (item is Map<String, dynamic>) {
                  final linked = item['linkedPageId'] as String?;
                  if (linked != null && linked.isNotEmpty) {
                    addEdge(view.id, linked, 'mindmap');
                  }
                }
              }
            } catch (_) {}
          }
        } else if (node.type == visualWikiBlockType) {
          final raw = node.attributes['data'] as String?;
          if (raw != null && raw.isNotEmpty) {
            try {
              final map = jsonDecode(raw) as Map<String, dynamic>;
              final cards = (map['cards'] as List<dynamic>?) ?? const [];
              for (final item in cards) {
                if (item is Map<String, dynamic>) {
                  final linked = item['linkedPageId'] as String?;
                  if (linked != null && linked.isNotEmpty) {
                    addEdge(view.id, linked, 'visual-wiki');
                  }
                }
              }
            } catch (_) {}
          }
        }

        final delta = node.delta;
        if (delta != null) {
          for (final op in delta) {
            final attrs = op.attributes;
            final mention = attrs?[MentionBlockKeys.mention];
            if (mention is Map) {
              final pageId = mention[MentionBlockKeys.pageId]?.toString();
              if (pageId != null && pageId.isNotEmpty) {
                addEdge(view.id, pageId, 'wiki-link');
              }
            }
          }
        }

        for (final child in node.children) {
          visitNode(child);
        }
      }

      visitNode(doc.root);
    }

    final incomingIds = edges
        .where((e) => e.toId == currentViewId)
        .map((e) => e.fromId)
        .toSet();
    final outgoingIds = edges
        .where((e) => e.fromId == currentViewId)
        .map((e) => e.toId)
        .toSet();

    return NotelyGraphData(
      viewsById: viewsById,
      edges: edges,
      incomingToCurrent:
          incomingIds.map((id) => viewsById[id]).whereType<ViewPB>().toList(),
      outgoingFromCurrent:
          outgoingIds.map((id) => viewsById[id]).whereType<ViewPB>().toList(),
    );
  }
}

class _NotePickerDialog extends StatefulWidget {
  const _NotePickerDialog({
    required this.title,
    required this.currentViewId,
    required this.views,
  });

  final String title;
  final String currentViewId;
  final List<ViewPB> views;

  @override
  State<_NotePickerDialog> createState() => _NotePickerDialogState();
}

class _NotePickerDialogState extends State<_NotePickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  bool _creating = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _createNewNote(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || _creating) return;
    setState(() => _creating = true);
    final created = (await ViewBackendService.createView(
      layoutType: ViewLayoutPB.Document,
      parentViewId: widget.currentViewId,
      name: trimmed,
    ))
        .toNullable();
    if (!mounted) return;
    setState(() => _creating = false);
    if (created != null) {
      Navigator.of(context).pop(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = widget.views
        .where(
          (v) =>
              _query.isEmpty ||
              v.name.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 500),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.link_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Search notes or type a new note title...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
                onSubmitted: (v) {
                  if (filtered.isNotEmpty) {
                    Navigator.of(context).pop(filtered.first);
                  } else if (v.trim().isNotEmpty) {
                    _createNewNote(v);
                  }
                },
              ),
              if (_query.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed:
                      _creating ? null : () => _createNewNote(_query.trim()),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: Text('Create & Link "${_query.trim()}"'),
                ),
              ],
              const SizedBox(height: 8),
              Flexible(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _query.trim().isEmpty
                                ? 'No other notes yet — type a name above to create & link one!'
                                : 'No matching note — click "Create & Link" above!',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.hintColor,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final view = filtered[index];
                          final iconText = view.icon.value.isNotEmpty
                              ? view.icon.value
                              : '📄';
                          return ListTile(
                            dense: true,
                            leading: Text(
                              iconText,
                              style: const TextStyle(fontSize: 16),
                            ),
                            title: Text(
                              view.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(
                              Icons.north_east_rounded,
                              size: 16,
                            ),
                            onTap: () => Navigator.of(context).pop(view),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
