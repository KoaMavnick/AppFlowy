import 'dart:async';

import 'package:appflowy/mobile/application/shortcuts/notely_android_shortcuts.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:flutter/material.dart';
import 'package:universal_platform/universal_platform.dart';

enum MobileTodoFilter {
  all,
  today,
  upcoming,
  byList,
}

/// Dedicated mobile To-do view modeled on clean minimal task managers:
/// All / Today / Upcoming / By List filters, inline quick-add, tap to
/// complete, tap to edit inline, and swipe-to-delete with Undo.
class MobileTodosPage extends StatefulWidget {
  const MobileTodosPage({
    super.key,
    this.includeWorkspaceScan = true,
    this.initialFilter = MobileTodoFilter.all,
  });

  static const routeName = '/mobile_todos';

  final bool includeWorkspaceScan;
  final MobileTodoFilter initialFilter;

  @override
  State<MobileTodosPage> createState() => _MobileTodosPageState();
}

class _MobileTodosPageState extends State<MobileTodosPage> {
  final TextEditingController _quickAddController = TextEditingController();
  final FocusNode _quickAddFocus = FocusNode();

  late MobileTodoFilter _filter;
  String? _editingTaskId;
  final TextEditingController _editController = TextEditingController();

  DateTime? _newTaskDueDate;
  String _newTaskList = 'Inbox';
  bool _loading = true;
  bool _showCompleted = true;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _quickAddController.dispose();
    _quickAddFocus.dispose();
    _editController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await ProductivityStore.instance.aggregateWorkspaceTasks(
      includeWorkspaceScan: widget.includeWorkspaceScan,
    );
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  DateTime _startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  bool _isTodayOrOverdue(GlobalTaskItem task, DateTime now) {
    if (task.dueAtMs == null) return false;
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAtMs!);
    final tomorrow = _startOfDay(now).add(const Duration(days: 1));
    return due.isBefore(tomorrow);
  }

  bool _isUpcoming(GlobalTaskItem task, DateTime now) {
    if (task.dueAtMs == null) return false;
    final due = DateTime.fromMillisecondsSinceEpoch(task.dueAtMs!);
    final tomorrow = _startOfDay(now).add(const Duration(days: 1));
    return !due.isBefore(tomorrow);
  }

  List<GlobalTaskItem> _filteredTasks(List<GlobalTaskItem> all) {
    final now = DateTime.now();
    Iterable<GlobalTaskItem> list = all;
    if (!_showCompleted) {
      list = list.where((t) => !t.done);
    }
    switch (_filter) {
      case MobileTodoFilter.all:
      case MobileTodoFilter.byList:
        break;
      case MobileTodoFilter.today:
        list = list.where((t) => _isTodayOrOverdue(t, now));
        break;
      case MobileTodoFilter.upcoming:
        list = list.where((t) => _isUpcoming(t, now)).toList()
          ..sort((a, b) => (a.dueAtMs ?? 0).compareTo(b.dueAtMs ?? 0));
        return list.toList();
    }
    return list.toList();
  }

  Future<void> _submitQuickAdd() async {
    final text = _quickAddController.text.trim();
    if (text.isEmpty) return;
    _quickAddController.clear();
    await ProductivityStore.instance.addQuickTask(
      title: text,
      dueDate: _newTaskDueDate,
      listGroup: _newTaskList,
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _toggleComplete(GlobalTaskItem item) async {
    final nextDone = !item.done;
    if (item.sourceViewId != null && item.sourceNodeId != null) {
      await ProductivityStore.instance.updateDocumentTodoNode(
        viewId: item.sourceViewId!,
        nodeId: item.sourceNodeId!,
        checked: nextDone,
      );
      await _refresh();
      return;
    }
    await ProductivityStore.instance.updateQuickTask(
      item.copyWith(done: nextDone),
    );
  }

  void _startInlineEdit(GlobalTaskItem item) {
    setState(() {
      _editingTaskId = item.id;
      _editController.text = item.title;
      _editController.selection = TextSelection.collapsed(
        offset: item.title.length,
      );
    });
  }

  Future<void> _commitInlineEdit(GlobalTaskItem item) async {
    final nextTitle = _editController.text.trim();
    setState(() => _editingTaskId = null);
    if (nextTitle.isEmpty || nextTitle == item.title) return;
    if (item.sourceViewId != null && item.sourceNodeId != null) {
      await ProductivityStore.instance.updateDocumentTodoNode(
        viewId: item.sourceViewId!,
        nodeId: item.sourceNodeId!,
        newTitle: nextTitle,
      );
      await _refresh();
      return;
    }
    await ProductivityStore.instance.updateQuickTask(
      item.copyWith(title: nextTitle),
    );
  }

  void _deleteWithUndo(GlobalTaskItem item) {
    if (item.sourceViewId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final snapshot = List<GlobalTaskItem>.from(
      ProductivityStore.instance.tasksNotifier.value,
    );
    final originalIndex = snapshot.indexWhere((t) => t.id == item.id);
    ProductivityStore.instance.tasksNotifier.value =
        snapshot.where((t) => t.id != item.id).toList();
    final undoFuture = ProductivityStore.instance.deleteQuickTasksWithUndo({
      item.id,
    });
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          'Deleted "${item.title}"',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            final current = List<GlobalTaskItem>.from(
              ProductivityStore.instance.tasksNotifier.value,
            );
            if (!current.any((t) => t.id == item.id)) {
              final insertAt = originalIndex < 0
                  ? 0
                  : originalIndex.clamp(0, current.length);
              current.insert(insertAt, item);
              ProductivityStore.instance.tasksNotifier.value = current;
            }
            unawaited(() async {
              final undo = await undoFuture;
              await undo();
            }());
          },
        ),
      ),
    );
  }

  Future<void> _pickTaskDueDate(GlobalTaskItem item) async {
    final now = DateTime.now();
    final initial = item.dueAtMs != null
        ? DateTime.fromMillisecondsSinceEpoch(item.dueAtMs!)
        : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null) return;
    await ProductivityStore.instance.updateQuickTask(
      item.copyWith(dueAtMs: picked.millisecondsSinceEpoch),
    );
  }

  Future<void> _pickNewTaskListDialog(List<String> existingLists) async {
    final controller = TextEditingController();
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Choose list'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...existingLists.map(
              (name) => ListTile(
                dense: true,
                title: Text(name),
                trailing: name == _newTaskList
                    ? const Icon(Icons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(ctx).pop(name),
              ),
            ),
            const Divider(),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                hintText: 'Or create a new list...',
                isDense: true,
              ),
              onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final v = controller.text.trim();
              Navigator.of(ctx).pop(v.isEmpty ? null : v);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (chosen != null && chosen.isNotEmpty && mounted) {
      setState(() => _newTaskList = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('To-Dos'),
        elevation: 0,
        actions: [
          if (UniversalPlatform.isAndroid)
            IconButton(
              tooltip: 'Add to home screen',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(Icons.add_to_home_screen_outlined, size: 20),
              onPressed: () async {
                final pinned =
                    await NotelyAndroidShortcutService.instance.pinShortcut(
                  id: 'notely_todos_shortcut',
                  label: 'To-Dos',
                  iconGlyph: '✓',
                  deepLinkUri:
                      NotelyAndroidShortcutService.buildTodosDeepLink(),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      pinned
                          ? 'Home screen shortcut added for To-Dos'
                          : 'Launcher shortcut pinning unavailable',
                    ),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: _showCompleted ? 'Hide completed' : 'Show completed',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(
              _showCompleted
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
              size: 20,
            ),
            onPressed: () => setState(() => _showCompleted = !_showCompleted),
          ),
        ],
      ),
      body: ValueListenableBuilder<List<GlobalTaskItem>>(
        valueListenable: ProductivityStore.instance.tasksNotifier,
        builder: (context, allTasks, _) {
          final visible = _filteredTasks(allTasks);
          final listNames = <String>{
            'Inbox',
            ...allTasks.map((t) => t.listGroup).where((g) => g.isNotEmpty),
          }.toList();

          return Column(
            children: [
              _buildFilterBar(theme, allTasks),
              _buildQuickAddComposer(theme, listNames),
              const Divider(height: 1),
              Expanded(
                child: _loading && allTasks.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : visible.isEmpty
                        ? _buildEmptyState(theme)
                        : _filter == MobileTodoFilter.byList
                            ? _buildGroupedByList(theme, visible)
                            : RefreshIndicator(
                                onRefresh: _refresh,
                                child: ListView.separated(
                                  padding: const EdgeInsets.only(bottom: 32),
                                  itemCount: visible.length,
                                  separatorBuilder: (_, __) => Divider(
                                    height: 1,
                                    indent: 48,
                                    color: theme.dividerColor
                                        .withValues(alpha: 0.35),
                                  ),
                                  itemBuilder: (context, i) =>
                                      _buildTaskRow(theme, visible[i]),
                                ),
                              ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterBar(ThemeData theme, List<GlobalTaskItem> allTasks) {
    final now = DateTime.now();
    final pendingCount = allTasks.where((t) => !t.done).length;
    final todayCount =
        allTasks.where((t) => !t.done && _isTodayOrOverdue(t, now)).length;
    final upcomingCount =
        allTasks.where((t) => !t.done && _isUpcoming(t, now)).length;

    final tabs = [
      (MobileTodoFilter.all, 'All ($pendingCount)', Icons.inbox_outlined),
      (MobileTodoFilter.today, 'Today ($todayCount)', Icons.today_outlined),
      (
        MobileTodoFilter.upcoming,
        'Upcoming ($upcomingCount)',
        Icons.date_range_outlined,
      ),
      (MobileTodoFilter.byList, 'By List', Icons.list_alt_outlined),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: tabs.map((entry) {
          final selected = _filter == entry.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _filter = entry.$1),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.14)
                      : theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.32),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.dividerColor.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      entry.$3,
                      size: 16,
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      entry.$2,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildQuickAddComposer(ThemeData theme, List<String> listNames) {
    final now = DateTime.now();
    String dueLabel = 'No date';
    if (_newTaskDueDate != null) {
      final d = _startOfDay(_newTaskDueDate!);
      final today = _startOfDay(now);
      if (d == today) {
        dueLabel = 'Today';
      } else if (d == today.add(const Duration(days: 1))) {
        dueLabel = 'Tomorrow';
      } else {
        dueLabel = '${d.month}/${d.day}';
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _quickAddController,
                  focusNode: _quickAddFocus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => unawaited(_submitQuickAdd()),
                  decoration: InputDecoration(
                    hintText: 'Add a task...',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: _submitQuickAdd,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Icon(Icons.add, size: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 14),
                label: Text(dueLabel, style: const TextStyle(fontSize: 12)),
                onPressed: () {
                  final today = _startOfDay(now);
                  setState(() {
                    if (_newTaskDueDate == null) {
                      _newTaskDueDate = today;
                    } else if (_startOfDay(_newTaskDueDate!) == today) {
                      _newTaskDueDate = today.add(const Duration(days: 1));
                    } else {
                      _newTaskDueDate = null;
                    }
                  });
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.folder_outlined, size: 14),
                label: Text(_newTaskList, style: const TextStyle(fontSize: 12)),
                onPressed: () => unawaited(_pickNewTaskListDialog(listNames)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGroupedByList(ThemeData theme, List<GlobalTaskItem> tasks) {
    final grouped = <String, List<GlobalTaskItem>>{};
    for (final t in tasks) {
      final bucket = t.listGroup.trim().isEmpty ? 'Inbox' : t.listGroup.trim();
      grouped.putIfAbsent(bucket, () => []).add(t);
    }
    final keys = grouped.keys.toList();
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          for (final key in keys) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(
                '$key (${grouped[key]!.length})',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            ...grouped[key]!.map((item) => _buildTaskRow(theme, item)),
          ],
        ],
      ),
    );
  }

  Widget _buildTaskRow(ThemeData theme, GlobalTaskItem item) {
    final isEditing = _editingTaskId == item.id;
    final canDelete = item.sourceViewId == null;
    final dueText = _formatDue(item.dueAtMs);

    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Checkbox(
              value: item.done,
              onChanged: (_) => unawaited(_toggleComplete(item)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
          Expanded(
            child: isEditing
                ? TextField(
                    controller: _editController,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => unawaited(_commitInlineEdit(item)),
                    onTapOutside: (_) => unawaited(_commitInlineEdit(item)),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                    style: const TextStyle(fontSize: 15),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _startInlineEdit(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              decoration: item.done
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                              color: item.done
                                  ? theme.hintColor
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                          if (dueText != null || item.listGroup != 'Inbox')
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                [
                                  if (dueText != null) dueText,
                                  if (item.listGroup != 'Inbox') item.listGroup,
                                  if (item.sourceViewId != null) item.source,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: theme.hintColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
          if (canDelete && isEditing)
            IconButton(
              tooltip: 'Set due date',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(Icons.event_outlined, size: 18),
              onPressed: () => unawaited(_pickTaskDueDate(item)),
            ),
        ],
      ),
    );

    if (!canDelete) return row;

    return Dismissible(
      key: ValueKey('mobile_todo_${item.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: theme.colorScheme.error.withValues(alpha: 0.85),
        child: Icon(
          Icons.delete_outline,
          color: theme.colorScheme.onError,
        ),
      ),
      onDismissed: (_) => _deleteWithUndo(item),
      child: row,
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No tasks in this view. Add one above.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: theme.hintColor),
        ),
      ),
    );
  }

  String? _formatDue(int? dueAtMs) {
    if (dueAtMs == null) return null;
    final due = _startOfDay(DateTime.fromMillisecondsSinceEpoch(dueAtMs));
    final today = _startOfDay(DateTime.now());
    if (due == today) return 'Today';
    if (due == today.add(const Duration(days: 1))) return 'Tomorrow';
    if (due.isBefore(today)) return 'Overdue · ${due.month}/${due.day}';
    return '${due.month}/${due.day}';
  }
}
