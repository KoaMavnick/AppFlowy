import 'dart:async';
import 'dart:math' as math;

import 'package:appflowy/plugins/writing/writing_project_models.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter/material.dart';

/// W5: Goals, Deadline Calculator, Session Word Timer, Writing History Bar Charts
/// & GitHub-Style Contribution Heatmap (Items 28, 29, 30, 31).
class WritingGoalsPanel extends StatefulWidget {
  const WritingGoalsPanel({
    super.key,
    required this.project,
    this.activeDocument,
    required this.onUpdateProject,
  });

  final WritingProject project;
  final ProjectDocument? activeDocument;
  final ValueChanged<WritingProject> onUpdateProject;

  @override
  State<WritingGoalsPanel> createState() => _WritingGoalsPanelState();
}

class _WritingGoalsPanelState extends State<WritingGoalsPanel> {
  late TextEditingController _targetCtrl;
  late TextEditingController _deadlineTargetCtrl;
  late TextEditingController _sessionGoalCtrl;
  late GoalUnit _unit;
  late GoalCadence _cadence;
  String _chartRange = 'day'; // 'day' | 'week' | 'month'
  bool _sessionRunning = false;
  int _sessionSeconds = 0;
  int _sessionStartWords = 0;
  Timer? _sessionTimer;

  @override
  void initState() {
    super.initState();
    _syncFromProject();
  }

  @override
  void didUpdateWidget(covariant WritingGoalsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.project.id != widget.project.id) {
      _syncFromProject(disposeFirst: true);
    }
  }

  void _syncFromProject({bool disposeFirst = false}) {
    if (disposeFirst) {
      _targetCtrl.dispose();
      _deadlineTargetCtrl.dispose();
      _sessionGoalCtrl.dispose();
    }
    final spec = widget.project.goalSpec;
    final defaultUnit =
        widget.project.type == WritingProjectType.screenplay &&
                spec.targetCount == 500 &&
                spec.unit == GoalUnit.words
            ? GoalUnit.pages
            : spec.unit;
    _unit = defaultUnit;
    _cadence = spec.cadence;
    _targetCtrl = TextEditingController(
      text: '${defaultUnit == GoalUnit.pages && spec.targetCount == 500 ? 3 : spec.targetCount}',
    );
    _deadlineTargetCtrl = TextEditingController(text: '${spec.deadlineTarget}');
    _sessionGoalCtrl = TextEditingController(text: '${spec.sessionTargetWords}');
    _sessionStartWords = widget.project.totalWords;
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    _targetCtrl.dispose();
    _deadlineTargetCtrl.dispose();
    _sessionGoalCtrl.dispose();
    super.dispose();
  }

  void _applyGoal() {
    final target = int.tryParse(_targetCtrl.text.trim()) ?? 500;
    final deadlineTarget =
        int.tryParse(_deadlineTargetCtrl.text.trim()) ?? widget.project.wordGoal;
    final sessionTarget = int.tryParse(_sessionGoalCtrl.text.trim()) ?? 300;
    final nextSpec = widget.project.goalSpec.copyWith(
      targetCount: math.max(1, target),
      unit: _unit,
      cadence: _cadence,
      deadlineTarget: math.max(1, deadlineTarget),
      sessionTargetWords: math.max(1, sessionTarget),
    );
    widget.onUpdateProject(
      widget.project.copyWith(
        goalSpec: nextSpec,
        dailyGoal: _unit == GoalUnit.pages ? target * 150 : target,
        wordGoal: deadlineTarget,
      ),
    );
  }

  void _toggleSession() {
    if (_sessionRunning) {
      _sessionTimer?.cancel();
      setState(() => _sessionRunning = false);
      return;
    }
    setState(() {
      _sessionRunning = true;
      if (_sessionSeconds == 0) {
        _sessionStartWords = widget.project.totalWords;
      }
    });
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _sessionSeconds++);
    });
  }

  void _resetSession() {
    _sessionTimer?.cancel();
    setState(() {
      _sessionRunning = false;
      _sessionSeconds = 0;
      _sessionStartWords = widget.project.totalWords;
    });
  }

  Future<void> _pickDeadlineDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(widget.project.goalSpec.deadlineDateIso) ??
        now.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked == null) return;
    final iso =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    widget.onUpdateProject(
      widget.project.copyWith(
        goalSpec: widget.project.goalSpec.copyWith(deadlineDateIso: iso),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spec = widget.project.goalSpec;
    final todayKey = _dateKey(DateTime.now());
    final todayLog = widget.project.writingHistory
        .where((l) => l.dateKey == todayKey)
        .firstOrNull;
    final todayValue = switch (_unit) {
      GoalUnit.words => todayLog?.netNewWords ?? widget.project.wordsWrittenToday,
      GoalUnit.pages =>
        todayLog?.netNewPages ?? ((widget.project.wordsWrittenToday / 150).floor()),
      GoalUnit.scenes => todayLog?.scenesAdded ?? 0,
      GoalUnit.minutes =>
        (todayLog?.minutesActive ?? 0) + (_sessionSeconds / 60).floor(),
    };
    final target = math.max(1, spec.targetCount);
    final goalProgress = (todayValue / target).clamp(0.0, 1.0);

    final requiredDaily = spec.requiredDailyForDeadline(
      currentCompleted: widget.project.totalWords,
    );

    final sessionWordsAdded = math.max(0, widget.project.totalWords - _sessionStartWords);
    final sessionProgress = spec.sessionTargetWords > 0
        ? (sessionWordsAdded / spec.sessionTargetWords).clamp(0.0, 1.0)
        : 0.0;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. Sentence Goal Builder (Item 28)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Daily / Recurring Goal',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message:
                        'NET NEW WRITING RULE: Counts only forward additions per document high-watermark. Deleting text never gives negative credit.',
                    child: Icon(
                      Icons.info_outline,
                      size: 15,
                      color: theme.hintColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('I will write', style: TextStyle(fontSize: 12.5)),
                  SizedBox(
                    width: 64,
                    child: TextField(
                      controller: _targetCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                    ),
                  ),
                  DropdownButton<GoalUnit>(
                    value: _unit,
                    isDense: true,
                    items: [
                      for (final u in GoalUnit.values)
                        DropdownMenuItem(value: u, child: Text(u.label)),
                    ],
                    onChanged: (u) {
                      if (u != null) setState(() => _unit = u);
                    },
                  ),
                  const Text('every', style: TextStyle(fontSize: 12.5)),
                  DropdownButton<GoalCadence>(
                    value: _cadence,
                    isDense: true,
                    items: [
                      for (final c in GoalCadence.values)
                        DropdownMenuItem(value: c, child: Text(c.label)),
                    ],
                    onChanged: (c) {
                      if (c != null) setState(() => _cadence = c);
                    },
                  ),
                  FilledButton(
                    onPressed: _applyGoal,
                    child: const Text('Set Goal'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: goalProgress,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                'Today (net new): $todayValue / $target ${_unit.label} (${(goalProgress * 100).round()}%) · Active doc: ${widget.activeDocument?.wordCount ?? widget.project.totalWords} words · Total project: ${widget.project.totalWords} words',
                style: TextStyle(fontSize: 11.5, color: theme.hintColor),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Deadline Goal + Skip Days + Session Timer (Item 29)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Deadline & Session Timer',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _deadlineTargetCtrl,
                      keyboardType: TextInputType.number,
                      onSubmitted: (_) => _applyGoal(),
                      decoration: const InputDecoration(
                        labelText: 'Total Target',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pickDeadlineDate,
                    icon: const Icon(Icons.event_outlined, size: 15),
                    label: Text(
                      spec.deadlineDateIso.isEmpty
                          ? 'Set Deadline Date'
                          : 'Due ${spec.deadlineDateIso}',
                    ),
                  ),
                  if (spec.deadlineDateIso.isNotEmpty)
                    Chip(
                      label: Text(
                        requiredDaily == 0
                            ? 'Target achieved!'
                            : 'Need ~$requiredDaily words/writing day',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Skip days:',
                    style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                  ),
                  for (final entry in const [
                    (1, 'M'),
                    (2, 'T'),
                    (3, 'W'),
                    (4, 'T'),
                    (5, 'F'),
                    (6, 'S'),
                    (7, 'S'),
                  ])
                    FilterChip(
                      label: Text(entry.$2, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      selected: spec.skipWeekdays.contains(entry.$1),
                      onSelected: (sel) {
                        final skips = List<int>.from(spec.skipWeekdays);
                        if (sel) {
                          skips.add(entry.$1);
                        } else {
                          skips.remove(entry.$1);
                        }
                        widget.onUpdateProject(
                          widget.project.copyWith(
                            goalSpec: spec.copyWith(skipWeekdays: skips),
                          ),
                        );
                      },
                    ),
                ],
              ),
              const Divider(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Session:', style: TextStyle(fontSize: 12.5)),
                  SizedBox(
                    width: 76,
                    child: TextField(
                      controller: _sessionGoalCtrl,
                      keyboardType: TextInputType.number,
                      onSubmitted: (_) => _applyGoal(),
                      decoration: const InputDecoration(
                        labelText: 'Words',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _toggleSession,
                    icon: Icon(
                      _sessionRunning ? Icons.pause : Icons.play_arrow,
                      size: 16,
                    ),
                    label: Text(
                      '${(_sessionSeconds ~/ 60).toString().padLeft(2, '0')}:${(_sessionSeconds % 60).toString().padLeft(2, '0')}',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reset session',
                    onPressed: _resetSession,
                    icon: const Icon(Icons.refresh, size: 17),
                  ),
                  Text(
                    '+$sessionWordsAdded / ${spec.sessionTargetWords} words',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: sessionProgress,
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Streaks, History Bar Chart & GitHub Heatmap (Item 30)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Writing History & Streaks',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  const Spacer(),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'day', label: Text('Day')),
                      ButtonSegment(value: 'week', label: Text('Wk')),
                      ButtonSegment(value: 'month', label: Text('Mo')),
                    ],
                    selected: {_chartRange},
                    onSelectionChanged: (s) =>
                        setState(() => _chartRange = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                children: [
                  Text(
                    'Current Streak: ${widget.project.currentStreak}d',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Longest Streak: ${widget.project.bestStreak}d',
                    style: TextStyle(fontSize: 12, color: theme.hintColor),
                  ),
                  Text(
                    'Logged Days: ${widget.project.writingHistory.length}',
                    style: TextStyle(fontSize: 12, color: theme.hintColor),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 92,
                child: _HistoryBarChart(
                  logs: widget.project.writingHistory,
                  range: _chartRange,
                  accent: theme.colorScheme.primary,
                  gridColor: theme.dividerColor,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '20-Week Contribution Heatmap',
                style: TextStyle(fontSize: 11.5, color: theme.hintColor),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 82,
                child: _HeatmapGrid(
                  logs: widget.project.writingHistory,
                  accent: theme.colorScheme.primary,
                  emptyColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _dateKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}

class _HistoryBarChart extends StatelessWidget {
  const _HistoryBarChart({
    required this.logs,
    required this.range,
    required this.accent,
    required this.gridColor,
  });

  final List<DailyWritingLog> logs;
  final String range;
  final Color accent;
  final Color gridColor;

  @override
  Widget build(BuildContext context) {
    final buckets = _aggregateBuckets(logs, range);
    final maxVal = buckets.fold<int>(
      1,
      (prev, b) => b.$2 > prev ? b.$2 : prev,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (label, val) in buckets)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    val > 0 ? '$val' : '',
                    style: const TextStyle(fontSize: 9.5),
                    overflow: TextOverflow.clip,
                  ),
                  const SizedBox(height: 2),
                  Container(
                    height: 54 * (val / maxVal),
                    decoration: BoxDecoration(
                      color: val > 0
                          ? accent.withValues(alpha: 0.78)
                          : gridColor.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 9.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  List<(String, int)> _aggregateBuckets(
    List<DailyWritingLog> items,
    String mode,
  ) {
    final byDate = {for (final l in items) l.dateKey: l.netNewWords};
    final now = DateTime.now();
    if (mode == 'day') {
      return List.generate(7, (idx) {
        final d = now.subtract(Duration(days: 6 - idx));
        final key =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        return ('${d.month}/${d.day}', byDate[key] ?? 0);
      });
    }
    if (mode == 'week') {
      return List.generate(6, (idx) {
        final end = now.subtract(Duration(days: (5 - idx) * 7));
        int sum = 0;
        for (int i = 0; i < 7; i++) {
          final d = end.subtract(Duration(days: i));
          final key =
              '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          sum += byDate[key] ?? 0;
        }
        return ('W${idx + 1}', sum);
      });
    }
    return List.generate(6, (idx) {
      final m = DateTime(now.year, now.month - (5 - idx));
      final prefix = '${m.year}-${m.month.toString().padLeft(2, '0')}';
      int sum = 0;
      for (final e in byDate.entries) {
        if (e.key.startsWith(prefix)) sum += e.value;
      }
      return ('${m.month}/${m.year % 100}', sum);
    });
  }
}

class _HeatmapGrid extends StatelessWidget {
  const _HeatmapGrid({
    required this.logs,
    required this.accent,
    required this.emptyColor,
  });

  final List<DailyWritingLog> logs;
  final Color accent;
  final Color emptyColor;

  @override
  Widget build(BuildContext context) {
    final byDate = {for (final l in logs) l.dateKey: l.netNewWords};
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today.subtract(const Duration(days: 20 * 7 - 1));

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (int week = 0; week < 20; week++)
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (int day = 0; day < 7; day++)
                    Builder(
                      builder: (_) {
                        final dt = start.add(Duration(days: week * 7 + day));
                        final key =
                            '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
                        final words = byDate[key] ?? 0;
                        final alpha = words == 0
                            ? 0.0
                            : words < 250
                                ? 0.28
                                : words < 750
                                    ? 0.55
                                    : 0.9;
                        return Tooltip(
                          message: '$key: $words net-new words',
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: words == 0
                                  ? emptyColor.withValues(alpha: 0.4)
                                  : accent.withValues(alpha: alpha),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
