import 'dart:async';

import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_platform/universal_platform.dart';

/// Pure shake gesture detector evaluating G-force accelerometer samples.
class ShakeDetector {
  ShakeDetector({
    this.sensitivity = 3.0,
    this.window = const Duration(milliseconds: 650),
    this.cooldown = const Duration(milliseconds: 1500),
  });

  /// `1.0` (least sensitive, requires harder shake) .. `5.0` (most sensitive).
  double sensitivity;
  final Duration window;
  final Duration cooldown;

  DateTime? _firstPeakAt;
  DateTime? _lastTriggerAt;

  /// Maps sensitivity `1.0..5.0` to threshold in Gs (`3.2G` down to `1.8G`).
  double get thresholdG =>
      (3.55 - (sensitivity.clamp(1.0, 5.0) * 0.35)).clamp(1.75, 3.3);

  /// Feed normalized acceleration magnitude `sqrt(x^2+y^2+z^2) / 9.80665`.
  bool evaluateSample(double gForce, DateTime now) {
    if (_lastTriggerAt != null && now.difference(_lastTriggerAt!) < cooldown) {
      return false;
    }
    if (gForce < thresholdG) {
      return false;
    }
    if (_firstPeakAt == null || now.difference(_firstPeakAt!) > window) {
      _firstPeakAt = now;
      return false;
    }
    _firstPeakAt = null;
    _lastTriggerAt = now;
    return true;
  }
}

/// Manages Android optional "Shake to lock" setting, sensor subscription, and
/// data-preserving lock/background behavior.
class ShakeToLockService {
  ShakeToLockService._();

  static final ShakeToLockService instance = ShakeToLockService._();

  static const EventChannel _sensorChannel =
      EventChannel('io.notely.app/shake_sensor');
  static const MethodChannel _lifecycleChannel =
      MethodChannel('io.notely.app/app_lifecycle');

  static const String _enabledKey = 'notely_shake_to_lock_enabled_v1';
  static const String _sensitivityKey = 'notely_shake_to_lock_sens_v1';

  final ValueNotifier<bool> enabledNotifier = ValueNotifier(false);
  final ValueNotifier<double> sensitivityNotifier = ValueNotifier(3.0);

  final ShakeDetector _detector = ShakeDetector();
  StreamSubscription<dynamic>? _sensorSub;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_enabledKey) ?? false;
    final sens = (prefs.getDouble(_sensitivityKey) ?? 3.0).clamp(1.0, 5.0);
    enabledNotifier.value = enabled;
    sensitivityNotifier.value = sens;
    _detector.sensitivity = sens;
    if (enabled && UniversalPlatform.isAndroid) {
      _startListening();
    }
  }

  Future<void> setEnabled(bool enabled) async {
    enabledNotifier.value = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
    if (enabled && UniversalPlatform.isAndroid) {
      _startListening();
    } else {
      await _stopListening();
    }
  }

  Future<void> setSensitivity(double sensitivity) async {
    final clamped = sensitivity.clamp(1.0, 5.0);
    sensitivityNotifier.value = clamped;
    _detector.sensitivity = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_sensitivityKey, clamped);
  }

  void _startListening() {
    _sensorSub?.cancel();
    _sensorSub = _sensorChannel.receiveBroadcastStream().listen(
      (sample) {
        final g = (sample as num?)?.toDouble();
        if (g == null) return;
        if (_detector.evaluateSample(g, DateTime.now())) {
          unawaited(handleShakeTriggered());
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _stopListening() async {
    await _sensorSub?.cancel();
    _sensorSub = null;
  }

  /// Safely flushes open edits before either locking (when App Lock is configured)
  /// or moving Notely to the background on Android.
  Future<void> handleShakeTriggered({
    Future<void> Function()? backgroundOverride,
  }) async {
    try {
      FocusManager.instance.primaryFocus?.unfocus();
    } catch (_) {}
    try {
      await NotelyCloudExtrasSync.instance.syncNow();
    } catch (_) {}

    if (SecurityVaultService.instance.config.enabled) {
      SecurityVaultService.instance.lockAppNow();
      return;
    }

    if (backgroundOverride != null) {
      await backgroundOverride();
    } else if (UniversalPlatform.isAndroid) {
      try {
        await _lifecycleChannel.invokeMethod<void>('moveToBackground');
      } catch (_) {}
    }
  }
}
