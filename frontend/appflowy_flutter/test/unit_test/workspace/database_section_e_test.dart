import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Per-database row open mode persists side/center/full options', () async {
    await NotelyDatabaseViewPrefs.setRowOpenMode(
      'db_1',
      DatabaseRowOpenMode.fullPage,
    );
    await NotelyDatabaseViewPrefs.setRowOpenMode(
      'db_2',
      DatabaseRowOpenMode.sidePeek,
    );

    expect(
      await NotelyDatabaseViewPrefs.getRowOpenMode('db_1'),
      DatabaseRowOpenMode.fullPage,
    );
    expect(
      await NotelyDatabaseViewPrefs.getRowOpenMode('db_2'),
      DatabaseRowOpenMode.sidePeek,
    );
  });

  test('Dashboard layout persists custom widget grid, sizing & extended views', () async {
    await NotelyDatabaseViewPrefs.setExtendedKind(
      'view_dash',
      NotelyExtendedViewKind.dashboard,
    );
    expect(
      NotelyDatabaseViewPrefs.extendedKindNotifier('view_dash').value,
      NotelyExtendedViewKind.dashboard,
    );

    final widgets = [
      const DashboardWidgetItem(
        id: 'w1',
        size: DashboardWidgetSize.large2x2,
        chartConfig: ChartWidgetConfig(
          id: 'w1',
          title: 'Spend by Category',
          databaseViewId: 'view_dash',
          chartKind: NotelyChartKind.donut,
          aggregation: ChartAggregation.sum,
        ),
      ),
    ];
    await NotelyDatabaseViewPrefs.saveDashboardWidgets('view_dash', widgets);
    final loaded = await NotelyDatabaseViewPrefs.loadDashboardWidgets('view_dash');
    expect(loaded.length, 1);
    expect(loaded.first.size, DashboardWidgetSize.large2x2);
    expect(loaded.first.chartConfig.chartKind, NotelyChartKind.donut);
    expect(loaded.first.chartConfig.aggregation, ChartAggregation.sum);
  });

  test('Recurring database template cadence check', () {
    final now = DateTime(2026, 6, 15, 10);
    final dailyFresh = DatabaseRowTemplate(
      id: 't1',
      name: 'Standup',
      recurrence: TemplateRecurrence.daily,
    );
    expect(DatabaseRowTemplateService.isRecurringTemplateDue(dailyFresh, now), isTrue);

    final dailyRecent = dailyFresh.copyWith(
      lastRunMs: now.subtract(const Duration(hours: 4)).millisecondsSinceEpoch,
    );
    expect(DatabaseRowTemplateService.isRecurringTemplateDue(dailyRecent, now), isFalse);

    final weeklyDue = dailyFresh.copyWith(
      recurrence: TemplateRecurrence.weekly,
      lastRunMs: now.subtract(const Duration(days: 8)).millisecondsSinceEpoch,
    );
    expect(DatabaseRowTemplateService.isRecurringTemplateDue(weeklyDue, now), isTrue);
  });
}
