import 'dart:io';

import 'package:appflowy/startup/startup.dart';
import 'package:appflowy_backend/log.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:uuid/uuid.dart';

final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
const String _prefsInstallDeviceIdKey = 'notely_install_device_id_v1';
String? _cachedDeviceId;

/// Returns a stable, globally unique per-installation device identifier.
///
/// Historically Android used `androidInfo.device` (hardware codename, not unique
/// per install), causing identically-modeled phones to skip each other's sync
/// updates and empty IDs to fail Firestore validation. We now persist a UUID
/// per installation in `SharedPreferences` while keeping test determinism.
Future<String> getDeviceId() async {
  if (integrationMode().isTest) {
    return 'test_device_id';
  }
  if (_cachedDeviceId != null && _cachedDeviceId!.isNotEmpty) {
    return _cachedDeviceId!;
  }

  try {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_prefsInstallDeviceIdKey);
    if (existing != null && existing.trim().isNotEmpty) {
      _cachedDeviceId = existing.trim();
      return _cachedDeviceId!;
    }

    var seed = '';
    try {
      if (Platform.isLinux) {
        final LinuxDeviceInfo linuxInfo = await deviceInfo.linuxInfo;
        seed = (linuxInfo.machineId ?? '').trim();
      } else if (Platform.isMacOS) {
        final MacOsDeviceInfo macInfo = await deviceInfo.macOsInfo;
        seed = (macInfo.systemGUID ?? '').trim();
      } else if (Platform.isWindows) {
        final WindowsDeviceInfo windowsInfo = await deviceInfo.windowsInfo;
        seed = windowsInfo.deviceId.trim();
      }
    } on PlatformException {
      Log.warn('Platform device info lookup failed; falling back to UUID.');
    }

    final prefix = Platform.operatingSystem;
    final generated = seed.isNotEmpty
        ? '${prefix}_${seed}_${const Uuid().v4().substring(0, 8)}'
        : '${prefix}_${const Uuid().v4()}';
    await prefs.setString(_prefsInstallDeviceIdKey, generated);
    _cachedDeviceId = generated;
    return generated;
  } catch (e) {
    Log.error('Failed to persist device ID: $e');
    _cachedDeviceId ??= '${Platform.operatingSystem}_${const Uuid().v4()}';
    return _cachedDeviceId!;
  }
}

/// Pure helper for tests to reset the in-memory device ID cache.
void resetCachedDeviceIdForTesting() {
  _cachedDeviceId = null;
}
