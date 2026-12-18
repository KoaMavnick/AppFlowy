import 'dart:io';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_blocks.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_recorder_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/video/video_block_component.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMediaBackendAdapter implements NotelyMediaBackendAdapter {
  bool audioStarted = false;
  bool audioPaused = false;
  bool audioStopped = false;
  bool played = false;
  bool playbackStopped = false;
  bool videoStarted = false;
  bool videoStopped = false;
  double fakeLevel = 0.72;
  String? errorToThrow;
  String lastAudioPath = '';
  String lastVideoPath = '';

  @override
  Future<String> startAudio(String targetPath) async {
    if (errorToThrow != null) {
      throw MediaCaptureException(errorToThrow!);
    }
    audioStarted = true;
    lastAudioPath = targetPath;
    File(targetPath).writeAsBytesSync(List<int>.filled(64, 1));
    return targetPath;
  }

  @override
  Future<void> pauseAudio() async {
    audioPaused = true;
  }

  @override
  Future<void> resumeAudio() async {
    audioPaused = false;
  }

  @override
  Future<double> pollLevel() async => fakeLevel;

  @override
  Future<String?> stopAudio() async {
    audioStopped = true;
    return lastAudioPath;
  }

  @override
  Future<void> playAudio(String path) async {
    played = true;
  }

  @override
  Future<void> stopPlayback() async {
    playbackStopped = true;
  }

  @override
  Future<String> startVideo(String targetPath) async {
    if (errorToThrow != null) {
      throw MediaCaptureException(errorToThrow!);
    }
    videoStarted = true;
    lastVideoPath = targetPath;
    File(targetPath).writeAsBytesSync(List<int>.filled(64, 2));
    return targetPath;
  }

  @override
  Future<String?> stopVideo() async {
    videoStopped = true;
    return lastVideoPath;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeMediaBackendAdapter fakeBackend;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferences.getInstance();
    NotelyCloudExtrasSync.instance.stop();
    fakeBackend = _FakeMediaBackendAdapter();
    NotelyMediaRecorderService.instance.resetForTest();
    NotelyMediaRecorderService.instance.setBackendOverride(fakeBackend);
  });

  tearDown(() async {
    NotelyMediaRecorderService.instance.resetForTest();
    NotelyCloudExtrasSync.instance.stop();
  });

  testWidgets('AudioBlock records with pause/resume, saves file, and plays',
      (tester) async {
    final node = audioBlockNode(title: 'Field Note');
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Provider<EditorState>.value(
            value: editorState,
            child: AudioBlockWidget(node: node),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Record audio'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(fakeBackend.audioStarted, isTrue);
    expect(find.textContaining('Recording 00:00'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause recording'));
    await tester.pump();
    expect(fakeBackend.audioPaused, isTrue);
    expect(find.textContaining('Recording paused'), findsOneWidget);

    await tester.tap(find.byTooltip('Resume recording'));
    await tester.pump();
    expect(fakeBackend.audioPaused, isFalse);

    await tester.tap(find.byTooltip('Stop & save recording'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(fakeBackend.audioStopped, isTrue);
    final savedUrl = node.attributes[AudioBlockKeys.url] as String? ?? '';
    expect(savedUrl, isNotEmpty);
    expect(find.text(savedUrl), findsOneWidget);

    await tester.tap(find.byTooltip('Play audio'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(fakeBackend.played, isTrue);

    await tester.tap(find.byTooltip('Stop playback'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(fakeBackend.playbackStopped, isTrue);
    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  test('Interruption mid-recording preserves partial file in local manifest',
      () async {
    final path = await NotelyMediaRecorderService.instance.startAudioRecording();
    expect(File(path).existsSync(), isTrue);

    final stoppedPath = await NotelyMediaRecorderService.instance
        .stopAudioRecording(interrupted: true);
    expect(stoppedPath, path);

    final manifest = await NotelyMediaRecorderService.instance.loadManifest();
    expect(manifest, isNotEmpty);
    expect(manifest.first['path'], path);
    expect(manifest.first['kind'], 'audio');
    expect(manifest.first['partial'], isTrue);
  });

  testWidgets('NotelyRecordMicHeaderButton inserts auto-record audio block',
      (tester) async {
    final view = ViewPB(id: 'doc-mic-1', name: 'Mic Doc');
    final editorState = EditorState.blank();
    NotelyActiveEditorRegistry.register(view.id, editorState);
    addTearDown(() {
      NotelyActiveEditorRegistry.unregister(view.id, editorState);
      editorState.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotelyRecordMicHeaderButton(view: view),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(NotelyRecordMicHeaderButton));
    await tester.pump(const Duration(milliseconds: 100));

    final nodes = editorState.document.root.children;
    final inserted = nodes.where((n) => n.type == AudioBlockKeys.type).toList();
    expect(inserted, hasLength(1));
    expect(inserted.first.attributes[AudioBlockKeys.autoRecord], isTrue);
  });

  test('AI transcription uses user BYOK endpoint and fails gracefully offline',
      () async {
    final tmp = await Directory.systemTemp.createTemp('notely_audio_tx_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final audioFile = File('${tmp.path}/clip.wav')..writeAsBytesSync([1, 2, 3]);

    // Without AI key configured -> helpful error, no crash
    final missingRes = await NotelyMediaRecorderService.instance
        .transcribeMediaFile(audioFile.path);
    expect(missingRes.ok, isFalse);
    expect(missingRes.error, contains('Settings'));

    // With OpenAI-compatible config -> posts file and returns transcript
    await NotelyAIByokService.instance.saveConfig(
      const NotelyAIConfig(
        baseUrl: 'https://api.example.test/v1',
      ),
    );
    await NotelyAIByokService.instance.saveApiKey('sk-test-token');

    final mockClient = MockClient.streaming((request, _) async {
      expect(request.url.toString(), 'https://api.example.test/v1/audio/transcriptions');
      expect(request.headers['Authorization'], 'Bearer sk-test-token');
      return http.StreamedResponse(
        Stream.value('{"text": "Hello Notely audio transcript"}'.codeUnits),
        200,
      );
    });

    final okRes = await NotelyMediaRecorderService.instance.transcribeMediaFile(
      audioFile.path,
      clientOverride: mockClient,
    );
    expect(okRes.ok, isTrue);
    expect(okRes.text, 'Hello Notely audio transcript');
  });

  testWidgets('VideoBlock records, handles missing camera errors, and cleans up',
      (tester) async {
    final node = videoBlockNode(title: 'Scene Cam');
    final editorState = EditorState(
      document: Document.blank()..insert([0], [node]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Provider<EditorState>.value(
            value: editorState,
            child: NotelyVideoBlockWidget(node: node),
          ),
        ),
      ),
    );
    await tester.pump();

    // Missing camera / permission error shows clear error message
    fakeBackend.errorToThrow = 'No webcam (/dev/video*) detected on this device.';
    await tester.tap(find.byTooltip('Record video'));
    await tester.pump();
    expect(
      find.text('No webcam (/dev/video*) detected on this device.'),
      findsOneWidget,
    );

    // Clear error and record successfully
    fakeBackend.errorToThrow = null;
    await tester.tap(find.byTooltip('Record video'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(fakeBackend.videoStarted, isTrue);
    expect(find.textContaining('Recording video'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop & save video'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(fakeBackend.videoStopped, isTrue);
    expect(
      node.attributes[VideoBlockKeys.url] as String? ?? '',
      isNotEmpty,
    );
    NotelyCloudExtrasSync.instance.stop();
    editorState.dispose();
  });

  test('Video interruption preserves partial video file in local manifest',
      () async {
    final path = await NotelyMediaRecorderService.instance.startOrCaptureVideo();
    expect(File(path).existsSync(), isTrue);

    final stoppedPath = await NotelyMediaRecorderService.instance
        .stopVideoRecording(interrupted: true);
    expect(stoppedPath, path);

    final manifest = await NotelyMediaRecorderService.instance.loadManifest();
    expect(manifest.first['path'], path);
    expect(manifest.first['kind'], 'video');
    expect(manifest.first['partial'], isTrue);
  });
}
