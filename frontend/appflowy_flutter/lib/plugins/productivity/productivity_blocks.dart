import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy/plugins/productivity/notely_notifications_scheduler.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:nanoid/nanoid.dart';
import 'package:window_manager/window_manager.dart';

export 'counter_block_component.dart';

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
    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: GlobalTasksPanel(viewKey: 'block_${widget.node.id}'),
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
    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: HabitTrackerPanel(viewKey: 'habit_block_${widget.node.id}'),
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

bool _isShiftPressed() {
  final keys = HardwareKeyboard.instance.logicalKeysPressed;
  return keys.contains(LogicalKeyboardKey.shiftLeft) ||
      keys.contains(LogicalKeyboardKey.shiftRight);
}

bool _isCtrlOrMetaPressed() {
  final keys = HardwareKeyboard.instance.logicalKeysPressed;
  return keys.contains(LogicalKeyboardKey.controlLeft) ||
      keys.contains(LogicalKeyboardKey.controlRight) ||
      keys.contains(LogicalKeyboardKey.metaLeft) ||
      keys.contains(LogicalKeyboardKey.metaRight);
}

void _showUndoSnackBar(
  BuildContext context, {
  required String message,
  required Future<void> Function() onUndo,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(message),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          unawaited(onUndo());
        },
      ),
    ),
  );
}

Future<void> _showCustomHeightDialog(
  BuildContext context, {
  required double? currentPx,
  required ValueChanged<double> onApply,
}) async {
  final ctrl = TextEditingController(
    text: (currentPx ?? 320).round().toString(),
  );
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Custom Max Height (px)'),
      content: SizedBox(
        width: 260,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Height in pixels (120–1200)',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) {
            final parsed = double.tryParse(v.trim());
            if (parsed != null) {
              onApply(parsed.clamp(120, 1200));
            }
            Navigator.pop(ctx);
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final parsed = double.tryParse(ctrl.text.trim());
            if (parsed != null) {
              onApply(parsed.clamp(120, 1200));
            }
            Navigator.pop(ctx);
          },
          child: const Text('Apply'),
        ),
      ],
    ),
  );
  ctrl.dispose();
}

class _ListViewSettingsButton extends StatelessWidget {
  const _ListViewSettingsButton({
    required this.config,
    required this.onChanged,
  });

  final NotelyListViewConfig config;
  final ValueChanged<NotelyListViewConfig> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'List height & density',
      icon: const Icon(Icons.tune_rounded, size: 16),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      onSelected: (val) async {
        switch (val) {
          case 'h_none':
            onChanged(
              config.copyWith(
                maxHeightPreset: NotelyListMaxHeightPreset.none,
                clearCustomPx: true,
              ),
            );
            break;
          case 'h_small':
            onChanged(
              config.copyWith(
                maxHeightPreset: NotelyListMaxHeightPreset.small,
              ),
            );
            break;
          case 'h_medium':
            onChanged(
              config.copyWith(
                maxHeightPreset: NotelyListMaxHeightPreset.medium,
              ),
            );
            break;
          case 'h_large':
            onChanged(
              config.copyWith(
                maxHeightPreset: NotelyListMaxHeightPreset.large,
              ),
            );
            break;
          case 'h_custom':
            await _showCustomHeightDialog(
              context,
              currentPx: config.customMaxHeightPx,
              onApply: (px) => onChanged(
                config.copyWith(
                  maxHeightPreset: NotelyListMaxHeightPreset.custom,
                  customMaxHeightPx: px,
                ),
              ),
            );
            break;
          case 'd_comfortable':
            onChanged(config.copyWith(density: NotelyListDensity.comfortable));
            break;
          case 'd_compact':
            onChanged(config.copyWith(density: NotelyListDensity.compact));
            break;
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            'MAX HEIGHT',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
        ),
        CheckedPopupMenuItem<String>(
          value: 'h_none',
          checked: config.maxHeightPreset == NotelyListMaxHeightPreset.none,
          child: const Text('None (auto)'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'h_small',
          checked: config.maxHeightPreset == NotelyListMaxHeightPreset.small,
          child: const Text('Small (220 px)'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'h_medium',
          checked: config.maxHeightPreset == NotelyListMaxHeightPreset.medium,
          child: const Text('Medium (340 px)'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'h_large',
          checked: config.maxHeightPreset == NotelyListMaxHeightPreset.large,
          child: const Text('Large (480 px)'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'h_custom',
          checked: config.maxHeightPreset == NotelyListMaxHeightPreset.custom,
          child: Text(
            config.customMaxHeightPx != null
                ? 'Custom (${config.customMaxHeightPx!.round()} px)...'
                : 'Custom px...',
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          enabled: false,
          height: 28,
          child: Text(
            'DENSITY',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
        ),
        CheckedPopupMenuItem<String>(
          value: 'd_comfortable',
          checked: config.density == NotelyListDensity.comfortable,
          child: const Text('Comfortable'),
        ),
        CheckedPopupMenuItem<String>(
          value: 'd_compact',
          checked: config.density == NotelyListDensity.compact,
          child: const Text('Compact'),
        ),
      ],
    );
  }
}

class GlobalTasksPanel extends StatefulWidget {
  const GlobalTasksPanel({
    super.key,
    this.compact = false,
    this.viewKey = 'tasks_default',
  });

  final bool compact;
  final String viewKey;

  @override
  State<GlobalTasksPanel> createState() => _GlobalTasksPanelState();
}

class _GlobalTasksPanelState extends State<GlobalTasksPanel> {
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _panelFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  DateTime? _dueDate;
  bool _loading = true;
  bool _hideCompleted = false;
  bool _multiSelectMode = false;
  String? _editingTaskId;
  final TextEditingController _inlineEditCtrl = TextEditingController();
  final FocusNode _inlineEditFocus = FocusNode();
  String? _hoveredTaskId;
  String? _focusedTaskId;
  String? _lastSelectedAnchorId;
  final Set<String> _selectedIds = {};
  NotelyListViewConfig _viewConfig = const NotelyListViewConfig();

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  Future<void> _initLoad() async {
    _viewConfig = await ProductivityStore.instance.loadListConfig(widget.viewKey);
    await _refresh();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inlineEditCtrl.dispose();
    _inlineEditFocus.dispose();
    _panelFocusNode.dispose();
    _scrollController.dispose();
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

  void _startInlineEdit(GlobalTaskItem task) {
    setState(() {
      _editingTaskId = task.id;
      _focusedTaskId = task.id;
      _inlineEditCtrl.text = task.title;
      _inlineEditCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: task.title.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineEditFocus.requestFocus();
    });
  }

  Future<void> _commitInlineEdit(GlobalTaskItem task) async {
    final trimmed = _inlineEditCtrl.text.trim();
    setState(() => _editingTaskId = null);
    if (trimmed.isEmpty || trimmed == task.title) return;
    if (task.sourceViewId == null) {
      await ProductivityStore.instance.updateQuickTask(
        task.copyWith(title: trimmed),
      );
    } else if (task.sourceNodeId != null) {
      await ProductivityStore.instance.updateDocumentTodoNode(
        viewId: task.sourceViewId!,
        nodeId: task.sourceNodeId!,
        newTitle: trimmed,
      );
      unawaited(_refresh());
    }
  }

  void _cancelInlineEdit() {
    setState(() => _editingTaskId = null);
  }

  Future<void> _toggleTask(GlobalTaskItem task, [bool? nextValue]) async {
    final targetDone = nextValue ?? !task.done;
    if (task.sourceViewId == null) {
      await ProductivityStore.instance.updateQuickTask(
        task.copyWith(done: targetDone),
      );
    } else if (task.sourceNodeId != null) {
      await ProductivityStore.instance.updateDocumentTodoNode(
        viewId: task.sourceViewId!,
        nodeId: task.sourceNodeId!,
        checked: targetDone,
      );
      unawaited(_refresh());
    }
  }

  Future<void> _deleteTasksWithUndo(
    List<GlobalTaskItem> visible,
    Set<String> targetIds,
  ) async {
    final quickIds = visible
        .where((t) => targetIds.contains(t.id) && t.sourceViewId == null)
        .map((t) => t.id)
        .toSet();
    if (quickIds.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Embedded page to-dos should be deleted directly inside their page.',
            ),
          ),
        );
      }
      return;
    }

    final undo =
        await ProductivityStore.instance.deleteQuickTasksWithUndo(quickIds);
    if (!mounted) return;
    setState(() {
      _selectedIds.removeAll(quickIds);
      if (_selectedIds.isEmpty) _multiSelectMode = false;
    });
    _showUndoSnackBar(
      context,
      message: quickIds.length == 1
          ? 'Task deleted'
          : '${quickIds.length} tasks deleted',
      onUndo: undo,
    );
  }

  void _handleRowTapSelection(
    GlobalTaskItem task,
    List<GlobalTaskItem> visible,
  ) {
    setState(() {
      _focusedTaskId = task.id;
      if (_isShiftPressed() && _lastSelectedAnchorId != null) {
        final anchorIdx =
            visible.indexWhere((t) => t.id == _lastSelectedAnchorId);
        final curIdx = visible.indexWhere((t) => t.id == task.id);
        if (anchorIdx >= 0 && curIdx >= 0) {
          final lo = math.min(anchorIdx, curIdx);
          final hi = math.max(anchorIdx, curIdx);
          _multiSelectMode = true;
          for (var i = lo; i <= hi; i++) {
            _selectedIds.add(visible[i].id);
          }
          return;
        }
      }

      if (_isCtrlOrMetaPressed() || _multiSelectMode) {
        _multiSelectMode = true;
        if (_selectedIds.contains(task.id)) {
          _selectedIds.remove(task.id);
        } else {
          _selectedIds.add(task.id);
        }
        _lastSelectedAnchorId = task.id;
        return;
      }

      _lastSelectedAnchorId = task.id;
      _startInlineEdit(task);
    });
  }

  Future<void> _showTaskDetailsPopover(GlobalTaskItem task) async {
    var dueAt = task.dueAtMs != null
        ? DateTime.fromMillisecondsSinceEpoch(task.dueAtMs!)
        : null;
    var reminderAt = task.reminderAtMs != null
        ? DateTime.fromMillisecondsSinceEpoch(task.reminderAtMs!)
        : null;
    var repeat = task.repeatRule;
    var group = task.listGroup;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            task.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined, size: 18),
                  title: Text(
                    dueAt != null
                        ? 'Due ${DateFormat.yMMMd().add_jm().format(dueAt!)}'
                        : 'Set due date',
                    style: const TextStyle(fontSize: 13),
                  ),
                  trailing: dueAt != null
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () => setLocal(() => dueAt = null),
                        )
                      : null,
                  onTap: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: dueAt ?? now,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null && ctx.mounted) {
                      final time = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(dueAt ?? now),
                      );
                      setLocal(() {
                        dueAt = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          time?.hour ?? 9,
                          time?.minute ?? 0,
                        );
                      });
                    }
                  },
                ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading:
                      const Icon(Icons.notifications_active_outlined, size: 18),
                  title: Text(
                    reminderAt != null
                        ? 'Remind ${DateFormat.MMMd().add_jm().format(reminderAt!)}'
                        : 'Set reminder',
                    style: const TextStyle(fontSize: 13),
                  ),
                  trailing: reminderAt != null
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () => setLocal(() => reminderAt = null),
                        )
                      : null,
                  onTap: () async {
                    final base = dueAt ?? DateTime.now();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: base,
                      firstDate: DateTime.now().subtract(const Duration(days: 1)),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null && ctx.mounted) {
                      final time = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(
                          reminderAt ?? base,
                        ),
                      );
                      setLocal(() {
                        reminderAt = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          time?.hour ?? 9,
                          time?.minute ?? 0,
                        );
                      });
                    }
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: repeat,
                  decoration: const InputDecoration(
                    labelText: 'Repeat',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None')),
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => repeat = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: group,
                  decoration: const InputDecoration(
                    labelText: 'List',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Inbox', child: Text('Inbox')),
                    DropdownMenuItem(value: 'Today', child: Text('Today')),
                    DropdownMenuItem(value: 'Upcoming', child: Text('Upcoming')),
                    DropdownMenuItem(value: 'Someday', child: Text('Someday')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => group = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final updated = task.copyWith(
                  dueAtMs: dueAt?.millisecondsSinceEpoch,
                  clearDueAt: dueAt == null,
                  reminderAtMs: reminderAt?.millisecondsSinceEpoch,
                  clearReminder: reminderAt == null,
                  repeatRule: repeat,
                  listGroup: group,
                );
                await ProductivityStore.instance.updateQuickTask(updated);
                if (reminderAt != null) {
                  await NotelyNotificationsScheduler.instance
                      .scheduleAndroidNotification(
                    id: task.id.hashCode & 0x7fffffff,
                    title: 'Task Reminder',
                    body: task.title,
                    triggerAt: reminderAt!,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  KeyEventResult _handlePanelKey(
    List<GlobalTaskItem> visible,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent || _editingTaskId != null || visible.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final idx = visible.indexWhere((t) => t.id == _focusedTaskId);
    final current = idx >= 0 ? visible[idx] : visible.first;

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      final nextIdx =
          (idx < 0 ? 0 : idx + delta).clamp(0, visible.length - 1);
      final target = visible[nextIdx];
      setState(() {
        _focusedTaskId = target.id;
        if (_isShiftPressed()) {
          _multiSelectMode = true;
          _selectedIds.add(current.id);
          _selectedIds.add(target.id);
        }
      });
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.f2 ||
        (key == LogicalKeyboardKey.keyE && !_isCtrlOrMetaPressed())) {
      _startInlineEdit(current);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      final targets =
          _selectedIds.isNotEmpty ? _selectedIds.toSet() : {current.id};
      unawaited(_deleteTasksWithUndo(visible, targets));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.space ||
        (key == LogicalKeyboardKey.enter && _isCtrlOrMetaPressed())) {
      if (_selectedIds.isNotEmpty) {
        final anyIncomplete = visible
            .where((t) => _selectedIds.contains(t.id))
            .any((t) => !t.done);
        unawaited(
          ProductivityStore.instance.bulkUpdateQuickTasks(
            _selectedIds,
            (t) => t.copyWith(done: anyIncomplete),
          ),
        );
      } else {
        unawaited(_toggleTask(current));
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape && _multiSelectMode) {
      setState(() {
        _multiSelectMode = false;
        _selectedIds.clear();
      });
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompactDensity =
        widget.compact || _viewConfig.density == NotelyListDensity.compact;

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
                tooltip: _multiSelectMode
                    ? 'Exit multi-select'
                    : 'Multi-select tasks',
                onPressed: () {
                  setState(() {
                    _multiSelectMode = !_multiSelectMode;
                    if (!_multiSelectMode) _selectedIds.clear();
                  });
                },
                icon: Icon(
                  _multiSelectMode
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                ),
              ),
              _ListViewSettingsButton(
                config: _viewConfig,
                onChanged: (next) async {
                  setState(() => _viewConfig = next);
                  await ProductivityStore.instance
                      .saveListConfig(widget.viewKey, next);
                },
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
          if (_selectedIds.isNotEmpty) ...[
            const SizedBox(height: 8),
            ValueListenableBuilder<List<GlobalTaskItem>>(
              valueListenable: ProductivityStore.instance.tasksNotifier,
              builder: (context, items, _) {
                final visible = _hideCompleted
                    ? items.where((t) => !t.done).toList()
                    : items;
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${_selectedIds.length} selected',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            ProductivityStore.instance.bulkUpdateQuickTasks(
                          _selectedIds,
                          (t) => t.copyWith(done: true),
                        ),
                        child: const Text('Complete'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Move selected tasks',
                        onSelected: (group) =>
                            ProductivityStore.instance.bulkUpdateQuickTasks(
                          _selectedIds,
                          (t) => t.copyWith(listGroup: group),
                        ),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'Inbox', child: Text('Move to Inbox')),
                          PopupMenuItem(value: 'Today', child: Text('Move to Today')),
                          PopupMenuItem(
                            value: 'Upcoming',
                            child: Text('Move to Upcoming'),
                          ),
                          PopupMenuItem(
                            value: 'Someday',
                            child: Text('Move to Someday'),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            'Move',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _deleteTasksWithUndo(
                          visible,
                          _selectedIds.toSet(),
                        ),
                        child: Text(
                          'Delete',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _selectedIds.clear();
                          _multiSelectMode = false;
                        }),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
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

                final displayed =
                    visible.take(widget.compact ? 15 : 100).toList();
                final maxHeight = _viewConfig.resolvedMaxHeight;

                Widget buildRow(int index) {
                  final t = displayed[index];
                  final isEditing = _editingTaskId == t.id;
                  final isSelected = _selectedIds.contains(t.id);
                  final isHovered = _hoveredTaskId == t.id;
                  final isFocused = _focusedTaskId == t.id;

                  final row = MouseRegion(
                    onEnter: (_) => setState(() => _hoveredTaskId = t.id),
                    onExit: (_) {
                      if (_hoveredTaskId == t.id) {
                        setState(() => _hoveredTaskId = null);
                      }
                    },
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onLongPress: () {
                        setState(() {
                          _multiSelectMode = true;
                          _selectedIds.add(t.id);
                          _focusedTaskId = t.id;
                          _lastSelectedAnchorId = t.id;
                        });
                      },
                      onTap: () => _handleRowTapSelection(t, displayed),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: isCompactDensity ? 2 : 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: isSelected
                              ? theme.colorScheme.primary.withValues(alpha: 0.08)
                              : isFocused
                                  ? theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.3)
                                  : Colors.transparent,
                        ),
                        child: Row(
                          children: [
                            if (_multiSelectMode)
                              Checkbox(
                                visualDensity: VisualDensity.compact,
                                value: isSelected,
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selectedIds.add(t.id);
                                    } else {
                                      _selectedIds.remove(t.id);
                                    }
                                    if (_selectedIds.isEmpty) {
                                      _multiSelectMode = false;
                                    }
                                  });
                                },
                              ),
                            Checkbox(
                              visualDensity: VisualDensity.compact,
                              value: t.done,
                              onChanged: (val) => _toggleTask(t, val),
                            ),
                            Expanded(
                              child: isEditing
                                  ? Focus(
                                      onKeyEvent: (_, evt) {
                                        if (evt is KeyDownEvent &&
                                            evt.logicalKey ==
                                                LogicalKeyboardKey.escape) {
                                          _cancelInlineEdit();
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      child: TextField(
                                        controller: _inlineEditCtrl,
                                        focusNode: _inlineEditFocus,
                                        autofocus: true,
                                        style: const TextStyle(fontSize: 12.5),
                                        decoration: const InputDecoration(
                                          isDense: true,
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 6,
                                          ),
                                        ),
                                        onSubmitted: (_) =>
                                            _commitInlineEdit(t),
                                        onTapOutside: (_) =>
                                            _commitInlineEdit(t),
                                      ),
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          t.title,
                                          style: TextStyle(
                                            fontSize:
                                                isCompactDensity ? 12 : 13,
                                            decoration: t.done
                                                ? TextDecoration.lineThrough
                                                : TextDecoration.none,
                                          ),
                                        ),
                                        if (!isCompactDensity ||
                                            t.dueAtMs != null ||
                                            t.repeatRule != 'none')
                                          Text(
                                            [
                                              if (t.listGroup != 'Inbox')
                                                t.listGroup,
                                              if (t.dueAtMs != null)
                                                'Due ${DateFormat.MMMd().add_jm().format(DateTime.fromMillisecondsSinceEpoch(t.dueAtMs!))}',
                                              if (t.repeatRule != 'none')
                                                'Repeats ${t.repeatRule}',
                                              if (t.dueAtMs == null &&
                                                  t.repeatRule == 'none')
                                                t.source,
                                            ].join(' · '),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: theme.hintColor,
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                            if (!isEditing && t.sourceViewId == null)
                              IconButton(
                                iconSize: 15,
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Edit due date, repeat & reminder',
                                onPressed: () => _showTaskDetailsPopover(t),
                                icon: Icon(
                                  Icons.schedule_outlined,
                                  color: (t.dueAtMs != null ||
                                          t.repeatRule != 'none')
                                      ? theme.colorScheme.primary
                                      : theme.hintColor,
                                ),
                              ),
                            if (!isEditing && t.sourceViewId == null)
                              AnimatedOpacity(
                                opacity: isHovered ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 120),
                                child: IconButton(
                                  iconSize: 16,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Delete task',
                                  onPressed: () =>
                                      _deleteTasksWithUndo(displayed, {t.id}),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );

                  if (t.sourceViewId != null) return row;
                  return Dismissible(
                    key: ValueKey('dismiss_task_${t.id}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      color: theme.colorScheme.error.withValues(alpha: 0.14),
                      child: Icon(
                        Icons.delete_outline,
                        color: theme.colorScheme.error,
                        size: 18,
                      ),
                    ),
                    onDismissed: (_) =>
                        _deleteTasksWithUndo(displayed, {t.id}),
                    child: row,
                  );
                }

                Widget listWidget;
                if (maxHeight != null) {
                  listWidget = ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: Scrollbar(
                      controller: _scrollController,
                      thumbVisibility: true,
                      thickness: 4,
                      child: ListView.builder(
                        controller: _scrollController,
                        shrinkWrap: true,
                        itemCount: displayed.length,
                        itemBuilder: (_, idx) => buildRow(idx),
                      ),
                    ),
                  );
                } else {
                  listWidget = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(displayed.length, buildRow),
                  );
                }

                return Focus(
                  focusNode: _panelFocusNode,
                  onKeyEvent: (_, evt) => _handlePanelKey(displayed, evt),
                  child: listWidget,
                );
              },
            ),
        ],
      ),
    );
  }
}

class HabitTrackerPanel extends StatefulWidget {
  const HabitTrackerPanel({
    super.key,
    this.compact = false,
    this.viewKey = 'habits_default',
  });

  final bool compact;
  final String viewKey;

  @override
  State<HabitTrackerPanel> createState() => _HabitTrackerPanelState();
}

class _HabitTrackerPanelState extends State<HabitTrackerPanel> {
  final TextEditingController _newHabitCtrl = TextEditingController();
  final FocusNode _panelFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  bool _showArchived = false;
  bool _multiSelectMode = false;
  String? _editingHabitId;
  final TextEditingController _inlineEditCtrl = TextEditingController();
  final FocusNode _inlineEditFocus = FocusNode();
  String? _hoveredHabitId;
  String? _focusedHabitId;
  String? _lastAnchorId;
  final Set<String> _selectedIds = {};
  NotelyListViewConfig _viewConfig = const NotelyListViewConfig();

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  Future<void> _initLoad() async {
    _viewConfig = await ProductivityStore.instance.loadListConfig(widget.viewKey);
    await ProductivityStore.instance.loadHabits();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _newHabitCtrl.dispose();
    _inlineEditCtrl.dispose();
    _inlineEditFocus.dispose();
    _panelFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startInlineEdit(HabitItem habit) {
    setState(() {
      _editingHabitId = habit.id;
      _focusedHabitId = habit.id;
      _inlineEditCtrl.text = habit.name;
      _inlineEditCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: habit.name.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineEditFocus.requestFocus();
    });
  }

  Future<void> _commitInlineEdit(HabitItem habit) async {
    final trimmed = _inlineEditCtrl.text.trim();
    setState(() => _editingHabitId = null);
    if (trimmed.isEmpty || trimmed == habit.name) return;
    await ProductivityStore.instance.updateHabit(habit.copyWith(name: trimmed));
  }

  void _cancelInlineEdit() {
    setState(() => _editingHabitId = null);
  }

  Future<void> _showHabitDetailsPopover(HabitItem habit) async {
    var repeat = habit.repeatRule;
    var reminderEnabled = habit.reminderEnabled;
    var reminderTime = TimeOfDay(
      hour: habit.reminderHour,
      minute: habit.reminderMinute,
    );
    var dueAt = habit.dueAtMs != null
        ? DateTime.fromMillisecondsSinceEpoch(habit.dueAtMs!)
        : null;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            habit.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
          content: SizedBox(
            width: 310,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: repeat,
                  decoration: const InputDecoration(
                    labelText: 'Repeat cadence',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'daily', child: Text('Daily')),
                    DropdownMenuItem(value: 'weekdays', child: Text('Weekdays')),
                    DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => repeat = v);
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined, size: 18),
                  title: Text(
                    dueAt != null
                        ? 'Target date: ${DateFormat.yMMMd().format(dueAt!)}'
                        : 'Optional target date',
                    style: const TextStyle(fontSize: 13),
                  ),
                  trailing: dueAt != null
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () => setLocal(() => dueAt = null),
                        )
                      : null,
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: dueAt ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null) setLocal(() => dueAt = picked);
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Daily reminder',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(reminderTime.format(ctx)),
                  value: reminderEnabled,
                  onChanged: (v) => setLocal(() => reminderEnabled = v),
                ),
                if (reminderEnabled)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.access_time, size: 16),
                      label: Text('Change time (${reminderTime.format(ctx)})'),
                      onPressed: () async {
                        final t = await showTimePicker(
                          context: ctx,
                          initialTime: reminderTime,
                        );
                        if (t != null) setLocal(() => reminderTime = t);
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final updated = habit.copyWith(
                  repeatRule: repeat,
                  dueAtMs: dueAt?.millisecondsSinceEpoch,
                  clearDueAt: dueAt == null,
                  reminderEnabled: reminderEnabled,
                  reminderHour: reminderTime.hour,
                  reminderMinute: reminderTime.minute,
                );
                await ProductivityStore.instance.updateHabit(updated);
                if (reminderEnabled) {
                  final now = DateTime.now();
                  var next = DateTime(
                    now.year,
                    now.month,
                    now.day,
                    reminderTime.hour,
                    reminderTime.minute,
                  );
                  if (next.isBefore(now)) {
                    next = next.add(const Duration(days: 1));
                  }
                  await NotelyNotificationsScheduler.instance
                      .scheduleAndroidNotification(
                    id: habit.id.hashCode & 0x7fffffff,
                    title: 'Habit Reminder',
                    body: habit.name,
                    triggerAt: next,
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _requestDeleteHabit(
    HabitItem habit, {
    Set<String>? bulkIds,
  }) async {
    final ids = bulkIds ?? {habit.id};
    final habits = ProductivityStore.instance.habitsNotifier.value;
    final hasAnyHistory = habits
        .where((h) => ids.contains(h.id))
        .any((h) => h.hasHistory);

    if (!hasAnyHistory) {
      final undo = await ProductivityStore.instance.deleteHabitsWithUndo(ids);
      if (!mounted) return;
      setState(() {
        _selectedIds.removeAll(ids);
        if (_selectedIds.isEmpty) _multiSelectMode = false;
      });
      _showUndoSnackBar(
        context,
        message: ids.length == 1
            ? 'Habit deleted'
            : '${ids.length} habits deleted',
        onUndo: undo,
      );
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ids.length == 1
              ? 'Delete "${habit.name}"?'
              : 'Delete ${ids.length} habits?',
        ),
        content: const Text(
          'This habit has recorded streak history. Archive keeps your history hidden from active lists, while Delete permanently removes it (with 6s Undo).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'archive'),
            child: const Text('Archive'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (!mounted || choice == null || choice == 'cancel') return;
    if (choice == 'archive') {
      await ProductivityStore.instance.archiveHabits(ids);
      if (!mounted) return;
      setState(() {
        _selectedIds.removeAll(ids);
        if (_selectedIds.isEmpty) _multiSelectMode = false;
      });
      _showUndoSnackBar(
        context,
        message: 'Archived (history preserved)',
        onUndo: () =>
            ProductivityStore.instance.archiveHabits(ids, archived: false),
      );
    } else if (choice == 'delete') {
      final undo = await ProductivityStore.instance.deleteHabitsWithUndo(ids);
      if (!mounted) return;
      setState(() {
        _selectedIds.removeAll(ids);
        if (_selectedIds.isEmpty) _multiSelectMode = false;
      });
      _showUndoSnackBar(
        context,
        message: 'Habit & history deleted',
        onUndo: undo,
      );
    }
  }

  void _handleHabitTap(HabitItem h, List<HabitItem> visible) {
    setState(() {
      _focusedHabitId = h.id;
      if (_isShiftPressed() && _lastAnchorId != null) {
        final a = visible.indexWhere((x) => x.id == _lastAnchorId);
        final b = visible.indexWhere((x) => x.id == h.id);
        if (a >= 0 && b >= 0) {
          _multiSelectMode = true;
          for (var i = math.min(a, b); i <= math.max(a, b); i++) {
            _selectedIds.add(visible[i].id);
          }
          return;
        }
      }
      if (_isCtrlOrMetaPressed() || _multiSelectMode) {
        _multiSelectMode = true;
        if (_selectedIds.contains(h.id)) {
          _selectedIds.remove(h.id);
        } else {
          _selectedIds.add(h.id);
        }
        _lastAnchorId = h.id;
        return;
      }
      _lastAnchorId = h.id;
      _startInlineEdit(h);
    });
  }

  KeyEventResult _handlePanelKey(List<HabitItem> visible, KeyEvent event) {
    if (event is! KeyDownEvent || _editingHabitId != null || visible.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final idx = visible.indexWhere((h) => h.id == _focusedHabitId);
    final current = idx >= 0 ? visible[idx] : visible.first;

    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      final nextIdx =
          (idx < 0 ? 0 : idx + delta).clamp(0, visible.length - 1);
      final target = visible[nextIdx];
      setState(() {
        _focusedHabitId = target.id;
        if (_isShiftPressed()) {
          _multiSelectMode = true;
          _selectedIds.add(current.id);
          _selectedIds.add(target.id);
        }
      });
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.f2 ||
        (key == LogicalKeyboardKey.keyE && !_isCtrlOrMetaPressed())) {
      _startInlineEdit(current);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      final targets =
          _selectedIds.isNotEmpty ? _selectedIds.toSet() : {current.id};
      unawaited(_requestDeleteHabit(current, bulkIds: targets));
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.space ||
        (key == LogicalKeyboardKey.enter && _isCtrlOrMetaPressed())) {
      if (_selectedIds.isNotEmpty) {
        final today = DateTime.now();
        final anyIncomplete = visible
            .where((h) => _selectedIds.contains(h.id))
            .any((h) => !h.isCompletedOn(today));
        unawaited(
          ProductivityStore.instance
              .bulkCompleteHabits(_selectedIds, anyIncomplete),
        );
      } else {
        unawaited(ProductivityStore.instance.toggleHabitToday(current.id));
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape && _multiSelectMode) {
      setState(() {
        _multiSelectMode = false;
        _selectedIds.clear();
      });
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = DateTime.now();
    final isCompactDensity =
        widget.compact || _viewConfig.density == NotelyListDensity.compact;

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
          final visible = _showArchived
              ? habits
              : habits.where((h) => !h.archived).toList();
          final maxHeight = _viewConfig.resolvedMaxHeight;

          Widget buildHabitEntry(int index) {
            final h = visible[index];
            final isEditing = _editingHabitId == h.id;
            final isSelected = _selectedIds.contains(h.id);
            final isHovered = _hoveredHabitId == h.id;
            final isFocused = _focusedHabitId == h.id;

            final row = MouseRegion(
              onEnter: (_) => setState(() => _hoveredHabitId = h.id),
              onExit: (_) {
                if (_hoveredHabitId == h.id) {
                  setState(() => _hoveredHabitId = null);
                }
              },
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onLongPress: () {
                  setState(() {
                    _multiSelectMode = true;
                    _selectedIds.add(h.id);
                    _focusedHabitId = h.id;
                    _lastAnchorId = h.id;
                  });
                },
                onTap: () => _handleHabitTap(h, visible),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: isCompactDensity ? 2 : 4,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: isSelected
                        ? theme.colorScheme.primary.withValues(alpha: 0.08)
                        : isFocused
                            ? theme.colorScheme.surfaceContainerHighest
                                .withValues(alpha: 0.3)
                            : Colors.transparent,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (_multiSelectMode)
                            Checkbox(
                              visualDensity: VisualDensity.compact,
                              value: isSelected,
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selectedIds.add(h.id);
                                  } else {
                                    _selectedIds.remove(h.id);
                                  }
                                  if (_selectedIds.isEmpty) {
                                    _multiSelectMode = false;
                                  }
                                });
                              },
                            ),
                          Checkbox(
                            visualDensity: VisualDensity.compact,
                            value: h.isCompletedOn(today),
                            onChanged: (_) => ProductivityStore.instance
                                .toggleHabitToday(h.id),
                          ),
                          Expanded(
                            child: isEditing
                                ? Focus(
                                    onKeyEvent: (_, evt) {
                                      if (evt is KeyDownEvent &&
                                          evt.logicalKey ==
                                              LogicalKeyboardKey.escape) {
                                        _cancelInlineEdit();
                                        return KeyEventResult.handled;
                                      }
                                      return KeyEventResult.ignored;
                                    },
                                    child: TextField(
                                      controller: _inlineEditCtrl,
                                      focusNode: _inlineEditFocus,
                                      autofocus: true,
                                      style: const TextStyle(fontSize: 13),
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 6,
                                        ),
                                      ),
                                      onSubmitted: (_) => _commitInlineEdit(h),
                                      onTapOutside: (_) => _commitInlineEdit(h),
                                    ),
                                  )
                                : Text(
                                    h.archived
                                        ? '${h.name} (archived)'
                                        : h.name,
                                    style: TextStyle(
                                      fontSize: isCompactDensity ? 12 : 13,
                                      fontWeight: FontWeight.w500,
                                      color: h.archived ? theme.hintColor : null,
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
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.12),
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
                          if (!isEditing)
                            IconButton(
                              iconSize: 15,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Edit cadence & reminder',
                              onPressed: () => _showHabitDetailsPopover(h),
                              icon: Icon(
                                Icons.schedule_outlined,
                                color: h.reminderEnabled
                                    ? theme.colorScheme.primary
                                    : theme.hintColor,
                              ),
                            ),
                          if (!isEditing && h.archived)
                            IconButton(
                              iconSize: 15,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Unarchive habit',
                              onPressed: () => ProductivityStore.instance
                                  .archiveHabits({h.id}, archived: false),
                              icon: const Icon(Icons.unarchive_outlined),
                            ),
                          if (!isEditing)
                            AnimatedOpacity(
                              opacity: isHovered ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 120),
                              child: IconButton(
                                iconSize: 16,
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Delete / archive habit',
                                onPressed: () => _requestDeleteHabit(h),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (!widget.compact && !isCompactDensity)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(40, 2, 8, 8),
                          child: SizedBox(
                            height: 82,
                            child: CustomPaint(
                              painter: _HabitHeatmapPainter(
                                completedDates: h.completedDates.toSet(),
                                accent: theme.colorScheme.primary,
                                emptyColor:
                                    theme.dividerColor.withValues(alpha: 0.25),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );

            return Dismissible(
              key: ValueKey('dismiss_habit_${h.id}'),
              direction: DismissDirection.endToStart,
              confirmDismiss: (_) async {
                await _requestDeleteHabit(h);
                return false;
              },
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                color: theme.colorScheme.error.withValues(alpha: 0.14),
                child: Icon(
                  Icons.delete_outline,
                  color: theme.colorScheme.error,
                  size: 18,
                ),
              ),
              child: row,
            );
          }

          Widget habitBody;
          if (maxHeight != null) {
            habitBody = ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Scrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                thickness: 4,
                child: ListView.builder(
                  controller: _scrollController,
                  shrinkWrap: true,
                  itemCount: visible.length,
                  itemBuilder: (_, idx) => buildHabitEntry(idx),
                ),
              ),
            );
          } else {
            habitBody = Column(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(visible.length, buildHabitEntry),
            );
          }

          return Focus(
            focusNode: _panelFocusNode,
            onKeyEvent: (_, evt) => _handlePanelKey(visible, evt),
            child: Column(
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
                    IconButton(
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      tooltip: _multiSelectMode
                          ? 'Exit multi-select'
                          : 'Multi-select habits',
                      onPressed: () {
                        setState(() {
                          _multiSelectMode = !_multiSelectMode;
                          if (!_multiSelectMode) _selectedIds.clear();
                        });
                      },
                      icon: Icon(
                        _multiSelectMode
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                      ),
                    ),
                    IconButton(
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      tooltip: _showArchived
                          ? 'Hide archived habits'
                          : 'Show archived habits',
                      onPressed: () =>
                          setState(() => _showArchived = !_showArchived),
                      icon: Icon(
                        _showArchived
                            ? Icons.inventory_2_rounded
                            : Icons.inventory_2_outlined,
                      ),
                    ),
                    _ListViewSettingsButton(
                      config: _viewConfig,
                      onChanged: (next) async {
                        setState(() => _viewConfig = next);
                        await ProductivityStore.instance
                            .saveListConfig(widget.viewKey, next);
                      },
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
                          onSubmitted: (_) async {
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
                if (_selectedIds.isNotEmpty) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${_selectedIds.length} selected',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextButton(
                          onPressed: () => ProductivityStore.instance
                              .bulkCompleteHabits(_selectedIds, true),
                          child: const Text('Complete Today'),
                        ),
                        TextButton(
                          onPressed: () => ProductivityStore.instance
                              .archiveHabits(_selectedIds),
                          child: const Text('Archive'),
                        ),
                        TextButton(
                          onPressed: () {
                            final first = visible.firstWhere(
                              (h) => _selectedIds.contains(h.id),
                              orElse: () => visible.first,
                            );
                            _requestDeleteHabit(
                              first,
                              bulkIds: _selectedIds.toSet(),
                            );
                          },
                          child: Text(
                            'Delete',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _selectedIds.clear();
                            _multiSelectMode = false;
                          }),
                          child: const Text('Clear'),
                        ),
                      ],
                    ),
                  ),
                ],
                habitBody,
              ],
            ),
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
            width: 360,
            height: 480,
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
                        GlobalTasksPanel(
                          compact: true,
                          viewKey: 'mini_tasks',
                        ),
                        SizedBox(height: 10),
                        HabitTrackerPanel(
                          compact: true,
                          viewKey: 'mini_habits',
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
  );
  try {
    await windowManager.setAlwaysOnTop(false);
  } catch (_) {}
}
