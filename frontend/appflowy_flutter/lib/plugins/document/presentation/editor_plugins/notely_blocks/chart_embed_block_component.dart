import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_data_loader.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_formula_engine.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:nanoid/nanoid.dart';
import 'package:provider/provider.dart';

enum NotelyChartKind {
  bar('bar', 'Bar Chart'),
  line('line', 'Line Chart'),
  area('area', 'Area Chart'),
  donut('donut', 'Donut / Pie'),
  scatter('scatter', 'Scatter Plot'),
  kpi('kpi', 'Number / KPI Card');

  const NotelyChartKind(this.id, this.label);
  final String id;
  final String label;

  static NotelyChartKind fromId(String? raw) {
    for (final k in NotelyChartKind.values) {
      if (k.id == raw) return k;
    }
    return NotelyChartKind.bar;
  }
}

enum ChartDataSource {
  database('database', 'Database / Sample'),
  sheet('sheet', 'Spreadsheet Range');

  const ChartDataSource(this.id, this.label);
  final String id;
  final String label;

  static ChartDataSource fromId(String? raw) {
    return ChartDataSource.values.firstWhere(
      (s) => s.id == raw,
      orElse: () => ChartDataSource.database,
    );
  }
}

enum ChartAggregation {
  count('count', 'Count'),
  sum('sum', 'Sum'),
  avg('avg', 'Average'),
  min('min', 'Min'),
  max('max', 'Max');

  const ChartAggregation(this.id, this.label);
  final String id;
  final String label;

  static ChartAggregation fromId(String? raw) {
    for (final a in ChartAggregation.values) {
      if (a.id == raw) return a;
    }
    return ChartAggregation.count;
  }
}

class ChartBucket {
  const ChartBucket(this.label, this.value);
  final String label;
  final double value;
}

class ChartWidgetConfig {
  const ChartWidgetConfig({
    this.id = '',
    this.title = 'Database Chart',
    this.chartKind = NotelyChartKind.bar,
    this.aggregation = ChartAggregation.count,
    this.dataSource = ChartDataSource.database,
    this.databaseViewId = '',
    this.groupFieldId = '',
    this.valueFieldId = '',
    this.sheetId = '',
    this.sheetRange = 'Sheet1!A1:B10',
    this.colSpan = 1,
    this.widthPx,
    this.height = 240,
    this.lockAspectRatio = false,
  });

  factory ChartWidgetConfig.fromJson(Map<String, dynamic> json) =>
      ChartWidgetConfig(
        id: json['id'] as String? ?? nanoid(6),
        title: json['title'] as String? ?? 'Database Chart',
        chartKind: NotelyChartKind.fromId(json['chartKind'] as String?),
        aggregation: ChartAggregation.fromId(json['aggregation'] as String?),
        dataSource: ChartDataSource.fromId(
          json['dataSource'] as String? ??
              ((json['sheetId'] as String? ?? '').isNotEmpty
                  ? 'sheet'
                  : 'database'),
        ),
        databaseViewId: json['databaseViewId'] as String? ?? '',
        groupFieldId: json['groupFieldId'] as String? ?? '',
        valueFieldId: json['valueFieldId'] as String? ?? '',
        sheetId: json['sheetId'] as String? ?? '',
        sheetRange: json['sheetRange'] as String? ?? 'Sheet1!A1:B10',
        colSpan: ((json['colSpan'] as num?)?.toInt() ?? 1).clamp(1, 2),
        widthPx: (json['widthPx'] as num?)?.toDouble(),
        height: ((json['height'] as num?)?.toDouble() ?? 240).clamp(160, 640),
        lockAspectRatio: json['lockAspectRatio'] == true,
      );

  final String id;
  final String title;
  final NotelyChartKind chartKind;
  final ChartAggregation aggregation;
  final ChartDataSource dataSource;
  final String databaseViewId;
  final String groupFieldId;
  final String valueFieldId;
  final String sheetId;
  final String sheetRange;
  final int colSpan;
  final double? widthPx;
  final double height;
  final bool lockAspectRatio;

  ChartWidgetConfig copyWith({
    String? title,
    NotelyChartKind? chartKind,
    ChartAggregation? aggregation,
    ChartDataSource? dataSource,
    String? databaseViewId,
    String? groupFieldId,
    String? valueFieldId,
    String? sheetId,
    String? sheetRange,
    int? colSpan,
    double? widthPx,
    bool clearWidth = false,
    double? height,
    bool? lockAspectRatio,
  }) =>
      ChartWidgetConfig(
        id: id,
        title: title ?? this.title,
        chartKind: chartKind ?? this.chartKind,
        aggregation: aggregation ?? this.aggregation,
        dataSource: dataSource ?? this.dataSource,
        databaseViewId: databaseViewId ?? this.databaseViewId,
        groupFieldId: groupFieldId ?? this.groupFieldId,
        valueFieldId: valueFieldId ?? this.valueFieldId,
        sheetId: sheetId ?? this.sheetId,
        sheetRange: sheetRange ?? this.sheetRange,
        colSpan: colSpan ?? this.colSpan,
        widthPx: clearWidth ? null : (widthPx ?? this.widthPx),
        height: height ?? this.height,
        lockAspectRatio: lockAspectRatio ?? this.lockAspectRatio,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'chartKind': chartKind.id,
        'aggregation': aggregation.id,
        if (dataSource != ChartDataSource.database)
          'dataSource': dataSource.id,
        'databaseViewId': databaseViewId,
        'groupFieldId': groupFieldId,
        'valueFieldId': valueFieldId,
        if (sheetId.isNotEmpty) 'sheetId': sheetId,
        if (sheetId.isNotEmpty) 'sheetRange': sheetRange,
        'colSpan': colSpan,
        if (widthPx != null) 'widthPx': widthPx,
        'height': height,
        if (lockAspectRatio) 'lockAspectRatio': true,
      };
}

class ChartSeriesData {
  const ChartSeriesData({required this.name, required this.values});
  final String name;
  final List<double> values;
}

class ChartAggregatedResult {
  const ChartAggregatedResult({
    required this.buckets,
    required this.kpiValue,
    required this.rowCount,
    this.seriesList = const [],
  });

  final List<ChartBucket> buckets;
  final double kpiValue;
  final int rowCount;
  final List<ChartSeriesData> seriesList;
}

/// Pure database row aggregator shared between `/chart` document blocks and
/// Dashboard views.
class ChartAggregator {
  const ChartAggregator._();

  static ChartAggregatedResult aggregateRows({
    required List<({String group, double? value})> rows,
    required ChartAggregation aggregation,
  }) {
    final grouped = <String, List<double?>>{};
    final allNumeric = <double>[];

    for (final r in rows) {
      final key = r.group.trim().isEmpty ? '(Empty)' : r.group.trim();
      grouped.putIfAbsent(key, () => []).add(r.value);
      if (r.value != null) allNumeric.add(r.value!);
    }

    double computeAgg(List<double?> vals, int count) {
      final nums = vals.whereType<double>().toList();
      switch (aggregation) {
        case ChartAggregation.count:
          return count.toDouble();
        case ChartAggregation.sum:
          return nums.fold<double>(0.0, (a, b) => a + b);
        case ChartAggregation.avg:
          return nums.isEmpty
              ? 0.0
              : nums.reduce((a, b) => a + b) / nums.length;
        case ChartAggregation.min:
          return nums.isEmpty ? 0.0 : nums.reduce(math.min);
        case ChartAggregation.max:
          return nums.isEmpty ? 0.0 : nums.reduce(math.max);
      }
    }

    final buckets = <ChartBucket>[
      for (final entry in grouped.entries)
        ChartBucket(entry.key, computeAgg(entry.value, entry.value.length)),
    ];

    final kpiValue = switch (aggregation) {
      ChartAggregation.count => rows.length.toDouble(),
      ChartAggregation.sum => allNumeric.fold<double>(0.0, (a, b) => a + b),
      ChartAggregation.avg => allNumeric.isEmpty
          ? 0.0
          : allNumeric.reduce((a, b) => a + b) / allNumeric.length,
      ChartAggregation.min =>
        allNumeric.isEmpty ? 0.0 : allNumeric.reduce(math.min),
      ChartAggregation.max =>
        allNumeric.isEmpty ? 0.0 : allNumeric.reduce(math.max),
    };

    return ChartAggregatedResult(
      buckets: buckets,
      kpiValue: kpiValue,
      rowCount: rows.length,
    );
  }

  static Future<ChartAggregatedResult> loadData(
    ChartWidgetConfig cfg,
  ) async {
    if (cfg.dataSource == ChartDataSource.sheet && cfg.sheetId.isNotEmpty) {
      return loadFromSheet(cfg);
    }
    return loadFromDatabase(cfg);
  }

  static Future<ChartAggregatedResult> loadFromSheet(
    ChartWidgetConfig cfg,
  ) async {
    final inMemory =
        NotelySheetRegistry.instance.sheetsNotifier.value[cfg.sheetId];
    final sheet = inMemory ??
        (await NotelySheetRegistry.instance.loadIndex())[cfg.sheetId];
    return aggregateSheet(cfg, sheet);
  }

  static ChartAggregatedResult aggregateSheet(
    ChartWidgetConfig cfg,
    NotelySheetDocument? sheet,
  ) {
    if (sheet == null) {
      return const ChartAggregatedResult(buckets: [], kpiValue: 0, rowCount: 0);
    }
    final extracted = SpreadsheetFormulaEngine.extractRangeSeries(
      sheet,
      cfg.sheetRange,
    );
    if (extracted.labels.isEmpty || extracted.series.isEmpty) {
      return const ChartAggregatedResult(buckets: [], kpiValue: 0, rowCount: 0);
    }
    final primary = extracted.series.first;
    final buckets = <ChartBucket>[
      for (int i = 0; i < extracted.labels.length; i++)
        ChartBucket(
          extracted.labels[i],
          i < primary.values.length ? primary.values[i] : 0.0,
        ),
    ];
    final allVals = [
      for (final s in extracted.series) ...s.values,
    ];
    final kpi = switch (cfg.aggregation) {
      ChartAggregation.count => extracted.labels.length.toDouble(),
      ChartAggregation.sum => allVals.fold<double>(0.0, (a, b) => a + b),
      ChartAggregation.avg =>
        allVals.isEmpty ? 0.0 : allVals.reduce((a, b) => a + b) / allVals.length,
      ChartAggregation.min =>
        allVals.isEmpty ? 0.0 : allVals.reduce(math.min),
      ChartAggregation.max =>
        allVals.isEmpty ? 0.0 : allVals.reduce(math.max),
    };
    return ChartAggregatedResult(
      buckets: buckets,
      kpiValue: kpi,
      rowCount: extracted.labels.length,
      seriesList: [
        for (final s in extracted.series)
          ChartSeriesData(name: s.name, values: s.values),
      ],
    );
  }

  static Future<ChartAggregatedResult> loadFromDatabase(
    ChartWidgetConfig cfg,
  ) async {
    if (cfg.databaseViewId.isEmpty) {
      return const ChartAggregatedResult(
        buckets: [
          ChartBucket('Q1', 24),
          ChartBucket('Q2', 38),
          ChartBucket('Q3', 31),
          ChartBucket('Q4', 47),
        ],
        kpiValue: 140,
        rowCount: 4,
      );
    }

    try {
      final db = await DatabaseViewBackendService(viewId: cfg.databaseViewId)
          .openDatabase()
          .fold<DatabasePB?>((d) => d, (_) => null);
      final fields =
          await FieldBackendService.getFields(viewId: cfg.databaseViewId)
              .fold<List<FieldPB>>((f) => f, (_) => []);

      if (db == null || fields.isEmpty) {
        return const ChartAggregatedResult(
          buckets: [],
          kpiValue: 0,
          rowCount: 0,
        );
      }

      final groupField = fields.firstWhere(
        (f) => f.id == cfg.groupFieldId,
        orElse: () => fields.firstWhere(
          (f) =>
              f.fieldType == FieldType.SingleSelect ||
              f.fieldType == FieldType.Status,
          orElse: () => fields.first,
        ),
      );
      final valueField =
          fields.where((f) => f.id == cfg.valueFieldId).firstOrNull ??
              fields.where((f) => f.fieldType == FieldType.Number).firstOrNull;

      final optionNames = _optionIdToName(groupField);
      final rows = <({String group, double? value})>[];

      for (final rowMeta in db.rows) {
        String groupVal = '(Empty)';
        final groupCell = await CellBackendService.getCell(
          viewId: cfg.databaseViewId,
          cellContext: CellContext(rowId: rowMeta.id, fieldId: groupField.id),
        ).fold<CellPB?>((c) => c, (_) => null);
        if (groupCell != null) {
          final raw = StringCellDataParser().parserData(groupCell.data) ?? '';
          groupVal = optionNames[raw] ?? (raw.isEmpty ? '(Empty)' : raw);
        }

        double? numVal;
        if (valueField != null) {
          final valCell = await CellBackendService.getCell(
            viewId: cfg.databaseViewId,
            cellContext: CellContext(rowId: rowMeta.id, fieldId: valueField.id),
          ).fold<CellPB?>((c) => c, (_) => null);
          if (valCell != null) {
            final raw = StringCellDataParser().parserData(valCell.data) ?? '';
            numVal = double.tryParse(
              raw.replaceAll(RegExp(r'[^0-9.\-]'), ''),
            );
          }
        }

        rows.add((group: groupVal, value: numVal));
      }

      return aggregateRows(rows: rows, aggregation: cfg.aggregation);
    } catch (_) {
      return const ChartAggregatedResult(buckets: [], kpiValue: 0, rowCount: 0);
    }
  }

  static Map<String, String> _optionIdToName(FieldPB field) {
    final map = <String, String>{};
    try {
      if (field.fieldType == FieldType.SingleSelect) {
        final opt = SingleSelectTypeOptionPB.fromBuffer(field.typeOptionData);
        for (final o in opt.options) {
          map[o.id] = o.name;
        }
      } else if (field.fieldType == FieldType.Status) {
        final opt = StatusTypeOptionPB.fromBuffer(field.typeOptionData);
        for (final o in opt.options) {
          map[o.id] = o.name;
        }
      }
    } catch (_) {}
    return map;
  }
}

/// Reusable interactive Chart + KPI renderer widget used by both `/chart`
/// document blocks and Database Dashboard views.
class NotelyChartCard extends StatefulWidget {
  const NotelyChartCard({
    super.key,
    required this.config,
    required this.onConfigChanged,
    this.onRemove,
  });

  final ChartWidgetConfig config;
  final ValueChanged<ChartWidgetConfig> onConfigChanged;
  final VoidCallback? onRemove;

  @override
  State<NotelyChartCard> createState() => _NotelyChartCardState();
}

class _NotelyChartCardState extends State<NotelyChartCard> {
  ChartAggregatedResult? _result;
  bool _loading = true;
  bool _hovered = false;
  int? _activeIndex;
  double? _dragW;
  double? _dragH;

  @override
  void initState() {
    super.initState();
    NotelySheetRegistry.instance.sheetsNotifier.addListener(_onSheetsChanged);
    _reload(fromInit: true);
  }

  @override
  void dispose() {
    NotelySheetRegistry.instance.sheetsNotifier.removeListener(_onSheetsChanged);
    super.dispose();
  }

  void _onSheetsChanged() {
    if (!mounted) return;
    if (widget.config.dataSource == ChartDataSource.sheet &&
        widget.config.sheetId.isNotEmpty) {
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _reload();
        });
      } else {
        _reload();
      }
    }
  }

  @override
  void didUpdateWidget(covariant NotelyChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.dataSource != widget.config.dataSource ||
        oldWidget.config.databaseViewId != widget.config.databaseViewId ||
        oldWidget.config.groupFieldId != widget.config.groupFieldId ||
        oldWidget.config.valueFieldId != widget.config.valueFieldId ||
        oldWidget.config.sheetId != widget.config.sheetId ||
        oldWidget.config.sheetRange != widget.config.sheetRange ||
        oldWidget.config.aggregation != widget.config.aggregation) {
      _reload(fromInit: true);
    }
  }

  Future<void> _reload({bool fromInit = false}) async {
    if (!mounted) return;
    if (widget.config.dataSource == ChartDataSource.sheet &&
        widget.config.sheetId.isNotEmpty) {
      final inMemory =
          NotelySheetRegistry.instance.sheetsNotifier.value[widget.config.sheetId];
      if (inMemory != null) {
        final computed = ChartAggregator.aggregateSheet(widget.config, inMemory);
        if (fromInit) {
          _result = computed;
          _loading = false;
          _activeIndex = null;
        } else {
          setState(() {
            _result = computed;
            _loading = false;
            _activeIndex = null;
          });
        }
        return;
      }
    }
    if (!fromInit) {
      setState(() => _loading = true);
    }
    final res = await ChartAggregator.loadData(widget.config);
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
      _activeIndex = null;
    });
  }

  Future<void> _configureDialog() async {
    var allViews = <ViewPB>[];
    var metas = <DatabaseMetaPB>[];
    try {
      allViews = await ViewBackendService.getAllViews()
          .fold<List<ViewPB>>((r) => r.items, (_) => []);
      metas = await DatabaseEventGetDatabases()
          .send()
          .fold<List<DatabaseMetaPB>>((r) => r.items, (_) => []);
    } catch (_) {}
    final dbIds = metas.map((m) => m.viewId).toSet();
    final dbs = allViews.where((v) => dbIds.contains(v.id)).toList();

    final sheets =
        (await NotelySheetRegistry.instance.loadIndex()).values.toList();

    var next = widget.config;
    List<FieldPB> fields = [];
    if (next.databaseViewId.isNotEmpty) {
      try {
        fields =
            await FieldBackendService.getFields(viewId: next.databaseViewId)
                .fold<List<FieldPB>>((f) => f, (_) => []);
      } catch (_) {}
    }

    if (!mounted) return;
    final titleCtrl = TextEditingController(text: next.title);
    final rangeCtrl = TextEditingController(text: next.sheetRange);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Configure Chart'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<NotelyChartKind>(
                    value: next.chartKind,
                    decoration: const InputDecoration(labelText: 'Chart Type'),
                    items: [
                      for (final k in NotelyChartKind.values)
                        DropdownMenuItem(value: k, child: Text(k.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() => next = next.copyWith(chartKind: v));
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<ChartAggregation>(
                    value: next.aggregation,
                    decoration: const InputDecoration(labelText: 'Aggregation'),
                    items: [
                      for (final a in ChartAggregation.values)
                        DropdownMenuItem(value: a, child: Text(a.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(
                          () => next = next.copyWith(aggregation: v),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<ChartDataSource>(
                    value: next.dataSource,
                    decoration: const InputDecoration(labelText: 'Data Source'),
                    items: [
                      for (final src in ChartDataSource.values)
                        DropdownMenuItem(value: src, child: Text(src.label)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(
                          () => next = next.copyWith(
                            dataSource: v,
                            sheetId: v == ChartDataSource.sheet &&
                                    next.sheetId.isEmpty &&
                                    sheets.isNotEmpty
                                ? sheets.first.id
                                : next.sheetId,
                          ),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  if (next.dataSource == ChartDataSource.sheet) ...[
                    DropdownButtonFormField<String>(
                      value: sheets.any((s) => s.id == next.sheetId)
                          ? next.sheetId
                          : (sheets.isNotEmpty ? sheets.first.id : null),
                      decoration: const InputDecoration(
                        labelText: 'Spreadsheet',
                      ),
                      items: [
                        for (final s in sheets)
                          DropdownMenuItem(
                            value: s.id,
                            child: Text(s.title),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => next = next.copyWith(sheetId: v));
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: rangeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Range (e.g. Sheet1!A1:B4)',
                      ),
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      value: dbs.any((d) => d.id == next.databaseViewId)
                          ? next.databaseViewId
                          : '',
                      decoration: const InputDecoration(labelText: 'Database'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Sample Data (unlinked)'),
                        ),
                        for (final db in dbs)
                          DropdownMenuItem(value: db.id, child: Text(db.name)),
                      ],
                      onChanged: (id) async {
                        final dbId = id ?? '';
                        final loadedFields = dbId.isEmpty
                            ? <FieldPB>[]
                            : await FieldBackendService.getFields(viewId: dbId)
                                .fold<List<FieldPB>>((f) => f, (_) => []);
                        setModalState(() {
                          fields = loadedFields;
                          next = next.copyWith(
                            databaseViewId: dbId,
                            groupFieldId: '',
                            valueFieldId: '',
                          );
                        });
                      },
                    ),
                    if (fields.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: fields.any((f) => f.id == next.groupFieldId)
                            ? next.groupFieldId
                            : '',
                        decoration:
                            const InputDecoration(labelText: 'Group By Field'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Auto')),
                          for (final f in fields)
                            DropdownMenuItem(value: f.id, child: Text(f.name)),
                        ],
                        onChanged: (v) => setModalState(
                          () => next = next.copyWith(groupFieldId: v ?? ''),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: fields.any((f) => f.id == next.valueFieldId)
                            ? next.valueFieldId
                            : '',
                        decoration: const InputDecoration(
                          labelText: 'Numeric Value Field',
                        ),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('Auto')),
                          for (final f in fields)
                            DropdownMenuItem(value: f.id, child: Text(f.name)),
                        ],
                        onChanged: (v) => setModalState(
                          () => next = next.copyWith(valueFieldId: v ?? ''),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: next.lockAspectRatio,
                    title: const Text('Lock aspect ratio when resizing'),
                    onChanged: (v) => setModalState(
                      () => next = next.copyWith(lockAspectRatio: v ?? false),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      widget.onConfigChanged(
        next.copyWith(
          title: titleCtrl.text.trim(),
          sheetRange: rangeCtrl.text.trim().isEmpty
              ? next.sheetRange
              : rangeCtrl.text.trim(),
        ),
      );
    }
    titleCtrl.dispose();
    rangeCtrl.dispose();
  }

  /// Muted shadcn/ui-inspired harmonious series palette derived from user
  /// accent + curated desaturated neutral-friendly chart tones.
  List<Color> _shadcnPalette(ThemeData theme) {
    final accent = theme.colorScheme.primary;
    final dark = theme.brightness == Brightness.dark;
    return [
      accent,
      dark ? const Color(0xFF56B499) : const Color(0xFF2A9D8F),
      dark ? const Color(0xFFD99B52) : const Color(0xFFC97A3D),
      dark ? const Color(0xFF9B8CE8) : const Color(0xFF6B5CA5),
      dark ? const Color(0xFFE06D75) : const Color(0xFFC75159),
      dark ? const Color(0xFF8FA0B5) : const Color(0xFF64748B),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final res = _result;
    final showHandles = _hovered || _dragW != null || _dragH != null;
    final effectiveH = (_dragH ?? widget.config.height).clamp(160.0, 640.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxAvailW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 640.0;
        final minW = math.min(220.0, maxAvailW);
        final storedW = widget.config.widthPx;
        final targetW = _dragW ?? storedW;
        final effectiveW = targetW?.clamp(minW, maxAvailW);

        final subtitle = widget.config.dataSource == ChartDataSource.sheet
            ? widget.config.sheetRange
            : (widget.config.databaseViewId.isEmpty
                ? 'Sample data'
                : widget.config.aggregation.label);

        return Align(
          alignment: Alignment.centerLeft,
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() {
              _hovered = false;
              _activeIndex = null;
            }),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: effectiveW,
                  height: effectiveH,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.config.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.hintColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh chart',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.refresh, size: 15),
                            onPressed: _reload,
                          ),
                          IconButton(
                            tooltip: 'Configure data & chart',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.tune, size: 15),
                            onPressed: _configureDialog,
                          ),
                          if (widget.onRemove != null)
                            IconButton(
                              tooltip: 'Remove widget',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close, size: 15),
                              onPressed: widget.onRemove,
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: _loading || res == null
                            ? const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : _buildVisual(theme, res),
                      ),
                    ],
                  ),
                ),
                // Right-edge width resize handle
                Positioned(
                  right: 0,
                  top: 10,
                  bottom: 16,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (d) {
                        setState(() {
                          final curW = _dragW ?? storedW ?? maxAvailW;
                          final nextW = (curW + d.delta.dx).clamp(minW, maxAvailW);
                          _dragW = nextW;
                          if (widget.config.lockAspectRatio && curW > 0) {
                            final curH = _dragH ?? widget.config.height;
                            _dragH = (nextW * (curH / curW)).clamp(160.0, 640.0);
                          }
                        });
                      },
                      onHorizontalDragEnd: (_) {
                        final w = _dragW ?? storedW;
                        final h = (_dragH ?? widget.config.height)
                            .clamp(160.0, 640.0);
                        setState(() {
                          _dragW = null;
                          _dragH = null;
                        });
                        widget.onConfigChanged(
                          widget.config.copyWith(widthPx: w, height: h),
                        );
                      },
                      onDoubleTap: () {
                        setState(() {
                          _dragW = null;
                          _dragH = null;
                        });
                        widget.onConfigChanged(
                          widget.config.copyWith(clearWidth: true, height: 240),
                        );
                      },
                      child: Tooltip(
                        message: 'Resize width (double-click to reset)',
                        child: Center(
                          child: Container(
                            width: 3,
                            height: 22,
                            decoration: BoxDecoration(
                              color: showHandles
                                  ? theme.dividerColor
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Bottom-edge height resize handle
                Positioned(
                  left: 14,
                  right: 16,
                  bottom: 0,
                  height: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragUpdate: (d) {
                        setState(() {
                          final curH = _dragH ?? widget.config.height;
                          final nextH = (curH + d.delta.dy).clamp(160.0, 640.0);
                          _dragH = nextH;
                          if (widget.config.lockAspectRatio && curH > 0) {
                            final curW = _dragW ?? storedW ?? maxAvailW;
                            _dragW =
                                (nextH * (curW / curH)).clamp(minW, maxAvailW);
                          }
                        });
                      },
                      onVerticalDragEnd: (_) {
                        final w = _dragW ?? storedW;
                        final h = (_dragH ?? widget.config.height)
                            .clamp(160.0, 640.0);
                        setState(() {
                          _dragW = null;
                          _dragH = null;
                        });
                        widget.onConfigChanged(
                          widget.config.copyWith(widthPx: w, height: h),
                        );
                      },
                      child: Tooltip(
                        message: 'Resize height',
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 3,
                            decoration: BoxDecoration(
                              color: showHandles
                                  ? theme.dividerColor
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Corner diagonal resize handle
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: 14,
                  height: 14,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeftDownRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) {
                        setState(() {
                          final curW = _dragW ?? storedW ?? maxAvailW;
                          final curH = _dragH ?? widget.config.height;
                          final nextW = (curW + d.delta.dx).clamp(minW, maxAvailW);
                          _dragW = nextW;
                          _dragH = widget.config.lockAspectRatio && curW > 0
                              ? (nextW * (curH / curW)).clamp(160.0, 640.0)
                              : (curH + d.delta.dy).clamp(160.0, 640.0);
                        });
                      },
                      onPanEnd: (_) {
                        final w = _dragW ?? storedW;
                        final h = (_dragH ?? widget.config.height)
                            .clamp(160.0, 640.0);
                        setState(() {
                          _dragW = null;
                          _dragH = null;
                        });
                        widget.onConfigChanged(
                          widget.config.copyWith(widthPx: w, height: h),
                        );
                      },
                      onDoubleTap: () {
                        setState(() {
                          _dragW = null;
                          _dragH = null;
                        });
                        widget.onConfigChanged(
                          widget.config.copyWith(clearWidth: true, height: 240),
                        );
                      },
                      child: Tooltip(
                        message: 'Resize chart (double-click to reset)',
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 11,
                            color: showHandles
                                ? theme.hintColor
                                : Colors.transparent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildVisual(ThemeData theme, ChartAggregatedResult res) {
    final palette = _shadcnPalette(theme);
    if (widget.config.chartKind == NotelyChartKind.kpi) {
      final formatted = res.kpiValue == res.kpiValue.roundToDouble()
          ? res.kpiValue.toInt().toString()
          : res.kpiValue.toStringAsFixed(2);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatted,
              style: TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              '${widget.config.aggregation.label} across ${res.rowCount} rows',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (res.buckets.isEmpty) {
      return Center(
        child: Text(
          widget.config.dataSource == ChartDataSource.sheet
              ? 'No numeric values found in range'
              : 'No rows found in database',
          style: TextStyle(color: theme.hintColor),
        ),
      );
    }

    if (widget.config.chartKind == NotelyChartKind.donut) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 340;
          final legendItems = [
            for (var i = 0; i < res.buckets.length; i++)
              Row(
                mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: palette[i % palette.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${res.buckets[i].label} (${_fmtNum(res.buckets[i].value)})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
          ];

          if (compact) {
            return Column(
              children: [
                Expanded(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _DonutChartPainter(
                      buckets: res.buckets,
                      colors: palette,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 4, children: legendItems),
              ],
            );
          }

          return Row(
            children: [
              Expanded(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _DonutChartPainter(
                    buckets: res.buckets,
                    colors: palette,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 132,
                child: ListView(
                  children: [
                    for (final item in legendItems)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: item,
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      );
    }

    final series = res.seriesList.isNotEmpty
        ? res.seriesList
        : [
            ChartSeriesData(
              name: widget.config.title,
              values: res.buckets.map((b) => b.value).toList(),
            ),
          ];
    final labels = res.buckets.map((b) => b.label).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (int s = 0; s < series.length; s++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: palette[s % palette.length],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        series[s].name,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              void updateHover(Offset localPos) {
                final plotW = math.max(1.0, constraints.maxWidth - 46);
                final idx = (((localPos.dx - 36) / plotW) * labels.length)
                    .floor()
                    .clamp(0, labels.length - 1);
                if (_activeIndex != idx) setState(() => _activeIndex = idx);
              }

              final hoveredIdx = _activeIndex;
              return Stack(
                children: [
                  MouseRegion(
                    onHover: (ev) => updateHover(ev.localPosition),
                    onExit: (_) => setState(() => _activeIndex = null),
                    child: GestureDetector(
                      onTapDown: (d) => updateHover(d.localPosition),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _ShadcnCartesianChartPainter(
                          labels: labels,
                          series: series,
                          kind: widget.config.chartKind,
                          palette: palette,
                          axisColor: theme.dividerColor,
                          labelColor: theme.colorScheme.onSurfaceVariant,
                          activeIndex: hoveredIdx,
                        ),
                      ),
                    ),
                  ),
                  if (hoveredIdx != null && hoveredIdx < labels.length)
                    Positioned(
                      right: 6,
                      top: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: theme.dividerColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              labels[hoveredIdx],
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            for (int s = 0; s < series.length; s++)
                              if (hoveredIdx < series[s].values.length)
                                Text(
                                  '${series[s].name}: ${_fmtNum(series[s].values[hoveredIdx])}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: palette[s % palette.length],
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

class _ShadcnCartesianChartPainter extends CustomPainter {
  const _ShadcnCartesianChartPainter({
    required this.labels,
    required this.series,
    required this.kind,
    required this.palette,
    required this.axisColor,
    required this.labelColor,
    this.activeIndex,
  });

  final List<String> labels;
  final List<ChartSeriesData> series;
  final NotelyChartKind kind;
  final List<Color> palette;
  final Color axisColor;
  final Color labelColor;
  final int? activeIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || series.isEmpty) return;
    final chartRect = Rect.fromLTRB(36, 10, size.width - 10, size.height - 24);
    if (chartRect.width <= 10 || chartRect.height <= 10) return;

    double rawMax = 1.0;
    for (final s in series) {
      for (final v in s.values) {
        if (v > rawMax) rawMax = v;
      }
    }

    // Horizontal shadcn/ui minimal gridlines + Y ticks
    final gridPaint = Paint()
      ..color = axisColor.withValues(alpha: 0.45)
      ..strokeWidth = 0.7;
    for (int t = 0; t <= 3; t++) {
      final frac = t / 3.0;
      final y = chartRect.bottom - frac * chartRect.height;
      canvas.drawLine(
        Offset(chartRect.left, y),
        Offset(chartRect.right, y),
        gridPaint,
      );
      final tickVal = rawMax * frac;
      final label = tickVal >= 1000
          ? '${(tickVal / 1000).toStringAsFixed(1)}k'
          : (tickVal == tickVal.roundToDouble()
              ? tickVal.toInt().toString()
              : tickVal.toStringAsFixed(1));
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(fontSize: 9.5, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chartRect.left - tp.width - 5, y - tp.height / 2));
    }

    final slotW = chartRect.width / labels.length;

    // Active crosshair highlight band
    if (activeIndex != null &&
        activeIndex! >= 0 &&
        activeIndex! < labels.length) {
      final bx = chartRect.left + slotW * activeIndex!;
      canvas.drawRect(
        Rect.fromLTWH(bx, chartRect.top, slotW, chartRect.height),
        Paint()..color = axisColor.withValues(alpha: 0.16),
      );
    }

    // X-axis labels
    for (int i = 0; i < labels.length; i++) {
      final cx = chartRect.left + slotW * (i + 0.5);
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(fontSize: 10, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(18, slotW - 4));
      tp.paint(canvas, Offset(cx - tp.width / 2, chartRect.bottom + 5));
    }

    if (kind == NotelyChartKind.bar) {
      final seriesCount = series.length;
      final groupW = math.min(slotW * 0.72, seriesCount * 28.0);
      final barW = math.max(6.0, (groupW / seriesCount) - 2);
      for (int i = 0; i < labels.length; i++) {
        final slotCenter = chartRect.left + slotW * (i + 0.5);
        final startX = slotCenter - (seriesCount * (barW + 2) - 2) / 2;
        for (int sIdx = 0; sIdx < seriesCount; sIdx++) {
          final val =
              i < series[sIdx].values.length ? series[sIdx].values[i] : 0.0;
          final ratio = (val / rawMax).clamp(0.0, 1.0);
          final cy = chartRect.bottom - ratio * chartRect.height;
          final left = startX + sIdx * (barW + 2);
          final color = palette[sIdx % palette.length];
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTRB(left, cy, left + barW, chartRect.bottom),
              topLeft: const Radius.circular(4),
              topRight: const Radius.circular(4),
            ),
            Paint()
              ..color = activeIndex == i ? color : color.withValues(alpha: 0.88),
          );
        }
      }
      return;
    }

    // Line, Area, and Scatter plots
    for (int sIdx = 0; sIdx < series.length; sIdx++) {
      final color = palette[sIdx % palette.length];
      final pts = <Offset>[];
      for (int i = 0; i < labels.length; i++) {
        final val =
            i < series[sIdx].values.length ? series[sIdx].values[i] : 0.0;
        final ratio = (val / rawMax).clamp(0.0, 1.0);
        final cx = chartRect.left + slotW * (i + 0.5);
        final cy = chartRect.bottom - ratio * chartRect.height;
        pts.add(Offset(cx, cy));
      }
      if (pts.isEmpty) continue;

      if (kind == NotelyChartKind.area || kind == NotelyChartKind.line) {
        final linePath = ui.Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int i = 1; i < pts.length; i++) {
          final midX = (pts[i - 1].dx + pts[i].dx) / 2;
          linePath.cubicTo(
            midX,
            pts[i - 1].dy,
            midX,
            pts[i].dy,
            pts[i].dx,
            pts[i].dy,
          );
        }
        if (kind == NotelyChartKind.area) {
          final fillPath = ui.Path.from(linePath)
            ..lineTo(pts.last.dx, chartRect.bottom)
            ..lineTo(pts.first.dx, chartRect.bottom)
            ..close();
          canvas.drawPath(
            fillPath,
            Paint()..color = color.withValues(alpha: 0.16),
          );
        }
        canvas.drawPath(
          linePath,
          Paint()
            ..color = color
            ..strokeWidth = 2.0
            ..style = PaintingStyle.stroke,
        );
      }

      for (int i = 0; i < pts.length; i++) {
        final r = kind == NotelyChartKind.scatter
            ? (activeIndex == i ? 6.0 : 4.5)
            : (activeIndex == i ? 4.5 : 3.0);
        canvas.drawCircle(pts[i], r, Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShadcnCartesianChartPainter oldDelegate) =>
      true;
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({required this.buckets, required this.colors});

  final List<ChartBucket> buckets;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = buckets.fold<double>(0.0, (a, b) => a + math.max(0, b.value));
    if (total <= 0) return;
    final radius = math.min(size.width, size.height) * 0.40;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    var startAngle = -math.pi / 2;

    for (var i = 0; i < buckets.length; i++) {
      final sweep = (math.max(0, buckets[i].value) / total) * math.pi * 2;
      canvas.drawArc(
        rect,
        startAngle,
        sweep,
        false,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.38,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) => true;
}

// ---------------------------------------------------------------------------
// Document Block Component (/chart)
// ---------------------------------------------------------------------------
class ChartEmbedBlockKeys {
  const ChartEmbedBlockKeys._();

  static const String type = 'notely_chart';
  static const String data = 'data';
}

Node chartEmbedBlockNode({ChartWidgetConfig? config}) => Node(
      type: ChartEmbedBlockKeys.type,
      attributes: {
        ChartEmbedBlockKeys.data: jsonEncode(
          (config ?? const ChartWidgetConfig(id: 'chart_1')).toJson(),
        ),
      },
    );

final SelectionMenuItem chartEmbedSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Chart / KPI Embed',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.bar_chart_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['chart', 'bar', 'line', 'donut', 'pie', 'kpi', 'analytics'],
  nodeBuilder: (_, __) => chartEmbedBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class ChartEmbedBlockComponentBuilder extends BlockComponentBuilder {
  ChartEmbedBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return ChartEmbedBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class ChartEmbedBlockWidget extends BlockComponentStatefulWidget {
  const ChartEmbedBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<ChartEmbedBlockWidget> createState() => _ChartEmbedBlockWidgetState();
}

class _ChartEmbedBlockWidgetState extends State<ChartEmbedBlockWidget> {
  late EditorState _editorState;
  late ChartWidgetConfig _config;

  @override
  void initState() {
    super.initState();
    _config = _parseConfig(widget.node.attributes[ChartEmbedBlockKeys.data]);
  }

  @override
  void didUpdateWidget(covariant ChartEmbedBlockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextCfg =
        _parseConfig(widget.node.attributes[ChartEmbedBlockKeys.data]);
    if (jsonEncode(nextCfg.toJson()) != jsonEncode(_config.toJson())) {
      _config = nextCfg;
    }
  }

  ChartWidgetConfig _parseConfig(dynamic raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        return ChartWidgetConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }
    return const ChartWidgetConfig(id: 'chart_1');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: NotelyChartCard(
        config: _config,
        onConfigChanged: (next) async {
          setState(() => _config = next);
          final txn = _editorState.transaction
            ..updateNode(widget.node, {
              ChartEmbedBlockKeys.data: jsonEncode(next.toJson()),
            });
          await _editorState.apply(txn);
        },
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}
