import 'dart:async';

import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:nanoid/nanoid.dart';

class CalendarMeetingsBlockKeys {
  const CalendarMeetingsBlockKeys._();

  static const String type = 'notely_calendar_meetings';
}

Node calendarMeetingsBlockNode() => Node(type: CalendarMeetingsBlockKeys.type);

final SelectionMenuItem calendarMeetingsSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Calendar & Meetings',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.event_note_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['calendar', 'meeting', 'schedule', 'events', 'agenda'],
  nodeBuilder: (_, __) => calendarMeetingsBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

enum CalendarHorizon { month, week, day }

class CalendarMeetingsBlockComponentBuilder extends BlockComponentBuilder {
  CalendarMeetingsBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return CalendarMeetingsBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class CalendarMeetingsBlockWidget extends BlockComponentStatefulWidget {
  const CalendarMeetingsBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<CalendarMeetingsBlockWidget> createState() =>
      _CalendarMeetingsBlockWidgetState();
}

class _CalendarMeetingsBlockWidgetState
    extends State<CalendarMeetingsBlockWidget> {
  @override
  Widget build(BuildContext context) {
    Widget child = const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: CalendarMeetingsHubWidget(),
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

/// Interactive Calendar + Meeting Notes Hub supporting Month / Week / Day views,
/// local events, optional Google Calendar OAuth read sync, linked Meeting Notes
/// page creation, reminders, and action-item promotion to Global Tasks.
class CalendarMeetingsHubWidget extends StatefulWidget {
  const CalendarMeetingsHubWidget({super.key});

  @override
  State<CalendarMeetingsHubWidget> createState() =>
      _CalendarMeetingsHubWidgetState();
}

class _CalendarMeetingsHubWidgetState extends State<CalendarMeetingsHubWidget> {
  CalendarHorizon _horizon = CalendarHorizon.month;
  DateTime _focusedDate = DateTime.now();
  List<CalendarEventRecord> _events = const [];
  GoogleCalendarSyncConfig _gcalConfig = const GoogleCalendarSyncConfig();
  bool _loading = true;
  bool _syncing = false;
  String? _syncStatus;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final events = await CalendarMeetingsStore.loadEvents();
    final cfg = await CalendarMeetingsStore.loadGoogleConfig();
    if (!mounted) return;
    setState(() {
      _events = events;
      _gcalConfig = cfg;
      _loading = false;
    });
  }

  Future<void> _syncGoogleCalendar() async {
    setState(() {
      _syncing = true;
      _syncStatus = null;
    });
    final provider = GoogleCalendarReadSyncProvider(_gcalConfig);
    final now = DateTime.now();
    final res = await provider.fetchEvents(
      timeMin: now.subtract(const Duration(days: 14)),
      timeMax: now.add(const Duration(days: 60)),
    );
    if (!mounted) return;
    if (res.error != null) {
      setState(() {
        _syncing = false;
        _syncStatus = res.error;
      });
      return;
    }
    final localOnly =
        _events.where((e) => e.source != 'google_calendar').toList();
    final merged = [...localOnly, ...res.events]
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
    await CalendarMeetingsStore.saveEvents(merged);
    if (!mounted) return;
    setState(() {
      _events = merged;
      _syncing = false;
      _syncStatus = 'Synced ${res.events.length} Google Calendar events';
    });
  }

  Future<void> _openGoogleConfigDialog() async {
    var enabled = _gcalConfig.enabled;
    final calCtrl = TextEditingController(text: _gcalConfig.calendarId);
    final tokCtrl = TextEditingController(text: _gcalConfig.accessToken);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Google Calendar Read Sync (Optional)'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Google Calendar read sync'),
                  value: enabled,
                  onChanged: (v) => setLocal(() => enabled = v),
                ),
                TextField(
                  controller: calCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Calendar ID',
                    hintText: 'primary',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'OAuth 2.0 Access Token',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      final next = GoogleCalendarSyncConfig(
        enabled: enabled,
        calendarId: calCtrl.text.trim().isEmpty ? 'primary' : calCtrl.text.trim(),
        accessToken: tokCtrl.text.trim(),
      );
      await CalendarMeetingsStore.saveGoogleConfig(next);
      if (mounted) setState(() => _gcalConfig = next);
      if (next.enabled) await _syncGoogleCalendar();
    }
    calCtrl.dispose();
    tokCtrl.dispose();
  }

  Future<void> _openCreateOrEditEvent([CalendarEventRecord? existing]) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final locCtrl = TextEditingController(text: existing?.location ?? '');
    final attCtrl = TextEditingController(
      text: (existing?.attendees ?? const []).join(', '),
    );
    final agendaCtrl = TextEditingController(text: existing?.agenda ?? '');
    final actionCtrl = TextEditingController();
    var start = existing?.startAt ??
        DateTime(
          _focusedDate.year,
          _focusedDate.month,
          _focusedDate.day,
          10,
        );
    var reminderMins = existing?.reminderMinutesBefore ?? 15;
    final items = [...(existing?.actionItems ?? const <MeetingActionItem>[])];

    final result = await showDialog<CalendarEventRecord>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'New Event' : 'Edit Event'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Event / Meeting title',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          DateFormat.yMMMd().add_jm().format(start),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final pickedDate = await showDatePicker(
                            context: ctx,
                            initialDate: start,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (pickedDate == null || !ctx.mounted) return;
                          final pickedTime = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay.fromDateTime(start),
                          );
                          setLocal(() {
                            start = DateTime(
                              pickedDate.year,
                              pickedDate.month,
                              pickedDate.day,
                              pickedTime?.hour ?? start.hour,
                              pickedTime?.minute ?? start.minute,
                            );
                          });
                        },
                        child: const Text('Change date/time'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: locCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Location / Link',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: attCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Attendees (comma-separated)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: agendaCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Agenda',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    // ignore: deprecated_member_use
                    value: reminderMins,
                    decoration: const InputDecoration(
                      labelText: 'Reminder',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('At start time')),
                      DropdownMenuItem(value: 15, child: Text('15 min before')),
                      DropdownMenuItem(value: 30, child: Text('30 min before')),
                      DropdownMenuItem(value: 60, child: Text('1 hour before')),
                    ],
                    onChanged: (v) {
                      if (v != null) setLocal(() => reminderMins = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: actionCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Add action item',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.tonal(
                        onPressed: () {
                          if (actionCtrl.text.trim().isEmpty) return;
                          setLocal(() {
                            items.add(
                              MeetingActionItem(
                                id: nanoid(6),
                                title: actionCtrl.text.trim(),
                              ),
                            );
                            actionCtrl.clear();
                          });
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  for (final it in items)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        it.done
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 18,
                      ),
                      title: Text(it.title, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                final attendees = attCtrl.text
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList();
                Navigator.pop(
                  ctx,
                  CalendarEventRecord(
                    id: existing?.id ?? 'evt_${nanoid(8)}',
                    title: titleCtrl.text.trim(),
                    startAt: start,
                    endAt: start.add(const Duration(hours: 1)),
                    location: locCtrl.text.trim(),
                    attendees: attendees,
                    agenda: agendaCtrl.text.trim(),
                    actionItems: items,
                    linkedNoteViewId: existing?.linkedNoteViewId,
                    reminderMinutesBefore: reminderMins,
                    source: existing?.source ?? 'local',
                    externalId: existing?.externalId,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    locCtrl.dispose();
    attCtrl.dispose();
    agendaCtrl.dispose();
    actionCtrl.dispose();

    if (result != null) {
      final next = [..._events]..removeWhere((e) => e.id == result.id);
      next.add(result);
      await CalendarMeetingsStore.saveEvents(next);
      if (mounted) setState(() => _events = next);
    }
  }

  Future<void> _openOrCreateMeetingNotes(CalendarEventRecord event) async {
    String? fallbackWsId;
    try {
      fallbackWsId =
          context.read<UserWorkspaceBloc>().state.currentWorkspace?.workspaceId;
    } catch (_) {}

    if (event.linkedNoteViewId != null && event.linkedNoteViewId!.isNotEmpty) {
      final view = await ViewBackendService.getView(event.linkedNoteViewId!)
          .then((res) => res.fold((v) => v, (_) => null));
      if (view != null && mounted) {
        getIt<TabsBloc>().add(TabsEvent.openTab(plugin: view.plugin(), view: view));
        return;
      }
    }

    String? parentId;
    try {
      final spaces = await ViewBackendService.getAllViews().then(
        (res) => res.fold((r) => r.items, (_) => <dynamic>[]),
      );
      if (spaces.isNotEmpty) {
        parentId = spaces.first.id as String;
      } else {
        parentId = fallbackWsId;
      }
    } catch (_) {}

    if (parentId == null || parentId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Open inside a workspace to create a linked note page.'),
          ),
        );
      }
      return;
    }

    final createdId = await CalendarMeetingsStore.createLinkedMeetingNotesPage(
      parentViewId: parentId,
      event: event,
    );
    if (createdId != null) {
      final updated = event.copyWith(linkedNoteViewId: createdId);
      final next = _events.map((e) => e.id == event.id ? updated : e).toList();
      await CalendarMeetingsStore.saveEvents(next);
      if (mounted) {
        setState(() => _events = next);
        final view = await ViewBackendService.getView(createdId)
            .then((res) => res.fold((v) => v, (_) => null));
        if (view != null && mounted) {
          getIt<TabsBloc>().add(TabsEvent.openTab(plugin: view.plugin(), view: view));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    return Container(
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    Icons.calendar_month_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    DateFormat('MMMM y').format(_focusedDate),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _focusedDate = _focusedDate.subtract(
                        Duration(
                          days: _horizon == CalendarHorizon.day
                              ? 1
                              : _horizon == CalendarHorizon.week
                                  ? 7
                                  : 30,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _focusedDate = DateTime.now()),
                    child: const Text('Today', style: TextStyle(fontSize: 12)),
                  ),
                  IconButton(
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(
                      () => _focusedDate = _focusedDate.add(
                        Duration(
                          days: _horizon == CalendarHorizon.day
                              ? 1
                              : _horizon == CalendarHorizon.week
                                  ? 7
                                  : 30,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<CalendarHorizon>(
                    segments: const [
                      ButtonSegment(
                        value: CalendarHorizon.month,
                        label: Text('Month', style: TextStyle(fontSize: 12)),
                      ),
                      ButtonSegment(
                        value: CalendarHorizon.week,
                        label: Text('Week', style: TextStyle(fontSize: 12)),
                      ),
                      ButtonSegment(
                        value: CalendarHorizon.day,
                        label: Text('Day', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    selected: {_horizon},
                    showSelectedIcon: false,
                    onSelectionChanged: (sel) {
                      if (sel.isNotEmpty) {
                        setState(() => _horizon = sel.first);
                      }
                    },
                  ),
                  IconButton(
                    tooltip: 'Google Calendar read sync settings',
                    onPressed: _openGoogleConfigDialog,
                    icon: _syncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _gcalConfig.enabled
                                ? Icons.cloud_done_outlined
                                : Icons.sync_rounded,
                            size: 18,
                          ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _openCreateOrEditEvent(),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text(
                      'New Event',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (_syncStatus != null) ...[
            const SizedBox(height: 6),
            Text(
              _syncStatus!,
              style: TextStyle(fontSize: 11.5, color: theme.hintColor),
            ),
          ],
          const SizedBox(height: 12),
          if (_horizon == CalendarHorizon.month)
            _buildMonthGrid(theme)
          else if (_horizon == CalendarHorizon.week)
            _buildWeekStrip(theme)
          else
            _buildDayAgenda(theme),
        ],
      ),
    );
  }

  List<CalendarEventRecord> _eventsForDay(DateTime day) {
    return _events
        .where(
          (e) =>
              e.startAt.year == day.year &&
              e.startAt.month == day.month &&
              e.startAt.day == day.day,
        )
        .toList();
  }

  Widget _buildMonthGrid(ThemeData theme) {
    final firstOfMonth = DateTime(_focusedDate.year, _focusedDate.month);
    final startOffset = (firstOfMonth.weekday - 1) % 7;
    final gridStart = firstOfMonth.subtract(Duration(days: startOffset));
    final today = DateTime.now();

    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 1.25,
          ),
          itemCount: 35,
          itemBuilder: (context, index) {
            final d = gridStart.add(Duration(days: index));
            final dayEvents = _eventsForDay(d);
            final isSelected = d.year == _focusedDate.year &&
                d.month == _focusedDate.month &&
                d.day == _focusedDate.day;
            final isToday = d.year == today.year &&
                d.month == today.month &&
                d.day == today.day;
            final inMonth = d.month == _focusedDate.month;

            return InkWell(
              onTap: () => setState(() => _focusedDate = d),
              child: Container(
                margin: const EdgeInsets.all(1.5),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.dividerColor.withValues(alpha: 0.25),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.day}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                        color: !inMonth
                            ? theme.hintColor.withValues(alpha: 0.5)
                            : isToday
                                ? theme.colorScheme.primary
                                : null,
                      ),
                    ),
                    for (final evt in dayEvents.take(2))
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          evt.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        _buildSelectedDayEvents(theme),
      ],
    );
  }

  Widget _buildWeekStrip(ThemeData theme) {
    final monday =
        _focusedDate.subtract(Duration(days: (_focusedDate.weekday - 1) % 7));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 7; i++) ...[
          Builder(
            builder: (context) {
              final d = monday.add(Duration(days: i));
              final evts = _eventsForDay(d);
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.dividerColor.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 88,
                      child: Text(
                        DateFormat('EEE, MMM d').format(d),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: evts.isEmpty
                          ? Text(
                              'No events',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.hintColor,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: evts
                                  .map((e) => _buildEventTile(e, theme))
                                  .toList(),
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildDayAgenda(ThemeData theme) {
    return _buildSelectedDayEvents(theme);
  }

  Widget _buildSelectedDayEvents(ThemeData theme) {
    final dayEvents = _eventsForDay(_focusedDate);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Events · ${DateFormat.yMMMEd().format(_focusedDate)}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (dayEvents.isEmpty)
          Text(
            'Nothing scheduled for this day.',
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          )
        else
          for (final evt in dayEvents) _buildEventTile(evt, theme),
      ],
    );
  }

  Widget _buildEventTile(CalendarEventRecord evt, ThemeData theme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${DateFormat.jm().format(evt.startAt)} · ${evt.title}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openOrCreateMeetingNotes(evt),
                    icon: const Icon(Icons.description_outlined, size: 14),
                    label: Text(
                      evt.linkedNoteViewId != null
                          ? 'Open Notes'
                          : 'Meeting Notes',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  IconButton(
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openCreateOrEditEvent(evt),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
            ],
          ),
          if (evt.actionItems.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final item in evt.actionItems)
                  ActionChip(
                    avatar: const Icon(Icons.task_alt_rounded, size: 14),
                    label: Text(
                      'Send "${item.title}" to Tasks',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () async {
                      await CalendarMeetingsStore.promoteActionItemToGlobalTasks(
                        event: evt,
                        item: item,
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:
                                Text('Added "${item.title}" to Global Tasks'),
                          ),
                        );
                      }
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
