import 'dart:convert';

import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pbenum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GlobalTaskItem {
  const GlobalTaskItem({
    required this.id,
    required this.title,
    this.done = false,
    this.dueAtMs,
    this.source = 'quick_add',
    this.sourceViewId,
    this.sourceNodeId,
  });

  factory GlobalTaskItem.fromJson(Map<String, dynamic> json) => GlobalTaskItem(
        id: json['id']?.toString() ?? nanoid(8),
        title: json['title']?.toString() ?? '',
        done: json['done'] as bool? ?? false,
        dueAtMs: (json['dueAtMs'] as num?)?.toInt(),
        source: json['source']?.toString() ?? 'quick_add',
        sourceViewId: json['sourceViewId']?.toString(),
        sourceNodeId: json['sourceNodeId']?.toString(),
      );

  final String id;
  final String title;
  final bool done;
  final int? dueAtMs;
  final String source;
  final String? sourceViewId;
  final String? sourceNodeId;

  GlobalTaskItem copyWith({
    String? title,
    bool? done,
    int? dueAtMs,
  }) =>
      GlobalTaskItem(
        id: id,
        title: title ?? this.title,
        done: done ?? this.done,
        dueAtMs: dueAtMs ?? this.dueAtMs,
        source: source,
        sourceViewId: sourceViewId,
        sourceNodeId: sourceNodeId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'done': done,
        if (dueAtMs != null) 'dueAtMs': dueAtMs,
        'source': source,
        if (sourceViewId != null) 'sourceViewId': sourceViewId,
        if (sourceNodeId != null) 'sourceNodeId': sourceNodeId,
      };
}

class HabitItem {
  const HabitItem({
    required this.id,
    required this.name,
    this.notes = '',
    this.reminderHour = 9,
    this.reminderMinute = 0,
    this.completedDates = const [],
  });

  factory HabitItem.fromJson(Map<String, dynamic> json) => HabitItem(
        id: json['id']?.toString() ?? nanoid(8),
        name: json['name']?.toString() ?? 'Daily Habit',
        notes: json['notes']?.toString() ?? '',
        reminderHour: (json['reminderHour'] as num?)?.toInt() ?? 9,
        reminderMinute: (json['reminderMinute'] as num?)?.toInt() ?? 0,
        completedDates: (json['completedDates'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );

  final String id;
  final String name;
  final String notes;
  final int reminderHour;
  final int reminderMinute;
  final List<String> completedDates;

  static String dateKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  bool isCompletedOn(DateTime dt) => completedDates.contains(dateKey(dt));

  int currentStreak([DateTime? todayOverride]) {
    final set = completedDates.toSet();
    var cursor = todayOverride ?? DateTime.now();
    cursor = DateTime(cursor.year, cursor.month, cursor.day);
    if (!set.contains(dateKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var streak = 0;
    while (set.contains(dateKey(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  HabitItem toggleDate(DateTime dt) {
    final k = dateKey(dt);
    final set = completedDates.toSet();
    if (set.contains(k)) {
      set.remove(k);
    } else {
      set.add(k);
    }
    final sorted = set.toList()..sort();
    return HabitItem(
      id: id,
      name: name,
      notes: notes,
      reminderHour: reminderHour,
      reminderMinute: reminderMinute,
      completedDates: sorted,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'notes': notes,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'completedDates': completedDates,
      };
}

class ProductivityStore {
  ProductivityStore._();

  static final ProductivityStore instance = ProductivityStore._();

  static const String _tasksKey = CalendarMeetingsStore.globalTasksKey;
  static const String _habitsKey = 'notely_habits_v1';
  static const MethodChannel _widgetChannel =
      MethodChannel('io.notely.app/widget');

  final ValueNotifier<List<GlobalTaskItem>> tasksNotifier =
      ValueNotifier(const []);
  final ValueNotifier<List<HabitItem>> habitsNotifier =
      ValueNotifier(const []);

  Future<List<GlobalTaskItem>> loadQuickTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_tasksKey);
    final list = <GlobalTaskItem>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final item in (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()) {
          list.add(GlobalTaskItem.fromJson(item));
        }
      } catch (_) {}
    }
    tasksNotifier.value = list;
    return list;
  }

  Future<void> saveQuickTasks(List<GlobalTaskItem> items) async {
    tasksNotifier.value = items;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _tasksKey,
      jsonEncode(items.map((t) => t.toJson()).toList()),
    );
    await syncNativeWidgetData();
  }

  Future<GlobalTaskItem> addQuickTask({
    required String title,
    DateTime? dueDate,
  }) async {
    final cur = await loadQuickTasks();
    final item = GlobalTaskItem(
      id: 'task_${nanoid(8)}',
      title: title.trim(),
      dueAtMs: dueDate?.millisecondsSinceEpoch,
    );
    final next = [item, ...cur];
    await saveQuickTasks(next);
    return item;
  }

  /// Scans workspace documents (skipping encrypted & locked pages) to collect
  /// embedded `- [ ]` to-do items alongside quick-add & meeting tasks.
  Future<List<GlobalTaskItem>> aggregateWorkspaceTasks({
    bool includeWorkspaceScan = true,
  }) async {
    final quick = await loadQuickTasks();
    if (!includeWorkspaceScan) return quick;

    final docTasks = <GlobalTaskItem>[];
    try {
      final views = await ViewBackendService.getAllViews()
          .then((r) => r.fold((s) => s.items, (_) => <dynamic>[]));
      for (final v in views) {
        if (v.layout != ViewLayoutPB.Document) continue;
        final vid = v.id as String;
        if (SecurityVaultService.instance.isViewLocked(vid)) continue;
        final res = await DocumentService().openDocument(documentId: vid);
        res.fold(
          (pb) {
            final doc = pb.toDocument();
            if (doc == null) return;
            for (final node in doc.root.children) {
              if (node.type == 'todo_list') {
                final text = node.delta?.toPlainText().trim() ?? '';
                if (text.isEmpty) continue;
                final checked = node.attributes['checked'] as bool? ?? false;
                docTasks.add(
                  GlobalTaskItem(
                    id: 'doc_${vid}_${node.id}',
                    title: text,
                    done: checked,
                    source: 'Page: ${v.name}',
                    sourceViewId: vid,
                    sourceNodeId: node.id,
                  ),
                );
              }
            }
          },
          (_) {},
        );
      }
    } catch (_) {}

    final merged = [...quick, ...docTasks];
    tasksNotifier.value = merged;
    await syncNativeWidgetData();
    return merged;
  }

  Future<List<HabitItem>> loadHabits() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_habitsKey);
    if (raw == null || raw.isEmpty) {
      final starter = [
        const HabitItem(id: 'hab_write', name: 'Write 500 words'),
        const HabitItem(id: 'hab_read', name: 'Read 20 pages'),
      ];
      habitsNotifier.value = starter;
      return starter;
    }
    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(HabitItem.fromJson)
          .toList();
      habitsNotifier.value = list;
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHabits(List<HabitItem> habits) async {
    habitsNotifier.value = habits;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _habitsKey,
      jsonEncode(habits.map((h) => h.toJson()).toList()),
    );
    await syncNativeWidgetData();
  }

  Future<void> toggleHabitToday(String habitId, [DateTime? dateOverride]) async {
    final targetDate = dateOverride ?? DateTime.now();
    final habits = await loadHabits();
    final next = habits
        .map((h) => h.id == habitId ? h.toggleDate(targetDate) : h)
        .toList();
    await saveHabits(next);
  }

  /// Syncs a compact JSON snapshot for Android `NotelyWidgetProvider` so home-screen
  /// widgets show live tasks + today's habits even offline.
  Future<void> syncNativeWidgetData() async {
    if (!defaultTargetPlatform.name.toLowerCase().contains('android')) return;
    try {
      final today = DateTime.now();
      final payload = jsonEncode({
        'tasks': tasksNotifier.value
            .where((t) => !t.done)
            .take(5)
            .map((t) => {'id': t.id, 'title': t.title, 'done': t.done})
            .toList(),
        'habits': habitsNotifier.value
            .take(4)
            .map(
              (h) => {
                'id': h.id,
                'name': h.name,
                'done': h.isCompletedOn(today),
                'streak': h.currentStreak(today),
              },
            )
            .toList(),
      });
      await _widgetChannel.invokeMethod<void>('updateWidgetSnapshot', {
        'snapshotJson': payload,
      });
    } catch (_) {}
  }
}
