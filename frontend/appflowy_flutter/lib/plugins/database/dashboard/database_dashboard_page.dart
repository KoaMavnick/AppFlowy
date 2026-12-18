import 'dart:async';

import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nanoid/nanoid.dart';

/// Notion-style configurable Database Dashboard view:
/// responsive 2-column grid of drag-reorderable and resizable KPI / Bar / Line /
/// Donut chart widgets backed by any workspace database.
class DatabaseDashboardPage extends StatefulWidget {
  const DatabaseDashboardPage({
    super.key,
    required this.view,
    required this.databaseController,
    this.shrinkWrap = false,
  });

  final ViewPB view;
  final DatabaseController databaseController;
  final bool shrinkWrap;

  @override
  State<DatabaseDashboardPage> createState() => _DatabaseDashboardPageState();
}

class _DatabaseDashboardPageState extends State<DatabaseDashboardPage> {
  List<DashboardWidgetItem> _widgets = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items =
        await NotelyDatabaseViewPrefs.loadDashboardWidgets(widget.view.id);
    if (!mounted) return;
    setState(() {
      _widgets = items;
      _loaded = true;
    });
  }

  Future<void> _persist() async {
    await NotelyDatabaseViewPrefs.saveDashboardWidgets(
      widget.view.id,
      _widgets,
    );
  }

  void _addWidget(NotelyChartKind kind) {
    final id = 'w_${nanoid(6)}';
    final next = [
      ..._widgets,
      DashboardWidgetItem(
        id: id,
        size: kind == NotelyChartKind.bar || kind == NotelyChartKind.line
            ? DashboardWidgetSize.wide2x1
            : DashboardWidgetSize.compact1x1,
        chartConfig: ChartWidgetConfig(
          id: id,
          title: '${widget.view.name} · ${kind.label}',
          databaseViewId: widget.view.id,
          chartKind: kind,
        ),
      ),
    ];
    setState(() => _widgets = next);
    unawaited(_persist());
  }

  void _swapPositions(int fromIndex, int toIndex) {
    if (fromIndex == toIndex ||
        fromIndex < 0 ||
        toIndex < 0 ||
        fromIndex >= _widgets.length ||
        toIndex >= _widgets.length) {
      return;
    }
    final next = [..._widgets];
    final moved = next.removeAt(fromIndex);
    next.insert(toIndex, moved);
    setState(() => _widgets = next);
    unawaited(_persist());
  }

  void _cycleSize(int index) {
    final cur = _widgets[index];
    final values = DashboardWidgetSize.values;
    final nextSize = values[(cur.size.index + 1) % values.length];
    final next = [..._widgets];
    next[index] = cur.copyWith(size: nextSize);
    setState(() => _widgets = next);
    unawaited(_persist());
  }

  void _updateConfig(int index, ChartWidgetConfig cfg) {
    final next = [..._widgets];
    next[index] = next[index].copyWith(chartConfig: cfg);
    setState(() => _widgets = next);
    unawaited(_persist());
  }

  void _deleteWidget(int index) {
    final next = [..._widgets]..removeAt(index);
    setState(() => _widgets = next);
    unawaited(_persist());
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    final theme = Theme.of(context);
    final afTheme = AFThemeExtension.of(context);
    final databaseSize = context.read<DatabasePluginWidgetBuilderSize?>();
    final horizontalPadding = databaseSize?.horizontalPadding ?? 24.0;
    final paddingLeft = widget.shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.dashboard_customize_outlined,
                  size: 16,
                  color: theme.hintColor,
                ),
                const SizedBox(width: 6),
                Text(
                  'Dashboard (${_widgets.length} widgets · drag to reorder)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: afTheme.onBackground,
                  ),
                ),
              ],
            ),
            PopupMenuButton<NotelyChartKind>(
              tooltip: 'Add chart or KPI widget',
              onSelected: _addWidget,
              itemBuilder: (_) => NotelyChartKind.values
                  .map(
                    (k) => PopupMenuItem(
                      value: k,
                      child: Row(
                        children: [
                          Icon(
                            switch (k) {
                              NotelyChartKind.bar => Icons.bar_chart_rounded,
                              NotelyChartKind.line => Icons.show_chart_rounded,
                              NotelyChartKind.area => Icons.area_chart_rounded,
                              NotelyChartKind.donut => Icons.pie_chart_rounded,
                              NotelyChartKind.scatter =>
                                Icons.scatter_plot_rounded,
                              NotelyChartKind.kpi => Icons.numbers_rounded,
                            },
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Text('Add ${k.label}'),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      size: 15,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Add Widget',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= 720;
            const gap = 12.0;
            final singleColWidth = constraints.maxWidth;
            final halfWidth = (constraints.maxWidth - gap) / 2;

            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < _widgets.length; i++)
                  _buildDraggableTile(
                    context,
                    index: i,
                    item: _widgets[i],
                    width: (twoColumns && _widgets[i].size.columnSpan == 1)
                        ? halfWidth
                        : singleColWidth,
                  ),
              ],
            );
          },
        ),
      ],
    );

    if (widget.shrinkWrap) {
      return Padding(
        padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 16),
        child: body,
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 24),
      child: body,
    );
  }

  Widget _buildDraggableTile(
    BuildContext context, {
    required int index,
    required DashboardWidgetItem item,
    required double width,
  }) {
    final theme = Theme.of(context);
    return DragTarget<int>(
      onAcceptWithDetails: (details) => _swapPositions(details.data, index),
      builder: (context, candidateData, _) {
        final isDropTarget = candidateData.isNotEmpty;
        return Container(
          width: width,
          decoration: isDropTarget
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.primary,
                    width: 2,
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Draggable<int>(
                    data: index,
                    feedback: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Text(
                          item.chartConfig.title,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 16,
                          color: theme.hintColor,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () => _cycleSize(index),
                    child: Text(
                      item.size.label,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  if (index > 0)
                    IconButton(
                      iconSize: 14,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Move earlier',
                      onPressed: () => _swapPositions(index, index - 1),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                  if (index < _widgets.length - 1)
                    IconButton(
                      iconSize: 14,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Move later',
                      onPressed: () => _swapPositions(index, index + 1),
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
                  IconButton(
                    iconSize: 14,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Remove widget',
                    onPressed: () => _deleteWidget(index),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              SizedBox(
                height: item.size.cardHeight,
                child: NotelyChartCard(
                  config: item.chartConfig,
                  onConfigChanged: (cfg) => _updateConfig(index, cfg),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
