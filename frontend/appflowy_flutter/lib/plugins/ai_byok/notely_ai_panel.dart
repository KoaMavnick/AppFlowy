import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Sparkle/star trigger button placed in the document editor header bar.
/// Opens [NotelyAIAssistantDrawer] where nothing is ever transmitted until
/// the user inspects the exact context preview and explicitly presses Send.
class NotelyAIHeaderButton extends StatelessWidget {
  const NotelyAIHeaderButton({
    super.key,
    required this.view,
  });

  final ViewPB view;

  @override
  Widget build(BuildContext context) {
    return FlowyTooltip(
      message: 'Notely AI Assistant (BYOK)',
      child: FlowyIconButton(
        width: 28,
        height: 28,
        icon: Icon(
          Icons.auto_awesome_rounded,
          size: 16,
          color: Theme.of(context).colorScheme.primary,
        ),
        onPressed: () {
          showGeneralDialog(
            context: context,
            barrierDismissible: true,
            barrierLabel: 'Close AI panel',
            barrierColor: Colors.black26,
            pageBuilder: (_, __, ___) => Align(
              alignment: Alignment.centerRight,
              child: Material(
                elevation: 16,
                child: SizedBox(
                  width: 420,
                  height: double.infinity,
                  child: NotelyAIAssistantPanel(view: view),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class NotelyAIAssistantPanel extends StatefulWidget {
  const NotelyAIAssistantPanel({
    super.key,
    required this.view,
  });

  final ViewPB view;

  @override
  State<NotelyAIAssistantPanel> createState() => _NotelyAIAssistantPanelState();
}

class _NotelyAIAssistantPanelState extends State<NotelyAIAssistantPanel> {
  final TextEditingController _promptCtrl = TextEditingController();
  List<ViewPB> _allViews = const [];
  final Set<String> _attachedViewIds = {};
  bool _includeSelectionOnly = false;
  bool _showExactPayloadPreview = true;
  bool _sending = false;
  String _contextPreview = '';
  String _responseText = '';
  String? _error;
  NotelyAIConfig _config = const NotelyAIConfig();
  bool _hasKey = false;

  @override
  void initState() {
    super.initState();
    _attachedViewIds.add(widget.view.id);
    _init();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final cfg = await NotelyAIByokService.instance.loadConfig();
    final key = await NotelyAIByokService.instance.loadApiKey();
    final views = await ViewBackendService.getAllViews()
        .then((r) => r.fold((s) => s.items, (_) => <ViewPB>[]));
    if (!mounted) return;
    setState(() {
      _config = cfg;
      _hasKey = (key ?? '').trim().isNotEmpty;
      _allViews = views
          .where((v) => v.layout == ViewLayoutPB.Document)
          .take(30)
          .toList();
    });
    await _rebuildContextPreview();
  }

  Future<void> _rebuildContextPreview() async {
    final buf = StringBuffer();
    for (final id in _attachedViewIds) {
      if (NotelyActiveEditorRegistry.isPageEncryptedAndLocked(id)) {
        continue;
      }
      if (id == widget.view.id) {
        final editor = NotelyActiveEditorRegistry.get(id);
        if (editor != null) {
          final sel = NotelyActiveEditorRegistry.extractSelectedText(editor);
          if (_includeSelectionOnly && sel.isNotEmpty) {
            buf.writeln('=== ${widget.view.name} (Selection) ===');
            buf.writeln(sel);
          } else {
            final full = NotelyActiveEditorRegistry.extractDocumentText(editor);
            buf.writeln('=== ${widget.view.name} ===');
            buf.writeln(full);
          }
          continue;
        }
      }

      final docRes = await DocumentService().openDocument(documentId: id);
      docRes.fold(
        (docData) {
          final doc = docData.toDocument();
          if (doc != null) {
            final viewName = _allViews
                    .cast<ViewPB?>()
                    .firstWhere((v) => v?.id == id, orElse: () => null)
                    ?.name ??
                id;
            buf.writeln('=== $viewName ===');
            for (final n in doc.root.children) {
              final line = n.delta?.toPlainText().trim() ?? '';
              if (line.isNotEmpty) buf.writeln(line);
            }
          }
        },
        (_) {},
      );
    }

    if (mounted) {
      setState(() => _contextPreview = buf.toString().trim());
    }
  }

  Future<void> _runPrompt(String presetOrCustom, [String? systemOverride]) async {
    final q = presetOrCustom.trim();
    if (q.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final answer = await NotelyAIByokService.instance.sendPrompt(
        systemPrompt: systemOverride ??
            'You are a concise, helpful writing & research assistant inside Notely.',
        userPrompt: q,
        contextText: _contextPreview,
      );
      if (!mounted) return;
      setState(() {
        _responseText = answer;
        _sending = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _sending = false;
      });
    }
  }

  Future<void> _insertResponseIntoCurrentPage() async {
    final editor = NotelyActiveEditorRegistry.get(widget.view.id);
    if (editor == null || _responseText.trim().isEmpty) return;
    final sel = editor.selection;
    final path = sel?.end.path ?? [editor.document.root.children.length];
    final insertNodes = _responseText
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .map((l) => paragraphNode(text: l))
        .toList();
    if (insertNodes.isEmpty) return;
    final txn = editor.transaction..insertNodes(path, insertNodes);
    await editor.apply(txn);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inserted AI response into page.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLocked =
        NotelyActiveEditorRegistry.isPageEncryptedAndLocked(widget.view.id);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Notely AI (BYOK)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.4),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_config.provider.label} · ${_config.model}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                    ),
                  ),
                  Text(
                    _hasKey ? 'Key ready' : 'No key set',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _hasKey
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (isLocked)
              Container(
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: theme.colorScheme.error),
                ),
                child: const Text(
                  'Current page is encrypted & locked — excluded from AI context.',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: const Text('Summarize', style: TextStyle(fontSize: 11.5)),
                  onPressed: _sending
                      ? null
                      : () => _runPrompt('Summarize the provided content concisely in bullet points.'),
                ),
                ActionChip(
                  label: const Text('Rewrite clearly', style: TextStyle(fontSize: 11.5)),
                  onPressed: _sending
                      ? null
                      : () => _runPrompt('Rewrite the provided content to be clearer and tighter while keeping meaning.'),
                ),
                ActionChip(
                  label: const Text('Continue writing', style: TextStyle(fontSize: 11.5)),
                  onPressed: _sending
                      ? null
                      : () => _runPrompt('Continue writing cleanly from where the text leaves off, matching voice and tone.'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Attached Pages Context (explicit opt-in)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(
                    () => _showExactPayloadPreview = !_showExactPayloadPreview,
                  ),
                  child: Text(
                    _showExactPayloadPreview ? 'Hide preview' : 'Show preview',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Prefer current selection only (when text is highlighted)',
                style: TextStyle(fontSize: 11.5),
              ),
              value: _includeSelectionOnly,
              onChanged: (v) async {
                setState(() => _includeSelectionOnly = v ?? false);
                await _rebuildContextPreview();
              },
            ),
            if (_allViews.isNotEmpty)
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: _allViews.map((v) {
                    final locked =
                        NotelyActiveEditorRegistry.isPageEncryptedAndLocked(v.id);
                    final selected = !locked && _attachedViewIds.contains(v.id);
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(
                          locked
                              ? '🔒 ${v.name}'
                              : (v.name.isEmpty ? 'Untitled' : v.name),
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: selected,
                        onSelected: locked
                            ? null
                            : (on) async {
                                setState(() {
                                  if (on) {
                                    _attachedViewIds.add(v.id);
                                  } else {
                                    _attachedViewIds.remove(v.id);
                                  }
                                });
                                await _rebuildContextPreview();
                              },
                      ),
                    );
                  }).toList(),
                ),
              ),
            if (_showExactPayloadPreview) ...[
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 110),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.45),
                  ),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _contextPreview.isEmpty
                        ? '(No page text will be sent — only your prompt.)'
                        : 'Exact text sent (${_contextPreview.length} chars):\n$_contextPreview',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: theme.hintColor,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptCtrl,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Ask about attached pages...',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _runPrompt(_promptCtrl.text),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _sending ? null : () => _runPrompt(_promptCtrl.text),
                  child: _sending
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.35),
                  ),
                ),
                child: _error != null
                    ? SelectableText(
                        _error!,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.error,
                        ),
                      )
                    : SingleChildScrollView(
                        child: SelectableText(
                          _responseText.isEmpty
                              ? 'Nothing is sent automatically. Select context above and click Send or a quick action.'
                              : _responseText,
                          style: TextStyle(
                            fontSize: 13,
                            color: _responseText.isEmpty
                                ? theme.hintColor
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
              ),
            ),
            if (_responseText.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _responseText));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('Copy'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.tonalIcon(
                    onPressed: _insertResponseIntoCurrentPage,
                    icon: const Icon(Icons.add_to_photos_outlined, size: 15),
                    label: const Text('Insert into page'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
