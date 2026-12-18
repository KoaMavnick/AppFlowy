import 'dart:convert';

import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/shared/notely_cloud_extras_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 16 - Widget snapshot & interactive pending actions sync', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferences.getInstance();
      await ProductivityStore.instance.saveQuickTasks(const []);
      await ProductivityStore.instance.saveHabits(const []);
      await ProductivityStore.instance.saveCounters(const []);
    });

    tearDown(() {
      NotelyCloudExtrasSync.instance.stop();
    });

    test('serializes tasks, habits, and counters and drains widget increments',
        () async {
      await ProductivityStore.instance.saveQuickTasks([
        const GlobalTaskItem(id: 't1', title: 'Draft scene'),
      ]);
      await ProductivityStore.instance.saveCounters([
        const NotelyCounterItem(
          id: 'c1',
          label: 'Water cups',
          value: 3,
          maxValue: 10,
        ),
      ]);

      final snap = jsonDecode(
        ProductivityStore.instance.buildNativeWidgetSnapshotJson(),
      ) as Map<String, dynamic>;

      expect((snap['tasks'] as List).length, 1);
      expect((snap['counters'] as List).first['value'], 3);
      expect((snap['counters'] as List).first['label'], 'Water cups');

      await ProductivityStore.instance.drainNativeWidgetPendingActions(
        pendingActionsJsonOverride: jsonEncode([
          {'action': 'toggle', 'kind': 'task', 'id': 't1'},
          {'action': 'increment', 'kind': 'counter', 'id': 'c1', 'delta': 2},
        ]),
      );

      expect(ProductivityStore.instance.tasksNotifier.value.first.done, isTrue);
      expect(
        ProductivityStore.instance.countersNotifier.value.first.value,
        5,
      );
      expect(
        ProductivityStore.instance.countersNotifier.value.first.historyMs,
        isNotEmpty,
      );
    });
  });
}
