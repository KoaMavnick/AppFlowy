import 'dart:io';

import 'package:flutter/services.dart';

enum SecureStorageBackend {
  libsecret('GNOME Keyring / libsecret'),
  androidKeystore('Android Keystore (AES-GCM)'),
  sessionMemory('Session memory only (install libsecret-tools for OS persistence)');

  const SecureStorageBackend(this.label);
  final String label;
}

/// Stores sensitive user credentials (BYOK AI API keys, cloud secrets, etc.)
/// strictly inside the OS secure store (`libsecret` via `secret-tool` on Linux,
/// `AndroidKeyStore` via MethodChannel on Android) — never written in plain-text
/// files or synced preferences.
class OsSecureKeyStore {
  OsSecureKeyStore._();

  static final OsSecureKeyStore instance = OsSecureKeyStore._();

  static const MethodChannel _androidChannel =
      MethodChannel('io.notely.app/secure_store');
  static const String _serviceName = 'io.notely.app';

  final Map<String, String> _sessionMemoryFallback = {};
  SecureStorageBackend? _lastBackend;

  SecureStorageBackend get currentBackend =>
      _lastBackend ??
      (Platform.isAndroid
          ? SecureStorageBackend.androidKeystore
          : SecureStorageBackend.libsecret);

  Future<SecureStorageBackend> setSecret(String key, String secret) async {
    if (secret.isEmpty) {
      await deleteSecret(key);
      return currentBackend;
    }

    if (Platform.isAndroid) {
      try {
        await _androidChannel.invokeMethod<void>('setSecret', {
          'key': key,
          'value': secret,
        });
        _lastBackend = SecureStorageBackend.androidKeystore;
        return SecureStorageBackend.androidKeystore;
      } catch (_) {}
    }

    if (Platform.isLinux) {
      try {
        final proc = await Process.start('secret-tool', [
          'store',
          '--label=Notely Secret ($key)',
          'service',
          _serviceName,
          'account',
          key,
        ]);
        proc.stdin.write(secret);
        await proc.stdin.close();
        final exit = await proc.exitCode.timeout(const Duration(seconds: 5));
        if (exit == 0) {
          _sessionMemoryFallback.remove(key);
          _lastBackend = SecureStorageBackend.libsecret;
          return SecureStorageBackend.libsecret;
        }
      } catch (_) {}
    }

    _sessionMemoryFallback[key] = secret;
    _lastBackend = SecureStorageBackend.sessionMemory;
    return SecureStorageBackend.sessionMemory;
  }

  Future<String?> getSecret(String key) async {
    if (Platform.isAndroid) {
      try {
        final val = await _androidChannel.invokeMethod<String>('getSecret', {
          'key': key,
        });
        if (val != null && val.isNotEmpty) {
          _lastBackend = SecureStorageBackend.androidKeystore;
          return val;
        }
      } catch (_) {}
    }

    if (Platform.isLinux) {
      try {
        final res = await Process.run('secret-tool', [
          'lookup',
          'service',
          _serviceName,
          'account',
          key,
        ]).timeout(const Duration(seconds: 5));
        if (res.exitCode == 0) {
          final out = res.stdout.toString().trimRight();
          if (out.isNotEmpty) {
            _lastBackend = SecureStorageBackend.libsecret;
            return out;
          }
        }
      } catch (_) {}
    }

    return _sessionMemoryFallback[key];
  }

  Future<void> deleteSecret(String key) async {
    _sessionMemoryFallback.remove(key);
    if (Platform.isAndroid) {
      try {
        await _androidChannel.invokeMethod<void>('deleteSecret', {'key': key});
      } catch (_) {}
    }
    if (Platform.isLinux) {
      try {
        await Process.run('secret-tool', [
          'clear',
          'service',
          _serviceName,
          'account',
          key,
        ]).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }
}
