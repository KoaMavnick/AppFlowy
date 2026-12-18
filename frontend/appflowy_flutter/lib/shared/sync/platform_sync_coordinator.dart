import 'dart:async';
import 'dart:io';

import 'package:appflowy/shared/sync/sync_engine.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/shared/sync/sync_transport.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/device_id.dart';
import 'package:appflowy/user/application/auth/firebase_auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Platform bridge connecting [NotelySyncEngine] to:
/// - **Android**: native single-doc Firestore `addSnapshotListener`, WorkManager
///   periodic fallback (>=15m), FCM data push wakeup & token rotation, and Doze
///   battery optimization / Android 13 notification permission prompts.
/// - **Linux desktop**: `org.kde.StatusNotifierItem` DBus tray menu (`Open`,
///   `Sync Now`, `Quit`), keep-running-in-tray on window close, adaptive
///   focus/background polling intervals, and outbox flush before quit.
class PlatformSyncCoordinator with WidgetsBindingObserver {
  PlatformSyncCoordinator._();

  static final PlatformSyncCoordinator instance = PlatformSyncCoordinator._();

  static const MethodChannel _androidMethodChannel =
      MethodChannel('io.notely.app/realtime_sync');
  static const EventChannel _androidEventChannel =
      EventChannel('io.notely.app/realtime_sync_events');
  static const MethodChannel _desktopTrayChannel =
      MethodChannel('io.notely.app/desktop_tray');

  StreamSubscription<dynamic>? _androidEventSub;
  bool _started = false;
  String? _listeningUid;
  String? _latestFcmToken;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}

    NotelySyncEngine.instance.statusNotifier.addListener(_onSyncStatusChanged);

    if (Platform.isAndroid) {
      await _startAndroidBridge();
    } else if (Platform.isLinux) {
      await _startLinuxTrayBridge();
    }
  }

  Future<void> stop() async {
    _started = false;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    NotelySyncEngine.instance.statusNotifier
        .removeListener(_onSyncStatusChanged);
    await _androidEventSub?.cancel();
    _androidEventSub = null;
    if (Platform.isAndroid) {
      try {
        await _androidMethodChannel.invokeMethod<void>('stopHeadListener');
        await _androidMethodChannel.invokeMethod<void>('cancelWorkManager');
      } catch (_) {}
    }
    _listeningUid = null;
  }

  Future<void> _startAndroidBridge() async {
    _androidMethodChannel.setMethodCallHandler((call) async {
      if (call.method == 'onFcmTokenRefresh') {
        final token = (call.arguments ?? '').toString();
        if (token.isNotEmpty) {
          _latestFcmToken = token;
          await _registerDeviceFcmToken(token);
        }
      }
    });

    _androidEventSub = _androidEventChannel.receiveBroadcastStream().listen(
      (event) {
        unawaited(NotelySyncEngine.instance.wakeFromRemotePush());
      },
      onError: (_) {},
    );

    await refreshAndroidSessionBindings();
  }

  Future<void> refreshAndroidSessionBindings() async {
    if (!Platform.isAndroid) return;
    try {
      final auth = getIt<AuthService>();
      if (auth is! FirebaseAuthService) return;
      final session = await auth.readSavedSession();
      if (session == null || !session.isValid) {
        if (_listeningUid != null) {
          await _androidMethodChannel.invokeMethod<void>('stopHeadListener');
          await _androidMethodChannel.invokeMethod<void>('cancelWorkManager');
          _listeningUid = null;
        }
        return;
      }

      if (_listeningUid != session.uid) {
        _listeningUid = session.uid;
        await _androidMethodChannel.invokeMethod<void>(
          'startHeadListener',
          {'uid': session.uid},
        );
        await _androidMethodChannel.invokeMethod<void>(
          'scheduleWorkManager',
          {'intervalMinutes': 15},
        );
        final token =
            await _androidMethodChannel.invokeMethod<String>('getFcmToken');
        if (token != null && token.isNotEmpty) {
          _latestFcmToken = token;
          await _registerDeviceFcmToken(token);
        }
      }
    } catch (_) {}
  }

  Future<void> _registerDeviceFcmToken(String fcmToken) async {
    try {
      final auth = getIt<AuthService>();
      if (auth is! FirebaseAuthService) return;
      final session = await auth.readSavedSession();
      if (session == null || !session.isValid) return;
      final devId = await getDeviceId();
      final transport =
          FirestoreSyncTransport(projectId: FirebaseConfig.projectId);
      await transport.upsertDevice(
        uid: session.uid,
        idToken: session.idToken,
        device: SyncDeviceInfo(
          deviceId: devId,
          name: 'Android (${devId.substring(0, devId.length > 8 ? 8 : devId.length)})',
          platform: 'android',
          lastSeenMs: DateTime.now().millisecondsSinceEpoch,
          fcmToken: fcmToken,
          isCurrent: true,
        ),
      );
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _androidMethodChannel
              .invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> openBatteryOptimizationSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _androidMethodChannel
              .invokeMethod<bool>('openBatteryOptimizationSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _androidMethodChannel
              .invokeMethod<bool>('requestNotificationPermission') ??
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _startLinuxTrayBridge() async {
    _desktopTrayChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onTraySyncNow':
          await NotelySyncEngine.instance.syncNow(skipHeadCheck: true);
        case 'onWindowHiddenToTray':
          NotelySyncEngine.instance.setAppFocused(false);
        case 'onTrayQuit':
          await NotelySyncEngine.instance.flushOutboxBeforeExit();
          await quitDesktopApp();
      }
    });

    final keepInTray =
        NotelySyncEngine.instance.statusNotifier.value.keepInTrayOnClose;
    await setKeepInTray(keepInTray);
  }

  Future<void> setKeepInTray(bool enabled) async {
    await NotelySyncEngine.instance.setKeepInTrayOnClose(enabled);
    if (!Platform.isLinux) return;
    try {
      await _desktopTrayChannel.invokeMethod<void>('setKeepInTray', enabled);
    } catch (_) {}
  }

  Future<void> quitDesktopApp() async {
    if (!Platform.isLinux) return;
    try {
      await _desktopTrayChannel.invokeMethod<void>('quitNow');
    } catch (_) {}
  }

  Future<void> showDesktopWindow() async {
    if (!Platform.isLinux) return;
    try {
      await _desktopTrayChannel.invokeMethod<void>('showWindow');
    } catch (_) {}
  }

  String? get latestFcmToken => _latestFcmToken;

  void _onSyncStatusChanged() {
    if (!Platform.isLinux) return;
    final st = NotelySyncEngine.instance.statusNotifier.value;
    final label = switch (st.kind) {
      SyncStateKind.syncing => 'Notely — Syncing...',
      SyncStateKind.synced => st.pendingOutboxCount > 0
          ? 'Notely — Pending (${st.pendingOutboxCount})'
          : 'Notely — Synced',
      SyncStateKind.offline => 'Notely — Offline',
      SyncStateKind.paused => 'Notely — Sync Paused',
      SyncStateKind.error => 'Notely — Sync Attention Needed',
      SyncStateKind.signedOut => 'Notely — Local Mode',
    };
    unawaited(
      _desktopTrayChannel
          .invokeMethod<void>('updateTrayStatus', label)
          .catchError((_) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotelySyncEngine.instance.setAppFocused(true);
      if (Platform.isAndroid) {
        unawaited(refreshAndroidSessionBindings());
        unawaited(_drainAndroidBackgroundCatchup());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      NotelySyncEngine.instance.setAppFocused(false);
    }
  }

  Future<void> _drainAndroidBackgroundCatchup() async {
    try {
      final info = await _androidMethodChannel
          .invokeMapMethod<String, dynamic>('consumeBackgroundCatchupStatus');
      if (info != null && info['pending'] == true) {
        await NotelySyncEngine.instance.syncNow(skipHeadCheck: true);
      }
    } catch (_) {}
  }
}
