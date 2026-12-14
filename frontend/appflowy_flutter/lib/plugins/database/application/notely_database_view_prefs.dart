import 'dart:async';
import 'dart:convert';

import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/widgets/row/row_detail.dart';
import 'package:appflowy/plugins/database_document/database_document_plugin.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
import 'package:appflowy/startup/plugin/plugin.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy_backend/protobuf/flowy-user/user_profile.pb.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DatabaseRowOpenMode {
  centerPeek('center', 'Centered modal'),
  sidePeek('side', 'Side peek'),
  fullPage('full', 'Full page');

  const DatabaseRowOpenMode(this.id, this.label);
  final String id;
  final String label;

  static DatabaseRowOpenMode fromId(String? raw) {
    return DatabaseRowOpenMode.values.firstWhere(
      (m) => m.id == raw,
      orElse: () => DatabaseRowOpenMode.centerPeek,
    );
  }
}

enum NotelyExtendedViewKind {
  standard('standard', 'Default layout'),
  feed('feed', 'Feed'),
  dashboard('dashboard', 'Dashboard');

  const NotelyExtendedViewKind(this.id, this.label);
  final String id;
  final String label;

  static NotelyExtendedViewKind fromId(String? raw) {
    return NotelyExtendedViewKind.values.firstWhere(
      (k) => k.id == raw,
      orElse: () => NotelyExtendedViewKind.standard,
    );
  }
}

enum DashboardWidgetSize {
  compact1x1('1x1', '1×1', 1, 260),
  wide2x1('2x1', '2×1 Wide', 2, 260),
  tall1x2('1x2', '1×2 Tall', 1, 400),
  large2x2('2x2', '2×2 Large', 2, 400);

  const DashboardWidgetSize(
    this.id,
    this.label,
    this.columnSpan,
    this.cardHeight,
  );
  final String id;
  final String label;
  final int columnSpan;
  final double cardHeight;

  static DashboardWidgetSize fromId(String? raw) {
    return DashboardWidgetSize.values.firstWhere(
      (s) => s.id == raw,
      orElse: () => DashboardWidgetSize.compact1x1,
    );
  }
}

class DashboardWidgetItem {
  const DashboardWidgetItem({
    required this.id,
    required this.chartConfig,
    this.size = DashboardWidgetSize.compact1x1,
  });

  factory DashboardWidgetItem.fromJson(Map<String, dynamic> json) {
    return DashboardWidgetItem(
      id: json['id']?.toString() ?? 'w1',
      chartConfig: ChartWidgetConfig.fromJson(
        json['chartConfig'] as Map<String, dynamic>? ?? const {},
      ),
      size: DashboardWidgetSize.fromId(json['size']?.toString()),
    );
  }

  final String id;
  final ChartWidgetConfig chartConfig;
  final DashboardWidgetSize size;

  DashboardWidgetItem copyWith({
    String? id,
    ChartWidgetConfig? chartConfig,
    DashboardWidgetSize? size,
  }) {
    return DashboardWidgetItem(
      id: id ?? this.id,
      chartConfig: chartConfig ?? this.chartConfig,
      size: size ?? this.size,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'chartConfig': chartConfig.toJson(),
        'size': size.id,
      };
}

/// Offline per-view / per-database preferences for extended Notion-like
/// features (Feed view, Dashboard view, Dashboard widget grid, and per-database
/// default Row open mode: Side Peek / Center Modal / Full Page).
class NotelyDatabaseViewPrefs {
  const NotelyDatabaseViewPrefs._();

  static const String _rowModePrefix = 'notely_db_row_open_v1_';
  static const String _extKindPrefix = 'notely_db_ext_kind_v1_';
  static const String _dashboardPrefix = 'notely_db_dashboard_v1_';
  static const String _timelineGroupPrefix = 'notely_db_timeline_group_v1_';

  static final Map<String, DatabaseRowOpenMode> _rowModeCache = {};
  static final Map<String, ValueNotifier<NotelyExtendedViewKind>> _extNotifiers =
      {};

  static ValueNotifier<NotelyExtendedViewKind> extendedKindNotifier(
    String viewId,
  ) {
    final notifier = _extNotifiers.putIfAbsent(
      viewId,
      () => ValueNotifier<NotelyExtendedViewKind>(NotelyExtendedViewKind.standard),
    );
    unawaited(_hydrateExtKind(viewId, notifier));
    return notifier;
  }

  static Future<void> _hydrateExtKind(
    String viewId,
    ValueNotifier<NotelyExtendedViewKind> notifier,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final kind = NotelyExtendedViewKind.fromId(
      prefs.getString('$_extKindPrefix$viewId'),
    );
    if (notifier.value != kind) {
      notifier.value = kind;
    }
  }

  static Future<void> setExtendedKind(
    String viewId,
    NotelyExtendedViewKind kind,
  ) async {
    final notifier = extendedKindNotifier(viewId);
    notifier.value = kind;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_extKindPrefix$viewId', kind.id);
  }

  static DatabaseRowOpenMode getCachedRowOpenMode(String viewOrDbId) {
    return _rowModeCache[viewOrDbId] ?? DatabaseRowOpenMode.centerPeek;
  }

  static Future<DatabaseRowOpenMode> getRowOpenMode(String viewOrDbId) async {
    final cached = _rowModeCache[viewOrDbId];
    if (cached != null) return cached;
    final prefs = await SharedPreferences.getInstance();
    final mode = DatabaseRowOpenMode.fromId(
      prefs.getString('$_rowModePrefix$viewOrDbId'),
    );
    _rowModeCache[viewOrDbId] = mode;
    return mode;
  }

  static Future<void> setRowOpenMode(
    String viewOrDbId,
    DatabaseRowOpenMode mode,
  ) async {
    _rowModeCache[viewOrDbId] = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_rowModePrefix$viewOrDbId', mode.id);
  }

  static Future<String?> getTimelineGroupFieldId(String viewId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_timelineGroupPrefix$viewId');
  }

  static Future<void> setTimelineGroupFieldId(
    String viewId,
    String? fieldId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (fieldId == null || fieldId.isEmpty) {
      await prefs.remove('$_timelineGroupPrefix$viewId');
    } else {
      await prefs.setString('$_timelineGroupPrefix$viewId', fieldId);
    }
  }

  static Future<List<DashboardWidgetItem>> loadDashboardWidgets(
    String viewId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_dashboardPrefix$viewId');
    if (raw == null || raw.isEmpty) {
      return defaultDashboardWidgets(viewId);
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final items = list
          .whereType<Map<String, dynamic>>()
          .map(DashboardWidgetItem.fromJson)
          .toList();
      return items.isEmpty ? defaultDashboardWidgets(viewId) : items;
    } catch (_) {
      return defaultDashboardWidgets(viewId);
    }
  }

  static Future<void> saveDashboardWidgets(
    String viewId,
    List<DashboardWidgetItem> widgets,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_dashboardPrefix$viewId',
      jsonEncode(widgets.map((w) => w.toJson()).toList()),
    );
  }

  static List<DashboardWidgetItem> defaultDashboardWidgets(String viewId) => [
        DashboardWidgetItem(
          id: 'w_kpi',
          chartConfig: ChartWidgetConfig(
            id: 'w_kpi',
            title: 'Total Records',
            databaseViewId: viewId,
            chartKind: NotelyChartKind.kpi,
          ),
        ),
        DashboardWidgetItem(
          id: 'w_donut',
          chartConfig: ChartWidgetConfig(
            id: 'w_donut',
            title: 'Breakdown',
            databaseViewId: viewId,
            chartKind: NotelyChartKind.donut,
          ),
        ),
        DashboardWidgetItem(
          id: 'w_bar',
          size: DashboardWidgetSize.wide2x1,
          chartConfig: ChartWidgetConfig(
            id: 'w_bar',
            title: 'Distribution',
            databaseViewId: viewId,
          ),
        ),
      ];

  /// Opens a database row respecting the database's configured [DatabaseRowOpenMode].
  static Future<void> openRowDetail(
    BuildContext context, {
    required DatabaseController databaseController,
    required RowController rowController,
    UserProfilePB? userProfile,
    bool allowOpenAsFullPage = true,
  }) async {
    final workspaceBloc = context.read<UserWorkspaceBloc>();
    final mode = await getRowOpenMode(databaseController.viewId);
    if (!context.mounted) return;

    if (mode == DatabaseRowOpenMode.fullPage && allowOpenAsFullPage) {
      final dbId = await DatabaseViewBackendService(
        viewId: databaseController.viewId,
      ).getDatabaseId().then((res) => res.fold((s) => s, (_) => null));
      if (dbId != null && context.mounted) {
        getIt<TabsBloc>().add(
          TabsEvent.openPlugin(
            plugin: DatabaseDocumentPlugin(
              data: DatabaseDocumentContext(
                view: databaseController.view,
                databaseId: dbId,
                rowId: rowController.rowId,
                documentId: rowController.rowMeta.documentId,
              ),
              pluginType: PluginType.databaseDocument,
            ),
            setLatest: false,
          ),
        );
        return;
      }
    }

    if (!context.mounted) return;
    await FlowyOverlay.show(
      context: context,
      builder: (_) => BlocProvider.value(
        value: workspaceBloc,
        child: RowDetailPage(
          databaseController: databaseController,
          rowController: rowController,
          allowOpenAsFullPage: allowOpenAsFullPage,
          userProfile: userProfile,
        ),
      ),
    );
  }
}
