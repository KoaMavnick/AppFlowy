import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/core/config/kv.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/startup/tasks/app_widget.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/log.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:universal_platform/universal_platform.dart';

/// Checks `KoaMavnick/AppFlowy` GitHub Release `notely-latest` for newer builds
/// and automatically downloads & applies updates on Linux and Android.
class NotelyUpdater {
  const NotelyUpdater._();

  static const String _releaseApiUrl =
      'https://api.github.com/repos/KoaMavnick/AppFlowy/releases/tags/notely-latest';
  static const String _kvLastUpdatedAt = 'notely_last_release_updated_at';

  static Future<void> checkAndUpdate() async {
    if (!UniversalPlatform.isLinux && !UniversalPlatform.isAndroid) {
      return;
    }

    try {
      final isAppImage =
          (Platform.environment['APPIMAGE'] ?? '').isNotEmpty;
      final assetName = UniversalPlatform.isLinux
          ? (isAppImage
              ? 'Notely-x86_64.AppImage'
              : 'Notely-linux-x86_64.tar.gz')
          : 'Notely-android-release.apk';

      final releaseJson = await _fetchJson(Uri.parse(_releaseApiUrl));
      final assets = (releaseJson['assets'] as List<dynamic>?) ?? const [];
      Map<String, dynamic>? targetAsset;
      for (final item in assets) {
        if (item is Map<String, dynamic> && item['name'] == assetName) {
          targetAsset = item;
          break;
        }
      }
      if (targetAsset == null) {
        return;
      }

      final remoteUpdatedAt = targetAsset['updated_at'] as String? ?? '';
      final downloadUrl = targetAsset['browser_download_url'] as String? ?? '';
      if (remoteUpdatedAt.isEmpty || downloadUrl.isEmpty) {
        return;
      }

      final kv = getIt<KeyValueStorage>();
      final lastApplied = await kv.get(_kvLastUpdatedAt);

      if (lastApplied == null) {
        // First time checking: on Linux compare against the binary's mtime;
        // on Android record the current release timestamp so we don't re-install
        // the exact APK the user just installed.
        if (UniversalPlatform.isLinux) {
          final exeMtime =
              File(Platform.resolvedExecutable).lastModifiedSync().toUtc();
          final remoteTime = DateTime.tryParse(remoteUpdatedAt)?.toUtc();
          if (remoteTime == null || !remoteTime.isAfter(exeMtime)) {
            await kv.set(_kvLastUpdatedAt, remoteUpdatedAt);
            return;
          }
        } else {
          await kv.set(_kvLastUpdatedAt, remoteUpdatedAt);
          return;
        }
      } else if (lastApplied == remoteUpdatedAt) {
        return;
      }

      Log.info('[NotelyUpdater] New build detected ($remoteUpdatedAt): $downloadUrl');

      if (UniversalPlatform.isLinux) {
        await _updateLinux(downloadUrl, remoteUpdatedAt, kv);
      } else if (UniversalPlatform.isAndroid) {
        await _updateAndroid(downloadUrl, remoteUpdatedAt, kv);
      }
    } catch (e) {
      Log.debug('[NotelyUpdater] Update check skipped: $e');
    }
  }

  static Future<void> _updateLinux(
    String downloadUrl,
    String remoteUpdatedAt,
    KeyValueStorage kv,
  ) async {
    final appImagePath = Platform.environment['APPIMAGE'] ?? '';
    if (appImagePath.isNotEmpty) {
      final tmpImg = File('$appImagePath.new');
      await _downloadFile(Uri.parse(downloadUrl), tmpImg);
      await Process.run('chmod', ['+x', tmpImg.path]);
      await tmpImg.rename(appImagePath);
      await kv.set(_kvLastUpdatedAt, remoteUpdatedAt);
      _promptRestart(appImagePath);
      return;
    }

    final exePath = Platform.resolvedExecutable;
    final parentDir = File(exePath).parent;
    final tmpTar =
        File(p.join(Directory.systemTemp.path, 'notely-update.tar.gz'));

    await _downloadFile(Uri.parse(downloadUrl), tmpTar);
    // Notely-linux-x86_64.tar.gz is created from `.`, so entries are `./Notely/...`.
    var result = await Process.run(
      'tar',
      ['-xzf', tmpTar.path, '--strip-components=2', '-C', parentDir.path, './Notely'],
    );
    if (result.exitCode != 0) {
      result = await Process.run(
        'tar',
        ['-xzf', tmpTar.path, '--strip-components=1', '-C', parentDir.path, 'Notely'],
      );
    }
    if (await tmpTar.exists()) {
      await tmpTar.delete();
    }
    if (result.exitCode != 0) {
      Log.error('[NotelyUpdater] tar extract failed: ${result.stderr}');
      return;
    }

    await kv.set(_kvLastUpdatedAt, remoteUpdatedAt);
    _promptRestart(exePath);
  }

  static void _promptRestart(String launchPath) {
    final context = AppGlobals.rootNavKey.currentContext;
    if (context != null && context.mounted) {
      unawaited(
        showCustomConfirmDialog(
          context: context,
          title: 'Notely Updated',
          description:
              'A new Notely build was downloaded and installed. Restart now to apply it.',
          confirmLabel: 'Restart Now',
          onConfirm: () {
            Process.start(
              launchPath,
              const [],
              mode: ProcessStartMode.detached,
            ).then((_) => exit(0));
          },
          builder: (context) => const SizedBox.shrink(),
        ),
      );
    }
  }

  static Future<void> _updateAndroid(
    String downloadUrl,
    String remoteUpdatedAt,
    KeyValueStorage kv,
  ) async {
    final dir = await getTemporaryDirectory();
    final apkFile = File(p.join(dir.path, 'Notely-update.apk'));
    await _downloadFile(Uri.parse(downloadUrl), apkFile);
    await kv.set(_kvLastUpdatedAt, remoteUpdatedAt);
    await OpenFilex.open(apkFile.path);
  }

  static Future<Map<String, dynamic>> _fetchJson(Uri uri) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Notely-Updater');
      final res = await req.close();
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('GitHub API status ${res.statusCode}', uri: uri);
      }
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _downloadFile(Uri uri, File target) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'Notely-Updater');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Download failed: ${res.statusCode}', uri: uri);
      }
      final sink = target.openWrite();
      await res.pipe(sink);
    } finally {
      client.close(force: true);
    }
  }
}
