import 'dart:async';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/inline_math_equation/inline_math_equation.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_recorder_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/video/video_block_component.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

// ---------------------------------------------------------------------------
// 1. Audio Block (/audio & /record audio) — Record, upload audio, URL, play
// ---------------------------------------------------------------------------
class AudioBlockKeys {
  const AudioBlockKeys._();

  static const String type = 'notely_audio';
  static const String url = 'url';
  static const String title = 'title';
  static const String autoRecord = 'auto_record';
  static const String transcript = 'transcript';
  static const String partial = 'partial';
}

Node audioBlockNode({
  String url = '',
  String title = 'Audio Clip',
  bool autoRecord = false,
  String transcript = '',
  bool partial = false,
}) =>
    Node(
      type: AudioBlockKeys.type,
      attributes: {
        AudioBlockKeys.url: url,
        AudioBlockKeys.title: title,
        if (autoRecord) AudioBlockKeys.autoRecord: true,
        if (transcript.isNotEmpty) AudioBlockKeys.transcript: transcript,
        if (partial) AudioBlockKeys.partial: true,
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
  keywords: const ['audio', 'sound', 'voice', 'podcast', 'mp3'],
  nodeBuilder: (_, __) => audioBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

final SelectionMenuItem recordAudioSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Record Audio',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.mic_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const [
    'record',
    'record audio',
    'mic',
    'microphone',
    'voice memo',
    'dictation',
  ],
  nodeBuilder: (_, __) => audioBlockNode(
    title: 'Voice Recording',
    autoRecord: true,
  ),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

/// Header mic button for quick in-page audio recording without opening "/" menu.
class NotelyRecordMicHeaderButton extends StatelessWidget {
  const NotelyRecordMicHeaderButton({
    super.key,
    required this.view,
  });

  final ViewPB view;

  Future<void> _insertAudioRecorder(BuildContext context) async {
    final editor = NotelyActiveEditorRegistry.get(view.id);
    if (editor == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Open the document editor first to insert audio.'),
          ),
        );
      }
      return;
    }
    final newNode = audioBlockNode(
      title: 'Voice Recording',
      autoRecord: true,
    );
    final sel = editor.selection;
    final txn = editor.transaction;
    if (sel != null) {
      final path = sel.start.path;
      final current = editor.getNodeAtPath(path);
      if (current != null &&
          current.type == ParagraphBlockKeys.type &&
          (current.delta?.isEmpty ?? true)) {
        txn.insertNode(path, newNode);
        txn.deleteNode(current);
      } else {
        txn.insertNode(path.next, newNode);
      }
    } else {
      final root = editor.document.root;
      txn.insertNode([root.children.length], newNode);
    }
    await editor.apply(txn);
  }

  @override
  Widget build(BuildContext context) {
    return FlowyTooltip(
      message: 'Record audio into page',
      child: FlowyIconButton(
        width: 28,
        height: 28,
        icon: Icon(
          Icons.mic_none_rounded,
          size: 16,
          color: Theme.of(context).iconTheme.color,
        ),
        onPressed: () => _insertAudioRecorder(context),
      ),
    );
  }
}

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

class _AudioBlockWidgetState extends State<AudioBlockWidget>
    with WidgetsBindingObserver {
  late EditorState _editorState;
  bool _playing = false;
  bool _recording = false;
  bool _paused = false;
  bool _transcribing = false;
  bool _aiTranscriptionAvailable = false;
  double _progress = 0.0;
  double _level = 0.0;
  int _elapsedSeconds = 0;
  String? _error;
  Timer? _tick;
  Timer? _levelTimer;
  Timer? _durationTimer;

  String get _url => widget.node.attributes[AudioBlockKeys.url] as String? ?? '';
  String get _title =>
      widget.node.attributes[AudioBlockKeys.title] as String? ?? 'Audio Clip';
  String get _transcript =>
      widget.node.attributes[AudioBlockKeys.transcript] as String? ?? '';
  bool get _isPartial =>
      widget.node.attributes[AudioBlockKeys.partial] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAiAvailability();
    final shouldAuto =
        widget.node.attributes[AudioBlockKeys.autoRecord] == true &&
            _url.isEmpty;
    if (shouldAuto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _clearAutoRecordFlag();
        _startRecording();
      });
    }
  }

  Future<void> _checkAiAvailability() async {
    final available =
        await NotelyMediaRecorderService.instance.hasAiTranscriptionConfigured();
    if (mounted) {
      setState(() => _aiTranscriptionAvailable = available);
    }
  }

  Future<void> _clearAutoRecordFlag() async {
    if (widget.node.attributes[AudioBlockKeys.autoRecord] != true) return;
    final txn = _editorState.transaction
      ..updateNode(widget.node, {AudioBlockKeys.autoRecord: null});
    await _editorState.apply(txn);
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        _recording) {
      _finishRecording(interrupted: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _levelTimer?.cancel();
    _durationTimer?.cancel();
    if (_recording) {
      // Preserve any buffered audio cleanly if block/page closes mid-recording.
      unawaited(
        NotelyMediaRecorderService.instance.stopAudioRecording(
          interrupted: true,
        ),
      );
    }
    super.dispose();
  }

  Future<void> _updateAudio(
    String title,
    String url, {
    String? transcript,
    bool? partial,
  }) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        AudioBlockKeys.title: title,
        AudioBlockKeys.url: url,
        AudioBlockKeys.autoRecord: null,
        if (transcript != null) AudioBlockKeys.transcript: transcript,
        if (partial != null) AudioBlockKeys.partial: partial ? true : null,
      });
    await _editorState.apply(txn);
  }

  Future<void> _startRecording() async {
    if (_recording) return;
    if (_playing) {
      await _stopPlayback();
    }
    setState(() {
      _error = null;
      _level = 0.0;
      _elapsedSeconds = 0;
    });
    try {
      await NotelyMediaRecorderService.instance.startAudioRecording();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _paused = false;
      });
      _levelTimer?.cancel();
      _levelTimer = Timer.periodic(const Duration(milliseconds: 140), (_) async {
        if (!mounted || !_recording || _paused) return;
        final lvl = await NotelyMediaRecorderService.instance.pollAudioLevel();
        if (mounted) {
          setState(() => _level = lvl);
        }
      });
      _durationTimer?.cancel();
      _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording || _paused) return;
        setState(() => _elapsedSeconds++);
      });
    } on MediaCaptureException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Audio recording failed: $e');
      }
    }
  }

  Future<void> _togglePauseRecording() async {
    if (!_recording) return;
    try {
      if (_paused) {
        await NotelyMediaRecorderService.instance.resumeAudioRecording();
        if (mounted) setState(() => _paused = false);
      } else {
        await NotelyMediaRecorderService.instance.pauseAudioRecording();
        if (mounted) {
          setState(() {
            _paused = true;
            _level = 0.0;
          });
        }
      }
    } on MediaCaptureException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _finishRecording({bool interrupted = false}) async {
    _levelTimer?.cancel();
    _durationTimer?.cancel();
    final savedPath = await NotelyMediaRecorderService.instance
        .stopAudioRecording(interrupted: interrupted);
    if (!mounted) return;
    setState(() {
      _recording = false;
      _paused = false;
      _level = 0.0;
    });
    if (savedPath != null && savedPath.isNotEmpty) {
      final resolvedTitle =
          _title == 'Audio Clip' ? 'Voice Recording' : _title;
      await _updateAudio(
        resolvedTitle,
        savedPath,
        partial: interrupted,
      );
      await _checkAiAvailability();
    }
  }

  Future<void> _stopPlayback() async {
    _tick?.cancel();
    await NotelyMediaRecorderService.instance.stopAudioPlayback();
    if (mounted) {
      setState(() {
        _playing = false;
        _progress = 0.0;
      });
    }
  }

  Future<void> _togglePlayback() async {
    if (_url.startsWith('http')) {
      await afLaunchUrlString(_url);
      return;
    }
    if (_playing) {
      await _stopPlayback();
      return;
    }
    try {
      await NotelyMediaRecorderService.instance.playLocalAudio(_url);
      if (!mounted) return;
      setState(() {
        _playing = true;
        _error = null;
      });
      _tick?.cancel();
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
    } on MediaCaptureException catch (e) {
      if (mounted) {
        setState(() {
          _playing = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _runTranscription() async {
    if (_url.isEmpty || _url.startsWith('http') || _transcribing) return;
    setState(() {
      _transcribing = true;
      _error = null;
    });
    final res =
        await NotelyMediaRecorderService.instance.transcribeMediaFile(_url);
    if (!mounted) return;
    setState(() => _transcribing = false);
    if (res.ok) {
      await _updateAudio(
        _title,
        _url,
        transcript: res.text.isEmpty ? '(No speech detected)' : res.text,
      );
    } else {
      setState(() => _error = res.error ?? 'Transcription failed.');
    }
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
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
    final hasFile = _url.isNotEmpty;
    final isLocalFile = hasFile && !_url.startsWith('http');

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _recording ? theme.colorScheme.primary : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (_recording) ...[
                IconButton(
                  tooltip: _paused ? 'Resume recording' : 'Pause recording',
                  icon: Icon(
                    _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    size: 22,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: _togglePauseRecording,
                ),
                IconButton(
                  tooltip: 'Stop & save recording',
                  icon: Icon(
                    Icons.stop_circle_rounded,
                    size: 26,
                    color: theme.colorScheme.error,
                  ),
                  onPressed: _finishRecording,
                ),
              ] else ...[
                IconButton(
                  tooltip: hasFile
                      ? (_playing ? 'Stop playback' : 'Play audio')
                      : 'Choose file or URL',
                  icon: Icon(
                    _playing
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_filled,
                    size: 28,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: hasFile ? _togglePlayback : _configureAudio,
                ),
                IconButton(
                  tooltip: 'Record audio',
                  icon: Icon(
                    Icons.mic_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: _startRecording,
                ),
              ],
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _recording
                                ? (_paused
                                    ? 'Recording paused (${_formatDuration(_elapsedSeconds)})'
                                    : 'Recording ${_formatDuration(_elapsedSeconds)}')
                                : _title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (!_recording && _isPartial)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              'Partial save',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: _recording ? _level : _progress,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _recording
                          ? (_paused
                              ? 'Paused — press Resume or Stop to save'
                              : 'Capturing live microphone input...')
                          : (hasFile
                              ? _url
                              : 'Record with mic, upload audio, or paste URL'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              if (!_recording && isLocalFile && _aiTranscriptionAvailable)
                TextButton.icon(
                  onPressed: _transcribing ? null : _runTranscription,
                  icon: _transcribing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.subtitles_outlined, size: 16),
                  label: Text(_transcribing ? 'Transcribing...' : 'Transcribe'),
                ),
              if (!_recording)
                IconButton(
                  tooltip: 'Choose file / URL',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: _configureAudio,
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: theme.colorScheme.error.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(Icons.close, size: 15),
                    onPressed: () => setState(() => _error = null),
                  ),
                ],
              ),
            ),
          ],
          if (_transcript.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Transcript',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.hintColor,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Copy transcript',
                        icon: const Icon(Icons.copy_outlined, size: 15),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _transcript));
                        },
                      ),
                    ],
                  ),
                  Text(_transcript, style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
          ],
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
// 3. Video (/video & /record video) & Inline Equation (/inline math)
// ---------------------------------------------------------------------------
class NotelyVideoBlockKeys {
  const NotelyVideoBlockKeys._();

  static const String title = 'title';
  static const String autoRecord = 'auto_record';
  static const String transcript = 'transcript';
  static const String partial = 'partial';
}

Node videoBlockNode({
  String url = '',
  String title = 'Video Clip',
  bool autoRecord = false,
  String transcript = '',
  bool partial = false,
}) =>
    Node(
      type: VideoBlockKeys.type,
      attributes: {
        VideoBlockKeys.url: url,
        NotelyVideoBlockKeys.title: title,
        if (autoRecord) NotelyVideoBlockKeys.autoRecord: true,
        if (transcript.isNotEmpty) NotelyVideoBlockKeys.transcript: transcript,
        if (partial) NotelyVideoBlockKeys.partial: true,
      },
    );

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
  nodeBuilder: (_, __) => videoBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

final SelectionMenuItem recordVideoSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Record Video',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.videocam_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['record', 'record video', 'webcam', 'camera', 'video'],
  nodeBuilder: (_, __) => videoBlockNode(
    title: 'Video Recording',
    autoRecord: true,
  ),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class NotelyVideoBlockComponentBuilder extends BlockComponentBuilder {
  NotelyVideoBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return NotelyVideoBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class NotelyVideoBlockWidget extends BlockComponentStatefulWidget {
  const NotelyVideoBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<NotelyVideoBlockWidget> createState() => _NotelyVideoBlockWidgetState();
}

class _NotelyVideoBlockWidgetState extends State<NotelyVideoBlockWidget>
    with WidgetsBindingObserver {
  late EditorState _editorState;
  bool _recording = false;
  bool _transcribing = false;
  bool _aiTranscriptionAvailable = false;
  int _elapsedSeconds = 0;
  String? _error;
  Timer? _durationTimer;

  String get _url =>
      widget.node.attributes[VideoBlockKeys.url] as String? ?? '';
  String get _title =>
      widget.node.attributes[NotelyVideoBlockKeys.title] as String? ??
          'Video Clip';
  String get _transcript =>
      widget.node.attributes[NotelyVideoBlockKeys.transcript] as String? ?? '';
  bool get _isPartial =>
      widget.node.attributes[NotelyVideoBlockKeys.partial] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAiAvailability();
    final shouldAuto =
        widget.node.attributes[NotelyVideoBlockKeys.autoRecord] == true &&
            _url.isEmpty;
    if (shouldAuto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _clearAutoRecordFlag();
        _startOrCaptureVideo();
      });
    }
  }

  Future<void> _checkAiAvailability() async {
    final available =
        await NotelyMediaRecorderService.instance.hasAiTranscriptionConfigured();
    if (mounted) {
      setState(() => _aiTranscriptionAvailable = available);
    }
  }

  Future<void> _clearAutoRecordFlag() async {
    if (widget.node.attributes[NotelyVideoBlockKeys.autoRecord] != true) return;
    final txn = _editorState.transaction
      ..updateNode(widget.node, {NotelyVideoBlockKeys.autoRecord: null});
    await _editorState.apply(txn);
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        _recording) {
      _stopVideo(interrupted: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _durationTimer?.cancel();
    if (_recording) {
      unawaited(
        NotelyMediaRecorderService.instance.stopVideoRecording(
          interrupted: true,
        ),
      );
    }
    super.dispose();
  }

  Future<void> _updateVideo(
    String title,
    String url, {
    String? transcript,
    bool? partial,
  }) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        VideoBlockKeys.url: url,
        NotelyVideoBlockKeys.title: title,
        NotelyVideoBlockKeys.autoRecord: null,
        if (transcript != null) NotelyVideoBlockKeys.transcript: transcript,
        if (partial != null)
          NotelyVideoBlockKeys.partial: partial ? true : null,
      });
    await _editorState.apply(txn);
  }

  Future<void> _startOrCaptureVideo() async {
    if (_recording) return;
    setState(() {
      _error = null;
      _elapsedSeconds = 0;
    });
    try {
      final path =
          await NotelyMediaRecorderService.instance.startOrCaptureVideo();
      if (!mounted) return;
      if (NotelyMediaRecorderService.instance.isRecordingVideo) {
        // Streaming capture active (Linux webcam / mock backend) until Stop.
        setState(() => _recording = true);
        _durationTimer?.cancel();
        _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted || !_recording) return;
          setState(() => _elapsedSeconds++);
        });
      } else if (path.isNotEmpty) {
        // Synchronous capture (e.g. Android native camera intent result).
        final resolvedTitle =
            _title == 'Video Clip' ? 'Video Recording' : _title;
        await _updateVideo(resolvedTitle, path, partial: false);
        await _checkAiAvailability();
      }
    } on MediaCaptureException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Video capture failed: $e');
      }
    }
  }

  Future<void> _stopVideo({bool interrupted = false}) async {
    _durationTimer?.cancel();
    final savedPath = await NotelyMediaRecorderService.instance
        .stopVideoRecording(interrupted: interrupted);
    if (!mounted) return;
    setState(() => _recording = false);
    if (savedPath != null && savedPath.isNotEmpty) {
      final resolvedTitle =
          _title == 'Video Clip' ? 'Video Recording' : _title;
      await _updateVideo(resolvedTitle, savedPath, partial: interrupted);
      await _checkAiAvailability();
    }
  }

  Future<void> _configureVideo() async {
    final titleCtrl = TextEditingController(text: _title);
    final urlCtrl = TextEditingController(text: _url);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Configure Video'),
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
                      labelText: 'Video URL or local file path',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Upload video file',
                  icon: const Icon(Icons.folder_open),
                  onPressed: () async {
                    final picked = await getIt<FilePickerService>()
                        .pickFiles(type: FileType.video);
                    if (picked != null && picked.files.isNotEmpty) {
                      urlCtrl.text = picked.files.first.path ?? '';
                      if (titleCtrl.text == 'Video Clip') {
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
      await _updateVideo(titleCtrl.text.trim(), urlCtrl.text.trim());
    }
    titleCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<void> _runTranscription() async {
    if (_url.isEmpty || _url.startsWith('http') || _transcribing) return;
    setState(() {
      _transcribing = true;
      _error = null;
    });
    final res =
        await NotelyMediaRecorderService.instance.transcribeMediaFile(_url);
    if (!mounted) return;
    setState(() => _transcribing = false);
    if (res.ok) {
      await _updateVideo(
        _title,
        _url,
        transcript: res.text.isEmpty ? '(No speech detected)' : res.text,
      );
    } else {
      setState(() => _error = res.error ?? 'Transcription failed.');
    }
  }

  Future<void> _openVideo() async {
    if (_url.isEmpty) {
      await _configureVideo();
      return;
    }
    if (_url.startsWith('http')) {
      await afLaunchUrlString(_url);
      return;
    }
    await afLaunchUrlString(Uri.file(_url).toString());
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasFile = _url.isNotEmpty;
    final isLocalFile = hasFile && !_url.startsWith('http');

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _recording ? theme.colorScheme.primary : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (_recording)
                IconButton(
                  tooltip: 'Stop & save video',
                  icon: Icon(
                    Icons.stop_circle_rounded,
                    size: 28,
                    color: theme.colorScheme.error,
                  ),
                  onPressed: _stopVideo,
                )
              else ...[
                IconButton(
                  tooltip: hasFile ? 'Open video' : 'Choose video file or URL',
                  icon: Icon(
                    hasFile
                        ? Icons.play_circle_filled
                        : Icons.ondemand_video_rounded,
                    size: 28,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: _openVideo,
                ),
                IconButton(
                  tooltip: 'Record video',
                  icon: Icon(
                    Icons.videocam_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: _startOrCaptureVideo,
                ),
              ],
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _recording
                                ? 'Recording video (${_formatDuration(_elapsedSeconds)})'
                                : _title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (!_recording && _isPartial)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              'Partial save',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _recording
                          ? 'Capturing from camera/webcam (interrupt-safe MP4)...'
                          : (hasFile
                              ? _url
                              : 'Record with camera/webcam, upload video, or paste URL'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
              if (!_recording && isLocalFile && _aiTranscriptionAvailable)
                TextButton.icon(
                  onPressed: _transcribing ? null : _runTranscription,
                  icon: _transcribing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.subtitles_outlined, size: 16),
                  label: Text(_transcribing ? 'Transcribing...' : 'Transcribe'),
                ),
              if (!_recording)
                IconButton(
                  tooltip: 'Choose file / URL',
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  onPressed: _configureVideo,
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: theme.colorScheme.error.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(Icons.close, size: 15),
                    onPressed: () => setState(() => _error = null),
                  ),
                ],
              ),
            ),
          ],
          if (_transcript.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Transcript',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.hintColor,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Copy transcript',
                        icon: const Icon(Icons.copy_outlined, size: 15),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _transcript));
                        },
                      ),
                    ],
                  ),
                  Text(_transcript, style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
          ],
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
