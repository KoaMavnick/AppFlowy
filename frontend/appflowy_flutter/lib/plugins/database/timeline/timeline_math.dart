import 'dart:math' as math;

/// Shared timeline layout, dependency cascade, and muted color helpers
/// (Item 32–38), extracted as pure Dart for unit testing and reuse across both
/// the Database Timeline View and Writing Project Story Timeline.
enum TimelineZoomLevel {
  hours('hours', 'Hours', 140.0),
  day('day', 'Day', 84.0),
  week('week', 'Week', 44.0),
  month('month', 'Month', 24.0),
  quarter('quarter', 'Quarter', 11.0),
  year('year', 'Year', 4.5);

  const TimelineZoomLevel(this.id, this.label, this.pixelsPerDay);
  final String id;
  final String label;
  final double pixelsPerDay;

  TimelineZoomLevel zoomIn() {
    final idx = TimelineZoomLevel.values.indexOf(this);
    if (idx <= 0) return this;
    return TimelineZoomLevel.values[idx - 1];
  }

  TimelineZoomLevel zoomOut() {
    final idx = TimelineZoomLevel.values.indexOf(this);
    if (idx >= TimelineZoomLevel.values.length - 1) return this;
    return TimelineZoomLevel.values[idx + 1];
  }
}

class TimelineDependencyEdge {
  const TimelineDependencyEdge({
    required this.predecessorId,
    required this.dependantId,
  });

  final String predecessorId;
  final String dependantId;
}

class TimelineScheduleSpan {
  const TimelineScheduleSpan({
    required this.id,
    required this.start,
    required this.end,
    this.blockedByIds = const [],
  });

  final String id;
  final DateTime start;
  final DateTime end;
  final List<String> blockedByIds;
}

class TimelineMath {
  const TimelineMath._();

  /// Muted Notion-inspired palette colors mapped deterministically from option text.
  static const List<int> mutedPaletteArgb = [
    0xFF4F7CAC, // muted slate blue
    0xFF5E8B7E, // sage green
    0xFFB07D4F, // warm ochre
    0xFF8A6B9E, // muted plum
    0xFFA45A6A, // dusty rosewood
    0xFF6B7280, // neutral cool grey
    0xFF4A8B8C, // muted teal
  ];

  static int mutedColorForLabel(String label) {
    if (label.trim().isEmpty || label == 'Ungrouped') {
      return mutedPaletteArgb[0];
    }
    var hash = 0;
    for (final unit in label.codeUnits) {
      hash = (hash * 31 + unit) & 0x7FFFFFFF;
    }
    return mutedPaletteArgb[hash % mutedPaletteArgb.length];
  }

  /// Given a moved item `[movedId]` now ending on `[newEnd]`, recursively pushes
  /// any dependant items forward if their start date overlaps `<= newEnd`,
  /// guarding against relation cycles cleanly.
  static Map<String, ({DateTime start, DateTime end})> computePushedDependants({
    required String movedId,
    required DateTime newStart,
    required DateTime newEnd,
    required List<TimelineScheduleSpan> allItems,
  }) {
    final byId = {for (final item in allItems) item.id: item};
    final result = <String, ({DateTime start, DateTime end})>{
      movedId: (start: newStart, end: newEnd),
    };
    final visited = <String>{movedId};
    final queue = <String>[movedId];

    while (queue.isNotEmpty) {
      final predId = queue.removeAt(0);
      final predDates = result[predId]!;
      for (final candidate in allItems) {
        if (!candidate.blockedByIds.contains(predId)) continue;
        if (visited.contains(candidate.id)) continue;

        final curStart = result[candidate.id]?.start ?? candidate.start;
        final curEnd = result[candidate.id]?.end ?? candidate.end;
        final minStart = predDates.end.add(const Duration(days: 1));
        if (!curStart.isAfter(predDates.end)) {
          final spanDays = math.max(0, curEnd.difference(curStart).inDays);
          final shiftedEnd = minStart.add(Duration(days: spanDays));
          result[candidate.id] = (start: minStart, end: shiftedEnd);
          visited.add(candidate.id);
          queue.add(candidate.id);
        }
      }
    }
    result.remove(movedId);
    byId.clear();
    return result;
  }

  /// Assigns compact non-overlapping vertical lane indices for overlapping bars.
  static List<int> assignNonOverlappingLanes(
    List<TimelineScheduleSpan> items,
  ) {
    final laneEnds = <DateTime>[];
    final lanes = List<int>.filled(items.length, 0);
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      int assigned = -1;
      for (int l = 0; l < laneEnds.length; l++) {
        if (item.start.isAfter(laneEnds[l])) {
          assigned = l;
          laneEnds[l] = item.end;
          break;
        }
      }
      if (assigned < 0) {
        assigned = laneEnds.length;
        laneEnds.add(item.end);
      }
      lanes[i] = assigned;
    }
    return lanes;
  }
}
