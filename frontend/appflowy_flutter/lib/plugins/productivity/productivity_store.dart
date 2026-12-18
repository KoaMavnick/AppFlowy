import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/ai_byok/notely_ai_byok_service.dart';
import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:appflowy/shared/sync/sync_models.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pbenum.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NotelyListMaxHeightPreset {
  none,
  small,
  medium,
  large,
  custom;

  static NotelyListMaxHeightPreset fromName(String? raw) {
    return NotelyListMaxHeightPreset.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NotelyListMaxHeightPreset.none,
    );
  }

  double? resolveHeight(double? customPx) {
    return switch (this) {
      none => null,
      small => 220,
      medium => 340,
      large => 480,
      custom => (customPx ?? 320).clamp(120, 1200),
    };
  }
}

enum NotelyListDensity {
  comfortable,
  compact;

  static NotelyListDensity fromName(String? raw) {
    return NotelyListDensity.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NotelyListDensity.comfortable,
    );
  }
}

class NotelyListViewConfig {
  const NotelyListViewConfig({
    this.maxHeightPreset = NotelyListMaxHeightPreset.none,
    this.customMaxHeightPx,
    this.density = NotelyListDensity.comfortable,
  });

  factory NotelyListViewConfig.fromJson(Map<String, dynamic> json) =>
      NotelyListViewConfig(
        maxHeightPreset: NotelyListMaxHeightPreset.fromName(
          json['maxHeightPreset']?.toString(),
        ),
        customMaxHeightPx: (json['customMaxHeightPx'] as num?)?.toDouble(),
        density: NotelyListDensity.fromName(json['density']?.toString()),
      );

  final NotelyListMaxHeightPreset maxHeightPreset;
  final double? customMaxHeightPx;
  final NotelyListDensity density;

  double? get resolvedMaxHeight =>
      maxHeightPreset.resolveHeight(customMaxHeightPx);

  NotelyListViewConfig copyWith({
    NotelyListMaxHeightPreset? maxHeightPreset,
    double? customMaxHeightPx,
    bool clearCustomPx = false,
    NotelyListDensity? density,
  }) =>
      NotelyListViewConfig(
        maxHeightPreset: maxHeightPreset ?? this.maxHeightPreset,
        customMaxHeightPx:
            clearCustomPx ? null : (customMaxHeightPx ?? this.customMaxHeightPx),
        density: density ?? this.density,
      );

  Map<String, dynamic> toJson() => {
        'maxHeightPreset': maxHeightPreset.name,
        if (customMaxHeightPx != null) 'customMaxHeightPx': customMaxHeightPx,
        'density': density.name,
      };
}

class GlobalTaskItem {
  const GlobalTaskItem({
    required this.id,
    required this.title,
    this.done = false,
    this.dueAtMs,
    this.reminderAtMs,
    this.repeatRule = 'none',
    this.listGroup = 'Inbox',
    this.source = 'quick_add',
    this.sourceViewId,
    this.sourceNodeId,
  });

  factory GlobalTaskItem.fromJson(Map<String, dynamic> json) => GlobalTaskItem(
        id: json['id']?.toString() ?? nanoid(8),
        title: json['title']?.toString() ?? '',
        done: json['done'] as bool? ?? false,
        dueAtMs: (json['dueAtMs'] as num?)?.toInt(),
        reminderAtMs: (json['reminderAtMs'] as num?)?.toInt(),
        repeatRule: json['repeatRule']?.toString() ?? 'none',
        listGroup: json['listGroup']?.toString() ?? 'Inbox',
        source: json['source']?.toString() ?? 'quick_add',
        sourceViewId: json['sourceViewId']?.toString(),
        sourceNodeId: json['sourceNodeId']?.toString(),
      );

  final String id;
  final String title;
  final bool done;
  final int? dueAtMs;
  final int? reminderAtMs;
  final String repeatRule;
  final String listGroup;
  final String source;
  final String? sourceViewId;
  final String? sourceNodeId;

  GlobalTaskItem copyWith({
    String? title,
    bool? done,
    int? dueAtMs,
    bool clearDueAt = false,
    int? reminderAtMs,
    bool clearReminder = false,
    String? repeatRule,
    String? listGroup,
    String? source,
  }) =>
      GlobalTaskItem(
        id: id,
        title: title ?? this.title,
        done: done ?? this.done,
        dueAtMs: clearDueAt ? null : (dueAtMs ?? this.dueAtMs),
        reminderAtMs: clearReminder ? null : (reminderAtMs ?? this.reminderAtMs),
        repeatRule: repeatRule ?? this.repeatRule,
        listGroup: listGroup ?? this.listGroup,
        source: source ?? this.source,
        sourceViewId: sourceViewId,
        sourceNodeId: sourceNodeId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'done': done,
        if (dueAtMs != null) 'dueAtMs': dueAtMs,
        if (reminderAtMs != null) 'reminderAtMs': reminderAtMs,
        if (repeatRule != 'none') 'repeatRule': repeatRule,
        if (listGroup != 'Inbox') 'listGroup': listGroup,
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
    this.reminderEnabled = false,
    this.repeatRule = 'daily',
    this.dueAtMs,
    this.archived = false,
    this.completedDates = const [],
  });

  factory HabitItem.fromJson(Map<String, dynamic> json) => HabitItem(
        id: json['id']?.toString() ?? nanoid(8),
        name: json['name']?.toString() ?? 'Daily Habit',
        notes: json['notes']?.toString() ?? '',
        reminderHour: (json['reminderHour'] as num?)?.toInt() ?? 9,
        reminderMinute: (json['reminderMinute'] as num?)?.toInt() ?? 0,
        reminderEnabled: json['reminderEnabled'] as bool? ?? false,
        repeatRule: json['repeatRule']?.toString() ?? 'daily',
        dueAtMs: (json['dueAtMs'] as num?)?.toInt(),
        archived: json['archived'] as bool? ?? false,
        completedDates: (json['completedDates'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );

  final String id;
  final String name;
  final String notes;
  final int reminderHour;
  final int reminderMinute;
  final bool reminderEnabled;
  final String repeatRule;
  final int? dueAtMs;
  final bool archived;
  final List<String> completedDates;

  bool get hasHistory => completedDates.isNotEmpty;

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

  HabitItem copyWith({
    String? name,
    String? notes,
    int? reminderHour,
    int? reminderMinute,
    bool? reminderEnabled,
    String? repeatRule,
    int? dueAtMs,
    bool clearDueAt = false,
    bool? archived,
    List<String>? completedDates,
  }) =>
      HabitItem(
        id: id,
        name: name ?? this.name,
        notes: notes ?? this.notes,
        reminderHour: reminderHour ?? this.reminderHour,
        reminderMinute: reminderMinute ?? this.reminderMinute,
        reminderEnabled: reminderEnabled ?? this.reminderEnabled,
        repeatRule: repeatRule ?? this.repeatRule,
        dueAtMs: clearDueAt ? null : (dueAtMs ?? this.dueAtMs),
        archived: archived ?? this.archived,
        completedDates: completedDates ?? this.completedDates,
      );

  HabitItem toggleDate(DateTime dt) {
    final k = dateKey(dt);
    final set = completedDates.toSet();
    if (set.contains(k)) {
      set.remove(k);
    } else {
      set.add(k);
    }
    final sorted = set.toList()..sort();
    return copyWith(completedDates: sorted);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'notes': notes,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        if (reminderEnabled) 'reminderEnabled': reminderEnabled,
        if (repeatRule != 'daily') 'repeatRule': repeatRule,
        if (dueAtMs != null) 'dueAtMs': dueAtMs,
        if (archived) 'archived': archived,
        'completedDates': completedDates,
      };
}

class NotelyCounterItem {
  const NotelyCounterItem({
    required this.id,
    this.label = 'Counter',
    this.value = 0,
    this.step = 1,
    this.minValue,
    this.maxValue,
    this.historyMs = const [],
  });

  factory NotelyCounterItem.fromJson(Map<String, dynamic> json) =>
      NotelyCounterItem(
        id: json['id']?.toString() ?? nanoid(8),
        label: json['label']?.toString() ?? 'Counter',
        value: (json['value'] as num?)?.toInt() ?? 0,
        step: (json['step'] as num?)?.toInt() ?? 1,
        minValue: (json['minValue'] as num?)?.toInt(),
        maxValue: (json['maxValue'] as num?)?.toInt(),
        historyMs: (json['historyMs'] as List<dynamic>? ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
      );

  final String id;
  final String label;
  final int value;
  final int step;
  final int? minValue;
  final int? maxValue;
  final List<int> historyMs;

  int clampVal(int raw) {
    var next = raw;
    if (minValue != null && next < minValue!) next = minValue!;
    if (maxValue != null && next > maxValue!) next = maxValue!;
    return next;
  }

  NotelyCounterItem copyWith({
    String? label,
    int? value,
    int? step,
    int? minValue,
    bool clearMin = false,
    int? maxValue,
    bool clearMax = false,
    List<int>? historyMs,
  }) =>
      NotelyCounterItem(
        id: id,
        label: label ?? this.label,
        value: value ?? this.value,
        step: step ?? this.step,
        minValue: clearMin ? null : (minValue ?? this.minValue),
        maxValue: clearMax ? null : (maxValue ?? this.maxValue),
        historyMs: historyMs ?? this.historyMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'value': value,
        'step': step,
        if (minValue != null) 'minValue': minValue,
        if (maxValue != null) 'maxValue': maxValue,
        if (historyMs.isNotEmpty) 'historyMs': historyMs,
      };
}

class ProductivityStore {
  ProductivityStore._();

  static final ProductivityStore instance = ProductivityStore._();

  static const String _tasksKey = CalendarMeetingsStore.globalTasksKey;
  static const String tasksPrefsKey = _tasksKey;
  static const String _habitsKey = 'notely_habits_v1';
  static const String habitsPrefsKey = _habitsKey;
  static const String countersPrefsKey = 'notely_counters_v1';
  static const String _listConfigPrefix = 'notely_list_cfg_v1_';
  static const MethodChannel _widgetChannel =
      MethodChannel('io.notely.app/widget');

  final ValueNotifier<List<GlobalTaskItem>> tasksNotifier =
      ValueNotifier(const []);
  final ValueNotifier<List<HabitItem>> habitsNotifier =
      ValueNotifier(const []);
  final ValueNotifier<List<NotelyCounterItem>> countersNotifier =
      ValueNotifier(const []);

  Future<NotelyListViewConfig> loadListConfig(String viewKey) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_listConfigPrefix$viewKey');
    if (raw == null || raw.isEmpty) {
      return const NotelyListViewConfig();
    }
    try {
      return NotelyListViewConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const NotelyListViewConfig();
    }
  }

  Future<void> saveListConfig(
    String viewKey,
    NotelyListViewConfig config,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_listConfigPrefix$viewKey',
      jsonEncode(config.toJson()),
    );
  }

  Future<List<GlobalTaskItem>> loadQuickTasks() async {
    await drainNativeWidgetPendingActions();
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
    NotelyCloudExtrasSync.instance.notifyLocalChange();
    await syncNativeWidgetData();
  }

  Future<GlobalTaskItem> addQuickTask({
    required String title,
    DateTime? dueDate,
    String listGroup = 'Inbox',
    String repeatRule = 'none',
    int? reminderAtMs,
  }) async {
    final cur = await loadQuickTasks();
    final item = GlobalTaskItem(
      id: 'task_${nanoid(8)}',
      title: title.trim(),
      dueAtMs: dueDate?.millisecondsSinceEpoch,
      reminderAtMs: reminderAtMs,
      repeatRule: repeatRule,
      listGroup: listGroup,
    );
    final next = [item, ...cur];
    await saveQuickTasks(next);
    return item;
  }

  Future<void> updateQuickTask(GlobalTaskItem updated) async {
    final cur = await loadQuickTasks();
    final next = cur.map((t) => t.id == updated.id ? updated : t).toList();
    await saveQuickTasks(next);
  }

  /// Deletes quick tasks matching [ids] and returns an async undo callback
  /// that restores every deleted task in its original relative position.
  Future<Future<void> Function()> deleteQuickTasksWithUndo(
    Set<String> ids,
  ) async {
    final snapshot = List<GlobalTaskItem>.from(await loadQuickTasks());
    final next = snapshot.where((t) => !ids.contains(t.id)).toList();
    await saveQuickTasks(next);
    for (final id in ids) {
      await NotelyCloudExtrasSync.instance.recordLocalDeletion(
        itemId: id,
        itemType: SyncItemType.task,
      );
    }
    return () async {
      final current = await loadQuickTasks();
      final existingIds = current.map((e) => e.id).toSet();
      final restored = List<GlobalTaskItem>.from(current);
      for (var i = 0; i < snapshot.length; i++) {
        final item = snapshot[i];
        if (ids.contains(item.id) && !existingIds.contains(item.id)) {
          final insertAt = i.clamp(0, restored.length);
          restored.insert(insertAt, item);
        }
      }
      await saveQuickTasks(restored);
    };
  }

  Future<void> bulkUpdateQuickTasks(
    Set<String> ids,
    GlobalTaskItem Function(GlobalTaskItem) transform,
  ) async {
    final cur = await loadQuickTasks();
    final next = cur.map((t) => ids.contains(t.id) ? transform(t) : t).toList();
    await saveQuickTasks(next);
  }

  /// Edits or toggles an in-document `- [ ]` to-do node if open in [NotelyActiveEditorRegistry].
  Future<bool> updateDocumentTodoNode({
    required String viewId,
    required String nodeId,
    String? newTitle,
    bool? checked,
  }) async {
    final editor = NotelyActiveEditorRegistry.get(viewId);
    if (editor == null) return false;
    final match = editor.document.root.children
        .where((n) => n.id == nodeId)
        .firstOrNull;
    if (match == null) return false;
    final txn = editor.transaction;
    if (newTitle != null) {
      final oldLen = match.delta?.length ?? 0;
      if (oldLen > 0) txn.deleteText(match, 0, oldLen);
      txn.insertText(match, 0, newTitle);
    }
    if (checked != null) {
      txn.updateNode(match, {...match.attributes, 'checked': checked});
    }
    await editor.apply(txn);
    return true;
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
    NotelyCloudExtrasSync.instance.notifyLocalChange();
    await syncNativeWidgetData();
  }

  Future<void> updateHabit(HabitItem updated) async {
    final habits = await loadHabits();
    final next =
        habits.map((h) => h.id == updated.id ? updated : h).toList();
    await saveHabits(next);
  }

  Future<void> archiveHabits(Set<String> ids, {bool archived = true}) async {
    final habits = await loadHabits();
    final next = habits
        .map((h) => ids.contains(h.id) ? h.copyWith(archived: archived) : h)
        .toList();
    await saveHabits(next);
  }

  /// Permanently removes habits in [ids] and returns an async undo callback
  /// that restores each deleted habit along with its full `completedDates`
  /// history and streak.
  Future<Future<void> Function()> deleteHabitsWithUndo(Set<String> ids) async {
    final snapshot = List<HabitItem>.from(await loadHabits());
    final next = snapshot.where((h) => !ids.contains(h.id)).toList();
    await saveHabits(next);
    for (final id in ids) {
      await NotelyCloudExtrasSync.instance.recordLocalDeletion(
        itemId: id,
        itemType: SyncItemType.habit,
      );
    }
    return () async {
      final current = await loadHabits();
      final existingIds = current.map((e) => e.id).toSet();
      final restored = List<HabitItem>.from(current);
      for (var i = 0; i < snapshot.length; i++) {
        final item = snapshot[i];
        if (ids.contains(item.id) && !existingIds.contains(item.id)) {
          restored.insert(i.clamp(0, restored.length), item);
        }
      }
      await saveHabits(restored);
    };
  }

  Future<void> toggleHabitToday(
    String habitId, [
    DateTime? dateOverride,
  ]) async {
    final targetDate = dateOverride ?? DateTime.now();
    final habits = await loadHabits();
    final next = habits
        .map((h) => h.id == habitId ? h.toggleDate(targetDate) : h)
        .toList();
    await saveHabits(next);
  }

  Future<void> bulkCompleteHabits(
    Set<String> ids,
    bool completedToday, [
    DateTime? dateOverride,
  ]) async {
    final targetDate = dateOverride ?? DateTime.now();
    final key = HabitItem.dateKey(targetDate);
    final habits = await loadHabits();
    final next = habits.map((h) {
      if (!ids.contains(h.id)) return h;
      final set = h.completedDates.toSet();
      if (completedToday) {
        set.add(key);
      } else {
        set.remove(key);
      }
      final sorted = set.toList()..sort();
      return h.copyWith(completedDates: sorted);
    }).toList();
    await saveHabits(next);
  }

  Future<List<NotelyCounterItem>> loadCounters() async {
    await drainNativeWidgetPendingActions();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(countersPrefsKey);
    final list = <NotelyCounterItem>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        for (final item in (jsonDecode(raw) as List<dynamic>)
            .whereType<Map<String, dynamic>>()) {
          list.add(NotelyCounterItem.fromJson(item));
        }
      } catch (_) {}
    }
    countersNotifier.value = list;
    return list;
  }

  Future<void> saveCounters(List<NotelyCounterItem> items) async {
    countersNotifier.value = items;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      countersPrefsKey,
      jsonEncode(items.map((c) => c.toJson()).toList()),
    );
    NotelyCloudExtrasSync.instance.notifyLocalChange();
    await syncNativeWidgetData();
  }

  Future<NotelyCounterItem> upsertCounter(NotelyCounterItem item) async {
    final cur = await loadCounters();
    final exists = cur.any((c) => c.id == item.id);
    final next = exists
        ? cur.map((c) => c.id == item.id ? item : c).toList()
        : [...cur, item];
    await saveCounters(next);
    return item;
  }

  Future<NotelyCounterItem?> incrementCounter(
    String id, {
    int? deltaOverride,
  }) async {
    final cur = await loadCounters();
    NotelyCounterItem? updated;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final next = cur.map((c) {
      if (c.id != id) return c;
      final nextVal = c.clampVal(c.value + (deltaOverride ?? c.step));
      updated = c.copyWith(
        value: nextVal,
        historyMs: [...c.historyMs.take(199), nowMs],
      );
      return updated!;
    }).toList();
    if (updated != null) {
      await saveCounters(next);
    }
    return updated;
  }

  Future<void> reloadCountersFromPrefs() async {
    await loadCounters();
  }

  Future<void> reloadAllFromPrefs() async {
    await loadQuickTasks();
    await loadHabits();
    await loadCounters();
  }

  /// Applies queued complete/delete/increment actions triggered from the native
  /// Android home-screen widget so widget edits stay in sync with the local store.
  Future<void> drainNativeWidgetPendingActions({
    String? pendingActionsJsonOverride,
  }) async {
    if (pendingActionsJsonOverride == null && (kIsWeb || !Platform.isAndroid)) {
      return;
    }
    try {
      final raw = pendingActionsJsonOverride ??
          await _widgetChannel.invokeMethod<String>(
            'drainWidgetActions',
          );
      if (raw == null || raw.isEmpty) return;
      final actions = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>();
      final prefs = await SharedPreferences.getInstance();
      final tasksRaw = prefs.getString(_tasksKey);
      var tasks = tasksRaw == null || tasksRaw.isEmpty
          ? <GlobalTaskItem>[]
          : (jsonDecode(tasksRaw) as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(GlobalTaskItem.fromJson)
              .toList();
      final habitsRaw = prefs.getString(_habitsKey);
      var habits = habitsRaw == null || habitsRaw.isEmpty
          ? <HabitItem>[]
          : (jsonDecode(habitsRaw) as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(HabitItem.fromJson)
              .toList();
      final countersRaw = prefs.getString(countersPrefsKey);
      var counters = countersRaw == null || countersRaw.isEmpty
          ? <NotelyCounterItem>[]
          : (jsonDecode(countersRaw) as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(NotelyCounterItem.fromJson)
              .toList();

      bool tasksDirty = false;
      bool habitsDirty = false;
      bool countersDirty = false;
      final today = DateTime.now();
      final nowMs = today.millisecondsSinceEpoch;

      for (final act in actions) {
        final op = act['action']?.toString() ?? '';
        final kind = act['kind']?.toString() ?? '';
        final id = act['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        if (kind == 'task') {
          if (op == 'toggle') {
            tasks = tasks
                .map((t) => t.id == id ? t.copyWith(done: !t.done) : t)
                .toList();
            tasksDirty = true;
          } else if (op == 'delete') {
            tasks = tasks.where((t) => t.id != id).toList();
            tasksDirty = true;
          }
        } else if (kind == 'habit') {
          if (op == 'toggle') {
            habits = habits
                .map((h) => h.id == id ? h.toggleDate(today) : h)
                .toList();
            habitsDirty = true;
          } else if (op == 'delete') {
            habits = habits.where((h) => h.id != id).toList();
            habitsDirty = true;
          }
        } else if (kind == 'counter' && op == 'increment') {
          counters = counters.map((c) {
            if (c.id != id) return c;
            final delta = (act['delta'] as num?)?.toInt() ?? c.step;
            return c.copyWith(
              value: c.clampVal(c.value + delta),
              historyMs: [...c.historyMs, nowMs],
            );
          }).toList();
          countersDirty = true;
        }
      }

      if (tasksDirty) {
        tasksNotifier.value = tasks;
        await prefs.setString(
          _tasksKey,
          jsonEncode(tasks.map((t) => t.toJson()).toList()),
        );
      }
      if (habitsDirty) {
        habitsNotifier.value = habits;
        await prefs.setString(
          _habitsKey,
          jsonEncode(habits.map((h) => h.toJson()).toList()),
        );
      }
      if (countersDirty) {
        countersNotifier.value = counters;
        await prefs.setString(
          countersPrefsKey,
          jsonEncode(counters.map((c) => c.toJson()).toList()),
        );
      }
    } catch (_) {}
  }

  String buildNativeWidgetSnapshotJson([DateTime? nowOverride]) {
    final today = nowOverride ?? DateTime.now();
    return jsonEncode({
      'tasks': tasksNotifier.value
          .where((t) => !t.done)
          .take(5)
          .map((t) => {'id': t.id, 'title': t.title, 'done': t.done})
          .toList(),
      'habits': habitsNotifier.value
          .where((h) => !h.archived)
          .take(3)
          .map(
            (h) => {
              'id': h.id,
              'name': h.name,
              'done': h.isCompletedOn(today),
              'streak': h.currentStreak(today),
            },
          )
          .toList(),
      'counters': countersNotifier.value
          .take(2)
          .map(
            (c) => {
              'id': c.id,
              'label': c.label,
              'value': c.value,
              'step': c.step,
            },
          )
          .toList(),
    });
  }

  /// Syncs a compact JSON snapshot for Android `NotelyWidgetProvider` so home-screen
  /// widgets show live tasks, today's habits, and counters even offline.
  Future<void> syncNativeWidgetData() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _widgetChannel.invokeMethod<void>('updateWidgetSnapshot', {
        'snapshotJson': buildNativeWidgetSnapshotJson(),
      });
    } catch (_) {}
  }
}
