import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:appflowy/plugins/storage_providers/media_storage_provider.dart';
import 'package:appflowy/shared/sync/hlc.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef MediaAuthTokenLoader = Future<String?> Function();
typedef MediaWifiCheck = Future<bool> Function();

/// Separate, content-hash deduplicated media/attachment transfer queue backed
/// by Firebase Storage REST v0 (with resumable uploads & on-demand downloads
/// for large files >5MB) or an injectable [MediaStorageProvider] for tests.
class MediaSyncQueue {
  MediaSyncQueue({
    required this.uid,
    this.bucket = FirebaseConfig.storageBucket,
    MediaAuthTokenLoader? authTokenLoader,
    MediaWifiCheck? isOnWifiOverride,
    MediaStorageProvider? storageProviderOverride,
    Directory? rootDirOverride,
    this.largeFileThresholdBytes = 5 * 1024 * 1024,
  })  : _authTokenLoader = authTokenLoader,
        _isOnWifiOverride = isOnWifiOverride,
        _storageProviderOverride = storageProviderOverride,
        _rootDirOverride = rootDirOverride;

  final String uid;
  final String bucket;
  final MediaAuthTokenLoader? _authTokenLoader;
  final MediaWifiCheck? _isOnWifiOverride;
  final MediaStorageProvider? _storageProviderOverride;
  final Directory? _rootDirOverride;
  final int largeFileThresholdBytes;
  final Random _jitter = Random();

  final ValueNotifier<List<SyncMediaTask>> tasksNotifier =
      ValueNotifier<List<SyncMediaTask>>(const []);

  final Map<String, SyncMediaTask> _tasks = {};
  final Set<String> _knownRemoteSha256 = {};
  bool _loaded = false;
  bool wifiOnly = false;

  List<SyncMediaTask> get tasks => _tasks.values.toList();
  int get pendingCount => _tasks.values
      .where((t) =>
          t.state == SyncMediaTransferState.pending ||
          t.state == SyncMediaTransferState.uploading ||
          t.state == SyncMediaTransferState.downloading ||
          t.state == SyncMediaTransferState.failed,
      )
      .length;

  Future<Directory> _baseDir() async {
    final root = _rootDirOverride ?? await getApplicationSupportDirectory();
    final safeUid = uid.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory(p.join(root.path, 'notely_sync_v2', safeUid, 'media'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _queueFile() async {
    final dir = await _baseDir();
    return File(p.join(dir.path, 'media_queue.json'));
  }

  Future<void> load() async {
    if (_loaded) return;
    final file = await _queueFile();
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final list = (decoded['tasks'] as List?) ?? const [];
          for (final item in list) {
            if (item is Map<String, dynamic>) {
              final task = SyncMediaTask.fromJson(item);
              if (task.mediaId.isNotEmpty) {
                _tasks[task.mediaId] = task;
              }
            }
          }
          final hashes = (decoded['knownHashes'] as List?) ?? const [];
          _knownRemoteSha256.addAll(hashes.map((e) => e.toString()));
        }
      } catch (_) {}
    }
    _loaded = true;
    _emit();
  }

  Future<void> _save() async {
    final file = await _queueFile();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'knownHashes': _knownRemoteSha256.toList(),
        'tasks': _tasks.values.map((t) => t.toJson()).toList(),
      }),
      flush: true,
    );
    await tmp.rename(file.path);
    _emit();
  }

  void _emit() {
    tasksNotifier.value = List.unmodifiable(_tasks.values);
  }

  String remotePathForHash(String sha256Hex, String ext) {
    final safeExt = ext.replaceAll(RegExp(r'[^a-zA-Z0-9\.]'), '');
    return 'users/$uid/media_blobs/$sha256Hex$safeExt';
  }

  /// Queues a local media/attachment file using SHA-256 content deduplication.
  /// If an identical content hash was already uploaded for this user, marks it
  /// completed immediately with zero duplicate upload bandwidth.
  Future<SyncMediaTask> enqueueUpload({
    required String mediaId,
    required File file,
    required String hlc,
    String mimeType = 'application/octet-stream',
  }) async {
    await load();
    final bytes = await file.readAsBytes();
    final hash = sha256.convert(bytes).toString();
    final ext = p.extension(file.path);
    final remotePath = remotePathForHash(hash, ext);

    final alreadyDeduplicated = _knownRemoteSha256.contains(hash) ||
        _tasks.values.any(
          (t) =>
              t.sha256 == hash && t.state == SyncMediaTransferState.completed,
        );

    final task = SyncMediaTask(
      mediaId: mediaId,
      sha256: hash,
      remotePath: remotePath,
      localPath: file.path,
      fileName: p.basename(file.path),
      mimeType: mimeType,
      byteSize: bytes.length,
      uploadedBytes: alreadyDeduplicated ? bytes.length : 0,
      state: alreadyDeduplicated
          ? SyncMediaTransferState.completed
          : SyncMediaTransferState.pending,
      hlc: hlc,
    );
    _tasks[mediaId] = task;
    await _save();
    return task;
  }

  /// Registers a remote media descriptor received from the change feed.
  /// Files larger than [largeFileThresholdBytes] stay as lightweight
  /// placeholders until [requestDownload] is invoked by the user.
  Future<SyncMediaTask> registerRemoteMedia({
    required String mediaId,
    required String sha256Hex,
    required String remotePath,
    required String fileName,
    required int byteSize,
    required String hlc,
    String mimeType = 'application/octet-stream',
  }) async {
    await load();
    if (sha256Hex.isNotEmpty) {
      _knownRemoteSha256.add(sha256Hex);
    }

    final existing = _tasks[mediaId];
    if (existing != null &&
        existing.sha256 == sha256Hex &&
        existing.localPath.isNotEmpty &&
        await File(existing.localPath).exists()) {
      return existing;
    }

    // Content-hash dedupe locally if another attachment already downloaded it!
    for (final candidate in _tasks.values) {
      if (candidate.sha256 == sha256Hex &&
          candidate.state == SyncMediaTransferState.completed &&
          candidate.localPath.isNotEmpty &&
          await File(candidate.localPath).exists()) {
        final reused = SyncMediaTask(
          mediaId: mediaId,
          sha256: sha256Hex,
          remotePath: remotePath,
          localPath: candidate.localPath,
          fileName: fileName,
          mimeType: mimeType,
          byteSize: byteSize,
          uploadedBytes: byteSize,
          state: SyncMediaTransferState.completed,
          hlc: hlc,
        );
        _tasks[mediaId] = reused;
        await _save();
        return reused;
      }
    }

    final dir = await _baseDir();
    final localTarget = p.join(
      dir.path,
      'downloads',
      '${sha256Hex.isEmpty ? mediaId : sha256Hex.substring(0, min(12, sha256Hex.length))}_$fileName',
    );
    final isLarge = byteSize > largeFileThresholdBytes;
    final task = SyncMediaTask(
      mediaId: mediaId,
      sha256: sha256Hex,
      remotePath: remotePath,
      localPath: localTarget,
      fileName: fileName,
      mimeType: mimeType,
      byteSize: byteSize,
      state: isLarge
          ? SyncMediaTransferState.remotePlaceholder
          : SyncMediaTransferState.downloading,
      hlc: hlc,
    );
    _tasks[mediaId] = task;
    await _save();
    return task;
  }

  /// Explicitly triggers on-demand download of a large placeholder file.
  Future<SyncMediaTask?> requestDownload(String mediaId) async {
    await load();
    final task = _tasks[mediaId];
    if (task == null) return null;
    if (task.state == SyncMediaTransferState.completed &&
        await File(task.localPath).exists()) {
      return task;
    }
    _tasks[mediaId] = task.copyWith(
      state: SyncMediaTransferState.downloading,
      nextRetryMs: 0,
      lastError: '',
    );
    await _save();
    await processQueue(ignoreWifiGuard: true);
    return _tasks[mediaId];
  }

  Future<bool> _canTransferNow() async {
    if (!wifiOnly) return true;
    if (_isOnWifiOverride != null) return _isOnWifiOverride();
    try {
      final result = await Connectivity().checkConnectivity();
      return result == ConnectivityResult.wifi ||
          result == ConnectivityResult.ethernet;
    } catch (_) {
      return true;
    }
  }

  Future<void> processQueue({
    bool ignoreWifiGuard = false,
    int? nowMs,
  }) async {
    await load();
    if (!ignoreWifiGuard && !await _canTransferNow()) {
      return;
    }

    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final provider = _storageProviderOverride ??
        FirebaseMediaStorageProvider(
          bucket: bucket,
          authTokenLoader: _authTokenLoader,
        );

    final pending = _tasks.values
        .where(
          (t) =>
              (t.state == SyncMediaTransferState.pending ||
                  t.state == SyncMediaTransferState.downloading ||
                  t.state == SyncMediaTransferState.failed) &&
              t.nextRetryMs <= now,
        )
        .toList()
      ..sort(
        (a, b) => HlcTimestamp.parseOrZero(a.hlc)
            .compareTo(HlcTimestamp.parseOrZero(b.hlc)),
      );

    for (final task in pending) {
      final isDownload = task.state == SyncMediaTransferState.downloading ||
          (task.state == SyncMediaTransferState.failed &&
              !File(task.localPath).existsSync() &&
              task.remotePath.isNotEmpty &&
              task.uploadedBytes == 0);
      try {
        if (isDownload) {
          final bytes = await provider.downloadBytes(task.remotePath);
          if (bytes == null) {
            throw HttpException('Media blob not yet available remotely');
          }
          final out = File(task.localPath);
          await out.parent.create(recursive: true);
          await out.writeAsBytes(bytes, flush: true);
          _tasks[task.mediaId] = task.copyWith(
            uploadedBytes: bytes.length,
            state: SyncMediaTransferState.completed,
            retryCount: 0,
            nextRetryMs: 0,
            lastError: '',
          );
          if (task.sha256.isNotEmpty) {
            _knownRemoteSha256.add(task.sha256);
          }
        } else {
          final f = File(task.localPath);
          if (!await f.exists()) {
            _tasks[task.mediaId] = task.copyWith(
              state: SyncMediaTransferState.failed,
              lastError: 'Local media file missing: ${task.localPath}',
            );
            await _save();
            continue;
          }
          final bytes = await f.readAsBytes();
          if (_storageProviderOverride == null && bytes.length > 256 * 1024) {
            await _resumableFirebaseUpload(task, bytes);
          } else {
            await provider.uploadBytes(
              objectPath: task.remotePath,
              bytes: bytes,
              contentType: task.mimeType,
            );
          }
          if (task.sha256.isNotEmpty) {
            _knownRemoteSha256.add(task.sha256);
          }
          _tasks[task.mediaId] = task.copyWith(
            uploadedBytes: bytes.length,
            state: SyncMediaTransferState.completed,
            retryCount: 0,
            nextRetryMs: 0,
            lastError: '',
          );
        }
        await _save();
      } catch (e) {
        final retries = task.retryCount + 1;
        final backoffMs = min(300000, 2000 * (1 << min(retries, 7)));
        final jitter = _jitter.nextInt(max(250, backoffMs ~/ 4));
        _tasks[task.mediaId] = task.copyWith(
          state: SyncMediaTransferState.failed,
          retryCount: retries,
          nextRetryMs: now + backoffMs + jitter,
          lastError: e.toString(),
        );
        await _save();
      }
    }
  }

  /// Firebase Storage JSON resumable session upload in 256KB chunks so killed
  /// or flaky connections resume cleanly without restarting from byte 0.
  Future<void> _resumableFirebaseUpload(
    SyncMediaTask task,
    Uint8List bytes,
  ) async {
    final token = _authTokenLoader != null ? await _authTokenLoader() : null;
    final encodedName = Uri.encodeQueryComponent(task.remotePath);
    final initUri = Uri.parse(
      'https://firebasestorage.googleapis.com/v0/b/$bucket/o?uploadType=resumable&name=$encodedName',
    );
    final client = HttpClient();
    try {
      final initReq = await client.postUrl(initUri);
      initReq.headers.set('Content-Type', 'application/json; charset=utf-8');
      initReq.headers.set('X-Upload-Content-Type', task.mimeType);
      initReq.headers.set('X-Upload-Content-Length', '${bytes.length}');
      if (token != null && token.isNotEmpty) {
        initReq.headers.set('Authorization', 'Firebase $token');
      }
      initReq.write(jsonEncode({'name': task.remotePath}));
      final initRes = await initReq.close().timeout(const Duration(seconds: 20));
      final initBody = await initRes.transform(utf8.decoder).join();
      if (initRes.statusCode < 200 || initRes.statusCode >= 300) {
        throw HttpException(
          'Firebase Storage resumable init HTTP ${initRes.statusCode}: $initBody',
        );
      }
      final uploadUrl = initRes.headers.value('location');
      if (uploadUrl == null || uploadUrl.isEmpty) {
        throw const HttpException('Missing Firebase resumable upload location');
      }

      const chunkSize = 256 * 1024;
      var offset = 0;
      while (offset < bytes.length) {
        final end = min(bytes.length, offset + chunkSize);
        final chunk = bytes.sublist(offset, end);
        final putReq = await client.putUrl(Uri.parse(uploadUrl));
        putReq.headers.set('Content-Type', task.mimeType);
        putReq.headers
            .set('Content-Range', 'bytes $offset-${end - 1}/${bytes.length}');
        putReq.add(chunk);
        final putRes =
            await putReq.close().timeout(const Duration(seconds: 30));
        await putRes.drain<void>();
        if (putRes.statusCode != 200 &&
            putRes.statusCode != 201 &&
            putRes.statusCode != 308) {
          throw HttpException('Resumable upload chunk HTTP ${putRes.statusCode}');
        }
        offset = end;
        _tasks[task.mediaId] = task.copyWith(uploadedBytes: offset);
        await _save();
      }
    } finally {
      client.close(force: true);
    }
  }
}
