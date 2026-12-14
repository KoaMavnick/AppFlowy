import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy/plugins/productivity/notely_notifications_scheduler.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:nanoid/nanoid.dart';
import 'package:window_manager/window_manager.dart';

class GlobalTasksBlockKeys {
  const GlobalTasksBlockKeys._();
  static const String type = 'notely_global_tasks';
}

class HabitTrackerBlockKeys {
  const HabitTrackerBlockKeys._();
  static const String type = 'notely_habit_tracker';
}

Node globalTasksBlockNode() => Node(type: GlobalTasksBlockKeys.type);
Node habitTrackerBlockNode() => Node(type: HabitTrackerBlockKeys.type);

final SelectionMenuItem globalTasksSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Global Tasks & To-Do',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.checklist_rtl_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['tasks', 'todo', 'to-do', 'global', 'inbox'],
  nodeBuilder: (_, __) => globalTasksBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

final SelectionMenuItem habitTrackerSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Habit Tracker (Heatmap)',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.local_fire_department_outlined,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['habit', 'habits', 'streak', 'heatmap', 'checkin'],
  nodeBuilder: (_, __) => habitTrackerBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class GlobalTasksBlockComponentBuilder extends BlockComponentBuilder {
  GlobalTasksBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return GlobalTasksBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class GlobalTasksBlockWidget extends BlockComponentStatefulWidget {
  const GlobalTasksBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<GlobalTasksBlockWidget> createState() => _GlobalTasksBlockWidgetState();
}

class _GlobalTasksBlockWidgetState extends State<GlobalTasksBlockWidget> {
  @override
  Widget build(BuildContext context) {
    Widget child = const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: GlobalTasksPanel(),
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

class HabitTrackerBlockComponentBuilder extends BlockComponentBuilder {
  HabitTrackerBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return HabitTrackerBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class HabitTrackerBlockWidget extends BlockComponentStatefulWidget {
  const HabitTrackerBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<HabitTrackerBlockWidget> createState() =>
      _HabitTrackerBlockWidgetState();
}

class _HabitTrackerBlockWidgetState extends State<HabitTrackerBlockWidget> {
  @override
  Widget build(BuildContext context) {
    Widget child = const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: HabitTrackerPanel(),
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

class GlobalTasksPanel extends StatefulWidget {
  const GlobalTasksPanel({super.key, this.compact = false});

  final bool compact;

  @override
  State<GlobalTasksPanel> createState() => _GlobalTasksPanelState();
}

class _GlobalTasksPanelState extends State<GlobalTasksPanel> {
  final TextEditingController _inputCtrl = TextEditingController();
  DateTime? _dueDate;
  bool _loading = true;
  bool _hideCompleted = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await ProductivityStore.instance.aggregateWorkspaceTasks();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    if (_inputCtrl.text.trim().isEmpty) return;
    final added = await ProductivityStore.instance.addQuickTask(
      title: _inputCtrl.text.trim(),
      dueDate: _dueDate,
    );
    if (_dueDate != null) {
      await NotelyNotificationsScheduler.instance.scheduleAndroidNotification(
        id: added.id.hashCode & 0x7fffffff,
        title: 'Task Reminder',
        body: added.title,
        triggerAt: _dueDate!,
      );
    }
    _inputCtrl.clear();
    if (mounted) setState(() => _dueDate = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.all(widget.compact ? 10 : 14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.checklist_rtl_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Global Tasks',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                tooltip: _hideCompleted ? 'Show done' : 'Hide done',
                onPressed: () =>
                    setState(() => _hideCompleted = !_hideCompleted),
                icon: Icon(
                  _hideCompleted
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                tooltip: 'Rescan workspace todos',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputCtrl,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'Quick add task...',
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      iconSize: 16,
                      tooltip: 'Set due time reminder',
                      icon: Icon(
                        Icons.alarm_add_rounded,
                        color: _dueDate != null
                            ? theme.colorScheme.primary
                            : theme.hintColor,
                      ),
                      onPressed: () async {
                        final now = DateTime.now();
                        final d = await showDatePicker(
                          context: context,
                          initialDate: now,
                          firstDate: now,
                          lastDate: DateTime(2035),
                        );
                        if (d == null || !context.mounted) return;
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay.fromDateTime(
                            now.add(const Duration(hours: 1)),
                          ),
                        );
                        if (mounted) {
                          setState(() {
                            _dueDate = DateTime(
                              d.year,
                              d.month,
                              d.day,
                              t?.hour ?? 9,
                              t?.minute ?? 0,
                            );
                          });
                        }
                      },
                    ),
                  ),
                  onSubmitted: (_) => _add(),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _add,
                child: const Text('Add', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator.adaptive()),
            )
          else
            ValueListenableBuilder<List<GlobalTaskItem>>(
              valueListenable: ProductivityStore.instance.tasksNotifier,
              builder: (context, items, _) {
                final visible = _hideCompleted
                    ? items.where((t) => !t.done).toList()
                    : items;
                if (visible.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'No tasks yet. Add one above or create `- [ ]` checkboxes in notes.',
                      style: TextStyle(fontSize: 12, color: theme.hintColor),
                    ),
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: visible.take(widget.compact ? 8 : 30).map((t) {
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: t.done,
                      title: Text(
                        t.title,
                        style: TextStyle(
                          fontSize: 12.5,
                          decoration: t.done
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),
                      subtitle: Text(
                        t.dueAtMs != null
                            ? '${t.source} · Due ${DateFormat.MMMd().add_jm().format(DateTime.fromMillisecondsSinceEpoch(t.dueAtMs!))}'
                            : t.source,
                        style: TextStyle(fontSize: 10.5, color: theme.hintColor),
                      ),
                      onChanged: (val) async {
                        if (t.sourceViewId == null) {
                          final quick =
                              await ProductivityStore.instance.loadQuickTasks();
                          final updated = quick
                              .map(
                                (q) => q.id == t.id
                                    ? q.copyWith(done: val ?? !t.done)
                                    : q,
                              )
                              .toList();
                          await ProductivityStore.instance
                              .saveQuickTasks(updated);
                          unawaited(_refresh());
                        }
                      },
                    );
                  }).toList(),
                );
              },
            ),
        ],
      ),
    );
  }
}

class HabitTrackerPanel extends StatefulWidget {
  const HabitTrackerPanel({super.key, this.compact = false});

  final bool compact;

  @override
  State<HabitTrackerPanel> createState() => _HabitTrackerPanelState();
}

class _HabitTrackerPanelState extends State<HabitTrackerPanel> {
  final TextEditingController _newHabitCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    ProductivityStore.instance.loadHabits();
  }

  @override
  void dispose() {
    _newHabitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateTime.now();

    return Container(
      padding: EdgeInsets.all(widget.compact ? 10 : 14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
      ),
      child: ValueListenableBuilder<List<HabitItem>>(
        valueListenable: ProductivityStore.instance.habitsNotifier,
        builder: (context, habits, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.local_fire_department_outlined,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Habit Tracker',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (!widget.compact) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _newHabitCtrl,
                        style: const TextStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          hintText: 'Add daily habit...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () async {
                        if (_newHabitCtrl.text.trim().isEmpty) return;
                        final next = [
                          ...habits,
                          HabitItem(
                            id: 'hab_${nanoid(6)}',
                            name: _newHabitCtrl.text.trim(),
                          ),
                        ];
                        _newHabitCtrl.clear();
                        await ProductivityStore.instance.saveHabits(next);
                      },
                      child: const Text('Add', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              for (final h in habits) ...[
                Row(
                  children: [
                    Checkbox(
                      value: h.isCompletedOn(today),
                      onChanged: (_) =>
                          ProductivityStore.instance.toggleHabitToday(h.id),
                    ),
                    Expanded(
                      child: Text(
                        h.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color:
                            theme.colorScheme.primary.withValues(alpha: 0.12),
                      ),
                      child: Text(
                        '${h.currentStreak(today)}d streak',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!widget.compact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(40, 2, 8, 10),
                    child: SizedBox(
                      height: 82,
                      child: CustomPaint(
                        painter: _HabitHeatmapPainter(
                          completedDates: h.completedDates.toSet(),
                          accent: theme.colorScheme.primary,
                          emptyColor: theme.dividerColor.withValues(alpha: 0.25),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _HabitHeatmapPainter extends CustomPainter {
  const _HabitHeatmapPainter({
    required this.completedDates,
    required this.accent,
    required this.emptyColor,
  });

  final Set<String> completedDates;
  final Color accent;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    const weeks = 26;
    const daysPerWeek = 7;
    const gap = 2.0;
    final cell = math.min(
      (size.width - gap * (weeks - 1)) / weeks,
      (size.height - gap * (daysPerWeek - 1)) / daysPerWeek,
    ).clamp(4.0, 12.0);
    final today = DateTime.now();
    final totalDays = weeks * daysPerWeek;
    final start = DateTime(today.year, today.month, today.day)
        .subtract(Duration(days: totalDays - 1));

    for (var w = 0; w < weeks; w++) {
      for (var d = 0; d < daysPerWeek; d++) {
        final day = start.add(Duration(days: w * 7 + d));
        final key = HabitItem.dateKey(day);
        final done = completedDates.contains(key);
        final rect = Rect.fromLTWH(
          w * (cell + gap),
          d * (cell + gap),
          cell,
          cell,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(2)),
          Paint()..color = done ? accent : emptyColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HabitHeatmapPainter oldDelegate) => true;
}

/// Compact desktop mini window mode toggling window_manager always-on-top +
/// compact floating overlay showing today's tasks & habits side by side.
Future<void> openDesktopMiniTasksWindow(BuildContext context) async {
  try {
    await windowManager.setAlwaysOnTop(true);
  } catch (_) {}
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Material(
          elevation: 16,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 340,
            height: 460,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Notely Mini Focus (Pinned)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        iconSize: 16,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(10),
                    child: Column(
                      children: [
                        GlobalTasksPanel(compact: true),
                        SizedBox(height: 10),
                        HabitTrackerPanel(compact: true),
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
  );
  try {
    await windowManager.setAlwaysOnTop(false);
  } catch (_) {}
}
