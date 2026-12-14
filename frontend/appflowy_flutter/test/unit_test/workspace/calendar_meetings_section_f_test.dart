import 'dart:convert';

import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Calendar events persist locally & build Meeting Notes template', () async {
    final start = DateTime(2026, 7, 1, 14, 30);
    final evt = CalendarEventRecord(
      id: 'evt_1',
      title: 'Product Architecture Review',
      startAt: start,
      endAt: start.add(const Duration(hours: 1)),
      location: 'Room B',
      attendees: const ['Alice', 'Bob'],
      agenda: 'Review Q3 roadmap and database performance',
      actionItems: const [
        MeetingActionItem(id: 'a1', title: 'Draft Q3 milestone doc'),
      ],
    );

    await CalendarMeetingsStore.saveEvents([evt]);
    final loaded = await CalendarMeetingsStore.loadEvents();
    expect(loaded.length, 1);
    expect(loaded.first.title, 'Product Architecture Review');
    expect(loaded.first.attendees, ['Alice', 'Bob']);

    final doc = CalendarMeetingsStore.buildMeetingNotesDocument(evt);
    final raw = jsonEncode(doc.root.toJson());
    expect(raw, contains('Meeting: Product Architecture Review'));
    expect(raw, contains('Attendees'));
    expect(raw, contains('Draft Q3 milestone doc'));

    await CalendarMeetingsStore.promoteActionItemToGlobalTasks(
      event: evt,
      item: evt.actionItems.first,
    );
    final prefs = await SharedPreferences.getInstance();
    final tasksJson = prefs.getString(CalendarMeetingsStore.globalTasksKey) ?? '';
    expect(tasksJson, contains('Draft Q3 milestone doc'));
  });

  test('Google Calendar read-sync JSON parser handles OAuth response cleanly', () {
    const sampleResponse = '''
{
  "items": [
    {
      "id": "gc_123",
      "summary": "Design Sync",
      "location": "Meet",
      "description": "UI review",
      "start": { "dateTime": "2026-07-02T15:00:00Z" },
      "end": { "dateTime": "2026-07-02T15:45:00Z" },
      "attendees": [{ "displayName": "Sam", "email": "sam@example.com" }]
    }
  ]
}
''';
    final parsed = GoogleCalendarReadSyncProvider.parseGoogleEventsJson(sampleResponse);
    expect(parsed.length, 1);
    expect(parsed.first.source, 'google_calendar');
    expect(parsed.first.externalId, 'gc_123');
    expect(parsed.first.attendees, ['Sam']);
  });
}
