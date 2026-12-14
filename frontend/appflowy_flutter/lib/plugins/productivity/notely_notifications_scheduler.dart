import 'dart:async';
import 'dart:io';

import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/workspace/application/notification/notification_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Cross-platform offline local notification scheduler:
/// - Linux Desktop: uses `local_notifier` (`NotificationMessage`) backed by
///   `Timer` polling every minute against due tasks, habit reminder times, and
///   upcoming calendar events.
/// - Android: delegates exact/inexact alarms to native Kotlin `AlarmManager`
///   via `io.notely.app/notifications` and persists schedules so
///   `NotelyReminderReceiver` restores them cleanly after device reboot.
class NotelyNotificationsScheduler {
  NotelyNotificationsScheduler._();

  static final NotelyNotificationsScheduler instance =
      NotelyNotificationsScheduler._();

  static const MethodChannel _channel =
      MethodChannel('io.notely.app/notifications');

  Timer? _desktopPollTimer;
  final Set<String> _firedKeys = {};

  void startDesktopScheduler() {
    if (!(Platform.isLinux || Platform.isMacOS || Platform.isWindows)) return;
    _desktopPollTimer?.cancel();
    _desktopPollTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => checkDueNotifications(),
    );
  }

  void dispose() {
    _desktopPollTimer?.cancel();
    _desktopPollTimer = null;
  }

  Future<void> checkDueNotifications({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();

    final tasks = await ProductivityStore.instance.loadQuickTasks();
    for (final t in tasks) {
      if (t.done || t.dueAtMs == null) continue;
      final due = DateTime.fromMillisecondsSinceEpoch(t.dueAtMs!);
      final key = 'task_${t.id}_${t.dueAtMs}';
      if (!due.isAfter(now) &&
          now.difference(due).inMinutes <= 15 &&
          !_firedKeys.contains(key)) {
        _firedKeys.add(key);
        _showDesktopNotification('Task Due', t.title, key);
      }
    }

    final habits = await ProductivityStore.instance.loadHabits();
    for (final h in habits) {
      if (h.isCompletedOn(now)) continue;
      if (now.hour == h.reminderHour && now.minute == h.reminderMinute) {
        final key = 'habit_${h.id}_${HabitItem.dateKey(now)}';
        if (!_firedKeys.contains(key)) {
          _firedKeys.add(key);
          _showDesktopNotification('Habit Check-In', h.name, key);
        }
      }
    }

    final events = await CalendarMeetingsStore.loadEvents();
    for (final e in events) {
      final triggerAt = e.startAt.subtract(
        Duration(minutes: e.reminderMinutesBefore),
      );
      final key = 'evt_${e.id}_${triggerAt.millisecondsSinceEpoch}';
      if (!triggerAt.isAfter(now) &&
          now.difference(triggerAt).inMinutes <= 15 &&
          !_firedKeys.contains(key)) {
        _firedKeys.add(key);
        _showDesktopNotification(
          'Upcoming Event (${e.reminderMinutesBefore}m)',
          e.title,
          key,
        );
      }
    }
  }

  void _showDesktopNotification(String title, String body, String id) {
    try {
      NotificationMessage(title: title, body: body, identifier: id);
    } catch (_) {}
  }

  Future<void> scheduleAndroidNotification({
    required int id,
    required String title,
    required String body,
    required DateTime triggerAt,
  }) async {
    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) return;
    try {
      await _channel.invokeMethod<void>('scheduleReminder', {
        'id': id,
        'title': title,
        'body': body,
        'triggerAtMs': triggerAt.millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  Future<void> requestAndroidPermissionIfNeeded() async {
    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) return;
    try {
      await _channel.invokeMethod<void>('requestPermission');
    } catch (_) {}
  }

  /// Fires an immediate goal-reached / reminder local notification on Linux
  /// Desktop (`local_notifier`) or Android (`NotificationManager` via
  /// `MainActivity` channel, requesting Android 13+ permission when needed).
  Future<void> fireImmediateNotification({
    required String title,
    required String body,
    required String id,
  }) async {
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      _showDesktopNotification(title, body, id);
      return;
    }
    if (Platform.isAndroid) {
      try {
        await requestAndroidPermissionIfNeeded();
        await _channel.invokeMethod<void>('showImmediateNotification', {
          'id': id.hashCode & 0x7FFFFFFF,
          'title': title,
          'body': body,
        });
      } catch (_) {}
    }
  }
}
