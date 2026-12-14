import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class HtmlEmbedBlockKeys {
  const HtmlEmbedBlockKeys._();

  static const String type = 'notely_html_embed';
  static const String html = 'html';
}

/// Strictly strips `<script>`, `<iframe>`, `<object>`, `<embed>`, and inline
/// `on*=` event attributes / `javascript:` URIs so sandboxed HTML embeds
/// have zero script execution or access to app internals.
String sanitizeSandboxedHtml(String raw) {
  var safe = raw;
  safe = safe.replaceAll(
    RegExp(
      r'<\s*(script|iframe|object|embed|style)[^>]*>[\s\S]*?<\s*/\s*\1\s*>',
      caseSensitive: false,
    ),
    '',
  );
  safe = safe.replaceAll(
    RegExp(
      r'\son[a-z]+\s*=\s*("[^"]*"|\x27[^\x27]*\x27|[^\s>]+)',
      caseSensitive: false,
    ),
    '',
  );
  safe = safe.replaceAll(RegExp(r'javascript\s*:', caseSensitive: false), '');
  return safe.trim();
}

const String _defaultHtmlSource = '''<h2>Sandboxed HTML Preview</h2>
<p>Supports static headings, <b>bold</b>, <i>italic</i>, <code>code</code>, and lists with zero script access.</p>
<ul>
  <li>Offline-first static preview</li>
  <li>Toggle Source / Preview anytime</li>
</ul>''';

Node htmlEmbedBlockNode({String html = _defaultHtmlSource}) {
  return Node(
    type: HtmlEmbedBlockKeys.type,
    attributes: {HtmlEmbedBlockKeys.html: html},
  );
}

final SelectionMenuItem htmlEmbedSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'HTML Embed (Sandboxed)',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.html_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['html', 'embed', 'source', 'web', 'sandbox'],
  nodeBuilder: (_, __) => htmlEmbedBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class HtmlEmbedBlockComponentBuilder extends BlockComponentBuilder {
  HtmlEmbedBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return HtmlEmbedBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class HtmlEmbedBlockWidget extends BlockComponentStatefulWidget {
  const HtmlEmbedBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<HtmlEmbedBlockWidget> createState() => _HtmlEmbedBlockWidgetState();
}

class _HtmlEmbedBlockWidgetState extends State<HtmlEmbedBlockWidget> {
  late EditorState _editorState;
  late TextEditingController _ctrl;
  bool _showSource = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.node.attributes[HtmlEmbedBlockKeys.html] as String? ??
          _defaultHtmlSource,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save(String v) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {HtmlEmbedBlockKeys.html: v});
    await _editorState.apply(txn);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sanitized = sanitizeSandboxedHtml(_ctrl.text);

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                Icon(Icons.code, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                const Text(
                  'HTML Embed (Sandboxed Static Preview)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _showSource = !_showSource),
                  child: Text(_showSource ? 'Preview' : 'Edit HTML'),
                ),
              ],
            ),
          ),
          if (_showSource)
            Padding(
              padding: const EdgeInsets.all(10),
              child: TextField(
                controller: _ctrl,
                minLines: 5,
                maxLines: 14,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  setState(() {});
                  _save(v);
                },
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _renderStaticHtmlBlocks(sanitized, theme),
              ),
            ),
        ],
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }

  List<Widget> _renderStaticHtmlBlocks(String html, ThemeData theme) {
    final cleaned = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp('</(h1|h2|h3|p|li|blockquote|div)>', caseSensitive: false),
          '\n',
        );
    final lines = cleaned.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) {
      return [
        Text('(Empty HTML block)', style: TextStyle(color: theme.hintColor)),
      ];
    }

    String stripTags(String s) =>
        s.replaceAll(RegExp('<[^>]+>'), '').replaceAll('&nbsp;', ' ').trim();

    return [
      for (final rawLine in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: rawLine.toLowerCase().contains('<h1')
              ? Text(
                  stripTags(rawLine),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                )
              : rawLine.toLowerCase().contains('<h2')
                  ? Text(
                      stripTags(rawLine),
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : rawLine.toLowerCase().contains('<h3')
                      ? Text(
                          stripTags(rawLine),
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      : rawLine.toLowerCase().contains('<li')
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('• '),
                                Expanded(child: Text(stripTags(rawLine))),
                              ],
                            )
                          : Text(stripTags(rawLine)),
        ),
    ];
  }
}
