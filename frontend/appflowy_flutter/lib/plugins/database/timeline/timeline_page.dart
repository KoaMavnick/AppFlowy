import 'dart:convert';
import 'dart:math';

import 'package:appflowy/mobile/presentation/database/card/card.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/field/field_info.dart';
import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/application/row/row_cache.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/date_cell_service.dart';
import 'package:appflowy/plugins/database/grid/application/grid_bloc.dart';
import 'package:appflowy/plugins/database/grid/presentation/grid_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/widgets/toolbar/grid_setting_bar.dart';
import 'package:appflowy/plugins/database/tab_bar/desktop/setting_menu.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/shared/flowy_error_page.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:universal_platform/universal_platform.dart';

enum TimelineScale { day, week, month, quarter }

class TimelinePageTabBarBuilderImpl extends DatabaseTabBarItemBuilder {
  final _toggleExtension = ToggleExtensionNotifier();

  @override
  Widget content(
    BuildContext context,
    ViewPB view,
    DatabaseController controller,
    bool shrinkWrap,
    String? initialRowId,
  ) {
    return TimelinePage(
      key: ValueKey('timeline_${controller.viewId}'),
      view: view,
      databaseController: controller,
      shrinkWrap: shrinkWrap,
    );
  }

  @override
  Widget settingBar(BuildContext context, DatabaseController controller) {
    return GridSettingBar(
      key: ValueKey('timeline_bar_${controller.viewId}'),
      controller: controller,
      toggleExtension: _toggleExtension,
    );
  }

  @override
  Widget settingBarExtension(
    BuildContext context,
    DatabaseController controller,
  ) {
    return DatabaseViewSettingExtension(
      key: ValueKey('timeline_ext_${controller.viewId}'),
      viewId: controller.viewId,
      databaseController: controller,
      toggleExtension: _toggleExtension,
    );
  }

  @override
  void dispose() {
    _toggleExtension.dispose();
    super.dispose();
  }
}

class TimelinePage extends StatefulWidget {
  const TimelinePage({
    super.key,
    required this.view,
    required this.databaseController,
    this.shrinkWrap = false,
  });

  final ViewPB view;
  final DatabaseController databaseController;
  final bool shrinkWrap;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  TimelineScale _scale = TimelineScale.month;
  String? _selectedDateFieldId;
  String? _groupFieldId;
  bool _showUnscheduled = false;
  final ScrollController _horizontalController = ScrollController();

  late final DateTime _rangeStart;
  late final DateTime _rangeEnd;

  double get _dayWidth => switch (_scale) {
        TimelineScale.day => 88.0,
        TimelineScale.week => 46.0,
        TimelineScale.month => 24.0,
        TimelineScale.quarter => 11.0,
      };

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _rangeStart = today.subtract(const Duration(days: 60));
    _rangeEnd = today.add(const Duration(days: 150));

    NotelyDatabaseViewPrefs.getTimelineGroupFieldId(widget.view.id).then((v) {
      if (mounted && v != null) setState(() => _groupFieldId = v);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToToday());
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  void _jumpToToday() {
    if (!_horizontalController.hasClients) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final offsetDays = today.difference(_rangeStart).inDays;
    final target = (offsetDays * _dayWidth - 160).clamp(
      0.0,
      _horizontalController.position.maxScrollExtent,
    );
    _horizontalController.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<GridBloc>(
      create: (_) => GridBloc(
        view: widget.view,
        databaseController: widget.databaseController,
        shrinkWrapped: widget.shrinkWrap,
      )..add(const GridEvent.initial()),
      child: BlocBuilder<GridBloc, GridState>(
        builder: (context, state) {
          return state.loadingState.when(
            idle: () => const Center(child: CircularProgressIndicator.adaptive()),
            loading: () =>
                const Center(child: CircularProgressIndicator.adaptive()),
            finish: (result) => result.fold(
              (_) => _buildTimeline(context, state),
              (err) => AppFlowyErrorPage(error: err),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTimeline(BuildContext context, GridState state) {
    final bloc = context.read<GridBloc>();
    final dateFields = state.fields
        .where((f) => f.fieldType == FieldType.DateTime)
        .toList();

    final configuredDateFieldId =
        widget.databaseController.databaseLayoutSetting?.calendar.fieldId;
    final activeDateField = dateFields.firstWhere(
      (f) => f.id == (_selectedDateFieldId ?? configuredDateFieldId),
      orElse: () => dateFields.isNotEmpty
          ? dateFields.first
          : FieldInfo.initial(FieldPB()),
    );
    final hasDateField = dateFields.isNotEmpty;

    final primaryField = state.fields.cast<FieldInfo?>().firstWhere(
          (f) => f?.isPrimary == true,
          orElse: () => state.fields.isNotEmpty ? state.fields.first : null,
        );
    final groupableFields = state.fields
        .where(
          (f) =>
              f.fieldType == FieldType.Status ||
              f.fieldType == FieldType.SingleSelect ||
              f.fieldType == FieldType.MultiSelect ||
              f.fieldType == FieldType.Checkbox,
        )
        .toList();

    final totalDays = _rangeEnd.difference(_rangeStart).inDays + 1;
    final canvasWidth = totalDays * _dayWidth;
    final databaseSize = context.read<DatabasePluginWidgetBuilderSize?>();
    final horizontalPadding = databaseSize?.horizontalPadding ?? 24.0;
    final paddingLeft = widget.shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;

    return _TimelineBodyLoader(
      databaseController: widget.databaseController,
      rowInfos: state.rowInfos,
      primaryFieldId: primaryField?.id,
      dateFieldId: hasDateField ? activeDateField.id : null,
      groupField: groupableFields.cast<FieldInfo?>().firstWhere(
            (f) => f?.id == _groupFieldId,
            orElse: () => null,
          ),
      builder: (context, items) {
        final scheduled = items.where((it) => it.startDate != null).toList();
        final unscheduled = items.where((it) => it.startDate == null).toList();

        return Padding(
          padding: EdgeInsets.fromLTRB(paddingLeft, 6, horizontalPadding, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize:
                widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
            children: [
              _buildToolbar(
                context,
                dateFields: dateFields,
                groupFields: groupableFields,
                selectedDateFieldId: hasDateField ? activeDateField.id : null,
                unscheduledCount: unscheduled.length,
                onCreateRow: () =>
                    bloc.add(const GridEvent.createRow(openRowDetail: true)),
              ),
              const VSpace(8),
              if (!hasDateField)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AFThemeExtension.of(context).borderColor,
                    ),
                  ),
                  child: const FlowyText.regular(
                    'Add a Date property to view items on the Timeline.',
                  ),
                )
              else
                Builder(
                  builder: (context) {
                    final box = Container(
                      height: widget.shrinkWrap
                          ? (scheduled.length * 42.0 + 90.0).clamp(180.0, 420.0)
                          : null,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AFThemeExtension.of(context).borderColor,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _TimelineCanvas(
                        scheduled: scheduled,
                        grouped: _groupFieldId != null,
                        rangeStart: _rangeStart,
                        totalDays: totalDays,
                        dayWidth: _dayWidth,
                        canvasWidth: canvasWidth,
                        horizontalController: _horizontalController,
                        scale: _scale,
                        onOpenRow: (rowId) => _openRow(context, rowId, bloc),
                        onUpdateDates: (item, newStart, newEnd, isRange) async {
                          await DateCellBackendService(
                            viewId: widget.view.id,
                            fieldId: activeDateField.id,
                            rowId: item.rowId,
                          ).update(
                            date: newStart,
                            endDate: isRange ? newEnd : null,
                            isRange: isRange,
                            includeTime: item.includeTime,
                          );
                        },
                      ),
                    );
                    return widget.shrinkWrap ? box : Expanded(child: box);
                  },
                ),
              if (_showUnscheduled && unscheduled.isNotEmpty) ...[
                const VSpace(8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AFThemeExtension.of(context).borderColor,
                    ),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: unscheduled.map((item) {
                      return ActionChip(
                        label: Text(
                          '${item.title.isEmpty ? "Untitled" : item.title} · Schedule today',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: hasDateField
                            ? () async {
                                final now = DateTime.now();
                                final today =
                                    DateTime(now.year, now.month, now.day);
                                await DateCellBackendService(
                                  viewId: widget.view.id,
                                  fieldId: activeDateField.id,
                                  rowId: item.rowId,
                                ).update(
                                  date: today,
                                  endDate: today.add(const Duration(days: 2)),
                                  isRange: true,
                                );
                              }
                            : null,
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context, {
    required List<FieldInfo> dateFields,
    required List<FieldInfo> groupFields,
    required String? selectedDateFieldId,
    required int unscheduledCount,
    required VoidCallback onCreateRow,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<TimelineScale>(
              segments: const [
                ButtonSegment(
                  value: TimelineScale.day,
                  label: Text('Day', style: TextStyle(fontSize: 12)),
                ),
                ButtonSegment(
                  value: TimelineScale.week,
                  label: Text('Week', style: TextStyle(fontSize: 12)),
                ),
                ButtonSegment(
                  value: TimelineScale.month,
                  label: Text('Month', style: TextStyle(fontSize: 12)),
                ),
                ButtonSegment(
                  value: TimelineScale.quarter,
                  label: Text('Quarter', style: TextStyle(fontSize: 12)),
                ),
              ],
              selected: {_scale},
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onSelectionChanged: (sel) {
                if (sel.isNotEmpty) {
                  setState(() => _scale = sel.first);
                }
              },
            ),
            if (groupFields.isNotEmpty)
              DropdownButton<String>(
                value: _groupFieldId ?? '',
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Group: None', style: TextStyle(fontSize: 12)),
                  ),
                  ...groupFields.map(
                    (f) => DropdownMenuItem(
                      value: f.id,
                      child: Text(
                        'Group: ${f.name}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
                onChanged: (val) {
                  final next = (val == null || val.isEmpty) ? null : val;
                  setState(() => _groupFieldId = next);
                  NotelyDatabaseViewPrefs.setTimelineGroupFieldId(
                    widget.view.id,
                    next,
                  );
                },
              ),
            if (dateFields.length > 1)
              DropdownButton<String>(
                value: selectedDateFieldId,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: dateFields
                    .map(
                      (f) => DropdownMenuItem(
                        value: f.id,
                        child: Text(f.name, style: const TextStyle(fontSize: 12)),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  setState(() => _selectedDateFieldId = val);
                },
              ),
            TextButton.icon(
              onPressed: _jumpToToday,
              icon: const Icon(Icons.today_rounded, size: 15),
              label: const Text('Today', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (unscheduledCount > 0)
              TextButton(
                onPressed: () =>
                    setState(() => _showUnscheduled = !_showUnscheduled),
                child: Text(
                  _showUnscheduled
                      ? 'Hide unscheduled ($unscheduledCount)'
                      : 'Unscheduled ($unscheduledCount)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            FilledButton.tonalIcon(
              onPressed: onCreateRow,
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('New', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ],
    );
  }

  void _openRow(BuildContext context, String rowId, GridBloc bloc) {
    final rowMeta = bloc.rowCache.getRow(rowId)?.rowMeta;
    if (rowMeta == null) return;

    if (UniversalPlatform.isMobile) {
      context.push(
        MobileRowDetailPage.routeName,
        extra: {
          MobileRowDetailPage.argRowId: rowId,
          MobileRowDetailPage.argDatabaseController: bloc.databaseController,
        },
      );
      return;
    }

    final rowController = RowController(
      viewId: widget.view.id,
      rowMeta: rowMeta,
      rowCache: bloc.rowCache,
    );
    NotelyDatabaseViewPrefs.openRowDetail(
      context,
      databaseController: bloc.databaseController,
      rowController: rowController,
      userProfile: bloc.userProfile,
    );
  }
}

class _TimelineItemData {
  const _TimelineItemData({
    required this.rowId,
    required this.icon,
    required this.title,
    required this.startDate,
    required this.endDate,
    required this.includeTime,
    required this.isRange,
    this.groupLabel = 'Ungrouped',
  });

  final String rowId;
  final String icon;
  final String title;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool includeTime;
  final bool isRange;
  final String groupLabel;
}

class _TimelineBodyLoader extends StatefulWidget {
  const _TimelineBodyLoader({
    required this.databaseController,
    required this.rowInfos,
    required this.primaryFieldId,
    required this.dateFieldId,
    this.groupField,
    required this.builder,
  });

  final DatabaseController databaseController;
  final List<RowInfo> rowInfos;
  final String? primaryFieldId;
  final String? dateFieldId;
  final FieldInfo? groupField;
  final Widget Function(BuildContext context, List<_TimelineItemData> items)
      builder;

  @override
  State<_TimelineBodyLoader> createState() => _TimelineBodyLoaderState();
}

class _TimelineBodyLoaderState extends State<_TimelineBodyLoader> {
  List<_TimelineItemData> _items = [];
  DatabaseCallbacks? _callbacks;

  @override
  void initState() {
    super.initState();
    _callbacks = DatabaseCallbacks(
      onRowsUpdated: (_, __) => _loadItems(),
      onNumOfRowsChanged: (_, __, ___) => _loadItems(),
    );
    widget.databaseController.addListener(onDatabaseChanged: _callbacks);
    _loadItems();
  }

  @override
  void didUpdateWidget(covariant _TimelineBodyLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rowInfos != widget.rowInfos ||
        oldWidget.dateFieldId != widget.dateFieldId ||
        oldWidget.primaryFieldId != widget.primaryFieldId ||
        oldWidget.groupField?.id != widget.groupField?.id) {
      _loadItems();
    }
  }

  @override
  void dispose() {
    widget.databaseController.removeListener(onDatabaseChanged: _callbacks);
    super.dispose();
  }

  Future<void> _loadItems() async {
    final loaded = <_TimelineItemData>[];
    for (final rowInfo in widget.rowInfos) {
      String title = '';
      if (widget.primaryFieldId != null) {
        final res = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext: CellContext(
            fieldId: widget.primaryFieldId!,
            rowId: rowInfo.rowId,
          ),
        );
        res.fold(
          (cell) {
            if (cell.data.isNotEmpty) {
              try {
                title = utf8.decode(cell.data);
              } catch (_) {}
            }
          },
          (_) {},
        );
      }

      DateTime? startDate;
      DateTime? endDate;
      bool includeTime = false;
      bool isRange = false;

      if (widget.dateFieldId != null) {
        final res = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext: CellContext(
            fieldId: widget.dateFieldId!,
            rowId: rowInfo.rowId,
          ),
        );
        res.fold(
          (cell) {
            if (cell.data.isNotEmpty) {
              try {
                final data = DateCellDataPB.fromBuffer(cell.data);
                includeTime = data.includeTime;
                isRange = data.isRange;
                if (data.hasTimestamp()) {
                  final dt = DateTime.fromMillisecondsSinceEpoch(
                    data.timestamp.toInt() * 1000,
                  );
                  startDate = DateTime(dt.year, dt.month, dt.day);
                }
                if (data.hasEndTimestamp()) {
                  final dt = DateTime.fromMillisecondsSinceEpoch(
                    data.endTimestamp.toInt() * 1000,
                  );
                  endDate = DateTime(dt.year, dt.month, dt.day);
                }
              } catch (_) {}
            }
          },
          (_) {},
        );
      }

      var groupLabel = 'Ungrouped';
      if (widget.groupField != null) {
        final gf = widget.groupField!;
        final gRes = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext: CellContext(fieldId: gf.id, rowId: rowInfo.rowId),
        );
        gRes.fold(
          (cell) {
            if (cell.data.isEmpty) return;
            try {
              if (gf.fieldType == FieldType.SingleSelect ||
                  gf.fieldType == FieldType.MultiSelect ||
                  gf.fieldType == FieldType.Status) {
                final sel = SelectOptionCellDataPB.fromBuffer(cell.data);
                if (sel.selectOptions.isNotEmpty) {
                  groupLabel = sel.selectOptions.first.name;
                }
              } else if (gf.fieldType == FieldType.Checkbox) {
                final cb = CheckboxCellDataPB.fromBuffer(cell.data);
                groupLabel = cb.isChecked ? 'Checked' : 'Unchecked';
              } else {
                final text = utf8.decode(cell.data).trim();
                if (text.isNotEmpty) groupLabel = text;
              }
            } catch (_) {}
          },
          (_) {},
        );
      }

      loaded.add(
        _TimelineItemData(
          rowId: rowInfo.rowId,
          icon: rowInfo.rowMeta.icon,
          title: title,
          startDate: startDate,
          endDate: endDate ?? startDate,
          includeTime: includeTime,
          isRange: isRange,
          groupLabel: groupLabel,
        ),
      );
    }

    if (!mounted) return;
    setState(() => _items = loaded);
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _items);
  }
}

class _TimelineRowEntry {
  const _TimelineRowEntry.header(this.headerTitle) : item = null;
  const _TimelineRowEntry.item(this.item) : headerTitle = null;
  final String? headerTitle;
  final _TimelineItemData? item;
}

class _TimelineCanvas extends StatelessWidget {
  const _TimelineCanvas({
    required this.scheduled,
    required this.grouped,
    required this.rangeStart,
    required this.totalDays,
    required this.dayWidth,
    required this.canvasWidth,
    required this.horizontalController,
    required this.scale,
    required this.onOpenRow,
    required this.onUpdateDates,
  });

  final List<_TimelineItemData> scheduled;
  final bool grouped;
  final DateTime rangeStart;
  final int totalDays;
  final double dayWidth;
  final double canvasWidth;
  final ScrollController horizontalController;
  final TimelineScale scale;
  final ValueChanged<String> onOpenRow;
  final Future<void> Function(
    _TimelineItemData item,
    DateTime newStart,
    DateTime newEnd,
    bool isRange,
  ) onUpdateDates;

  List<_TimelineRowEntry> _buildEntries() {
    if (!grouped) {
      return scheduled.map(_TimelineRowEntry.item).toList();
    }
    final byGroup = <String, List<_TimelineItemData>>{};
    for (final it in scheduled) {
      byGroup.putIfAbsent(it.groupLabel, () => []).add(it);
    }
    final entries = <_TimelineRowEntry>[];
    for (final entry in byGroup.entries) {
      entries.add(_TimelineRowEntry.header('${entry.key} (${entry.value.length})'));
      for (final item in entry.value) {
        entries.add(_TimelineRowEntry.item(item));
      }
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayOffset = today.difference(rangeStart).inDays * dayWidth;
    final borderColor = AFThemeExtension.of(context).borderColor;
    final entries = _buildEntries();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sticky left title rail
        SizedBox(
          width: 210,
          child: Column(
            children: [
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: borderColor),
                    right: BorderSide(color: borderColor),
                  ),
                ),
                child: FlowyText.semibold(
                  'Item',
                  fontSize: 12,
                  color: Theme.of(context).hintColor,
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    if (entry.headerTitle != null) {
                      return Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          border: Border(
                            bottom: BorderSide(
                              color: borderColor.withValues(alpha: 0.4),
                            ),
                            right: BorderSide(color: borderColor),
                          ),
                        ),
                        child: Text(
                          entry.headerTitle!,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }
                    final item = entry.item!;
                    return InkWell(
                      onTap: () => onOpenRow(item.rowId),
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: borderColor.withValues(alpha: 0.4),
                            ),
                            right: BorderSide(color: borderColor),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (item.icon.isNotEmpty) ...[
                              FlowyText(item.icon, fontSize: 14),
                              const HSpace(6),
                            ],
                            Expanded(
                              child: FlowyText.regular(
                                item.title.isEmpty ? 'Untitled' : item.title,
                                fontSize: 13,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        // Scrollable horizontal timeline grid
        Expanded(
          child: SingleChildScrollView(
            controller: horizontalController,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: canvasWidth,
              child: Stack(
                children: [
                  Column(
                    children: [
                      _buildDateHeader(context, borderColor),
                      Expanded(
                        child: ListView.builder(
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            if (entry.headerTitle != null) {
                              return Container(
                                height: 30,
                                width: canvasWidth,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.25),
                                  border: Border(
                                    bottom: BorderSide(
                                      color: borderColor.withValues(alpha: 0.4),
                                    ),
                                  ),
                                ),
                              );
                            }
                            final item = entry.item!;
                            return _TimelineBarRow(
                              item: item,
                              rangeStart: rangeStart,
                              dayWidth: dayWidth,
                              canvasWidth: canvasWidth,
                              borderColor: borderColor,
                              onTap: () => onOpenRow(item.rowId),
                              onUpdateDates: onUpdateDates,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (todayOffset >= 0 && todayOffset <= canvasWidth)
                    Positioned(
                      left: todayOffset + dayWidth * 0.5,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: Container(
                          width: 2,
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDateHeader(BuildContext context, Color borderColor) {
    final labels = <Widget>[];
    final step = scale == TimelineScale.quarter ? 7 : 1;
    for (int d = 0; d < totalDays; d += step) {
      final date = rangeStart.add(Duration(days: d));
      final width = min(step, totalDays - d) * dayWidth;
      final text = switch (scale) {
        TimelineScale.quarter => DateFormat('MMM d').format(date),
        TimelineScale.day => DateFormat('EEE d').format(date),
        TimelineScale.week || TimelineScale.month => date.day == 1
            ? DateFormat('MMM d').format(date)
            : '${date.day}',
      };
      labels.add(
        Container(
          width: width,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(color: borderColor.withValues(alpha: 0.28)),
              bottom: BorderSide(color: borderColor),
            ),
          ),
          child: FlowyText.regular(
            text,
            fontSize: 11,
            color: date.day == 1
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).hintColor,
          ),
        ),
      );
    }
    return Row(children: labels);
  }
}

class _TimelineBarRow extends StatefulWidget {
  const _TimelineBarRow({
    required this.item,
    required this.rangeStart,
    required this.dayWidth,
    required this.canvasWidth,
    required this.borderColor,
    required this.onTap,
    required this.onUpdateDates,
  });

  final _TimelineItemData item;
  final DateTime rangeStart;
  final double dayWidth;
  final double canvasWidth;
  final Color borderColor;
  final VoidCallback onTap;
  final Future<void> Function(
    _TimelineItemData item,
    DateTime newStart,
    DateTime newEnd,
    bool isRange,
  ) onUpdateDates;

  @override
  State<_TimelineBarRow> createState() => _TimelineBarRowState();
}

class _TimelineBarRowState extends State<_TimelineBarRow> {
  double _dragDx = 0;
  double _resizeDx = 0;

  @override
  Widget build(BuildContext context) {
    final start = widget.item.startDate!;
    final end = widget.item.endDate ?? start;
    final startDays = start.difference(widget.rangeStart).inDays;
    final durationDays = max(1, end.difference(start).inDays + 1);

    final double left = (startDays * widget.dayWidth + _dragDx)
        .clamp(
          0.0,
          max(0.0, widget.canvasWidth - widget.dayWidth),
        )
        .toDouble();
    final barWidth = max(
      widget.dayWidth,
      durationDays * widget.dayWidth + _resizeDx,
    );

    return Container(
      height: 40,
      width: widget.canvasWidth,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: widget.borderColor.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: 6,
            height: 28,
            width: barWidth,
            child: GestureDetector(
              onTap: widget.onTap,
              onHorizontalDragUpdate: (details) {
                setState(() => _dragDx += details.delta.dx);
              },
              onHorizontalDragEnd: (_) async {
                final deltaDays = (_dragDx / widget.dayWidth).round();
                setState(() => _dragDx = 0);
                if (deltaDays != 0) {
                  await widget.onUpdateDates(
                    widget.item,
                    start.add(Duration(days: deltaDays)),
                    end.add(Duration(days: deltaDays)),
                    widget.item.isRange || end != start,
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.item.title.isEmpty ? 'Untitled' : widget.item.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    GestureDetector(
                      onHorizontalDragUpdate: (details) {
                        setState(() => _resizeDx += details.delta.dx);
                      },
                      onHorizontalDragEnd: (_) async {
                        final deltaDays = (_resizeDx / widget.dayWidth).round();
                        setState(() => _resizeDx = 0);
                        if (deltaDays != 0) {
                          final candidateEnd = end.add(Duration(days: deltaDays));
                          final clampedEnd =
                              candidateEnd.isBefore(start) ? start : candidateEnd;
                          await widget.onUpdateDates(
                            widget.item,
                            start,
                            clampedEnd,
                            true,
                          );
                        }
                      },
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: Container(
                          width: 10,
                          height: double.infinity,
                          alignment: Alignment.center,
                          child: Container(
                            width: 3,
                            height: 14,
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
