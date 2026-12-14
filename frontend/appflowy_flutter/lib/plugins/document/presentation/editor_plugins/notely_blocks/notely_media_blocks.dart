import 'dart:async';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/inline_math_equation/inline_math_equation.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/video/video_block_component.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// ---------------------------------------------------------------------------
// 1. Audio Block (/audio) — Upload local audio, URL, or voice memo marker
// ---------------------------------------------------------------------------
class AudioBlockKeys {
  const AudioBlockKeys._();

  static const String type = 'notely_audio';
  static const String url = 'url';
  static const String title = 'title';
}

Node audioBlockNode({String url = '', String title = 'Audio Clip'}) => Node(
      type: AudioBlockKeys.type,
      attributes: {
        AudioBlockKeys.url: url,
        AudioBlockKeys.title: title,
      },
    );

final SelectionMenuItem audioBlockSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Audio',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.audiotrack_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['audio', 'sound', 'voice', 'podcast', 'mp3', 'record'],
  nodeBuilder: (_, __) => audioBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class AudioBlockComponentBuilder extends BlockComponentBuilder {
  AudioBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return AudioBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class AudioBlockWidget extends BlockComponentStatefulWidget {
  const AudioBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<AudioBlockWidget> createState() => _AudioBlockWidgetState();
}

class _AudioBlockWidgetState extends State<AudioBlockWidget> {
  late EditorState _editorState;
  bool _playing = false;
  double _progress = 0.0;
  Timer? _tick;

  String get _url => widget.node.attributes[AudioBlockKeys.url] as String? ?? '';
  String get _title =>
      widget.node.attributes[AudioBlockKeys.title] as String? ?? 'Audio Clip';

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
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _updateAudio(String title, String url) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        AudioBlockKeys.title: title,
        AudioBlockKeys.url: url,
      });
    await _editorState.apply(txn);
  }

  void _togglePlayback() {
    if (_url.startsWith('http')) {
      afLaunchUrlString(_url);
      return;
    }
    setState(() => _playing = !_playing);
    _tick?.cancel();
    if (_playing) {
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        setState(() {
          _progress += 0.02;
          if (_progress >= 1.0) {
            _progress = 0.0;
            _playing = false;
            _tick?.cancel();
          }
        });
      });
    }
  }

  Future<void> _configureAudio() async {
    final titleCtrl = TextEditingController(text: _title);
    final urlCtrl = TextEditingController(text: _url);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configure Audio'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Audio URL or local path',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Upload audio file',
                  icon: const Icon(Icons.folder_open),
                  onPressed: () async {
                    final picked = await getIt<FilePickerService>()
                        .pickFiles(type: FileType.audio);
                    if (picked != null && picked.files.isNotEmpty) {
                      urlCtrl.text = picked.files.first.path ?? '';
                      if (titleCtrl.text == 'Audio Clip') {
                        titleCtrl.text = picked.files.first.name;
                      }
                    }
                  },
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _updateAudio(titleCtrl.text.trim(), urlCtrl.text.trim());
    }
    titleCtrl.dispose();
    urlCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              _playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
              size: 30,
              color: theme.colorScheme.primary,
            ),
            onPressed: _url.isEmpty ? _configureAudio : _togglePlayback,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 4),
                Text(
                  _url.isEmpty ? 'Click to upload audio or paste URL' : _url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: theme.hintColor),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Choose file / URL',
            icon: const Icon(Icons.edit_outlined, size: 17),
            onPressed: _configureAudio,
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
}

// ---------------------------------------------------------------------------
// 2. Web Bookmark Block (/bookmark)
// ---------------------------------------------------------------------------
class WebBookmarkBlockKeys {
  const WebBookmarkBlockKeys._();

  static const String type = 'notely_web_bookmark';
  static const String url = 'url';
  static const String title = 'title';
  static const String description = 'description';
}

Node webBookmarkBlockNode({
  String url = 'https://github.com/KoaMavnick/AppFlowy',
  String title = 'Web Bookmark',
  String description = 'Click edit to set URL, title, and description.',
}) =>
    Node(
      type: WebBookmarkBlockKeys.type,
      attributes: {
        WebBookmarkBlockKeys.url: url,
        WebBookmarkBlockKeys.title: title,
        WebBookmarkBlockKeys.description: description,
      },
    );

final SelectionMenuItem webBookmarkSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Web Bookmark',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.bookmark_outline_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['bookmark', 'link', 'url', 'web', 'preview'],
  nodeBuilder: (_, __) => webBookmarkBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class WebBookmarkBlockComponentBuilder extends BlockComponentBuilder {
  WebBookmarkBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return WebBookmarkBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class WebBookmarkBlockWidget extends BlockComponentStatefulWidget {
  const WebBookmarkBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<WebBookmarkBlockWidget> createState() => _WebBookmarkBlockWidgetState();
}

class _WebBookmarkBlockWidgetState extends State<WebBookmarkBlockWidget> {
  late EditorState _editorState;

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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url =
        widget.node.attributes[WebBookmarkBlockKeys.url] as String? ?? '';
    final title =
        widget.node.attributes[WebBookmarkBlockKeys.title] as String? ??
            'Web Bookmark';
    final desc =
        widget.node.attributes[WebBookmarkBlockKeys.description] as String? ??
            '';
    final host = Uri.tryParse(url)?.host ?? '';

    Widget child = InkWell(
      onTap: () {
        if (url.startsWith('http')) afLaunchUrlString(url);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      desc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: theme.hintColor),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Icon(
                        Icons.public,
                        size: 13,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          host.isNotEmpty ? '$host — $url' : url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit bookmark',
              icon: const Icon(Icons.edit_outlined, size: 17),
              onPressed: () async {
                final uCtrl = TextEditingController(text: url);
                final tCtrl = TextEditingController(text: title);
                final dCtrl = TextEditingController(text: desc);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Edit Web Bookmark'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: uCtrl,
                          decoration: const InputDecoration(labelText: 'URL'),
                        ),
                        TextField(
                          controller: tCtrl,
                          decoration: const InputDecoration(labelText: 'Title'),
                        ),
                        TextField(
                          controller: dCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Description'),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  final txn = _editorState.transaction
                    ..updateNode(widget.node, {
                      WebBookmarkBlockKeys.url: uCtrl.text.trim(),
                      WebBookmarkBlockKeys.title: tCtrl.text.trim(),
                      WebBookmarkBlockKeys.description: dCtrl.text.trim(),
                    });
                  await _editorState.apply(txn);
                }
                uCtrl.dispose();
                tCtrl.dispose();
                dCtrl.dispose();
              },
            ),
          ],
        ),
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
}

// ---------------------------------------------------------------------------
// 3. Video (/video) & Inline Equation (/inline math) Slash Commands
// ---------------------------------------------------------------------------
final SelectionMenuItem videoSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Video',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.ondemand_video_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['video', 'youtube', 'vimeo', 'mp4', 'embed'],
  nodeBuilder: (_, __) => Node(
    type: VideoBlockKeys.type,
    attributes: const {VideoBlockKeys.url: ''},
  ),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

final SelectionMenuItem inlineMathSlashMenuItem = SelectionMenuItem(
  getName: () => 'Inline Equation (LaTeX)',
  icon: (_, onSelected, style) => Icon(
    Icons.functions_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['inline', 'math', 'katex', 'latex', 'equation', 'formula'],
  handler: (editorState, _, __) {
    final sel = editorState.selection;
    if (sel == null) return;
    final node = editorState.getNodeAtPath(sel.start.path);
    if (node == null) return;
    final txn = editorState.transaction
      ..insertText(
        node,
        sel.startIndex,
        'E=mc^2',
        attributes: const {InlineMathEquationKeys.formula: 'E=mc^2'},
      );
    editorState.apply(txn);
  },
);
