import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:appflowy/plugins/writing/writing_v2_models.dart';
import 'package:archive/archive.dart';
// ignore: depend_on_referenced_packages
import 'package:pdf/pdf.dart';
// ignore: depend_on_referenced_packages
import 'package:pdf/widgets.dart' as pw;

enum WritingProjectType {
  novel('novel', 'Novel', '📚'),
  screenplay('screenplay', 'Screenplay', '🎬');

  const WritingProjectType(this.id, this.label, this.emoji);
  final String id;
  final String label;
  final String emoji;

  static WritingProjectType fromId(String? value) =>
      value == 'screenplay' ? WritingProjectType.screenplay : WritingProjectType.novel;
}

enum SceneStatus {
  outline('outline', 'Outline'),
  drafting('drafting', 'Drafting'),
  revision('revision', 'Revision'),
  finalDraft('final', 'Final');

  const SceneStatus(this.id, this.label);
  final String id;
  final String label;

  static SceneStatus fromId(String? value) {
    for (final s in SceneStatus.values) {
      if (s.id == value) return s;
    }
    return SceneStatus.drafting;
  }
}

enum RevisionColor {
  white('white', 'First Draft (White)', 0xFFE5E7EB),
  blue('blue', 'Blue Revision', 0xFF60A5FA),
  pink('pink', 'Pink Revision', 0xFFF472B6),
  yellow('yellow', 'Yellow Revision', 0xFFFBBF24),
  green('green', 'Green Revision', 0xFF34D399);

  const RevisionColor(this.id, this.label, this.argb);
  final String id;
  final String label;
  final int argb;

  static RevisionColor fromId(String? value) {
    for (final c in RevisionColor.values) {
      if (c.id == value) return c;
    }
    return RevisionColor.white;
  }
}

class SceneSnapshot {
  const SceneSnapshot({
    required this.id,
    required this.sceneId,
    required this.label,
    required this.createdAtIso,
    required this.contentText,
    required this.wordCount,
    this.authorId = 'local_author',
    this.revisionColor = RevisionColor.white,
  });

  factory SceneSnapshot.fromJson(Map<String, dynamic> json) => SceneSnapshot(
        id: json['id'] as String? ?? '',
        sceneId: json['sceneId'] as String? ?? '',
        label: json['label'] as String? ?? 'Snapshot',
        createdAtIso: json['createdAtIso'] as String? ?? '',
        contentText: json['contentText'] as String? ?? '',
        wordCount: (json['wordCount'] as num?)?.toInt() ?? 0,
        authorId: json['authorId'] as String? ?? 'local_author',
        revisionColor: RevisionColor.fromId(json['revisionColor'] as String?),
      );

  final String id;
  final String sceneId;
  final String label;
  final String createdAtIso;
  final String contentText;
  final int wordCount;
  final String authorId;
  final RevisionColor revisionColor;

  Map<String, dynamic> toJson() => {
        'id': id,
        'sceneId': sceneId,
        'label': label,
        'createdAtIso': createdAtIso,
        'contentText': contentText,
        'wordCount': wordCount,
        'authorId': authorId,
        'revisionColor': revisionColor.id,
      };
}

/// Local-first change record designed for future multi-author sync compatibility
/// without faking real-time network collaboration.
class LocalRevisionChange {
  const LocalRevisionChange({
    required this.changeId,
    required this.sceneId,
    required this.actorId,
    required this.authorName,
    required this.timestampIso,
    required this.revisionColor,
    required this.summary,
  });

  factory LocalRevisionChange.fromJson(Map<String, dynamic> json) =>
      LocalRevisionChange(
        changeId: json['changeId'] as String? ?? '',
        sceneId: json['sceneId'] as String? ?? '',
        actorId: json['actorId'] as String? ?? 'local_author',
        authorName: json['authorName'] as String? ?? 'You (Local)',
        timestampIso: json['timestampIso'] as String? ?? '',
        revisionColor: RevisionColor.fromId(json['revisionColor'] as String?),
        summary: json['summary'] as String? ?? '',
      );

  final String changeId;
  final String sceneId;
  final String actorId;
  final String authorName;
  final String timestampIso;
  final RevisionColor revisionColor;
  final String summary;

  Map<String, dynamic> toJson() => {
        'changeId': changeId,
        'sceneId': sceneId,
        'actorId': actorId,
        'authorName': authorName,
        'timestampIso': timestampIso,
        'revisionColor': revisionColor.id,
        'summary': summary,
      };
}

class WritingScene {
  const WritingScene({
    required this.id,
    required this.chapterTitle,
    required this.title,
    this.status = SceneStatus.drafting,
    this.order = 0,
    this.viewId = '',
    this.synopsis = '',
    this.bodyText = '',
    this.sceneNumber = '',
    this.revisionColor = RevisionColor.white,
    this.snapshots = const [],
  });

  factory WritingScene.fromJson(Map<String, dynamic> json) => WritingScene(
        id: json['id'] as String? ?? '',
        chapterTitle: json['chapterTitle'] as String? ?? 'Act I',
        title: json['title'] as String? ?? 'Untitled Scene',
        status: SceneStatus.fromId(json['status'] as String?),
        order: (json['order'] as num?)?.toInt() ?? 0,
        viewId: json['viewId'] as String? ?? '',
        synopsis: json['synopsis'] as String? ?? '',
        bodyText: json['bodyText'] as String? ?? '',
        sceneNumber: json['sceneNumber'] as String? ?? '',
        revisionColor: RevisionColor.fromId(json['revisionColor'] as String?),
        snapshots: (json['snapshots'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SceneSnapshot.fromJson)
            .toList(),
      );

  final String id;
  final String chapterTitle;
  final String title;
  final SceneStatus status;
  final int order;
  final String viewId;
  final String synopsis;
  final String bodyText;
  final String sceneNumber;
  final RevisionColor revisionColor;
  final List<SceneSnapshot> snapshots;

  int get wordCount => countWords(bodyText);

  WritingScene copyWith({
    String? chapterTitle,
    String? title,
    SceneStatus? status,
    int? order,
    String? viewId,
    String? synopsis,
    String? bodyText,
    String? sceneNumber,
    RevisionColor? revisionColor,
    List<SceneSnapshot>? snapshots,
  }) {
    return WritingScene(
      id: id,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      title: title ?? this.title,
      status: status ?? this.status,
      order: order ?? this.order,
      viewId: viewId ?? this.viewId,
      synopsis: synopsis ?? this.synopsis,
      bodyText: bodyText ?? this.bodyText,
      sceneNumber: sceneNumber ?? this.sceneNumber,
      revisionColor: revisionColor ?? this.revisionColor,
      snapshots: snapshots ?? this.snapshots,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'chapterTitle': chapterTitle,
        'title': title,
        'status': status.id,
        'order': order,
        'viewId': viewId,
        'synopsis': synopsis,
        'bodyText': bodyText,
        'sceneNumber': sceneNumber,
        'revisionColor': revisionColor.id,
        'snapshots': snapshots.map((s) => s.toJson()).toList(),
      };
}

class WritingBeat {
  const WritingBeat({
    required this.id,
    required this.act,
    required this.title,
    this.summary = '',
    this.templateName = 'Custom',
    this.linkedSceneId = '',
    this.status = SceneStatus.outline,
    this.targetWords = 1500,
    this.order = 0,
  });

  factory WritingBeat.fromJson(Map<String, dynamic> json) => WritingBeat(
        id: json['id'] as String? ?? '',
        act: json['act'] as String? ?? 'Act I',
        title: json['title'] as String? ?? 'Beat',
        summary: json['summary'] as String? ?? '',
        templateName: json['templateName'] as String? ?? 'Custom',
        linkedSceneId: json['linkedSceneId'] as String? ?? '',
        status: SceneStatus.fromId(json['status'] as String?),
        targetWords: (json['targetWords'] as num?)?.toInt() ?? 1500,
        order: (json['order'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String act;
  final String title;
  final String summary;
  final String templateName;
  final String linkedSceneId;
  final SceneStatus status;
  final int targetWords;
  final int order;

  WritingBeat copyWith({
    String? act,
    String? title,
    String? summary,
    String? templateName,
    String? linkedSceneId,
    SceneStatus? status,
    int? targetWords,
    int? order,
  }) =>
      WritingBeat(
        id: id,
        act: act ?? this.act,
        title: title ?? this.title,
        summary: summary ?? this.summary,
        templateName: templateName ?? this.templateName,
        linkedSceneId: linkedSceneId ?? this.linkedSceneId,
        status: status ?? this.status,
        targetWords: targetWords ?? this.targetWords,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'act': act,
        'title': title,
        'summary': summary,
        'templateName': templateName,
        'linkedSceneId': linkedSceneId,
        'status': status.id,
        'targetWords': targetWords,
        'order': order,
      };
}

class CharacterRelation {
  const CharacterRelation({
    required this.targetCharacterId,
    required this.targetName,
    required this.relation,
  });

  factory CharacterRelation.fromJson(Map<String, dynamic> json) =>
      CharacterRelation(
        targetCharacterId: json['targetCharacterId'] as String? ?? '',
        targetName: json['targetName'] as String? ?? '',
        relation: json['relation'] as String? ?? '',
      );

  final String targetCharacterId;
  final String targetName;
  final String relation;

  Map<String, dynamic> toJson() => {
        'targetCharacterId': targetCharacterId,
        'targetName': targetName,
        'relation': relation,
      };
}

class WritingCharacter {
  const WritingCharacter({
    required this.id,
    required this.name,
    this.role = 'Supporting',
    this.archetype = '',
    this.bio = '',
    this.imageUrl = '',
    this.customFields = const {},
    this.relationships = const [],
  });

  factory WritingCharacter.fromJson(Map<String, dynamic> json) =>
      WritingCharacter(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        role: json['role'] as String? ?? 'Supporting',
        archetype: json['archetype'] as String? ?? '',
        bio: json['bio'] as String? ?? '',
        imageUrl: json['imageUrl'] as String? ?? '',
        customFields: (json['customFields'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, v?.toString() ?? '')),
        relationships: (json['relationships'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CharacterRelation.fromJson)
            .toList(),
      );

  final String id;
  final String name;
  final String role;
  final String archetype;
  final String bio;
  final String imageUrl;
  final Map<String, String> customFields;
  final List<CharacterRelation> relationships;

  WritingCharacter copyWith({
    String? name,
    String? role,
    String? archetype,
    String? bio,
    String? imageUrl,
    Map<String, String>? customFields,
    List<CharacterRelation>? relationships,
  }) =>
      WritingCharacter(
        id: id,
        name: name ?? this.name,
        role: role ?? this.role,
        archetype: archetype ?? this.archetype,
        bio: bio ?? this.bio,
        imageUrl: imageUrl ?? this.imageUrl,
        customFields: customFields ?? this.customFields,
        relationships: relationships ?? this.relationships,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'archetype': archetype,
        'bio': bio,
        'imageUrl': imageUrl,
        'customFields': customFields,
        'relationships': relationships.map((r) => r.toJson()).toList(),
      };
}

class WritingLocation {
  const WritingLocation({
    required this.id,
    required this.name,
    this.category = 'Interior',
    this.description = '',
    this.atmosphere = '',
  });

  factory WritingLocation.fromJson(Map<String, dynamic> json) =>
      WritingLocation(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        category: json['category'] as String? ?? 'Interior',
        description: json['description'] as String? ?? '',
        atmosphere: json['atmosphere'] as String? ?? '',
      );

  final String id;
  final String name;
  final String category;
  final String description;
  final String atmosphere;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'description': description,
        'atmosphere': atmosphere,
      };
}

class WritingWorldEntry {
  const WritingWorldEntry({
    required this.id,
    required this.category,
    required this.title,
    this.content = '',
  });

  factory WritingWorldEntry.fromJson(Map<String, dynamic> json) =>
      WritingWorldEntry(
        id: json['id'] as String? ?? '',
        category: json['category'] as String? ?? 'Lore',
        title: json['title'] as String? ?? '',
        content: json['content'] as String? ?? '',
      );

  final String id;
  final String category;
  final String title;
  final String content;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'title': title,
        'content': content,
      };
}

class WritingResearchItem {
  const WritingResearchItem({
    required this.id,
    required this.title,
    this.url = '',
    this.filePath = '',
    this.note = '',
  });

  factory WritingResearchItem.fromJson(Map<String, dynamic> json) =>
      WritingResearchItem(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        url: json['url'] as String? ?? '',
        filePath: json['filePath'] as String? ?? '',
        note: json['note'] as String? ?? '',
      );

  final String id;
  final String title;
  final String url;
  final String filePath;
  final String note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'filePath': filePath,
        'note': note,
      };
}

class WritingTimelineEvent {
  const WritingTimelineEvent({
    required this.id,
    required this.title,
    this.timeLabel = 'Day 1',
    this.track = 'Main Plot',
    this.summary = '',
    this.linkedSceneId = '',
    this.order = 0,
  });

  factory WritingTimelineEvent.fromJson(Map<String, dynamic> json) =>
      WritingTimelineEvent(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        timeLabel: json['timeLabel'] as String? ?? 'Day 1',
        track: json['track'] as String? ?? 'Main Plot',
        summary: json['summary'] as String? ?? '',
        linkedSceneId: json['linkedSceneId'] as String? ?? '',
        order: (json['order'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String title;
  final String timeLabel;
  final String track;
  final String summary;
  final String linkedSceneId;
  final int order;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'timeLabel': timeLabel,
        'track': track,
        'summary': summary,
        'linkedSceneId': linkedSceneId,
        'order': order,
      };
}

class WritingProject {
  const WritingProject({
    required this.id,
    required this.type,
    required this.title,
    this.schemaVersion = 2,
    this.coverImage = '',
    this.logline = '',
    this.synopsis = '',
    this.genre = 'Drama',
    this.status = 'In Progress',
    this.author = 'Author',
    this.wordGoal = 50000,
    this.dailyGoal = 500,
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.lastWrittenDate = '',
    this.wordsWrittenToday = 0,
    this.autoNumberScenes = true,
    this.rootViewId = '',
    this.sectionViewIds = const {},
    this.scenes = const [],
    this.beats = const [],
    this.characters = const [],
    this.locations = const [],
    this.worldbuilding = const [],
    this.research = const [],
    this.timeline = const [],
    this.notesText = '',
    this.revisionLog = const [],
    this.folders = const [],
    this.documents = const [],
    this.goalSpec = const WritingGoalSpec(),
    this.writingHistory = const [],
    this.documentWatermarks = const {},
  });

  factory WritingProject.fromJson(Map<String, dynamic> json) => WritingProject(
        id: json['id'] as String? ?? '',
        schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
        type: WritingProjectType.fromId(json['type'] as String?),
        title: json['title'] as String? ?? 'Untitled Project',
        coverImage: json['coverImage'] as String? ?? '',
        logline: json['logline'] as String? ?? '',
        synopsis: json['synopsis'] as String? ?? '',
        genre: json['genre'] as String? ?? 'Drama',
        status: json['status'] as String? ?? 'In Progress',
        author: json['author'] as String? ?? 'Author',
        wordGoal: (json['wordGoal'] as num?)?.toInt() ?? 50000,
        dailyGoal: (json['dailyGoal'] as num?)?.toInt() ?? 500,
        currentStreak: (json['currentStreak'] as num?)?.toInt() ?? 0,
        bestStreak: (json['bestStreak'] as num?)?.toInt() ?? 0,
        lastWrittenDate: json['lastWrittenDate'] as String? ?? '',
        wordsWrittenToday: (json['wordsWrittenToday'] as num?)?.toInt() ?? 0,
        autoNumberScenes: json['autoNumberScenes'] as bool? ?? true,
        rootViewId: json['rootViewId'] as String? ?? '',
        sectionViewIds:
            (json['sectionViewIds'] as Map<String, dynamic>? ?? const {})
                .map((k, v) => MapEntry(k, v?.toString() ?? '')),
        scenes: (json['scenes'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingScene.fromJson)
            .toList(),
        beats: (json['beats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingBeat.fromJson)
            .toList(),
        characters: (json['characters'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingCharacter.fromJson)
            .toList(),
        locations: (json['locations'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingLocation.fromJson)
            .toList(),
        worldbuilding: (json['worldbuilding'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingWorldEntry.fromJson)
            .toList(),
        research: (json['research'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingResearchItem.fromJson)
            .toList(),
        timeline: (json['timeline'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WritingTimelineEvent.fromJson)
            .toList(),
        notesText: json['notesText'] as String? ?? '',
        revisionLog: (json['revisionLog'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(LocalRevisionChange.fromJson)
            .toList(),
        folders: (json['folders'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProjectFolder.fromJson)
            .toList(),
        documents: (json['documents'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProjectDocument.fromJson)
            .toList(),
        goalSpec: json['goalSpec'] is Map<String, dynamic>
            ? WritingGoalSpec.fromJson(json['goalSpec'] as Map<String, dynamic>)
            : const WritingGoalSpec(),
        writingHistory: (json['writingHistory'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(DailyWritingLog.fromJson)
            .toList(),
        documentWatermarks:
            (json['documentWatermarks'] as Map<String, dynamic>? ?? const {})
                .map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0)),
      );

  final String id;
  final int schemaVersion;
  final WritingProjectType type;
  final String title;
  final String coverImage;
  final String logline;
  final String synopsis;
  final String genre;
  final String status;
  final String author;
  final int wordGoal;
  final int dailyGoal;
  final int currentStreak;
  final int bestStreak;
  final String lastWrittenDate;
  final int wordsWrittenToday;
  final bool autoNumberScenes;
  final String rootViewId;
  final Map<String, String> sectionViewIds;
  final List<WritingScene> scenes;
  final List<WritingBeat> beats;
  final List<WritingCharacter> characters;
  final List<WritingLocation> locations;
  final List<WritingWorldEntry> worldbuilding;
  final List<WritingResearchItem> research;
  final List<WritingTimelineEvent> timeline;
  final String notesText;
  final List<LocalRevisionChange> revisionLog;
  final List<ProjectFolder> folders;
  final List<ProjectDocument> documents;
  final WritingGoalSpec goalSpec;
  final List<DailyWritingLog> writingHistory;
  final Map<String, int> documentWatermarks;

  List<ProjectDocument> get activeDocuments =>
      documents.where((d) => !d.inRecycleBin).toList();

  List<ProjectDocument> get recycledDocuments =>
      documents.where((d) => d.inRecycleBin).toList();

  int get totalWords {
    if (documents.isNotEmpty) {
      final v2Words = activeDocuments.fold<int>(0, (acc, d) => acc + d.wordCount);
      if (v2Words > 0) return v2Words;
    }
    return scenes.fold<int>(0, (acc, s) => acc + s.wordCount);
  }

  /// Standard manuscript (~250 words/page) or screenplay (~150 words/page).
  int get estimatedPages {
    final wordsPerPage = type == WritingProjectType.screenplay ? 150 : 250;
    return math.max(1, (totalWords / wordsPerPage).ceil());
  }

  WritingProject copyWith({
    int? schemaVersion,
    WritingProjectType? type,
    String? title,
    String? coverImage,
    String? logline,
    String? synopsis,
    String? genre,
    String? status,
    String? author,
    int? wordGoal,
    int? dailyGoal,
    int? currentStreak,
    int? bestStreak,
    String? lastWrittenDate,
    int? wordsWrittenToday,
    bool? autoNumberScenes,
    String? rootViewId,
    Map<String, String>? sectionViewIds,
    List<WritingScene>? scenes,
    List<WritingBeat>? beats,
    List<WritingCharacter>? characters,
    List<WritingLocation>? locations,
    List<WritingWorldEntry>? worldbuilding,
    List<WritingResearchItem>? research,
    List<WritingTimelineEvent>? timeline,
    String? notesText,
    List<LocalRevisionChange>? revisionLog,
    List<ProjectFolder>? folders,
    List<ProjectDocument>? documents,
    WritingGoalSpec? goalSpec,
    List<DailyWritingLog>? writingHistory,
    Map<String, int>? documentWatermarks,
  }) =>
      WritingProject(
        id: id,
        schemaVersion: schemaVersion ?? this.schemaVersion,
        type: type ?? this.type,
        title: title ?? this.title,
        coverImage: coverImage ?? this.coverImage,
        logline: logline ?? this.logline,
        synopsis: synopsis ?? this.synopsis,
        genre: genre ?? this.genre,
        status: status ?? this.status,
        author: author ?? this.author,
        wordGoal: wordGoal ?? this.wordGoal,
        dailyGoal: dailyGoal ?? this.dailyGoal,
        currentStreak: currentStreak ?? this.currentStreak,
        bestStreak: bestStreak ?? this.bestStreak,
        lastWrittenDate: lastWrittenDate ?? this.lastWrittenDate,
        wordsWrittenToday: wordsWrittenToday ?? this.wordsWrittenToday,
        autoNumberScenes: autoNumberScenes ?? this.autoNumberScenes,
        rootViewId: rootViewId ?? this.rootViewId,
        sectionViewIds: sectionViewIds ?? this.sectionViewIds,
        scenes: scenes ?? this.scenes,
        beats: beats ?? this.beats,
        characters: characters ?? this.characters,
        locations: locations ?? this.locations,
        worldbuilding: worldbuilding ?? this.worldbuilding,
        research: research ?? this.research,
        timeline: timeline ?? this.timeline,
        notesText: notesText ?? this.notesText,
        revisionLog: revisionLog ?? this.revisionLog,
        folders: folders ?? this.folders,
        documents: documents ?? this.documents,
        goalSpec: goalSpec ?? this.goalSpec,
        writingHistory: writingHistory ?? this.writingHistory,
        documentWatermarks: documentWatermarks ?? this.documentWatermarks,
      );

  Map<String, dynamic> toJson() => {
        'format': 'notely-writing-project/v2',
        'schemaVersion': schemaVersion,
        'id': id,
        'type': type.id,
        'title': title,
        'coverImage': coverImage,
        'logline': logline,
        'synopsis': synopsis,
        'genre': genre,
        'status': status,
        'author': author,
        'wordGoal': wordGoal,
        'dailyGoal': dailyGoal,
        'currentStreak': currentStreak,
        'bestStreak': bestStreak,
        'lastWrittenDate': lastWrittenDate,
        'wordsWrittenToday': wordsWrittenToday,
        'autoNumberScenes': autoNumberScenes,
        'rootViewId': rootViewId,
        'sectionViewIds': sectionViewIds,
        'scenes': scenes.map((s) => s.toJson()).toList(),
        'beats': beats.map((b) => b.toJson()).toList(),
        'characters': characters.map((c) => c.toJson()).toList(),
        'locations': locations.map((l) => l.toJson()).toList(),
        'worldbuilding': worldbuilding.map((w) => w.toJson()).toList(),
        'research': research.map((r) => r.toJson()).toList(),
        'timeline': timeline.map((t) => t.toJson()).toList(),
        'notesText': notesText,
        'revisionLog': revisionLog.map((r) => r.toJson()).toList(),
        'folders': folders.map((f) => f.toJson()).toList(),
        'documents': documents.map((d) => d.toJson()).toList(),
        'goalSpec': goalSpec.toJson(),
        'writingHistory': writingHistory.map((h) => h.toJson()).toList(),
        'documentWatermarks': documentWatermarks,
      };
}

/// Unified `.notelyproj.zip` project bundle codec (Item 13):
/// Bundle layout:
/// - `manifest.json`: bundle version, project metadata summary, asset mapping
/// - `project.json`: full serialized WritingProject (folders, goals, history, metadata)
/// - `documents/<docId>.json`: individual typed ProjectDocument JSON files
/// - `assets/<filename>`: embedded cover, character, and location image files
class WritingProjectZipCodec {
  const WritingProjectZipCodec._();

  static Uint8List exportZipBytes(WritingProject project) {
    final archive = Archive();
    final assetMap = <String, String>{};

    void maybePackAsset(String localPath) {
      if (localPath.isEmpty || localPath.startsWith('http')) return;
      final file = File(localPath);
      if (!file.existsSync()) return;
      final fileName =
          'assets/${assetMap.length}_${localPath.split('/').last}';
      final bytes = file.readAsBytesSync();
      archive.addFile(ArchiveFile(fileName, bytes.length, bytes));
      assetMap[localPath] = fileName;
    }

    maybePackAsset(project.coverImage);
    for (final doc in project.documents) {
      if (doc.characterDetail?.imagePath.isNotEmpty ?? false) {
        maybePackAsset(doc.characterDetail!.imagePath);
      }
      for (final img in doc.locationDetail?.imagePaths ?? const <String>[]) {
        maybePackAsset(img);
      }
      for (final mapPath
          in doc.locationDetail?.mapAttachments ?? const <String>[]) {
        maybePackAsset(mapPath);
      }
    }

    final manifestBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert({
        'format': 'notely-writing-zip/v2',
        'projectId': project.id,
        'title': project.title,
        'type': project.type.id,
        'documentCount': project.documents.length,
        'exportedAtIso': DateTime.now().toIso8601String(),
        'assets': assetMap,
      }),
    );
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );

    final projectBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(project.toJson()),
    );
    archive.addFile(
      ArchiveFile('project.json', projectBytes.length, projectBytes),
    );

    for (final doc in project.documents) {
      final docBytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(doc.toJson()),
      );
      archive.addFile(
        ArchiveFile('documents/${doc.id}.json', docBytes.length, docBytes),
      );
    }

    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }

  static WritingProject importZipBytes(
    Uint8List zipBytes, {
    String? assetsTargetDirPath,
  }) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    ArchiveFile? projectEntry;
    ArchiveFile? manifestEntry;
    final docEntries = <ArchiveFile>[];
    final assetEntries = <String, ArchiveFile>{};

    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == 'project.json') {
        projectEntry = file;
      } else if (file.name == 'manifest.json') {
        manifestEntry = file;
      } else if (file.name.startsWith('documents/') &&
          file.name.endsWith('.json')) {
        docEntries.add(file);
      } else if (file.name.startsWith('assets/')) {
        assetEntries[file.name] = file;
      }
    }

    if (projectEntry == null) {
      throw const FormatException('Invalid Notely bundle: missing project.json');
    }

    final projectJson =
        jsonDecode(utf8.decode(projectEntry.content as List<int>))
            as Map<String, dynamic>;
    var project = WritingProject.fromJson(projectJson);

    // Restore embedded documents if any were edited separately inside the zip.
    if (docEntries.isNotEmpty) {
      final docsById = <String, ProjectDocument>{
        for (final d in project.documents) d.id: d,
      };
      for (final f in docEntries) {
        final dJson =
            jsonDecode(utf8.decode(f.content as List<int>))
                as Map<String, dynamic>;
        final doc = ProjectDocument.fromJson(dJson);
        if (doc.id.isNotEmpty) docsById[doc.id] = doc;
      }
      project = project.copyWith(documents: docsById.values.toList());
    }

    // Restore packed assets into local directory if provided.
    if (assetsTargetDirPath != null &&
        manifestEntry != null &&
        assetEntries.isNotEmpty) {
      final manifest =
          jsonDecode(utf8.decode(manifestEntry.content as List<int>))
              as Map<String, dynamic>;
      final rawMap = (manifest['assets'] as Map<String, dynamic>? ?? const {})
          .map((k, v) => MapEntry(k, v.toString()));
      final restoredDir = Directory(assetsTargetDirPath);
      if (!restoredDir.existsSync()) restoredDir.createSync(recursive: true);

      final pathRemap = <String, String>{};
      for (final entry in rawMap.entries) {
        final assetFile = assetEntries[entry.value];
        if (assetFile == null) continue;
        final outName = entry.value.replaceFirst('assets/', '');
        final outFile = File('${restoredDir.path}/$outName');
        outFile.writeAsBytesSync(assetFile.content as List<int>);
        pathRemap[entry.key] = outFile.path;
      }

      if (pathRemap.isNotEmpty) {
        project = project.copyWith(
          coverImage: pathRemap[project.coverImage] ?? project.coverImage,
          documents: project.documents.map((doc) {
            var updated = doc;
            if (doc.characterDetail != null) {
              final img = doc.characterDetail!.imagePath;
              if (pathRemap.containsKey(img)) {
                updated = updated.copyWith(
                  characterDetail: doc.characterDetail!
                      .copyWith(imagePath: pathRemap[img]),
                );
              }
            }
            if (doc.locationDetail != null) {
              final imgs = doc.locationDetail!.imagePaths
                  .map((p) => pathRemap[p] ?? p)
                  .toList();
              final maps = doc.locationDetail!.mapAttachments
                  .map((p) => pathRemap[p] ?? p)
                  .toList();
              updated = updated.copyWith(
                locationDetail: doc.locationDetail!.copyWith(
                  imagePaths: imgs,
                  mapAttachments: maps,
                ),
              );
            }
            return updated;
          }).toList(),
        );
      }
    }

    return project;
  }
}

int countWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

/// Story structure beat sheet templates (Plottr / Save the Cat / Hero's Journey).
class StoryStructureTemplates {
  const StoryStructureTemplates._();

  static const List<String> names = [
    'Three-Act Structure',
    'Save the Cat',
    "Hero's Journey",
    'Custom',
  ];

  static List<WritingBeat> build(String templateName) {
    final specs = switch (templateName) {
      'Save the Cat' => const [
          ('Act I', 'Opening Image'),
          ('Act I', 'Theme Stated'),
          ('Act I', 'Set-Up'),
          ('Act I', 'Catalyst'),
          ('Act I', 'Debate'),
          ('Act II', 'Break into Two'),
          ('Act II', 'B Story'),
          ('Act II', 'Fun and Games'),
          ('Act II', 'Midpoint'),
          ('Act II', 'Bad Guys Close In'),
          ('Act II', 'All Is Lost'),
          ('Act II', 'Dark Night of the Soul'),
          ('Act III', 'Break into Three'),
          ('Act III', 'Finale'),
          ('Act III', 'Final Image'),
        ],
      "Hero's Journey" => const [
          ('Act I', 'Ordinary World'),
          ('Act I', 'Call to Adventure'),
          ('Act I', 'Refusal of the Call'),
          ('Act I', 'Meeting the Mentor'),
          ('Act II', 'Crossing the Threshold'),
          ('Act II', 'Tests, Allies, Enemies'),
          ('Act II', 'Approach to the Inmost Cave'),
          ('Act II', 'The Ordeal'),
          ('Act II', 'Reward'),
          ('Act III', 'The Road Back'),
          ('Act III', 'Resurrection'),
          ('Act III', 'Return with the Elixir'),
        ],
      'Custom' => const [
          ('Act I', 'Opening Scene'),
          ('Act II', 'Turning Point'),
          ('Act III', 'Climax & Resolution'),
        ],
      _ => const [
          ('Act I', 'Setup & Ordinary World'),
          ('Act I', 'Inciting Incident'),
          ('Act I', 'Plot Point 1'),
          ('Act II', 'Rising Action'),
          ('Act II', 'Midpoint Reversal'),
          ('Act II', 'Plot Point 2 / Low Point'),
          ('Act III', 'Climax'),
          ('Act III', 'Resolution'),
        ],
    };

    return [
      for (var i = 0; i < specs.length; i++)
        WritingBeat(
          id: 'beat_${templateName.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '_')}_$i',
          act: specs[i].$1,
          title: specs[i].$2,
          templateName: templateName,
          order: i,
        ),
    ];
  }
}

/// Scans scenes for `@Character` mentions and character name appearances.
Map<String, List<WritingScene>> analyzeCharacterAppearances(
  WritingProject project,
) {
  final map = <String, List<WritingScene>>{};
  for (final char in project.characters) {
    final name = char.name.trim();
    if (name.isEmpty) {
      map[char.id] = const [];
      continue;
    }
    final pattern = RegExp(
      '(@${RegExp.escape(name)}|\\b${RegExp.escape(name)}\\b)',
      caseSensitive: false,
    );
    map[char.id] = project.scenes
        .where(
          (s) =>
              pattern.hasMatch(s.bodyText) ||
              pattern.hasMatch(s.synopsis) ||
              pattern.hasMatch(s.title),
        )
        .toList();
  }
  return map;
}

/// Splits a scene into two scenes at [splitOffset] inside `scene.bodyText`.
List<WritingScene> splitSceneInProject(
  List<WritingScene> scenes, {
  required String sceneId,
  required int splitOffset,
  required String secondSceneId,
}) {
  final idx = scenes.indexWhere((s) => s.id == sceneId);
  if (idx < 0) return scenes;
  final target = scenes[idx];
  final clamped = splitOffset.clamp(0, target.bodyText.length);
  final firstText = target.bodyText.substring(0, clamped).trimRight();
  final secondText = target.bodyText.substring(clamped).trimLeft();

  final next = List<WritingScene>.from(scenes);
  next[idx] = target.copyWith(bodyText: firstText);
  next.insert(
    idx + 1,
    WritingScene(
      id: secondSceneId,
      chapterTitle: target.chapterTitle,
      title: '${target.title} (Part 2)',
      status: target.status,
      order: idx + 1,
      bodyText: secondText,
      revisionColor: target.revisionColor,
    ),
  );
  return [
    for (var i = 0; i < next.length; i++) next[i].copyWith(order: i),
  ];
}

/// Merges [sceneId] with the scene immediately after it.
List<WritingScene> mergeWithNextScene(
  List<WritingScene> scenes, {
  required String sceneId,
}) {
  final idx = scenes.indexWhere((s) => s.id == sceneId);
  if (idx < 0 || idx + 1 >= scenes.length) return scenes;
  final current = scenes[idx];
  final following = scenes[idx + 1];
  final combinedBody = [
    current.bodyText.trimRight(),
    following.bodyText.trimLeft(),
  ].where((p) => p.isNotEmpty).join('\n\n');

  final next = List<WritingScene>.from(scenes);
  next[idx] = current.copyWith(
    bodyText: combinedBody,
    snapshots: [...current.snapshots, ...following.snapshots],
  );
  next.removeAt(idx + 1);
  return [
    for (var i = 0; i < next.length; i++) next[i].copyWith(order: i),
  ];
}

class DiffLine {
  const DiffLine(this.prefix, this.text);
  final String prefix; // ' ', '+', '-'
  final String text;
}

List<DiffLine> computeLineDiff(String oldText, String newText) {
  final oldLines = oldText.split('\n');
  final newLines = newText.split('\n');
  final oldSet = oldLines.toSet();
  final newSet = newLines.toSet();
  final out = <DiffLine>[];
  for (final l in oldLines) {
    if (!newSet.contains(l)) {
      out.add(DiffLine('-', l));
    }
  }
  for (final l in newLines) {
    out.add(DiffLine(oldSet.contains(l) ? ' ' : '+', l));
  }
  return out;
}

/// Screenplay element classification for Fountain & PDF rendering.
enum FountainElementType {
  sceneHeading,
  action,
  character,
  parenthetical,
  dialogue,
  transition,
  centered,
}

class FountainLine {
  const FountainLine(this.type, this.text);
  final FountainElementType type;
  final String text;
}

/// Industry-standard Fountain parser and serializer.
class FountainCodec {
  const FountainCodec._();

  static final RegExp _sluglineRegex = RegExp(
    r'^(INT\.|EXT\.|EST\.|INT\./EXT\.|INT/EXT\.|I/E\.)\s*.+',
    caseSensitive: false,
  );
  static final RegExp _transitionRegex = RegExp(
    r'^([A-Z0-9\s]+TO:|FADE IN:|FADE OUT\.|CUT TO:|SMASH CUT TO:|DISSOLVE TO:)$',
  );

  static List<FountainLine> classifyLines(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final result = <FountainLine>[];
    var inDialogue = false;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        inDialogue = false;
        continue;
      }

      if (trimmed.startsWith('>') && trimmed.endsWith('<')) {
        result.add(
          FountainLine(
            FountainElementType.centered,
            trimmed.substring(1, trimmed.length - 1).trim(),
          ),
        );
        inDialogue = false;
      } else if (trimmed.startsWith('.') && trimmed.length > 1) {
        result.add(
          FountainLine(
            FountainElementType.sceneHeading,
            trimmed.substring(1).trim().toUpperCase(),
          ),
        );
        inDialogue = false;
      } else if (_sluglineRegex.hasMatch(trimmed)) {
        result.add(
          FountainLine(FountainElementType.sceneHeading, trimmed.toUpperCase()),
        );
        inDialogue = false;
      } else if (trimmed.startsWith('>') && !trimmed.endsWith('<')) {
        result.add(
          FountainLine(
            FountainElementType.transition,
            trimmed.substring(1).trim().toUpperCase(),
          ),
        );
        inDialogue = false;
      } else if (_transitionRegex.hasMatch(trimmed)) {
        result.add(FountainLine(FountainElementType.transition, trimmed));
        inDialogue = false;
      } else if (inDialogue && trimmed.startsWith('(') && trimmed.endsWith(')')) {
        result.add(FountainLine(FountainElementType.parenthetical, trimmed));
      } else if (inDialogue) {
        result.add(FountainLine(FountainElementType.dialogue, trimmed));
      } else if (_looksLikeCharacterCue(trimmed, lines, i)) {
        final name = trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
        result.add(
          FountainLine(FountainElementType.character, name.toUpperCase()),
        );
        inDialogue = true;
      } else {
        result.add(FountainLine(FountainElementType.action, trimmed));
        inDialogue = false;
      }
    }
    return result;
  }

  static bool _looksLikeCharacterCue(
    String trimmed,
    List<String> lines,
    int index,
  ) {
    if (trimmed.startsWith('@')) return true;
    final prevEmpty = index == 0 || lines[index - 1].trim().isEmpty;
    final hasNext = index + 1 < lines.length && lines[index + 1].trim().isNotEmpty;
    final clean = trimmed.replaceAll(RegExp(r'\s*\(.*\)$'), '');
    final isUpper = clean == clean.toUpperCase() && RegExp('[A-Z]').hasMatch(clean);
    return prevEmpty && hasNext && isUpper && clean.length <= 42;
  }

  static WritingProject parse(
    String fountainText, {
    required String projectId,
    String fallbackTitle = 'Imported Screenplay',
  }) {
    final normalized = fountainText.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    var title = fallbackTitle;
    var author = 'Author';
    var bodyStart = 0;

    // Parse Fountain title-page key: value headers before first blank line
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) {
        bodyStart = i + 1;
        break;
      }
      final colon = line.indexOf(':');
      if (colon > 0) {
        final key = line.substring(0, colon).trim().toLowerCase();
        final val = line.substring(colon + 1).trim();
        if (key == 'title' && val.isNotEmpty) title = val;
        if (key == 'author' && val.isNotEmpty) author = val;
      } else {
        bodyStart = 0;
        break;
      }
    }

    final bodyLines = lines.sublist(bodyStart);
    final scenes = <WritingScene>[];
    var currentTitle = 'INT. OPENING SCENE - DAY';
    final buffer = StringBuffer();
    var sceneIdx = 0;

    void flushScene() {
      final content = buffer.toString().trim();
      if (content.isEmpty && scenes.isNotEmpty) return;
      sceneIdx++;
      scenes.add(
        WritingScene(
          id: 'scene_$sceneIdx',
          chapterTitle: 'Script',
          title: currentTitle,
          sceneNumber: '$sceneIdx',
          order: scenes.length,
          bodyText: content.isEmpty ? currentTitle : content,
        ),
      );
      buffer.clear();
    }

    for (final rawLine in bodyLines) {
      final trimmed = rawLine.trim();
      if (_sluglineRegex.hasMatch(trimmed) ||
          (trimmed.startsWith('.') && trimmed.length > 1)) {
        if (buffer.isNotEmpty) {
          flushScene();
        }
        currentTitle = trimmed.startsWith('.')
            ? trimmed.substring(1).trim().toUpperCase()
            : trimmed.toUpperCase();
        buffer.writeln(currentTitle);
      } else {
        buffer.writeln(rawLine);
      }
    }
    flushScene();

    return WritingProject(
      id: projectId,
      type: WritingProjectType.screenplay,
      title: title,
      author: author,
      wordGoal: 22000,
      scenes: scenes,
      beats: StoryStructureTemplates.build('Save the Cat'),
    );
  }

  static String export(WritingProject project) {
    final buf = StringBuffer();
    buf.writeln('Title: ${project.title}');
    buf.writeln('Credit: Written by');
    buf.writeln('Author: ${project.author}');
    if (project.logline.isNotEmpty) {
      buf.writeln('Notes: ${project.logline}');
    }
    buf.writeln();

    final sorted = [...project.scenes]..sort((a, b) => a.order.compareTo(b.order));
    for (var i = 0; i < sorted.length; i++) {
      final s = sorted[i];
      final numSuffix = project.autoNumberScenes
          ? ' #${s.sceneNumber.isNotEmpty ? s.sceneNumber : '${i + 1}'}#'
          : '';
      final body = s.bodyText.trim();
      if (!body.toUpperCase().startsWith('INT.') &&
          !body.toUpperCase().startsWith('EXT.') &&
          s.title.isNotEmpty) {
        buf.writeln('.${s.title.toUpperCase()}$numSuffix');
      } else if (numSuffix.isNotEmpty && body.contains('\n')) {
        final firstNewline = body.indexOf('\n');
        buf.writeln('${body.substring(0, firstNewline)}$numSuffix');
        buf.writeln(body.substring(firstNewline + 1));
        buf.writeln();
        continue;
      }
      buf.writeln(body);
      buf.writeln();
    }
    return buf.toString().trimRight();
  }
}

/// Compiles Novel & Screenplay projects to Markdown, Fountain, DOCX, and PDF.
class WritingExportService {
  const WritingExportService._();

  static String exportMarkdown(WritingProject project) {
    final buf = StringBuffer();
    buf.writeln('# ${project.title}');
    if (project.author.isNotEmpty) buf.writeln('_by ${project.author}_');
    if (project.logline.isNotEmpty) {
      buf.writeln('\n> ${project.logline}');
    }
    if (project.synopsis.isNotEmpty) {
      buf.writeln('\n## Synopsis\n${project.synopsis}');
    }
    buf.writeln();

    final sorted = [...project.scenes]..sort((a, b) => a.order.compareTo(b.order));
    String? lastChapter;
    for (var i = 0; i < sorted.length; i++) {
      final scene = sorted[i];
      if (scene.chapterTitle.isNotEmpty && scene.chapterTitle != lastChapter) {
        lastChapter = scene.chapterTitle;
        buf.writeln('## ${scene.chapterTitle}\n');
      }
      final numLabel = project.autoNumberScenes
          ? '[${scene.sceneNumber.isNotEmpty ? scene.sceneNumber : i + 1}] '
          : '';
      buf.writeln('### $numLabel${scene.title}');
      buf.writeln();
      buf.writeln(scene.bodyText.trim());
      buf.writeln();
    }
    return buf.toString();
  }

  static String exportFountain(WritingProject project) =>
      FountainCodec.export(project);

  /// Generates a valid OOXML `.docx` archive offline using `package:archive`.
  static Uint8List exportDocxBytes(WritingProject project) {
    String xmlEscape(String input) => input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');

    final paragraphs = StringBuffer();
    void addPara(String text, {bool bold = false, int szHalfPt = 24}) {
      paragraphs.write(
        '<w:p><w:r><w:rPr>'
        '${bold ? '<w:b/>' : ''}'
        '<w:sz w:val="$szHalfPt"/>'
        '</w:rPr><w:t xml:space="preserve">${xmlEscape(text)}</w:t></w:r></w:p>',
      );
    }

    addPara(project.title, bold: true, szHalfPt: 36);
    if (project.author.isNotEmpty) {
      addPara('by ${project.author}');
    }
    if (project.logline.isNotEmpty) {
      addPara(project.logline, szHalfPt: 22);
    }

    final sorted = [...project.scenes]..sort((a, b) => a.order.compareTo(b.order));
    String? lastChapter;
    for (final scene in sorted) {
      if (scene.chapterTitle.isNotEmpty && scene.chapterTitle != lastChapter) {
        lastChapter = scene.chapterTitle;
        addPara(scene.chapterTitle, bold: true, szHalfPt: 28);
      }
      addPara(scene.title, bold: true);
      for (final line in scene.bodyText.split('\n')) {
        addPara(line);
      }
    }

    const contentTypes = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';

    const rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    $paragraphs
  </w:body>
</w:document>''';

    final archive = Archive();
    void addFile(String path, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addFile('[Content_Types].xml', contentTypes);
    addFile('_rels/.rels', rels);
    addFile('word/document.xml', documentXml);

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded ?? const <int>[]);
  }

  /// Renders either industry-standard US Letter Screenplay PDF (Courier 12pt,
  /// 1.5" left margin, indented character/dialogue/parenthetical blocks) or
  /// Novel Manuscript PDF.
  static Future<Uint8List> exportPdfBytes(WritingProject project) async {
    final doc = pw.Document(title: project.title, author: project.author);
    final sorted = [...project.scenes]..sort((a, b) => a.order.compareTo(b.order));

    if (project.type == WritingProjectType.screenplay) {
      final courier = pw.Font.courier();
      final courierBold = pw.Font.courierBold();
      const ptPerInch = PdfPageFormat.inch;

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.only(
            left: 1.5 * ptPerInch,
            right: 1.0 * ptPerInch,
            top: 1.0 * ptPerInch,
            bottom: 1.0 * ptPerInch,
          ),
          header: (ctx) => ctx.pageNumber == 1
              ? pw.SizedBox()
              : pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                    '${ctx.pageNumber}.',
                    style: pw.TextStyle(font: courier, fontSize: 12),
                  ),
                ),
          build: (_) {
            final widgets = <pw.Widget>[
              pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 120),
                  child: pw.Column(
                    children: [
                      pw.Text(
                        project.title.toUpperCase(),
                        style: pw.TextStyle(font: courierBold, fontSize: 16),
                      ),
                      pw.SizedBox(height: 16),
                      pw.Text(
                        'Written by',
                        style: pw.TextStyle(font: courier, fontSize: 12),
                      ),
                      pw.SizedBox(height: 8),
                      pw.Text(
                        project.author,
                        style: pw.TextStyle(font: courier, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              pw.NewPage(),
            ];

            for (var sIdx = 0; sIdx < sorted.length; sIdx++) {
              final scene = sorted[sIdx];
              final sceneNum = scene.sceneNumber.isNotEmpty
                  ? scene.sceneNumber
                  : '${sIdx + 1}';
              final classified = FountainCodec.classifyLines(scene.bodyText);
              var showedSlugline = false;

              for (final line in classified) {
                switch (line.type) {
                  case FountainElementType.sceneHeading:
                    showedSlugline = true;
                    final label = project.autoNumberScenes
                        ? '$sceneNum   ${line.text}'
                        : line.text;
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
                        child: pw.Text(
                          label,
                          style: pw.TextStyle(font: courierBold, fontSize: 12),
                        ),
                      ),
                    );
                  case FountainElementType.character:
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(
                          left: 2.2 * ptPerInch,
                          top: 10,
                        ),
                        child: pw.Text(
                          line.text,
                          style: pw.TextStyle(font: courier, fontSize: 12),
                        ),
                      ),
                    );
                  case FountainElementType.parenthetical:
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(
                          left: 1.6 * ptPerInch,
                          right: 1.4 * ptPerInch,
                        ),
                        child: pw.Text(
                          line.text,
                          style: pw.TextStyle(font: courier, fontSize: 12),
                        ),
                      ),
                    );
                  case FountainElementType.dialogue:
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(
                          left: 1.0 * ptPerInch,
                          right: 1.5 * ptPerInch,
                          bottom: 2,
                        ),
                        child: pw.Text(
                          line.text,
                          style: pw.TextStyle(font: courier, fontSize: 12),
                        ),
                      ),
                    );
                  case FountainElementType.transition:
                    widgets.add(
                      pw.Align(
                        alignment: pw.Alignment.centerRight,
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 10),
                          child: pw.Text(
                            line.text,
                            style: pw.TextStyle(font: courier, fontSize: 12),
                          ),
                        ),
                      ),
                    );
                  case FountainElementType.centered:
                    widgets.add(
                      pw.Center(
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 6),
                          child: pw.Text(
                            line.text,
                            style: pw.TextStyle(font: courier, fontSize: 12),
                          ),
                        ),
                      ),
                    );
                  case FountainElementType.action:
                    if (!showedSlugline && scene.title.isNotEmpty) {
                      showedSlugline = true;
                      final heading = project.autoNumberScenes
                          ? '$sceneNum   ${scene.title.toUpperCase()}'
                          : scene.title.toUpperCase();
                      widgets.add(
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
                          child: pw.Text(
                            heading,
                            style: pw.TextStyle(font: courierBold, fontSize: 12),
                          ),
                        ),
                      );
                    }
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 8),
                        child: pw.Text(
                          line.text,
                          style: pw.TextStyle(font: courier, fontSize: 12),
                        ),
                      ),
                    );
                }
              }
            }
            return widgets;
          },
        ),
      );
    } else {
      final times = pw.Font.times();
      final timesBold = pw.Font.timesBold();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(PdfPageFormat.inch),
          build: (_) {
            final widgets = <pw.Widget>[
              pw.Center(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 140, bottom: 24),
                  child: pw.Column(
                    children: [
                      pw.Text(
                        project.title,
                        style: pw.TextStyle(font: timesBold, fontSize: 24),
                      ),
                      pw.SizedBox(height: 12),
                      pw.Text(
                        'by ${project.author}',
                        style: pw.TextStyle(font: times, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              pw.NewPage(),
            ];

            String? lastChapter;
            for (final scene in sorted) {
              if (scene.chapterTitle.isNotEmpty &&
                  scene.chapterTitle != lastChapter) {
                lastChapter = scene.chapterTitle;
                widgets.add(
                  pw.Center(
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 24, bottom: 16),
                      child: pw.Text(
                        scene.chapterTitle,
                        style: pw.TextStyle(font: timesBold, fontSize: 18),
                      ),
                    ),
                  ),
                );
              } else {
                widgets.add(
                  pw.Center(
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 10),
                      child: pw.Text(
                        '* * *',
                        style: pw.TextStyle(font: times, fontSize: 12),
                      ),
                    ),
                  ),
                );
              }
              for (final para in scene.bodyText.split('\n\n')) {
                final trimmed = para.trim();
                if (trimmed.isEmpty) continue;
                widgets.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 10),
                    child: pw.Text(
                      trimmed,
                      textAlign: pw.TextAlign.justify,
                      style: pw.TextStyle(
                        font: times,
                        fontSize: 12,
                        lineSpacing: 4,
                      ),
                    ),
                  ),
                );
              }
            }
            return widgets;
          },
        ),
      );
    }

    return doc.save();
  }
}
