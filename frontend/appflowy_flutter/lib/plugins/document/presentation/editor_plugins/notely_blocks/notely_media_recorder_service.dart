import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MediaCaptureException implements Exception {
  const MediaCaptureException(this.message);
  final String message;

  @override
  String toString() => message;
}

class NotelyTranscriptionResult {
  const NotelyTranscriptionResult({
    required this.ok,
    required this.text,
    this.error,
  });

  final bool ok;
  final String text;
  final String? error;
}

abstract class NotelyMediaBackendAdapter {
  Future<String> startAudio(String targetPath);
  Future<void> pauseAudio();
  Future<void> resumeAudio();
  Future<double> pollLevel();
  Future<String?> stopAudio();
  Future<void> playAudio(String path);
  Future<void> stopPlayback();
  Future<String> startVideo(String targetPath);
  Future<String?> stopVideo();
}

/// Cross-platform Audio & Video capture service (Linux desktop + Android) with
/// runtime permission handling, missing-hardware diagnostics, crash/interruption
/// partial-file preservation, local manifest tracking, and optional AI
/// transcription using the user's BYOK AI configuration.
class NotelyMediaRecorderService {
  NotelyMediaRecorderService._();

  static final NotelyMediaRecorderService instance =
      NotelyMediaRecorderService._();

  static const MethodChannel _channel =
      MethodChannel('io.notely.app/media_capture');
  static const String recordingsManifestKey = 'notely_recordings_manifest_v1';

  NotelyMediaBackendAdapter? _backendOverride;
  String? _activeAudioPath;
  String? _activeVideoPath;
  bool _isRecordingAudio = false;
  bool _isPausedAudio = false;
  bool _isRecordingVideo = false;
  Process? _linuxAudioProcess;
  Process? _linuxPlayProcess;
  Process? _linuxVideoProcess;
  int _linuxSampleTick = 0;

  @visibleForTesting
  void setBackendOverride(NotelyMediaBackendAdapter? adapter) {
    _backendOverride = adapter;
  }

  @visibleForTesting
  void resetForTest() {
    _backendOverride = null;
    _activeAudioPath = null;
    _activeVideoPath = null;
    _isRecordingAudio = false;
    _isPausedAudio = false;
    _isRecordingVideo = false;
  }

  bool get isRecordingAudio => _isRecordingAudio;
  bool get isPausedAudio => _isPausedAudio;
  bool get isRecordingVideo => _isRecordingVideo;
  String? get activeAudioPath => _activeAudioPath;
  String? get activeVideoPath => _activeVideoPath;

  Future<Directory> _recordingsDir() async {
    if (_backendOverride != null) {
      final dir = Directory(
        p.join(Directory.systemTemp.path, 'notely_recordings_test'),
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir;
    }
    Directory base;
    try {
      base = await getApplicationSupportDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final dir = Directory(p.join(base.path, 'notely_recordings'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _recordManifestEntry({
    required String path,
    required String kind,
    bool partial = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(recordingsManifestKey);
    final entries = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final e in (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()) {
          entries.add(e);
        }
      } catch (_) {}
    }
    entries.removeWhere((e) => e['path'] == path);
    entries.insert(0, {
      'path': path,
      'kind': kind,
      'partial': partial,
      'createdAtIso': DateTime.now().toIso8601String(),
    });
    await prefs.setString(
      recordingsManifestKey,
      jsonEncode(entries.take(200).toList()),
    );
    NotelyCloudExtrasSync.instance.notifyLocalChange();
  }

  Future<List<Map<String, dynamic>>> loadManifest() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(recordingsManifestKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _findLinuxBinary(List<String> candidates) async {
    for (final bin in candidates) {
      try {
        final res = await Process.run('which', [bin]);
        if (res.exitCode == 0 && (res.stdout as String).trim().isNotEmpty) {
          return bin;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<String> startAudioRecording() async {
    if (_isRecordingAudio) {
      throw const MediaCaptureException('Audio recording already in progress.');
    }
    final dir = await _recordingsDir();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ext = Platform.isAndroid ? 'm4a' : 'wav';
    final path = p.join(dir.path, 'aud_$ts.$ext');

    if (_backendOverride != null) {
      final saved = await _backendOverride!.startAudio(path);
      _activeAudioPath = saved;
      _isRecordingAudio = true;
      _isPausedAudio = false;
      return saved;
    }

    if (Platform.isAndroid) {
      try {
        final res = await _channel.invokeMethod<String>('startAudioRecording', {
          'filePath': path,
        });
        _activeAudioPath = res ?? path;
        _isRecordingAudio = true;
        _isPausedAudio = false;
        return _activeAudioPath!;
      } on PlatformException catch (e) {
        throw MediaCaptureException(
          e.message ?? 'Could not access microphone on Android.',
        );
      }
    }

    if (Platform.isLinux) {
      final bin = await _findLinuxBinary(['arecord', 'parecord', 'ffmpeg']);
      if (bin == null) {
        throw const MediaCaptureException(
          'No Linux audio recorder found. Install "alsa-utils" (arecord) or "ffmpeg".',
        );
      }
      final args = switch (bin) {
        'arecord' => ['-f', 'cd', '-t', 'wav', path],
        'parecord' => ['--file-format=wav', path],
        _ => ['-f', 'alsa', '-i', 'default', '-y', path],
      };
      try {
        _linuxAudioProcess = await Process.start(bin, args);
        _activeAudioPath = path;
        _isRecordingAudio = true;
        _isPausedAudio = false;
        _linuxSampleTick = 0;
        // Pre-register manifest entry right away so unexpected interruption
        // keeps a record of the partial file on disk.
        await _recordManifestEntry(path: path, kind: 'audio', partial: true);
        return path;
      } catch (e) {
        throw MediaCaptureException('Failed to start Linux audio capture: $e');
      }
    }

    throw MediaCaptureException(
      'Audio recording is not implemented on ${Platform.operatingSystem}.',
    );
  }

  Future<void> pauseAudioRecording() async {
    if (!_isRecordingAudio || _isPausedAudio) return;
    if (_backendOverride != null) {
      await _backendOverride!.pauseAudio();
      _isPausedAudio = true;
      return;
    }
    if (Platform.isAndroid) {
      await _channel.invokeMethod<bool>('pauseAudioRecording');
      _isPausedAudio = true;
      return;
    }
    if (Platform.isLinux && _linuxAudioProcess != null) {
      Process.killPid(_linuxAudioProcess!.pid, ProcessSignal.sigstop);
      _isPausedAudio = true;
    }
  }

  Future<void> resumeAudioRecording() async {
    if (!_isRecordingAudio || !_isPausedAudio) return;
    if (_backendOverride != null) {
      await _backendOverride!.resumeAudio();
      _isPausedAudio = false;
      return;
    }
    if (Platform.isAndroid) {
      await _channel.invokeMethod<bool>('resumeAudioRecording');
      _isPausedAudio = false;
      return;
    }
    if (Platform.isLinux && _linuxAudioProcess != null) {
      Process.killPid(_linuxAudioProcess!.pid, ProcessSignal.sigcont);
      _isPausedAudio = false;
    }
  }

  Future<double> pollAudioLevel() async {
    if (!_isRecordingAudio || _isPausedAudio) return 0.0;
    if (_backendOverride != null) {
      return (await _backendOverride!.pollLevel()).clamp(0.0, 1.0);
    }
    if (Platform.isAndroid) {
      try {
        final v = await _channel.invokeMethod<double>('getAudioAmplitude');
        return (v ?? 0.0).clamp(0.0, 1.0);
      } catch (_) {
        return 0.0;
      }
    }
    if (Platform.isLinux && _activeAudioPath != null) {
      // Sample recent PCM bytes appended to WAV to show genuine signal energy.
      _linuxSampleTick++;
      try {
        final f = File(_activeAudioPath!);
        if (await f.exists()) {
          final len = await f.length();
          if (len > 128) {
            final raf = await f.open();
            final tail = len > 256 ? len - 256 : 44;
            await raf.setPosition(tail);
            final bytes = await raf.read(200);
            await raf.close();
            if (bytes.length >= 4) {
              double sum = 0;
              for (int i = 0; i + 1 < bytes.length; i += 2) {
                var sample = bytes[i] | (bytes[i + 1] << 8);
                if (sample >= 32768) sample -= 65536;
                sum += sample.abs();
              }
              final norm = (sum / (bytes.length / 2)) / 12000.0;
              return norm.clamp(0.08, 1.0);
            }
          }
        }
      } catch (_) {}
      return 0.15 + 0.15 * ((math.sin(_linuxSampleTick * 0.6) + 1) * 0.5);
    }
    return 0.0;
  }

  Future<String?> stopAudioRecording({bool interrupted = false}) async {
    if (!_isRecordingAudio) return _activeAudioPath;
    final path = _activeAudioPath;
    String? finalPath = path;

    if (_backendOverride != null) {
      finalPath = await _backendOverride!.stopAudio() ?? path;
    } else if (Platform.isAndroid) {
      try {
        finalPath =
            await _channel.invokeMethod<String>('stopAudioRecording') ?? path;
      } catch (_) {
        finalPath = path;
      }
    } else if (Platform.isLinux && _linuxAudioProcess != null) {
      if (_isPausedAudio) {
        Process.killPid(_linuxAudioProcess!.pid, ProcessSignal.sigcont);
      }
      _linuxAudioProcess!.kill(ProcessSignal.sigint);
      try {
        await _linuxAudioProcess!.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {
        _linuxAudioProcess!.kill(ProcessSignal.sigkill);
      }
      _linuxAudioProcess = null;
    }

    _isRecordingAudio = false;
    _isPausedAudio = false;
    _activeAudioPath = null;

    if (finalPath != null && finalPath.isNotEmpty) {
      await _recordManifestEntry(
        path: finalPath,
        kind: 'audio',
        partial: interrupted,
      );
    }
    return finalPath;
  }

  Future<void> playLocalAudio(String filePath) async {
    if (_backendOverride != null) {
      await _backendOverride!.playAudio(filePath);
      return;
    }
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('playAudio', {'filePath': filePath});
      } on PlatformException catch (e) {
        throw MediaCaptureException(e.message ?? 'Cannot play audio file.');
      }
      return;
    }
    if (Platform.isLinux) {
      await stopAudioPlayback();
      final bin = await _findLinuxBinary(['ffplay', 'paplay', 'aplay']);
      if (bin == null) {
        throw const MediaCaptureException(
          'No Linux audio player found (install ffmpeg/ffplay, pulseaudio-utils, or alsa-utils).',
        );
      }
      final args = bin == 'ffplay'
          ? ['-nodisp', '-autoexit', '-loglevel', 'quiet', filePath]
          : [filePath];
      _linuxPlayProcess = await Process.start(bin, args);
    }
  }

  Future<void> stopAudioPlayback() async {
    if (_backendOverride != null) {
      await _backendOverride!.stopPlayback();
      return;
    }
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('stopAudioPlayback');
      } catch (_) {}
      return;
    }
    if (Platform.isLinux && _linuxPlayProcess != null) {
      _linuxPlayProcess!.kill();
      _linuxPlayProcess = null;
    }
  }

  /// Starts or captures video from webcam (Linux v4l2 `ffmpeg`) or Android camera.
  /// On Android, camera activity returns the saved file synchronously in [startVideoCapture].
  Future<String> startOrCaptureVideo() async {
    if (_isRecordingVideo) {
      throw const MediaCaptureException('Video recording already in progress.');
    }
    final dir = await _recordingsDir();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final path = p.join(dir.path, 'vid_$ts.mp4');

    if (_backendOverride != null) {
      final res = await _backendOverride!.startVideo(path);
      _activeVideoPath = res;
      _isRecordingVideo = true;
      return res;
    }

    if (Platform.isAndroid) {
      try {
        final capturedPath = await _channel.invokeMethod<String>(
          'captureVideo',
          {'filePath': path},
        );
        if (capturedPath == null || capturedPath.isEmpty) {
          throw const MediaCaptureException('Video capture was cancelled.');
        }
        await _recordManifestEntry(path: capturedPath, kind: 'video');
        return capturedPath;
      } on PlatformException catch (e) {
        throw MediaCaptureException(
          e.message ?? 'Camera unavailable or permission denied.',
        );
      }
    }

    if (Platform.isLinux) {
      final bin = await _findLinuxBinary(['ffmpeg']);
      if (bin == null) {
        throw const MediaCaptureException(
          'ffmpeg is required for Linux webcam recording. Install ffmpeg first.',
        );
      }
      final cam = _detectLinuxWebcamDevice();
      if (cam == null) {
        throw const MediaCaptureException(
          'No webcam (/dev/video*) detected on this Linux device.',
        );
      }
      try {
        // Fragmented MP4 ensures partial captures stay valid if interrupted.
        _linuxVideoProcess = await Process.start(bin, [
          '-f',
          'v4l2',
          '-i',
          cam,
          '-movflags',
          'frag_keyframe+empty_moov',
          '-pix_fmt',
          'yuv420p',
          '-y',
          path,
        ]);
        _activeVideoPath = path;
        _isRecordingVideo = true;
        await _recordManifestEntry(path: path, kind: 'video', partial: true);
        return path;
      } catch (e) {
        throw MediaCaptureException('Failed to start webcam capture: $e');
      }
    }

    throw MediaCaptureException(
      'Video capture is not supported on ${Platform.operatingSystem}.',
    );
  }

  String? _detectLinuxWebcamDevice() {
    try {
      final devDir = Directory('/dev');
      if (!devDir.existsSync()) return null;
      final cams = devDir
          .listSync()
          .whereType<FileSystemEntity>()
          .map((e) => e.path)
          .where((p) => RegExp(r'/dev/video\d+$').hasMatch(p))
          .toList()
        ..sort();
      return cams.isEmpty ? null : cams.first;
    } catch (_) {
      return null;
    }
  }

  Future<String?> stopVideoRecording({bool interrupted = false}) async {
    if (!_isRecordingVideo) return _activeVideoPath;
    final path = _activeVideoPath;
    String? finalPath = path;

    if (_backendOverride != null) {
      finalPath = await _backendOverride!.stopVideo() ?? path;
    } else if (Platform.isLinux && _linuxVideoProcess != null) {
      try {
        _linuxVideoProcess!.stdin.writeln('q');
      } catch (_) {}
      _linuxVideoProcess!.kill(ProcessSignal.sigint);
      try {
        await _linuxVideoProcess!.exitCode.timeout(const Duration(seconds: 4));
      } catch (_) {
        _linuxVideoProcess!.kill(ProcessSignal.sigkill);
      }
      _linuxVideoProcess = null;
    }

    _isRecordingVideo = false;
    _activeVideoPath = null;

    if (finalPath != null && finalPath.isNotEmpty) {
      await _recordManifestEntry(
        path: finalPath,
        kind: 'video',
        partial: interrupted,
      );
    }
    return finalPath;
  }

  Future<bool> hasAiTranscriptionConfigured() async {
    final key = await NotelyAIByokService.instance.loadApiKey();
    final cfg = await NotelyAIByokService.instance.loadConfig();
    return key != null &&
        key.trim().isNotEmpty &&
        cfg.provider != AIProviderKind.anthropicCompatible;
  }

  Future<NotelyTranscriptionResult> transcribeMediaFile(
    String filePath, {
    http.Client? clientOverride,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return const NotelyTranscriptionResult(
        ok: false,
        text: '',
        error: 'Recording file not found on disk.',
      );
    }
    final cfg = await NotelyAIByokService.instance.loadConfig();
    final key = await NotelyAIByokService.instance.loadApiKey();
    if (key == null || key.trim().isEmpty) {
      return const NotelyTranscriptionResult(
        ok: false,
        text: '',
        error: 'Configure an AI API key in Settings -> AI to transcribe.',
      );
    }
    if (cfg.provider == AIProviderKind.anthropicCompatible) {
      return const NotelyTranscriptionResult(
        ok: false,
        text: '',
        error:
            'Audio transcription requires an OpenAI-compatible endpoint (/audio/transcriptions).',
      );
    }

    final base = cfg.baseUrl.endsWith('/')
        ? cfg.baseUrl.substring(0, cfg.baseUrl.length - 1)
        : cfg.baseUrl;
    final endpoint = Uri.parse('$base/audio/transcriptions');

    final client = clientOverride ?? http.Client();
    try {
      final req = http.MultipartRequest('POST', endpoint)
        ..headers['Authorization'] = 'Bearer ${key.trim()}'
        ..fields['model'] = 'whisper-1'
        ..files.add(await http.MultipartFile.fromPath('file', filePath));
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 60));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final text = (decoded['text'] ?? '').toString().trim();
        return NotelyTranscriptionResult(ok: true, text: text);
      }
      return NotelyTranscriptionResult(
        ok: false,
        text: '',
        error: 'Transcription failed (HTTP ${streamed.statusCode}): $body',
      );
    } catch (e) {
      return NotelyTranscriptionResult(
        ok: false,
        text: '',
        error: 'Transcription request failed: $e',
      );
    } finally {
      if (clientOverride == null) {
        client.close();
      }
    }
  }
}
