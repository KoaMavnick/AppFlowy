import 'package:appflowy/plugins/productivity/notely_notifications_scheduler.dart';
import 'package:appflowy/plugins/productivity/productivity_blocks.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Global quick tasks persist & merge cleanly without workspace crash', () async {
    final added = await ProductivityStore.instance.addQuickTask(
      title: 'Finish manuscript chapter 4',
      dueDate: DateTime(2026, 8, 1, 9, 30),
    );
    expect(added.title, 'Finish manuscript chapter 4');

    final list = await ProductivityStore.instance.aggregateWorkspaceTasks(
      includeWorkspaceScan: false,
    );
    expect(list.length, 1);
    expect(list.first.done, isFalse);

    expect(globalTasksBlockNode().type, GlobalTasksBlockKeys.type);
    expect(habitTrackerBlockNode().type, HabitTrackerBlockKeys.type);
  });

  test('Habit tracker streak math, daily toggle & scheduler run offline', () async {
    final day1 = DateTime(2026, 6, 10);
    final day2 = DateTime(2026, 6, 11);
    final day3 = DateTime(2026, 6, 12);

    final hab = HabitItem(
      id: 'h1',
      name: 'Write daily',
      completedDates: [
        HabitItem.dateKey(day1),
        HabitItem.dateKey(day2),
        HabitItem.dateKey(day3),
      ],
    );
    expect(hab.currentStreak(day3), 3);
    expect(hab.isCompletedOn(day2), isTrue);

    await ProductivityStore.instance.saveHabits([hab]);
    await ProductivityStore.instance.toggleHabitToday('h1', day3);
    final reloaded = await ProductivityStore.instance.loadHabits();
    expect(reloaded.first.isCompletedOn(day3), isFalse);
    expect(reloaded.first.currentStreak(day3), 2);

    // Due notification pass runs cleanly without throwing in headless test mode
    await NotelyNotificationsScheduler.instance.checkDueNotifications(
      nowOverride: day3,
    );
  });

  test('Legacy task/habit JSON loads untouched & delete/archive/undo preserves history', () async {
    SharedPreferences.setMockInitialValues({
      'notely_global_tasks_v1':
          '[{"id":"legacy_t1","title":"Old task","done":false,"source":"quick_add"}]',
      'notely_habits_v1':
          '[{"id":"legacy_h1","name":"Old habit","notes":"","reminderHour":9,"reminderMinute":0,"completedDates":["2026-06-10","2026-06-11"]}]',
    });

    final tasks = await ProductivityStore.instance.loadQuickTasks();
    expect(tasks.single.title, 'Old task');
    expect(tasks.single.repeatRule, 'none');
    expect(tasks.single.listGroup, 'Inbox');

    await ProductivityStore.instance.updateQuickTask(
      tasks.single.copyWith(title: 'Edited inline', repeatRule: 'weekly'),
    );
    expect(
      (await ProductivityStore.instance.loadQuickTasks()).single.title,
      'Edited inline',
    );

    final undoTask = await ProductivityStore.instance.deleteQuickTasksWithUndo(
      {'legacy_t1'},
    );
    expect(await ProductivityStore.instance.loadQuickTasks(), isEmpty);
    await undoTask();
    expect(
      (await ProductivityStore.instance.loadQuickTasks()).single.title,
      'Edited inline',
    );

    final habits = await ProductivityStore.instance.loadHabits();
    expect(habits.single.archived, isFalse);
    expect(habits.single.hasHistory, isTrue);

    await ProductivityStore.instance.archiveHabits({'legacy_h1'}, archived: true);
    expect(
      (await ProductivityStore.instance.loadHabits()).single.archived,
      isTrue,
    );

    final undoHabit = await ProductivityStore.instance.deleteHabitsWithUndo(
      {'legacy_h1'},
    );
    expect(await ProductivityStore.instance.loadHabits(), isEmpty);
    await undoHabit();
    final restored = (await ProductivityStore.instance.loadHabits()).single;
    expect(restored.completedDates, ['2026-06-10', '2026-06-11']);

    // Default list config is none + comfortable; custom settings persist per viewKey
    final defCfg = await ProductivityStore.instance.loadListConfig('tasks_default');
    expect(defCfg.maxHeightPreset, NotelyListMaxHeightPreset.none);
    expect(defCfg.density, NotelyListDensity.comfortable);
    await ProductivityStore.instance.saveListConfig(
      'tasks_default',
      const NotelyListViewConfig(
        maxHeightPreset: NotelyListMaxHeightPreset.custom,
        customMaxHeightPx: 280,
        density: NotelyListDensity.compact,
      ),
    );
    final savedCfg = await ProductivityStore.instance.loadListConfig('tasks_default');
    expect(savedCfg.resolvedMaxHeight, 280);
    expect(savedCfg.density, NotelyListDensity.compact);
  });
}
