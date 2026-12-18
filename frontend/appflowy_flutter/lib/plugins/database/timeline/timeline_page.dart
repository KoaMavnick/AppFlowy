import 'dart:convert';
import 'dart:math';

import 'package:appflowy/mobile/presentation/database/card/card.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/field/field_info.dart';
import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/application/row/row_cache.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/date_cell_service.dart';
import 'package:appflowy/plugins/database/grid/application/grid_bloc.dart';
import 'package:appflowy/plugins/database/grid/presentation/grid_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/widgets/toolbar/grid_setting_bar.dart';
import 'package:appflowy/plugins/database/tab_bar/desktop/setting_menu.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/database/timeline/timeline_math.dart';
import 'package:appflowy/shared/flowy_error_page.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:universal_platform/universal_platform.dart';

typedef TimelineScale = TimelineZoomLevel;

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
  TimelineZoomLevel _scale = TimelineZoomLevel.month;
  String? _selectedDateFieldId;
  String? _endDateFieldId; // optional separate end-date property
  String? _groupFieldId;
  String? _dependencyRelationFieldId;
  bool _autoPushDependants = true;
  bool _showSideTable = false;
  bool _showUnscheduled = false;
  bool _showBarDates = false;
  bool _showBarStatus = true;
  String _searchQuery = '';
  final Set<String> _collapsedGroups = {};
  List<DatabaseRowTemplate> _rowTemplates = const [];

  final ScrollController _horizontalController = ScrollController();
  final ScrollController _leftVerticalController = ScrollController();
  final ScrollController _rightVerticalController = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  bool _syncingScroll = false;

  late final DateTime _rangeStart;
  late final DateTime _rangeEnd;
  TimelineZoomLevel _pinchStartScale = TimelineZoomLevel.month;

  double get _dayWidth => _scale.pixelsPerDay;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _rangeStart = today.subtract(const Duration(days: 120));
    _rangeEnd = today.add(const Duration(days: 245));

    _leftVerticalController.addListener(() {
      if (_syncingScroll || !_rightVerticalController.hasClients) return;
      _syncingScroll = true;
      _rightVerticalController.jumpTo(
        _leftVerticalController.offset.clamp(
          0.0,
          _rightVerticalController.position.maxScrollExtent,
        ),
      );
      _syncingScroll = false;
    });
    _rightVerticalController.addListener(() {
      if (_syncingScroll || !_leftVerticalController.hasClients) return;
      _syncingScroll = true;
      _leftVerticalController.jumpTo(
        _rightVerticalController.offset.clamp(
          0.0,
          _leftVerticalController.position.maxScrollExtent,
        ),
      );
      _syncingScroll = false;
    });

    NotelyDatabaseViewPrefs.getTimelineGroupFieldId(widget.view.id).then((v) {
      if (mounted && v != null) setState(() => _groupFieldId = v);
    });
    _loadTemplates();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToToday());
  }

  Future<void> _loadTemplates() async {
    try {
      final res =
          await DatabaseViewBackendService(viewId: widget.view.id).getDatabaseId();
      final dbId = res.fold<String?>((id) => id, (_) => null);
      if (dbId == null || dbId.isEmpty) return;
      final tpls = await DatabaseRowTemplateService.loadTemplates(dbId);
      if (mounted) setState(() => _rowTemplates = tpls);
    } catch (_) {}
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    _leftVerticalController.dispose();
    _rightVerticalController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _jumpToToday() {
    if (!_horizontalController.hasClients) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final offsetDays = today.difference(_rangeStart).inDays;
    final target = (offsetDays * _dayWidth - 180).clamp(
      0.0,
      _horizontalController.position.maxScrollExtent,
    );
    _horizontalController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _stepViewport(int direction) {
    if (!_horizontalController.hasClients) return;
    final stepPx = max(160.0, _dayWidth * 14) * direction;
    final target = (_horizontalController.offset + stepPx).clamp(
      0.0,
      _horizontalController.position.maxScrollExtent,
    );
    _horizontalController.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  DateTime _visibleCenterDate() {
    if (!_horizontalController.hasClients) return DateTime.now();
    final dayOffset = (_horizontalController.offset / _dayWidth).round() + 5;
    return _rangeStart.add(Duration(days: dayOffset.clamp(0, 365)));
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
    final relationFields = state.fields
        .where((f) => f.fieldType == FieldType.Relation)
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
    final horizontalPadding = databaseSize?.horizontalPadding ?? 20.0;
    final paddingLeft = widget.shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;

    return _TimelineBodyLoader(
      databaseController: widget.databaseController,
      rowInfos: state.rowInfos,
      primaryFieldId: primaryField?.id,
      dateFieldId: hasDateField ? activeDateField.id : null,
      endDateFieldId: _endDateFieldId,
      groupField: groupableFields.cast<FieldInfo?>().firstWhere(
            (f) => f?.id == _groupFieldId,
            orElse: () => null,
          ),
      colorField: groupableFields.cast<FieldInfo?>().firstOrNull,
      dependencyFieldId: _dependencyRelationFieldId,
      builder: (context, rawItems) {
        final q = _searchQuery.trim().toLowerCase();
        final filtered = q.isEmpty
            ? rawItems
            : rawItems
                .where(
                  (it) =>
                      it.title.toLowerCase().contains(q) ||
                      it.groupLabel.toLowerCase().contains(q),
                )
                .toList();
        final scheduled = filtered.where((it) => it.startDate != null).toList();
        final unscheduled =
            filtered.where((it) => it.startDate == null).toList();

        return Padding(
          padding: EdgeInsets.fromLTRB(paddingLeft, 6, horizontalPadding, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize:
                widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
            children: [
              _buildToolbar(
                context,
                bloc: bloc,
                dateFields: dateFields,
                groupFields: groupableFields,
                relationFields: relationFields,
                selectedDateFieldId: hasDateField ? activeDateField.id : null,
                unscheduledCount: unscheduled.length,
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
                    final box = Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent &&
                            (HardwareKeyboard.instance.isControlPressed ||
                                HardwareKeyboard.instance.isMetaPressed)) {
                          setState(() {
                            _scale = event.scrollDelta.dy < 0
                                ? _scale.zoomIn()
                                : _scale.zoomOut();
                          });
                        }
                      },
                      child: GestureDetector(
                        onScaleStart: (_) => _pinchStartScale = _scale,
                        onScaleUpdate: (details) {
                          if ((details.scale - 1.0).abs() > 0.22) {
                            setState(() {
                              _scale = details.scale > 1.0
                                  ? _pinchStartScale.zoomIn()
                                  : _pinchStartScale.zoomOut();
                            });
                          }
                        },
                        child: Container(
                          height: widget.shrinkWrap
                              ? (scheduled.length * 40.0 + 110.0)
                                  .clamp(220.0, 480.0)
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
                            collapsedGroups: _collapsedGroups,
                            onToggleGroup: (g) => setState(() {
                              if (_collapsedGroups.contains(g)) {
                                _collapsedGroups.remove(g);
                              } else {
                                _collapsedGroups.add(g);
                              }
                            }),
                            showSideTable: _showSideTable,
                            showBarStatus: _showBarStatus,
                            showBarDates: _showBarDates,
                            rangeStart: _rangeStart,
                            totalDays: totalDays,
                            dayWidth: _dayWidth,
                            canvasWidth: canvasWidth,
                            horizontalController: _horizontalController,
                            leftVerticalController: _leftVerticalController,
                            rightVerticalController: _rightVerticalController,
                            scale: _scale,
                            onOpenRow: (rowId) =>
                                _openRow(context, rowId, bloc),
                            onCreateRow: () => bloc.add(
                              const GridEvent.createRow(openRowDetail: true),
                            ),
                            onDropUnscheduled: (item, dropDate) =>
                                _updateItemDates(
                              item: item,
                              newStart: dropDate,
                              newEnd: dropDate.add(const Duration(days: 2)),
                              isRange: true,
                              dateFieldId: activeDateField.id,
                              allScheduled: scheduled,
                            ),
                            onUpdateDates: (item, s, e, isRange) =>
                                _updateItemDates(
                              item: item,
                              newStart: s,
                              newEnd: e,
                              isRange: isRange,
                              dateFieldId: activeDateField.id,
                              allScheduled: scheduled,
                            ),
                          ),
                        ),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'No date (drag onto timeline or tap to schedule today):',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: unscheduled.map((item) {
                          final chip = ActionChip(
                            label: Text(
                              item.title.isEmpty ? 'Untitled' : item.title,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: hasDateField
                                ? () {
                                    final now = DateTime.now();
                                    final today =
                                        DateTime(now.year, now.month, now.day);
                                    _updateItemDates(
                                      item: item,
                                      newStart: today,
                                      newEnd:
                                          today.add(const Duration(days: 2)),
                                      isRange: true,
                                      dateFieldId: activeDateField.id,
                                      allScheduled: scheduled,
                                    );
                                  }
                                : null,
                          );
                          return Draggable<_TimelineItemData>(
                            data: item,
                            feedback: Material(
                              elevation: 4,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                child: Text(
                                  item.title.isEmpty ? 'Untitled' : item.title,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                            child: chip,
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _updateItemDates({
    required _TimelineItemData item,
    required DateTime newStart,
    required DateTime newEnd,
    required bool isRange,
    required String dateFieldId,
    required List<_TimelineItemData> allScheduled,
  }) async {
    Future<void> persistOne(
      String rowId,
      DateTime s,
      DateTime e,
      bool range,
      bool includeTime,
    ) async {
      if (_endDateFieldId != null && _endDateFieldId!.isNotEmpty) {
        await DateCellBackendService(
          viewId: widget.view.id,
          fieldId: dateFieldId,
          rowId: rowId,
        ).update(date: s, includeTime: includeTime);
        await DateCellBackendService(
          viewId: widget.view.id,
          fieldId: _endDateFieldId!,
          rowId: rowId,
        ).update(date: e, includeTime: includeTime);
      } else {
        await DateCellBackendService(
          viewId: widget.view.id,
          fieldId: dateFieldId,
          rowId: rowId,
        ).update(
          date: s,
          endDate: range ? e : null,
          isRange: range,
          includeTime: includeTime,
        );
      }
    }

    await persistOne(item.rowId, newStart, newEnd, isRange, item.includeTime);

    if (_autoPushDependants && _dependencyRelationFieldId != null) {
      final spans = [
        for (final s in allScheduled)
          TimelineScheduleSpan(
            id: s.rowId,
            start: s.startDate!,
            end: s.endDate ?? s.startDate!,
            blockedByIds: s.blockedByRowIds,
          ),
      ];
      final pushed = TimelineMath.computePushedDependants(
        movedId: item.rowId,
        newStart: newStart,
        newEnd: newEnd,
        allItems: spans,
      );
      for (final entry in pushed.entries) {
        final target =
            allScheduled.where((s) => s.rowId == entry.key).firstOrNull;
        await persistOne(
          entry.key,
          entry.value.start,
          entry.value.end,
          true,
          target?.includeTime ?? false,
        );
      }
    }
  }

  Widget _buildToolbar(
    BuildContext context, {
    required GridBloc bloc,
    required List<FieldInfo> dateFields,
    required List<FieldInfo> groupFields,
    required List<FieldInfo> relationFields,
    required String? selectedDateFieldId,
    required int unscheduledCount,
  }) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: _showSideTable ? 'Hide table' : 'Show table',
              icon: Icon(
                _showSideTable
                    ? Icons.keyboard_double_arrow_left_rounded
                    : Icons.keyboard_double_arrow_right_rounded,
                size: 18,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  setState(() => _showSideTable = !_showSideTable),
            ),
            AnimatedBuilder(
              animation: _horizontalController,
              builder: (_, __) => Text(
                DateFormat('MMMM yyyy').format(_visibleCenterDate()),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            DropdownButton<TimelineZoomLevel>(
              value: _scale,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final z in TimelineZoomLevel.values)
                  DropdownMenuItem(
                    value: z,
                    child: Text(z.label, style: const TextStyle(fontSize: 12.5)),
                  ),
              ],
              onChanged: (z) {
                if (z != null) setState(() => _scale = z);
              },
            ),
            IconButton(
              tooltip: 'Previous',
              icon: const Icon(Icons.chevron_left_rounded, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () => _stepViewport(-1),
            ),
            TextButton(
              onPressed: _jumpToToday,
              child: const Text('Today', style: TextStyle(fontSize: 12.5)),
            ),
            IconButton(
              tooltip: 'Next',
              icon: const Icon(Icons.chevron_right_rounded, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () => _stepViewport(1),
            ),
            SizedBox(
              width: 130,
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 15),
                  hintText: 'Search timeline',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: OutlineInputBorder(),
                ),
              ),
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
            if (dateFields.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Date, Dependency & Visibility options',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune_rounded, size: 15, color: theme.hintColor),
                      const SizedBox(width: 4),
                      Text(
                        'Properties',
                        style: TextStyle(fontSize: 12, color: theme.hintColor),
                      ),
                    ],
                  ),
                ),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    enabled: false,
                    child: Text(
                      'Start / Range Date Field',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
                    ),
                  ),
                  for (final f in dateFields)
                    PopupMenuItem(
                      value: 'start:${f.id}',
                      child: Text(
                        '${selectedDateFieldId == f.id ? "✓ " : ""}${f.name}',
                      ),
                    ),
                  if (dateFields.length > 1) ...[
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      enabled: false,
                      child: Text(
                        'Separate End Date Field',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'end:',
                      child: Text(
                        '${_endDateFieldId == null ? "✓ " : ""}Same field (Date range)',
                      ),
                    ),
                    for (final f in dateFields)
                      PopupMenuItem(
                        value: 'end:${f.id}',
                        child: Text(
                          '${_endDateFieldId == f.id ? "✓ " : ""}${f.name}',
                        ),
                      ),
                  ],
                  if (relationFields.isNotEmpty) ...[
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      enabled: false,
                      child: Text(
                        'Dependencies ("Blocked by")',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'dep:',
                      child: Text(
                        '${_dependencyRelationFieldId == null ? "✓ " : ""}None',
                      ),
                    ),
                    for (final r in relationFields)
                      PopupMenuItem(
                        value: 'dep:${r.id}',
                        child: Text(
                          '${_dependencyRelationFieldId == r.id ? "✓ " : ""}${r.name}',
                        ),
                      ),
                    PopupMenuItem(
                      value: 'toggle:push',
                      child: Text(
                        '${_autoPushDependants ? "✓ " : ""}Auto-push dependants',
                      ),
                    ),
                  ],
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'toggle:status',
                    child: Text(
                      '${_showBarStatus ? "✓ " : ""}Show status on bars',
                    ),
                  ),
                  PopupMenuItem(
                    value: 'toggle:dates',
                    child: Text(
                      '${_showBarDates ? "✓ " : ""}Show dates on bars',
                    ),
                  ),
                ],
                onSelected: (cmd) {
                  setState(() {
                    if (cmd.startsWith('start:')) {
                      _selectedDateFieldId = cmd.substring(6);
                    } else if (cmd.startsWith('end:')) {
                      final id = cmd.substring(4);
                      _endDateFieldId = id.isEmpty ? null : id;
                    } else if (cmd.startsWith('dep:')) {
                      final id = cmd.substring(4);
                      _dependencyRelationFieldId = id.isEmpty ? null : id;
                    } else if (cmd == 'toggle:status') {
                      _showBarStatus = !_showBarStatus;
                    } else if (cmd == 'toggle:dates') {
                      _showBarDates = !_showBarDates;
                    } else if (cmd == 'toggle:push') {
                      _autoPushDependants = !_autoPushDependants;
                    }
                  });
                },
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
                      ? 'Hide No Date ($unscheduledCount)'
                      : 'No date ($unscheduledCount)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () =>
                      bloc.add(const GridEvent.createRow(openRowDetail: true)),
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('New', style: TextStyle(fontSize: 12)),
                ),
                if (_rowTemplates.isNotEmpty)
                  PopupMenuButton<DatabaseRowTemplate>(
                    tooltip: 'New from template',
                    icon: const Icon(Icons.arrow_drop_down, size: 20),
                    onSelected: (tpl) =>
                        DatabaseRowTemplateService.createRowFromTemplate(
                      databaseController: widget.databaseController,
                      template: tpl,
                    ),
                    itemBuilder: (_) => [
                      for (final t in _rowTemplates)
                        PopupMenuItem(value: t, child: Text(t.name)),
                    ],
                  ),
              ],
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
    this.statusColorArgb = 0xFF4F7CAC,
    this.blockedByRowIds = const [],
  });

  final String rowId;
  final String icon;
  final String title;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool includeTime;
  final bool isRange;
  final String groupLabel;
  final int statusColorArgb;
  final List<String> blockedByRowIds;
}

class _TimelineBodyLoader extends StatefulWidget {
  const _TimelineBodyLoader({
    required this.databaseController,
    required this.rowInfos,
    required this.primaryFieldId,
    required this.dateFieldId,
    this.endDateFieldId,
    this.groupField,
    this.colorField,
    this.dependencyFieldId,
    required this.builder,
  });

  final DatabaseController databaseController;
  final List<RowInfo> rowInfos;
  final String? primaryFieldId;
  final String? dateFieldId;
  final String? endDateFieldId;
  final FieldInfo? groupField;
  final FieldInfo? colorField;
  final String? dependencyFieldId;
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
        oldWidget.endDateFieldId != widget.endDateFieldId ||
        oldWidget.primaryFieldId != widget.primaryFieldId ||
        oldWidget.groupField?.id != widget.groupField?.id ||
        oldWidget.dependencyFieldId != widget.dependencyFieldId) {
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

      if (widget.endDateFieldId != null && widget.endDateFieldId!.isNotEmpty) {
        final endRes = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext: CellContext(
            fieldId: widget.endDateFieldId!,
            rowId: rowInfo.rowId,
          ),
        );
        endRes.fold(
          (cell) {
            if (cell.data.isNotEmpty) {
              try {
                final data = DateCellDataPB.fromBuffer(cell.data);
                if (data.hasTimestamp()) {
                  final dt = DateTime.fromMillisecondsSinceEpoch(
                    data.timestamp.toInt() * 1000,
                  );
                  endDate = DateTime(dt.year, dt.month, dt.day);
                  isRange = true;
                }
              } catch (_) {}
            }
          },
          (_) {},
        );
      }

      String readSelectLabel(FieldInfo? f, List<int> bytes) {
        if (f == null || bytes.isEmpty) return 'Ungrouped';
        try {
          if (f.fieldType == FieldType.SingleSelect ||
              f.fieldType == FieldType.MultiSelect ||
              f.fieldType == FieldType.Status) {
            final sel = SelectOptionCellDataPB.fromBuffer(bytes);
            if (sel.selectOptions.isNotEmpty) {
              return sel.selectOptions.first.name;
            }
          } else if (f.fieldType == FieldType.Checkbox) {
            final cb = CheckboxCellDataPB.fromBuffer(bytes);
            return cb.isChecked ? 'Done' : 'Open';
          } else {
            final t = utf8.decode(bytes).trim();
            if (t.isNotEmpty) return t;
          }
        } catch (_) {}
        return 'Ungrouped';
      }

      var groupLabel = 'Ungrouped';
      if (widget.groupField != null) {
        final gRes = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext:
              CellContext(fieldId: widget.groupField!.id, rowId: rowInfo.rowId),
        );
        gRes.fold(
          (cell) => groupLabel = readSelectLabel(widget.groupField, cell.data),
          (_) {},
        );
      }

      var colorLabel = groupLabel;
      if (widget.groupField == null && widget.colorField != null) {
        final cRes = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext:
              CellContext(fieldId: widget.colorField!.id, rowId: rowInfo.rowId),
        );
        cRes.fold(
          (cell) => colorLabel = readSelectLabel(widget.colorField, cell.data),
          (_) {},
        );
      }

      final blockedBy = <String>[];
      if (widget.dependencyFieldId != null &&
          widget.dependencyFieldId!.isNotEmpty) {
        final relRes = await CellBackendService.getCell(
          viewId: widget.databaseController.viewId,
          cellContext: CellContext(
            fieldId: widget.dependencyFieldId!,
            rowId: rowInfo.rowId,
          ),
        );
        relRes.fold(
          (cell) {
            if (cell.data.isEmpty) return;
            try {
              final rel = RelationCellDataPB.fromBuffer(cell.data);
              blockedBy.addAll(rel.rowIds);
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
          statusColorArgb: TimelineMath.mutedColorForLabel(colorLabel),
          blockedByRowIds: blockedBy,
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
  const _TimelineRowEntry.header(this.rawGroup, this.headerTitle)
      : item = null,
        isAddRow = false;
  const _TimelineRowEntry.item(this.item)
      : rawGroup = null,
        headerTitle = null,
        isAddRow = false;
  const _TimelineRowEntry.addNew()
      : rawGroup = null,
        headerTitle = null,
        item = null,
        isAddRow = true;

  final String? rawGroup;
  final String? headerTitle;
  final _TimelineItemData? item;
  final bool isAddRow;
}

class _TimelineCanvas extends StatelessWidget {
  const _TimelineCanvas({
    required this.scheduled,
    required this.grouped,
    required this.collapsedGroups,
    required this.onToggleGroup,
    required this.showSideTable,
    required this.showBarStatus,
    required this.showBarDates,
    required this.rangeStart,
    required this.totalDays,
    required this.dayWidth,
    required this.canvasWidth,
    required this.horizontalController,
    required this.leftVerticalController,
    required this.rightVerticalController,
    required this.scale,
    required this.onOpenRow,
    required this.onCreateRow,
    required this.onDropUnscheduled,
    required this.onUpdateDates,
  });

  final List<_TimelineItemData> scheduled;
  final bool grouped;
  final Set<String> collapsedGroups;
  final ValueChanged<String> onToggleGroup;
  final bool showSideTable;
  final bool showBarStatus;
  final bool showBarDates;
  final DateTime rangeStart;
  final int totalDays;
  final double dayWidth;
  final double canvasWidth;
  final ScrollController horizontalController;
  final ScrollController leftVerticalController;
  final ScrollController rightVerticalController;
  final TimelineZoomLevel scale;
  final ValueChanged<String> onOpenRow;
  final VoidCallback onCreateRow;
  final void Function(_TimelineItemData item, DateTime dropDate)
      onDropUnscheduled;
  final Future<void> Function(
    _TimelineItemData item,
    DateTime newStart,
    DateTime newEnd,
    bool isRange,
  ) onUpdateDates;

  List<_TimelineRowEntry> _buildEntries() {
    final entries = <_TimelineRowEntry>[];
    if (!grouped) {
      for (final item in scheduled) {
        entries.add(_TimelineRowEntry.item(item));
      }
    } else {
      final byGroup = <String, List<_TimelineItemData>>{};
      for (final it in scheduled) {
        byGroup.putIfAbsent(it.groupLabel, () => []).add(it);
      }
      for (final entry in byGroup.entries) {
        entries.add(
          _TimelineRowEntry.header(
            entry.key,
            '${entry.key} (${entry.value.length})',
          ),
        );
        if (!collapsedGroups.contains(entry.key)) {
          for (final item in entry.value) {
            entries.add(_TimelineRowEntry.item(item));
          }
        }
      }
    }
    entries.add(const _TimelineRowEntry.addNew());
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayOffset = today.difference(rangeStart).inDays * dayWidth;
    final borderColor = AFThemeExtension.of(context).borderColor;
    final entries = _buildEntries();

    final rowIndexById = <String, int>{};
    for (int i = 0; i < entries.length; i++) {
      final it = entries[i].item;
      if (it != null) rowIndexById[it.rowId] = i;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSideTable)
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
                    controller: leftVerticalController,
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      if (entry.headerTitle != null) {
                        final isCollapsed =
                            collapsedGroups.contains(entry.rawGroup);
                        return InkWell(
                          onTap: () => onToggleGroup(entry.rawGroup!),
                          child: Container(
                            height: 32,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10),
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
                            child: Row(
                              children: [
                                Icon(
                                  isCollapsed
                                      ? Icons.chevron_right_rounded
                                      : Icons.expand_more_rounded,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    entry.headerTitle!,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      if (entry.isAddRow) {
                        return InkWell(
                          onTap: onCreateRow,
                          child: Container(
                            height: 40,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              border: Border(
                                right: BorderSide(color: borderColor),
                              ),
                            ),
                            child: Text(
                              '+ New',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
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
        // Scrollable & virtualized horizontal timeline grid
        Expanded(
          child: DragTarget<_TimelineItemData>(
            onAcceptWithDetails: (details) {
              final renderBox = context.findRenderObject() as RenderBox?;
              if (renderBox == null) return;
              final local = renderBox.globalToLocal(details.offset);
              final scrollX = horizontalController.hasClients
                  ? horizontalController.offset
                  : 0.0;
              final x = (local.dx - (showSideTable ? 210 : 0) + scrollX)
                  .clamp(0.0, canvasWidth);
              final days = (x / dayWidth).floor();
              onDropUnscheduled(
                details.data,
                rangeStart.add(Duration(days: days)),
              );
            },
            builder: (ctx, _, __) => Scrollbar(
              controller: horizontalController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: horizontalController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: canvasWidth,
                  child: Stack(
                    children: [
                      // Virtualized weekend & vertical column gridlines
                      Positioned.fill(
                        top: 40,
                        child: CustomPaint(
                          painter: _TimelineGridBackgroundPainter(
                            rangeStart: rangeStart,
                            totalDays: totalDays,
                            dayWidth: dayWidth,
                            horizontalController: horizontalController,
                            gridColor: borderColor.withValues(alpha: 0.22),
                            weekendColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest
                                .withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                      Column(
                        children: [
                          // Virtualized Date Axis
                          SizedBox(
                            height: 40,
                            width: canvasWidth,
                            child: CustomPaint(
                              painter: _TimelineAxisPainter(
                                rangeStart: rangeStart,
                                totalDays: totalDays,
                                dayWidth: dayWidth,
                                scale: scale,
                                horizontalController: horizontalController,
                                borderColor: borderColor,
                                textColor: Theme.of(context).hintColor,
                                accentColor:
                                    Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              controller: rightVerticalController,
                              itemCount: entries.length,
                              itemBuilder: (context, index) {
                                final entry = entries[index];
                                if (entry.headerTitle != null) {
                                  return Container(
                                    height: 32,
                                    width: canvasWidth,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest
                                          .withValues(alpha: 0.22),
                                      border: Border(
                                        bottom: BorderSide(
                                          color:
                                              borderColor.withValues(alpha: 0.4),
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                if (entry.isAddRow) {
                                  return InkWell(
                                    onTap: onCreateRow,
                                    child: SizedBox(
                                      height: 40,
                                      width: canvasWidth,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 16),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            '+ New',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                            ),
                                          ),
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
                                  showStatus: showBarStatus,
                                  showDates: showBarDates,
                                  onTap: () => onOpenRow(item.rowId),
                                  onUpdateDates: onUpdateDates,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                      // Dependency arrows overlay
                      if (scheduled.any((s) => s.blockedByRowIds.isNotEmpty))
                        Positioned.fill(
                          top: 40,
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _DependencyArrowsPainter(
                                entries: entries,
                                rowIndexById: rowIndexById,
                                rangeStart: rangeStart,
                                dayWidth: dayWidth,
                                arrowColor: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                        ),
                      if (todayOffset >= 0 && todayOffset <= canvasWidth)
                        Positioned(
                          left: todayOffset + dayWidth * 0.5 - 11,
                          top: 8,
                          bottom: 0,
                          width: 22,
                          child: IgnorePointer(
                            child: Column(
                              children: [
                                Container(
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEB5757),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${today.day}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 4,
                                  height: 4,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEB5757),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    width: 1.5,
                                    color: const Color(0xFFEB5757)
                                        .withValues(alpha: 0.78),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimelineAxisPainter extends CustomPainter {
  _TimelineAxisPainter({
    required this.rangeStart,
    required this.totalDays,
    required this.dayWidth,
    required this.scale,
    required this.horizontalController,
    required this.borderColor,
    required this.textColor,
    required this.accentColor,
  }) : super(repaint: horizontalController);

  final DateTime rangeStart;
  final int totalDays;
  final double dayWidth;
  final TimelineZoomLevel scale;
  final ScrollController horizontalController;
  final Color borderColor;
  final Color textColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final scrollX =
        horizontalController.hasClients ? horizontalController.offset : 0.0;
    final viewMin = max(0.0, scrollX - 200);
    final viewMax = min(size.width, scrollX + 1800);

    final startDay = (viewMin / dayWidth).floor().clamp(0, totalDays - 1);
    final endDay = (viewMax / dayWidth).ceil().clamp(0, totalDays - 1);
    final step = switch (scale) {
      TimelineZoomLevel.year => 14,
      TimelineZoomLevel.quarter => 7,
      _ => 1,
    };
    final alignedStart = (startDay ~/ step) * step;

    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = borderColor
        ..strokeWidth = 1,
    );

    for (int d = alignedStart; d <= endDay; d += step) {
      final x = d * dayWidth;
      final date = rangeStart.add(Duration(days: d));

      final label = switch (scale) {
        TimelineZoomLevel.year => DateFormat('MMM').format(date),
        TimelineZoomLevel.quarter => DateFormat('MMM d').format(date),
        TimelineZoomLevel.day ||
        TimelineZoomLevel.hours =>
          DateFormat('EEE d').format(date),
        TimelineZoomLevel.week || TimelineZoomLevel.month =>
          date.day == 1 ? DateFormat('MMM d').format(date) : '${date.day}',
      };
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 11,
            color: date.day == 1 ? accentColor : textColor,
            fontWeight: date.day == 1 ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: step * dayWidth - 2);
      tp.paint(canvas, Offset(x + 4, (size.height - tp.height) / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineAxisPainter oldDelegate) =>
      oldDelegate.dayWidth != dayWidth || oldDelegate.scale != scale;
}

class _TimelineGridBackgroundPainter extends CustomPainter {
  _TimelineGridBackgroundPainter({
    required this.rangeStart,
    required this.totalDays,
    required this.dayWidth,
    required this.horizontalController,
    required this.gridColor,
    required this.weekendColor,
  }) : super(repaint: horizontalController);

  final DateTime rangeStart;
  final int totalDays;
  final double dayWidth;
  final ScrollController horizontalController;
  final Color gridColor;
  final Color weekendColor;

  @override
  void paint(Canvas canvas, Size size) {
    final scrollX =
        horizontalController.hasClients ? horizontalController.offset : 0.0;
    final viewMin = max(0.0, scrollX - 200);
    final viewMax = min(size.width, scrollX + 1800);
    final startDay = (viewMin / dayWidth).floor().clamp(0, totalDays - 1);
    final endDay = (viewMax / dayWidth).ceil().clamp(0, totalDays - 1);

    final wkPaint = Paint()..color = weekendColor;
    final linePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (int d = startDay; d <= endDay; d++) {
      final date = rangeStart.add(Duration(days: d));
      final x = d * dayWidth;
      if (date.weekday == DateTime.saturday ||
          date.weekday == DateTime.sunday) {
        canvas.drawRect(Rect.fromLTWH(x, 0, dayWidth, size.height), wkPaint);
      }
      if (dayWidth >= 12 || d % 7 == 0) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineGridBackgroundPainter oldDelegate) =>
      oldDelegate.dayWidth != dayWidth;
}

class _DependencyArrowsPainter extends CustomPainter {
  _DependencyArrowsPainter({
    required this.entries,
    required this.rowIndexById,
    required this.rangeStart,
    required this.dayWidth,
    required this.arrowColor,
  });

  final List<_TimelineRowEntry> entries;
  final Map<String, int> rowIndexById;
  final DateTime rangeStart;
  final double dayWidth;
  final Color arrowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = arrowColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    double rowCenterY(int idx) {
      double y = 0;
      for (int i = 0; i < idx; i++) {
        y += entries[i].headerTitle != null ? 32.0 : 40.0;
      }
      return y + 20.0;
    }

    for (int i = 0; i < entries.length; i++) {
      final dep = entries[i].item;
      if (dep == null || dep.startDate == null || dep.blockedByRowIds.isEmpty) {
        continue;
      }
      final depLeft =
          dep.startDate!.difference(rangeStart).inDays * dayWidth;
      final depY = rowCenterY(i);

      for (final predId in dep.blockedByRowIds) {
        final predIdx = rowIndexById[predId];
        if (predIdx == null) continue;
        final pred = entries[predIdx].item;
        if (pred == null || pred.startDate == null) continue;
        final predEnd = pred.endDate ?? pred.startDate!;
        final predRight =
            (predEnd.difference(rangeStart).inDays + 1) * dayWidth;
        final predY = rowCenterY(predIdx);

        final path = Path()
          ..moveTo(predRight, predY)
          ..cubicTo(
            predRight + 18,
            predY,
            depLeft - 18,
            depY,
            depLeft,
            depY,
          );
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DependencyArrowsPainter oldDelegate) => true;
}

class _TimelineBarRow extends StatefulWidget {
  const _TimelineBarRow({
    required this.item,
    required this.rangeStart,
    required this.dayWidth,
    required this.canvasWidth,
    required this.borderColor,
    required this.showStatus,
    required this.showDates,
    required this.onTap,
    required this.onUpdateDates,
  });

  final _TimelineItemData item;
  final DateTime rangeStart;
  final double dayWidth;
  final double canvasWidth;
  final Color borderColor;
  final bool showStatus;
  final bool showDates;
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
  double _leftResizeDx = 0;
  double _rightResizeDx = 0;

  @override
  Widget build(BuildContext context) {
    final start = widget.item.startDate!;
    final end = widget.item.endDate ?? start;
    final startDays = start.difference(widget.rangeStart).inDays;
    final durationDays = max(1, end.difference(start).inDays + 1);
    final isMilestone = !widget.item.isRange && end == start;
    final barColor = Color(widget.item.statusColorArgb);

    final double baseLeft = startDays * widget.dayWidth;
    final double left = (baseLeft + _dragDx + _leftResizeDx)
        .clamp(0.0, max(0.0, widget.canvasWidth - widget.dayWidth));
    final double width = isMilestone
        ? max(widget.dayWidth, 120.0)
        : max(
            widget.dayWidth,
            durationDays * widget.dayWidth + _rightResizeDx - _leftResizeDx,
          );

    return Container(
      height: 40,
      width: widget.canvasWidth,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: widget.borderColor.withValues(alpha: 0.4)),
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: 6,
            height: 28,
            width: width,
            child: GestureDetector(
              onTap: widget.onTap,
              onHorizontalDragUpdate: (d) => setState(() => _dragDx += d.delta.dx),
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
              // Item 39 Android gesture: long-press-then-drag resizes end date
              onLongPressMoveUpdate: (details) {
                setState(() => _rightResizeDx = details.offsetFromOrigin.dx);
              },
              onLongPressEnd: (_) async {
                final deltaDays = (_rightResizeDx / widget.dayWidth).round();
                setState(() => _rightResizeDx = 0);
                if (deltaDays != 0) {
                  final cand = end.add(Duration(days: deltaDays));
                  await widget.onUpdateDates(
                    widget.item,
                    start,
                    cand.isBefore(start) ? start : cand,
                    true,
                  );
                }
              },
              child: isMilestone
                  ? Row(
                      children: [
                        Transform.rotate(
                          angle: pi / 4,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.item.title.isEmpty
                                ? 'Milestone'
                                : widget.item.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF28282B)
                            : Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Theme.of(context)
                              .dividerColor
                              .withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        children: [
                          // Left edge resize handle
                          GestureDetector(
                            onHorizontalDragUpdate: (d) =>
                                setState(() => _leftResizeDx += d.delta.dx),
                            onHorizontalDragEnd: (_) async {
                              final delta =
                                  (_leftResizeDx / widget.dayWidth).round();
                              setState(() => _leftResizeDx = 0);
                              if (delta != 0) {
                                final cand = start.add(Duration(days: delta));
                                await widget.onUpdateDates(
                                  widget.item,
                                  cand.isAfter(end) ? end : cand,
                                  end,
                                  true,
                                );
                              }
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeLeftRight,
                              child: SizedBox(
                                width: 8,
                                height: double.infinity,
                                child: Center(
                                  child: Container(
                                    width: 2.5,
                                    height: 12,
                                    color: barColor.withValues(alpha: 0.5),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.item.title.isEmpty
                                          ? 'Untitled'
                                          : widget.item.title,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  if (widget.showStatus &&
                                      widget.item.groupLabel != 'Ungrouped')
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: Text(
                                        widget.item.groupLabel,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Theme.of(context).hintColor,
                                        ),
                                      ),
                                    ),
                                  if (widget.showDates)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4),
                                      child: Text(
                                        '${start.month}/${start.day}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Theme.of(context).hintColor,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          // Right edge resize handle
                          GestureDetector(
                            onHorizontalDragUpdate: (d) =>
                                setState(() => _rightResizeDx += d.delta.dx),
                            onHorizontalDragEnd: (_) async {
                              final delta =
                                  (_rightResizeDx / widget.dayWidth).round();
                              setState(() => _rightResizeDx = 0);
                              if (delta != 0) {
                                final cand = end.add(Duration(days: delta));
                                await widget.onUpdateDates(
                                  widget.item,
                                  start,
                                  cand.isBefore(start) ? start : cand,
                                  true,
                                );
                              }
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeLeftRight,
                              child: SizedBox(
                                width: 8,
                                height: double.infinity,
                                child: Center(
                                  child: Container(
                                    width: 2.5,
                                    height: 12,
                                    color: barColor.withValues(alpha: 0.5),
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
