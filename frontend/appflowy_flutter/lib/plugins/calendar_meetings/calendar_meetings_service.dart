import 'dart:convert';
import 'dart:io';

import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pbenum.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MeetingActionItem {
  const MeetingActionItem({
    required this.id,
    required this.title,
    this.done = false,
    this.promotedTaskId,
  });

  factory MeetingActionItem.fromJson(Map<String, dynamic> json) =>
      MeetingActionItem(
        id: json['id']?.toString() ?? nanoid(6),
        title: json['title']?.toString() ?? '',
        done: json['done'] as bool? ?? false,
        promotedTaskId: json['promotedTaskId']?.toString(),
      );

  final String id;
  final String title;
  final bool done;
  final String? promotedTaskId;

  MeetingActionItem copyWith({
    String? title,
    bool? done,
    String? promotedTaskId,
  }) =>
      MeetingActionItem(
        id: id,
        title: title ?? this.title,
        done: done ?? this.done,
        promotedTaskId: promotedTaskId ?? this.promotedTaskId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'done': done,
        if (promotedTaskId != null) 'promotedTaskId': promotedTaskId,
      };
}

class CalendarEventRecord {
  const CalendarEventRecord({
    required this.id,
    required this.title,
    required this.startAt,
    required this.endAt,
    this.allDay = false,
    this.location = '',
    this.attendees = const [],
    this.agenda = '',
    this.notes = '',
    this.actionItems = const [],
    this.linkedNoteViewId,
    this.reminderMinutesBefore = 15,
    this.source = 'local',
    this.externalId,
  });

  factory CalendarEventRecord.fromJson(Map<String, dynamic> json) {
    final start = DateTime.fromMillisecondsSinceEpoch(
      (json['startAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
    final end = DateTime.fromMillisecondsSinceEpoch(
      (json['endAtMs'] as num?)?.toInt() ??
          start.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    );
    return CalendarEventRecord(
      id: json['id']?.toString() ?? nanoid(8),
      title: json['title']?.toString() ?? 'Untitled Event',
      startAt: start,
      endAt: end,
      allDay: json['allDay'] as bool? ?? false,
      location: json['location']?.toString() ?? '',
      attendees: (json['attendees'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      agenda: json['agenda']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
      actionItems: (json['actionItems'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MeetingActionItem.fromJson)
          .toList(),
      linkedNoteViewId: json['linkedNoteViewId']?.toString(),
      reminderMinutesBefore:
          (json['reminderMinutesBefore'] as num?)?.toInt() ?? 15,
      source: json['source']?.toString() ?? 'local',
      externalId: json['externalId']?.toString(),
    );
  }

  final String id;
  final String title;
  final DateTime startAt;
  final DateTime endAt;
  final bool allDay;
  final String location;
  final List<String> attendees;
  final String agenda;
  final String notes;
  final List<MeetingActionItem> actionItems;
  final String? linkedNoteViewId;
  final int reminderMinutesBefore;
  final String source; // 'local' | 'google_calendar'
  final String? externalId;

  CalendarEventRecord copyWith({
    String? title,
    DateTime? startAt,
    DateTime? endAt,
    bool? allDay,
    String? location,
    List<String>? attendees,
    String? agenda,
    String? notes,
    List<MeetingActionItem>? actionItems,
    String? linkedNoteViewId,
    int? reminderMinutesBefore,
    String? source,
    String? externalId,
  }) =>
      CalendarEventRecord(
        id: id,
        title: title ?? this.title,
        startAt: startAt ?? this.startAt,
        endAt: endAt ?? this.endAt,
        allDay: allDay ?? this.allDay,
        location: location ?? this.location,
        attendees: attendees ?? this.attendees,
        agenda: agenda ?? this.agenda,
        notes: notes ?? this.notes,
        actionItems: actionItems ?? this.actionItems,
        linkedNoteViewId: linkedNoteViewId ?? this.linkedNoteViewId,
        reminderMinutesBefore:
            reminderMinutesBefore ?? this.reminderMinutesBefore,
        source: source ?? this.source,
        externalId: externalId ?? this.externalId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'startAtMs': startAt.millisecondsSinceEpoch,
        'endAtMs': endAt.millisecondsSinceEpoch,
        'allDay': allDay,
        'location': location,
        'attendees': attendees,
        'agenda': agenda,
        'notes': notes,
        'actionItems': actionItems.map((a) => a.toJson()).toList(),
        if (linkedNoteViewId != null) 'linkedNoteViewId': linkedNoteViewId,
        'reminderMinutesBefore': reminderMinutesBefore,
        'source': source,
        if (externalId != null) 'externalId': externalId,
      };
}

class GoogleCalendarSyncConfig {
  const GoogleCalendarSyncConfig({
    this.enabled = false,
    this.calendarId = 'primary',
    this.accessToken = '',
    this.clientId = '',
  });

  factory GoogleCalendarSyncConfig.fromJson(Map<String, dynamic> json) =>
      GoogleCalendarSyncConfig(
        enabled: json['enabled'] as bool? ?? false,
        calendarId: json['calendarId']?.toString() ?? 'primary',
        accessToken: json['accessToken']?.toString() ?? '',
        clientId: json['clientId']?.toString() ?? '',
      );

  final bool enabled;
  final String calendarId;
  final String accessToken;
  final String clientId;

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'calendarId': calendarId,
        'accessToken': accessToken,
        'clientId': clientId,
      };
}

class CalendarSyncResult {
  const CalendarSyncResult({
    required this.events,
    this.error,
  });

  final List<CalendarEventRecord> events;
  final String? error;
}

/// Provider abstraction for read-only external calendar integration.
abstract class CalendarSyncProvider {
  Future<CalendarSyncResult> fetchEvents({
    required DateTime timeMin,
    required DateTime timeMax,
  });
}

class GoogleCalendarReadSyncProvider implements CalendarSyncProvider {
  const GoogleCalendarReadSyncProvider(this.config);

  final GoogleCalendarSyncConfig config;

  @override
  Future<CalendarSyncResult> fetchEvents({
    required DateTime timeMin,
    required DateTime timeMax,
  }) async {
    if (!config.enabled || config.accessToken.trim().isEmpty) {
      return const CalendarSyncResult(
        events: [],
        error: 'Google Calendar read sync is disabled or missing an OAuth token.',
      );
    }
    final client = HttpClient();
    try {
      final uri = Uri.https(
        'www.googleapis.com',
        '/calendar/v3/calendars/${Uri.encodeComponent(config.calendarId)}/events',
        {
          'singleEvents': 'true',
          'orderBy': 'startTime',
          'timeMin': timeMin.toUtc().toIso8601String(),
          'timeMax': timeMax.toUtc().toIso8601String(),
          'maxResults': '50',
        },
      );
      final req = await client.getUrl(uri);
      req.headers.set('Authorization', 'Bearer ${config.accessToken.trim()}');
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return CalendarSyncResult(
          events: const [],
          error: 'Google Calendar HTTP ${res.statusCode}',
        );
      }
      final parsed = parseGoogleEventsJson(body);
      return CalendarSyncResult(events: parsed);
    } catch (e) {
      return CalendarSyncResult(events: const [], error: e.toString());
    } finally {
      client.close(force: true);
    }
  }

  /// Pure JSON parser (safe for unit tests with no network calls).
  static List<CalendarEventRecord> parseGoogleEventsJson(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final items = decoded['items'] as List<dynamic>? ?? const [];
    final out = <CalendarEventRecord>[];
    for (final raw in items) {
      if (raw is! Map<String, dynamic>) continue;
      final startMap = raw['start'] as Map<String, dynamic>? ?? const {};
      final endMap = raw['end'] as Map<String, dynamic>? ?? const {};
      final startStr =
          (startMap['dateTime'] ?? startMap['date'])?.toString() ?? '';
      final endStr = (endMap['dateTime'] ?? endMap['date'])?.toString() ?? '';
      final start = DateTime.tryParse(startStr);
      if (start == null) continue;
      final end = DateTime.tryParse(endStr) ?? start.add(const Duration(hours: 1));
      final attendees = (raw['attendees'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((a) => (a['displayName'] ?? a['email'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();
      final extId = raw['id']?.toString() ?? nanoid(8);
      out.add(
        CalendarEventRecord(
          id: 'gcal_$extId',
          title: raw['summary']?.toString() ?? 'Calendar Event',
          startAt: start.toLocal(),
          endAt: end.toLocal(),
          allDay: startMap['dateTime'] == null,
          location: raw['location']?.toString() ?? '',
          attendees: attendees,
          agenda: raw['description']?.toString() ?? '',
          source: 'google_calendar',
          externalId: extId,
        ),
      );
    }
    return out;
  }
}

class CalendarMeetingsStore {
  const CalendarMeetingsStore._();

  static const String _eventsKey = 'notely_calendar_events_v1';
  static const String _gcalConfigKey = 'notely_gcal_config_v1';
  static const String globalTasksKey = 'notely_global_tasks_v1';

  static Future<List<CalendarEventRecord>> loadEvents() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_eventsKey);
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now();
      return [
        CalendarEventRecord(
          id: 'evt_welcome',
          title: 'Weekly Planning & Sync',
          startAt: DateTime(now.year, now.month, now.day, 10),
          endAt: DateTime(now.year, now.month, now.day, 10, 45),
          location: 'Desk / Local',
          attendees: const ['Me'],
          agenda: 'Review active projects, top 3 priorities, and blockers.',
          actionItems: const [
            MeetingActionItem(id: 'ai_1', title: 'Review weekly goals'),
          ],
        ),
      ];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(CalendarEventRecord.fromJson)
          .toList()
        ..sort((a, b) => a.startAt.compareTo(b.startAt));
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveEvents(List<CalendarEventRecord> events) async {
    final prefs = await SharedPreferences.getInstance();
    final sorted = [...events]..sort((a, b) => a.startAt.compareTo(b.startAt));
    await prefs.setString(
      _eventsKey,
      jsonEncode(sorted.map((e) => e.toJson()).toList()),
    );
  }

  static Future<GoogleCalendarSyncConfig> loadGoogleConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_gcalConfigKey);
    if (raw == null || raw.isEmpty) return const GoogleCalendarSyncConfig();
    try {
      return GoogleCalendarSyncConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const GoogleCalendarSyncConfig();
    }
  }

  static Future<void> saveGoogleConfig(GoogleCalendarSyncConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_gcalConfigKey, jsonEncode(cfg.toJson()));
  }

  static Document buildMeetingNotesDocument(CalendarEventRecord event) {
    final doc = Document.blank();
    final dateStr =
        '${event.startAt.year}-${event.startAt.month.toString().padLeft(2, '0')}-${event.startAt.day.toString().padLeft(2, '0')} '
        '${event.startAt.hour.toString().padLeft(2, '0')}:${event.startAt.minute.toString().padLeft(2, '0')}';
    doc.insert(
      [0],
      [
        headingNode(level: 1, text: 'Meeting: ${event.title}'),
        paragraphNode(
          text:
              'When: $dateStr${event.location.isNotEmpty ? ' · Location: ${event.location}' : ''}',
        ),
        headingNode(level: 2, text: 'Attendees'),
        if (event.attendees.isEmpty)
          bulletedListNode(text: 'Add attendees...')
        else
          for (final a in event.attendees) bulletedListNode(text: a),
        headingNode(level: 2, text: 'Agenda'),
        paragraphNode(
          text: event.agenda.isNotEmpty
              ? event.agenda
              : 'Topics and goals for this session.',
        ),
        headingNode(level: 2, text: 'Notes'),
        paragraphNode(
          text: event.notes.isNotEmpty ? event.notes : 'Capture discussion notes here...',
        ),
        headingNode(level: 2, text: 'Action Items'),
        if (event.actionItems.isEmpty)
          todoListNode(checked: false, text: 'Follow-up task')
        else
          for (final item in event.actionItems)
            todoListNode(checked: item.done, text: item.title),
      ],
    );
    return doc;
  }

  /// Creates a real linked AppFlowy/Notely subpage pre-populated with
  /// attendees, agenda, notes, and action items for [event], returning the new
  /// viewId if created.
  static Future<String?> createLinkedMeetingNotesPage({
    required String parentViewId,
    required CalendarEventRecord event,
  }) async {
    final doc = buildMeetingNotesDocument(event);
    final bytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
    final res = await ViewBackendService.createView(
      parentViewId: parentViewId,
      name: 'Meeting · ${event.title}',
      layoutType: ViewLayoutPB.Document,
      initialDataBytes: bytes,
    );
    return res.fold((v) => v.id, (_) => null);
  }

  static Future<void> promoteActionItemToGlobalTasks({
    required CalendarEventRecord event,
    required MeetingActionItem item,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(globalTasksKey);
    final list = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        list.addAll(
          (jsonDecode(raw) as List<dynamic>).whereType<Map<String, dynamic>>(),
        );
      } catch (_) {}
    }
    final taskId = item.promotedTaskId ?? 'task_${nanoid(8)}';
    list.removeWhere((t) => t['id'] == taskId);
    list.add({
      'id': taskId,
      'title': item.title,
      'done': item.done,
      'source': 'Meeting: ${event.title}',
      'dueAtMs': event.startAt.millisecondsSinceEpoch,
      'createdAtMs': DateTime.now().millisecondsSinceEpoch,
    });
    await prefs.setString(globalTasksKey, jsonEncode(list));
  }
}
