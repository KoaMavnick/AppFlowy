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
}
