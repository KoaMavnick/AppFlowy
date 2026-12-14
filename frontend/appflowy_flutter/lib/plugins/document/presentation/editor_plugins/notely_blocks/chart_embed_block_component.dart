import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_data_loader.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';
import 'package:provider/provider.dart';

enum NotelyChartKind {
  bar('bar', 'Bar Chart'),
  line('line', 'Line Chart'),
  donut('donut', 'Donut / Pie'),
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
    this.databaseViewId = '',
    this.groupFieldId = '',
    this.valueFieldId = '',
    this.colSpan = 1,
    this.height = 240,
  });

  factory ChartWidgetConfig.fromJson(Map<String, dynamic> json) =>
      ChartWidgetConfig(
        id: json['id'] as String? ?? nanoid(6),
        title: json['title'] as String? ?? 'Database Chart',
        chartKind: NotelyChartKind.fromId(json['chartKind'] as String?),
        aggregation: ChartAggregation.fromId(json['aggregation'] as String?),
        databaseViewId: json['databaseViewId'] as String? ?? '',
        groupFieldId: json['groupFieldId'] as String? ?? '',
        valueFieldId: json['valueFieldId'] as String? ?? '',
        colSpan: ((json['colSpan'] as num?)?.toInt() ?? 1).clamp(1, 2),
        height: ((json['height'] as num?)?.toDouble() ?? 240).clamp(160, 480),
      );

  final String id;
  final String title;
  final NotelyChartKind chartKind;
  final ChartAggregation aggregation;
  final String databaseViewId;
  final String groupFieldId;
  final String valueFieldId;
  final int colSpan;
  final double height;

  ChartWidgetConfig copyWith({
    String? title,
    NotelyChartKind? chartKind,
    ChartAggregation? aggregation,
    String? databaseViewId,
    String? groupFieldId,
    String? valueFieldId,
    int? colSpan,
    double? height,
  }) =>
      ChartWidgetConfig(
        id: id,
        title: title ?? this.title,
        chartKind: chartKind ?? this.chartKind,
        aggregation: aggregation ?? this.aggregation,
        databaseViewId: databaseViewId ?? this.databaseViewId,
        groupFieldId: groupFieldId ?? this.groupFieldId,
        valueFieldId: valueFieldId ?? this.valueFieldId,
        colSpan: colSpan ?? this.colSpan,
        height: height ?? this.height,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'chartKind': chartKind.id,
        'aggregation': aggregation.id,
        'databaseViewId': databaseViewId,
        'groupFieldId': groupFieldId,
        'valueFieldId': valueFieldId,
        'colSpan': colSpan,
        'height': height,
      };
}

class ChartAggregatedResult {
  const ChartAggregatedResult({
    required this.buckets,
    required this.kpiValue,
    required this.rowCount,
  });

  final List<ChartBucket> buckets;
  final double kpiValue;
  final int rowCount;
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

    final db = await DatabaseViewBackendService(viewId: cfg.databaseViewId)
        .openDatabase()
        .fold<DatabasePB?>((d) => d, (_) => null);
    final fields = await FieldBackendService.getFields(viewId: cfg.databaseViewId)
        .fold<List<FieldPB>>((f) => f, (_) => []);

    if (db == null || fields.isEmpty) {
      return const ChartAggregatedResult(buckets: [], kpiValue: 0, rowCount: 0);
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
    final valueField = fields.where((f) => f.id == cfg.valueFieldId).firstOrNull ??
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

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant NotelyChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.databaseViewId != widget.config.databaseViewId ||
        oldWidget.config.groupFieldId != widget.config.groupFieldId ||
        oldWidget.config.valueFieldId != widget.config.valueFieldId ||
        oldWidget.config.aggregation != widget.config.aggregation) {
      _reload();
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final res = await ChartAggregator.loadFromDatabase(widget.config);
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
  }

  Future<void> _configureDialog() async {
    final allViews = await ViewBackendService.getAllViews()
        .fold<List<ViewPB>>((r) => r.items, (_) => []);
    final metas = await DatabaseEventGetDatabases()
        .send()
        .fold<List<DatabaseMetaPB>>((r) => r.items, (_) => []);
    final dbIds = metas.map((m) => m.viewId).toSet();
    final dbs = allViews.where((v) => dbIds.contains(v.id)).toList();

    var next = widget.config;
    List<FieldPB> fields = [];
    if (next.databaseViewId.isNotEmpty) {
      fields = await FieldBackendService.getFields(viewId: next.databaseViewId)
          .fold<List<FieldPB>>((f) => f, (_) => []);
    }

    if (!mounted) return;
    final titleCtrl = TextEditingController(text: next.title);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Configure Chart Widget'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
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
                      decoration:
                          const InputDecoration(labelText: 'Numeric Value Field'),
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
      widget.onConfigChanged(next.copyWith(title: titleCtrl.text.trim()));
    }
    titleCtrl.dispose();
  }

  static const List<Color> _seriesColors = [
    Color(0xFF1A6DC4),
    Color(0xFF1B7A43),
    Color(0xFF6D597A),
    Color(0xFFC28E0E),
    Color(0xFFC43838),
    Color(0xFF476C7A),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final res = _result;

    return Container(
      height: widget.config.height,
      padding: const EdgeInsets.all(14),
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
                child: Text(
                  widget.config.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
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
          const SizedBox(height: 8),
          Expanded(
            child: _loading || res == null
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _buildVisual(theme, res),
          ),
        ],
      ),
    );
  }

  Widget _buildVisual(ThemeData theme, ChartAggregatedResult res) {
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
          'No rows found in database',
          style: TextStyle(color: theme.hintColor),
        ),
      );
    }

    if (widget.config.chartKind == NotelyChartKind.donut) {
      return Row(
        children: [
          Expanded(
            child: CustomPaint(
              painter: _DonutChartPainter(
                buckets: res.buckets,
                colors: _seriesColors,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 130,
            child: ListView(
              children: [
                for (var i = 0; i < res.buckets.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: _seriesColors[i % _seriesColors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${res.buckets[i].label} (${res.buckets[i].value.toStringAsFixed(res.buckets[i].value == res.buckets[i].value.roundToDouble() ? 0 : 1)})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return CustomPaint(
      painter: _BarOrLineChartPainter(
        buckets: res.buckets,
        isLine: widget.config.chartKind == NotelyChartKind.line,
        accent: theme.colorScheme.primary,
        axisColor: theme.dividerColor,
        labelColor: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _BarOrLineChartPainter extends CustomPainter {
  const _BarOrLineChartPainter({
    required this.buckets,
    required this.isLine,
    required this.accent,
    required this.axisColor,
    required this.labelColor,
  });

  final List<ChartBucket> buckets;
  final bool isLine;
  final Color accent;
  final Color axisColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;
    final chartRect = Rect.fromLTRB(32, 10, size.width - 12, size.height - 26);
    final maxVal = math.max(
      1.0,
      buckets.map((b) => b.value).reduce(math.max),
    );

    canvas.drawLine(
      chartRect.bottomLeft,
      chartRect.bottomRight,
      Paint()..color = axisColor,
    );

    final slotW = chartRect.width / buckets.length;
    final pts = <Offset>[];
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final ratio = (b.value / maxVal).clamp(0.0, 1.0);
      final cx = chartRect.left + slotW * (i + 0.5);
      final cy = chartRect.bottom - ratio * chartRect.height;
      pts.add(Offset(cx, cy));

      if (!isLine) {
        final barW = math.min(34.0, slotW * 0.62);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(cx - barW / 2, cy, cx + barW / 2, chartRect.bottom),
            const Radius.circular(4),
          ),
          Paint()..color = accent,
        );
      }

      final tp = TextPainter(
        text: TextSpan(
          text: b.label,
          style: TextStyle(fontSize: 10, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(20, slotW - 4));
      tp.paint(canvas, Offset(cx - tp.width / 2, chartRect.bottom + 4));
    }

    if (isLine && pts.isNotEmpty) {
      final path = ui.Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = accent
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke,
      );
      for (final p in pts) {
        canvas.drawCircle(p, 4, Paint()..color = accent);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarOrLineChartPainter oldDelegate) => true;
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({required this.buckets, required this.colors});

  final List<ChartBucket> buckets;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = buckets.fold<double>(0.0, (a, b) => a + math.max(0, b.value));
    if (total <= 0) return;
    final radius = math.min(size.width, size.height) * 0.42;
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
          ..strokeWidth = radius * 0.42,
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
