import 'package:appflowy/plugins/database/timeline/timeline_math.dart';
import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('TimelineZoomLevel supports Hours/Day/Week/Month/Quarter/Year stepping', () {
    expect(TimelineZoomLevel.values.length, 6);
    var z = TimelineZoomLevel.month;
    z = z.zoomIn();
    expect(z, TimelineZoomLevel.week);
    z = z.zoomIn().zoomIn();
    expect(z, TimelineZoomLevel.hours);
    expect(z.zoomIn(), TimelineZoomLevel.hours);
    expect(TimelineZoomLevel.year.zoomOut(), TimelineZoomLevel.year);
  });

  test('TimelineMath dependency push shifts transitive dependants & ignores cycles', () {
    final items = [
      TimelineScheduleSpan(
        id: 'task_a',
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 3),
        blockedByIds: const ['task_c'], // cycle guard test
      ),
      TimelineScheduleSpan(
        id: 'task_b',
        start: DateTime(2026, 12, 4),
        end: DateTime(2026, 12, 6),
        blockedByIds: const ['task_a'],
      ),
      TimelineScheduleSpan(
        id: 'task_c',
        start: DateTime(2026, 12, 7),
        end: DateTime(2026, 12, 8),
        blockedByIds: const ['task_b'],
      ),
    ];

    // Move task_a forward by 5 days (now ends Dec 8) -> pushes B to Dec 9..11, pushes C to Dec 12..13
    final shifted = TimelineMath.computePushedDependants(
      movedId: 'task_a',
      newStart: DateTime(2026, 12, 6),
      newEnd: DateTime(2026, 12, 8),
      allItems: items,
    );

    expect(shifted['task_b']?.start, DateTime(2026, 12, 9));
    expect(shifted['task_b']?.end, DateTime(2026, 12, 11));
    expect(shifted['task_c']?.start, DateTime(2026, 12, 12));
    expect(shifted['task_c']?.end, DateTime(2026, 12, 13));
  });

  test('TimelineMath assigns non-overlapping lanes and StoryTimelineItem preserves in-world dates', () {
    final lanes = TimelineMath.assignNonOverlappingLanes([
      TimelineScheduleSpan(
        id: '1',
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 5),
      ),
      TimelineScheduleSpan(
        id: '2',
        start: DateTime(2026, 12, 3),
        end: DateTime(2026, 12, 7),
      ),
      TimelineScheduleSpan(
        id: '3',
        start: DateTime(2026, 12, 6),
        end: DateTime(2026, 12, 8),
      ),
    ]);
    expect(lanes, [0, 1, 0]);

    const item = StoryTimelineItem(
      id: 'ev1',
      title: 'Coronation',
      inWorldDate: 'Year 312, Day 4',
      sequenceOrder: 4,
      linkedSceneDocId: 'scene_4',
      linkedCharacterDocIds: ['ch_king'],
      linkedLocationDocId: 'loc_citadel',
    );
    final roundtrip = StoryTimelineItem.fromJson(item.toJson());
    expect(roundtrip.inWorldDate, 'Year 312, Day 4');
    expect(roundtrip.linkedSceneDocId, 'scene_4');
    expect(roundtrip.linkedCharacterDocIds, ['ch_king']);
  });
}
