import 'dart:math' as math;

enum ProjectDocumentCategory {
  story('Story'),
  worldOfStory('World of story'),
  structureAndNotes('Structure and notes');

  const ProjectDocumentCategory(this.label);
  final String label;
}

enum ProjectDocumentType {
  // Story
  screenplay(
    id: 'screenplay',
    label: 'Screenplay',
    category: ProjectDocumentCategory.story,
    description:
        'Industry-standard screenplay with paper pagination, 16-element toolbar, scene cards, analysis, and Fountain/PDF export.',
    defaultName: 'Untitled Screenplay',
  ),
  novel(
    id: 'novel',
    label: 'Novel',
    category: ProjectDocumentCategory.story,
    description:
        'Multi-chapter manuscript with 3-pane binder, distraction-free editor, corkboard, outline, snapshots, and compile export.',
    defaultName: 'Untitled Novel',
  ),
  comicBook(
    id: 'comic_book',
    label: 'Comic book',
    category: ProjectDocumentCategory.story,
    description:
        'Script format preset built on the screenplay engine (Page, Panel, Caption, Dialogue, SFX — text script only, no drawing tools).',
    defaultName: 'Untitled Comic Script',
    isScreenplayPreset: true,
  ),
  audioplay(
    id: 'audioplay',
    label: 'Audioplay',
    category: ProjectDocumentCategory.story,
    description:
        'Audio drama preset built on the screenplay engine (Cue, Music, SFX, Voice/Character, Dialogue) with clean PDF/text export.',
    defaultName: 'Untitled Audioplay',
    isScreenplayPreset: true,
  ),
  stageplay(
    id: 'stageplay',
    label: 'Stageplay',
    category: ProjectDocumentCategory.story,
    description:
        'Theatre play preset built on the screenplay engine (Act, Scene, Stage Direction, Character, Dialogue) with stage margins.',
    defaultName: 'Untitled Stageplay',
    isScreenplayPreset: true,
  ),

  // World of story
  character(
    id: 'character',
    label: 'Character',
    category: ProjectDocumentCategory.worldOfStory,
    description:
        'Character profile sheet with aliases, role, age, appearance, personality, backstory, goals, flaws, arc, relationships & appearances.',
    defaultName: 'New Character',
  ),
  location(
    id: 'location',
    label: 'Location',
    category: ProjectDocumentCategory.worldOfStory,
    description:
        'Setting sheet with description, reference images, map attachments, sub-locations, custom fields & scene appearances.',
    defaultName: 'New Location',
  ),
  world(
    id: 'world',
    label: 'World',
    category: ProjectDocumentCategory.worldOfStory,
    description:
        'Worldbuilding bible with starter sections for History, Magic/Tech, Cultures, Factions, and Rules.',
    defaultName: 'World Bible',
  ),

  // Structure & notes
  outline(
    id: 'outline',
    label: 'Outline',
    category: ProjectDocumentCategory.structureAndNotes,
    description: 'Hierarchical scene & chapter outline with status, POV & word targets.',
    defaultName: 'Story Outline',
  ),
  beatSheet(
    id: 'beat_sheet',
    label: 'Beat sheet',
    category: ProjectDocumentCategory.structureAndNotes,
    description:
        'Structured story beats (Three-Act, Save the Cat, Hero\'s Journey, or Custom) linked to scenes.',
    defaultName: 'Beat Sheet',
  ),
  indexCardsBoard(
    id: 'index_cards',
    label: 'Index cards board',
    category: ProjectDocumentCategory.structureAndNotes,
    description: 'Drag-and-drop corkboard of scene & plot index cards.',
    defaultName: 'Index Cards',
  ),
  researchNotes(
    id: 'research_notes',
    label: 'Research notes',
    category: ProjectDocumentCategory.structureAndNotes,
    description: 'Reference links, attachments, clippings, and source notes.',
    defaultName: 'Research Notes',
  ),
  timeline(
    id: 'timeline',
    label: 'Timeline',
    category: ProjectDocumentCategory.structureAndNotes,
    description:
        'Story timeline supporting both calendar dates and custom in-world dates linked to scenes, characters & locations.',
    defaultName: 'Story Timeline',
  ),
  whiteboard(
    id: 'whiteboard',
    label: 'Whiteboard',
    category: ProjectDocumentCategory.structureAndNotes,
    description: 'Freeform infinite canvas embedded cleanly inside your project.',
    defaultName: 'Project Whiteboard',
  ),
  genericNote(
    id: 'generic_note',
    label: 'Generic note',
    category: ProjectDocumentCategory.structureAndNotes,
    description: 'Clean Notely document note for brainstorms, logs, or misc writing.',
    defaultName: 'Project Note',
  );

  const ProjectDocumentType({
    required this.id,
    required this.label,
    required this.category,
    required this.description,
    required this.defaultName,
    this.isScreenplayPreset = false,
  });

  final String id;
  final String label;
  final ProjectDocumentCategory category;
  final String description;
  final String defaultName;
  final bool isScreenplayPreset;

  static ProjectDocumentType fromId(String? value) {
    for (final t in ProjectDocumentType.values) {
      if (t.id == value) return t;
    }
    return ProjectDocumentType.genericNote;
  }
}

/// All 16 elements in the Screenplay Editor top element toolbar (Item 19).
enum ScreenplayElementType {
  scene('scene', 'Scene', 'Ctrl+1', 'INT. LOCATION - DAY'),
  action('action', 'Action', 'Ctrl+2', 'Action description...'),
  character('character', 'Character', 'Ctrl+3', 'CHARACTER'),
  parenthetical('parenthetical', 'Parenthetical', 'Ctrl+4', '(beat)'),
  dialogue('dialogue', 'Dialogue', 'Ctrl+5', 'Spoken dialogue...'),
  transition('transition', 'Transition', 'Ctrl+6', 'CUT TO:'),
  shot('shot', 'Shot', 'Ctrl+7', 'CLOSE ON - SUBJECT'),
  text('text', 'Text', 'Ctrl+8', 'Free text block...'),
  note('note', 'Note', 'Ctrl+9', '[[Production or script note]]'),
  outline('outline', 'Outline', 'Ctrl+0', '# Sequence / beat heading'),
  newAct('new_act', 'New Act', 'Ctrl+Shift+A', 'ACT I'),
  endAct('end_act', 'End Act', 'Ctrl+Shift+E', 'END OF ACT I'),
  lyrics('lyrics', 'Lyrics', 'Ctrl+Shift+L', '~ Sung lyrics ~'),
  image('image', 'Image', 'Ctrl+Shift+I', 'Image caption / file path'),
  sequence('sequence', 'Sequence', 'Ctrl+Shift+Q', 'SEQUENCE: Title'),
  dualDialogue('dual_dialogue', 'Dual dialogue', 'Ctrl+Shift+D', 'Simultaneous dialogue');

  const ScreenplayElementType(
    this.id,
    this.label,
    this.shortcut,
    this.placeholder,
  );

  final String id;
  final String label;
  final String shortcut;
  final String placeholder;

  static ScreenplayElementType fromId(String? value) {
    for (final e in ScreenplayElementType.values) {
      if (e.id == value) return e;
    }
    return ScreenplayElementType.action;
  }

  /// Standard Tab cycling order for screenplay writing.
  ScreenplayElementType nextOnTab() {
    switch (this) {
      case ScreenplayElementType.scene:
        return ScreenplayElementType.action;
      case ScreenplayElementType.action:
        return ScreenplayElementType.character;
      case ScreenplayElementType.character:
        return ScreenplayElementType.dialogue;
      case ScreenplayElementType.parenthetical:
        return ScreenplayElementType.dialogue;
      case ScreenplayElementType.dialogue:
        return ScreenplayElementType.parenthetical;
      case ScreenplayElementType.transition:
        return ScreenplayElementType.scene;
      default:
        return ScreenplayElementType.action;
    }
  }

  /// Standard Enter continuation element.
  ScreenplayElementType nextOnEnter() {
    switch (this) {
      case ScreenplayElementType.scene:
      case ScreenplayElementType.transition:
      case ScreenplayElementType.shot:
      case ScreenplayElementType.newAct:
      case ScreenplayElementType.endAct:
      case ScreenplayElementType.sequence:
        return ScreenplayElementType.action;
      case ScreenplayElementType.character:
        return ScreenplayElementType.dialogue;
      case ScreenplayElementType.parenthetical:
        return ScreenplayElementType.dialogue;
      case ScreenplayElementType.dialogue:
        return ScreenplayElementType.action;
      case ScreenplayElementType.action:
        return ScreenplayElementType.action;
      default:
        return this;
    }
  }
}

class ScreenplayBlockLine {
  const ScreenplayBlockLine({
    required this.id,
    required this.type,
    required this.text,
    this.secondCharacter = '',
    this.secondDialogue = '',
    this.sceneNumber = '',
    this.revisionColorId = 'white',
    this.imagePath = '',
    this.isStarredRevision = false,
  });

  factory ScreenplayBlockLine.fromJson(Map<String, dynamic> json) =>
      ScreenplayBlockLine(
        id: json['id']?.toString() ?? '',
        type: ScreenplayElementType.fromId(json['type']?.toString()),
        text: json['text']?.toString() ?? '',
        secondCharacter: json['secondCharacter']?.toString() ?? '',
        secondDialogue: json['secondDialogue']?.toString() ?? '',
        sceneNumber: json['sceneNumber']?.toString() ?? '',
        revisionColorId: json['revisionColorId']?.toString() ?? 'white',
        imagePath: json['imagePath']?.toString() ?? '',
        isStarredRevision: json['isStarredRevision'] as bool? ?? false,
      );

  final String id;
  final ScreenplayElementType type;
  final String text;
  final String secondCharacter;
  final String secondDialogue;
  final String sceneNumber;
  final String revisionColorId;
  final String imagePath;
  final bool isStarredRevision;

  ScreenplayBlockLine copyWith({
    ScreenplayElementType? type,
    String? text,
    String? secondCharacter,
    String? secondDialogue,
    String? sceneNumber,
    String? revisionColorId,
    String? imagePath,
    bool? isStarredRevision,
  }) =>
      ScreenplayBlockLine(
        id: id,
        type: type ?? this.type,
        text: text ?? this.text,
        secondCharacter: secondCharacter ?? this.secondCharacter,
        secondDialogue: secondDialogue ?? this.secondDialogue,
        sceneNumber: sceneNumber ?? this.sceneNumber,
        revisionColorId: revisionColorId ?? this.revisionColorId,
        imagePath: imagePath ?? this.imagePath,
        isStarredRevision: isStarredRevision ?? this.isStarredRevision,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.id,
        'text': text,
        if (secondCharacter.isNotEmpty) 'secondCharacter': secondCharacter,
        if (secondDialogue.isNotEmpty) 'secondDialogue': secondDialogue,
        if (sceneNumber.isNotEmpty) 'sceneNumber': sceneNumber,
        if (revisionColorId != 'white') 'revisionColorId': revisionColorId,
        if (imagePath.isNotEmpty) 'imagePath': imagePath,
        if (isStarredRevision) 'isStarredRevision': true,
      };
}

class ScriptCommentReply {
  const ScriptCommentReply({
    required this.id,
    required this.author,
    required this.body,
    required this.createdAtIso,
  });

  factory ScriptCommentReply.fromJson(Map<String, dynamic> json) =>
      ScriptCommentReply(
        id: json['id']?.toString() ?? '',
        author: json['author']?.toString() ?? 'Author',
        body: json['body']?.toString() ?? '',
        createdAtIso: json['createdAtIso']?.toString() ?? '',
      );

  final String id;
  final String author;
  final String body;
  final String createdAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'author': author,
        'body': body,
        'createdAtIso': createdAtIso,
      };
}

class ScriptCommentThread {
  const ScriptCommentThread({
    required this.id,
    required this.lineId,
    required this.excerpt,
    required this.author,
    required this.body,
    required this.createdAtIso,
    this.startOffset = 0,
    this.endOffset = 0,
    this.resolved = false,
    this.replies = const [],
  });

  factory ScriptCommentThread.fromJson(Map<String, dynamic> json) =>
      ScriptCommentThread(
        id: json['id']?.toString() ?? '',
        lineId: json['lineId']?.toString() ?? '',
        excerpt: json['excerpt']?.toString() ?? '',
        author: json['author']?.toString() ?? 'Author',
        body: json['body']?.toString() ?? '',
        createdAtIso: json['createdAtIso']?.toString() ?? '',
        startOffset: (json['startOffset'] as num?)?.toInt() ?? 0,
        endOffset: (json['endOffset'] as num?)?.toInt() ?? 0,
        resolved: json['resolved'] as bool? ?? false,
        replies: (json['replies'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ScriptCommentReply.fromJson)
            .toList(),
      );

  final String id;
  final String lineId;
  final String excerpt;
  final String author;
  final String body;
  final String createdAtIso;
  final int startOffset;
  final int endOffset;
  final bool resolved;
  final List<ScriptCommentReply> replies;

  ScriptCommentThread copyWith({
    bool? resolved,
    List<ScriptCommentReply>? replies,
  }) =>
      ScriptCommentThread(
        id: id,
        lineId: lineId,
        excerpt: excerpt,
        author: author,
        body: body,
        createdAtIso: createdAtIso,
        startOffset: startOffset,
        endOffset: endOffset,
        resolved: resolved ?? this.resolved,
        replies: replies ?? this.replies,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'lineId': lineId,
        'excerpt': excerpt,
        'author': author,
        'body': body,
        'createdAtIso': createdAtIso,
        'startOffset': startOffset,
        'endOffset': endOffset,
        'resolved': resolved,
        'replies': replies.map((r) => r.toJson()).toList(),
      };
}

class ProjectFolder {
  const ProjectFolder({
    required this.id,
    required this.name,
    this.parentFolderId = '',
    this.order = 0,
  });

  factory ProjectFolder.fromJson(Map<String, dynamic> json) => ProjectFolder(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Folder',
        parentFolderId: json['parentFolderId']?.toString() ?? '',
        order: (json['order'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String name;
  final String parentFolderId;
  final int order;

  ProjectFolder copyWith({String? name, String? parentFolderId, int? order}) =>
      ProjectFolder(
        id: id,
        name: name ?? this.name,
        parentFolderId: parentFolderId ?? this.parentFolderId,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'parentFolderId': parentFolderId,
        'order': order,
      };
}

class CharacterRelationshipLink {
  const CharacterRelationshipLink({
    required this.targetDocId,
    required this.targetName,
    required this.relationLabel,
  });

  factory CharacterRelationshipLink.fromJson(Map<String, dynamic> json) =>
      CharacterRelationshipLink(
        targetDocId: json['targetDocId']?.toString() ?? '',
        targetName: json['targetName']?.toString() ?? '',
        relationLabel: json['relationLabel']?.toString() ?? '',
      );

  final String targetDocId;
  final String targetName;
  final String relationLabel;

  Map<String, dynamic> toJson() => {
        'targetDocId': targetDocId,
        'targetName': targetName,
        'relationLabel': relationLabel,
      };
}

class CharacterProfileDetail {
  const CharacterProfileDetail({
    this.aliases = '',
    this.role = 'Supporting',
    this.age = '',
    this.appearance = '',
    this.personality = '',
    this.backstory = '',
    this.goals = '',
    this.flaws = '',
    this.arc = '',
    this.imagePath = '',
    this.notes = '',
    this.relationships = const [],
    this.customFields = const {},
  });

  factory CharacterProfileDetail.fromJson(Map<String, dynamic> json) =>
      CharacterProfileDetail(
        aliases: json['aliases']?.toString() ?? '',
        role: json['role']?.toString() ?? 'Supporting',
        age: json['age']?.toString() ?? '',
        appearance: json['appearance']?.toString() ?? '',
        personality: json['personality']?.toString() ?? '',
        backstory: json['backstory']?.toString() ?? '',
        goals: json['goals']?.toString() ?? '',
        flaws: json['flaws']?.toString() ?? '',
        arc: json['arc']?.toString() ?? '',
        imagePath: json['imagePath']?.toString() ?? '',
        notes: json['notes']?.toString() ?? '',
        relationships: (json['relationships'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CharacterRelationshipLink.fromJson)
            .toList(),
        customFields: (json['customFields'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, v?.toString() ?? '')),
      );

  final String aliases;
  final String role;
  final String age;
  final String appearance;
  final String personality;
  final String backstory;
  final String goals;
  final String flaws;
  final String arc;
  final String imagePath;
  final String notes;
  final List<CharacterRelationshipLink> relationships;
  final Map<String, String> customFields;

  CharacterProfileDetail copyWith({
    String? aliases,
    String? role,
    String? age,
    String? appearance,
    String? personality,
    String? backstory,
    String? goals,
    String? flaws,
    String? arc,
    String? imagePath,
    String? notes,
    List<CharacterRelationshipLink>? relationships,
    Map<String, String>? customFields,
  }) =>
      CharacterProfileDetail(
        aliases: aliases ?? this.aliases,
        role: role ?? this.role,
        age: age ?? this.age,
        appearance: appearance ?? this.appearance,
        personality: personality ?? this.personality,
        backstory: backstory ?? this.backstory,
        goals: goals ?? this.goals,
        flaws: flaws ?? this.flaws,
        arc: arc ?? this.arc,
        imagePath: imagePath ?? this.imagePath,
        notes: notes ?? this.notes,
        relationships: relationships ?? this.relationships,
        customFields: customFields ?? this.customFields,
      );

  Map<String, dynamic> toJson() => {
        'aliases': aliases,
        'role': role,
        'age': age,
        'appearance': appearance,
        'personality': personality,
        'backstory': backstory,
        'goals': goals,
        'flaws': flaws,
        'arc': arc,
        'imagePath': imagePath,
        'notes': notes,
        'relationships': relationships.map((r) => r.toJson()).toList(),
        'customFields': customFields,
      };
}

class LocationProfileDetail {
  const LocationProfileDetail({
    this.description = '',
    this.imagePaths = const [],
    this.mapAttachments = const [],
    this.subLocations = const [],
    this.customFields = const {},
  });

  factory LocationProfileDetail.fromJson(Map<String, dynamic> json) =>
      LocationProfileDetail(
        description: json['description']?.toString() ?? '',
        imagePaths: (json['imagePaths'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        mapAttachments: (json['mapAttachments'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        subLocations: (json['subLocations'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        customFields: (json['customFields'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, v?.toString() ?? '')),
      );

  final String description;
  final List<String> imagePaths;
  final List<String> mapAttachments;
  final List<String> subLocations;
  final Map<String, String> customFields;

  LocationProfileDetail copyWith({
    String? description,
    List<String>? imagePaths,
    List<String>? mapAttachments,
    List<String>? subLocations,
    Map<String, String>? customFields,
  }) =>
      LocationProfileDetail(
        description: description ?? this.description,
        imagePaths: imagePaths ?? this.imagePaths,
        mapAttachments: mapAttachments ?? this.mapAttachments,
        subLocations: subLocations ?? this.subLocations,
        customFields: customFields ?? this.customFields,
      );

  Map<String, dynamic> toJson() => {
        'description': description,
        'imagePaths': imagePaths,
        'mapAttachments': mapAttachments,
        'subLocations': subLocations,
        'customFields': customFields,
      };
}

class WorldProfileDetail {
  const WorldProfileDetail({
    this.history = '',
    this.magicTech = '',
    this.cultures = '',
    this.factions = '',
    this.rules = '',
    this.extraNotes = '',
  });

  factory WorldProfileDetail.starter() => const WorldProfileDetail(
        history: 'Foundational eras, turning points, and historical conflicts.',
        magicTech: 'Rules, costs, limitations, and daily impact of magic or tech.',
        cultures: 'Customs, languages, values, and social hierarchies.',
        factions: 'Organizations, alliances, rivalries, and goals.',
        rules: 'Continuity rules and non-negotiable constraints of the setting.',
      );

  factory WorldProfileDetail.fromJson(Map<String, dynamic> json) =>
      WorldProfileDetail(
        history: json['history']?.toString() ?? '',
        magicTech: json['magicTech']?.toString() ?? '',
        cultures: json['cultures']?.toString() ?? '',
        factions: json['factions']?.toString() ?? '',
        rules: json['rules']?.toString() ?? '',
        extraNotes: json['extraNotes']?.toString() ?? '',
      );

  final String history;
  final String magicTech;
  final String cultures;
  final String factions;
  final String rules;
  final String extraNotes;

  WorldProfileDetail copyWith({
    String? history,
    String? magicTech,
    String? cultures,
    String? factions,
    String? rules,
    String? extraNotes,
  }) =>
      WorldProfileDetail(
        history: history ?? this.history,
        magicTech: magicTech ?? this.magicTech,
        cultures: cultures ?? this.cultures,
        factions: factions ?? this.factions,
        rules: rules ?? this.rules,
        extraNotes: extraNotes ?? this.extraNotes,
      );

  Map<String, dynamic> toJson() => {
        'history': history,
        'magicTech': magicTech,
        'cultures': cultures,
        'factions': factions,
        'rules': rules,
        'extraNotes': extraNotes,
      };
}

class StoryTimelineItem {
  const StoryTimelineItem({
    required this.id,
    required this.title,
    this.startDateIso = '',
    this.endDateIso = '',
    this.inWorldDate = 'Year 1, Day 1',
    this.sequenceOrder = 1,
    this.track = 'Main Plot',
    this.summary = '',
    this.linkedSceneDocId = '',
    this.linkedCharacterDocIds = const [],
    this.linkedLocationDocId = '',
    this.dependsOnItemId = '',
  });

  factory StoryTimelineItem.fromJson(Map<String, dynamic> json) =>
      StoryTimelineItem(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Event',
        startDateIso: json['startDateIso']?.toString() ?? '',
        endDateIso: json['endDateIso']?.toString() ?? '',
        inWorldDate: json['inWorldDate']?.toString() ?? 'Year 1, Day 1',
        sequenceOrder: (json['sequenceOrder'] as num?)?.toInt() ?? 1,
        track: json['track']?.toString() ?? 'Main Plot',
        summary: json['summary']?.toString() ?? '',
        linkedSceneDocId: json['linkedSceneDocId']?.toString() ?? '',
        linkedCharacterDocIds:
            (json['linkedCharacterDocIds'] as List<dynamic>? ?? const [])
                .map((e) => e.toString())
                .toList(),
        linkedLocationDocId: json['linkedLocationDocId']?.toString() ?? '',
        dependsOnItemId: json['dependsOnItemId']?.toString() ?? '',
      );

  final String id;
  final String title;
  final String startDateIso;
  final String endDateIso;
  final String inWorldDate;
  final int sequenceOrder;
  final String track;
  final String summary;
  final String linkedSceneDocId;
  final List<String> linkedCharacterDocIds;
  final String linkedLocationDocId;
  final String dependsOnItemId;

  StoryTimelineItem copyWith({
    String? title,
    String? startDateIso,
    String? endDateIso,
    String? inWorldDate,
    int? sequenceOrder,
    String? track,
    String? summary,
    String? linkedSceneDocId,
    List<String>? linkedCharacterDocIds,
    String? linkedLocationDocId,
    String? dependsOnItemId,
  }) =>
      StoryTimelineItem(
        id: id,
        title: title ?? this.title,
        startDateIso: startDateIso ?? this.startDateIso,
        endDateIso: endDateIso ?? this.endDateIso,
        inWorldDate: inWorldDate ?? this.inWorldDate,
        sequenceOrder: sequenceOrder ?? this.sequenceOrder,
        track: track ?? this.track,
        summary: summary ?? this.summary,
        linkedSceneDocId: linkedSceneDocId ?? this.linkedSceneDocId,
        linkedCharacterDocIds:
            linkedCharacterDocIds ?? this.linkedCharacterDocIds,
        linkedLocationDocId: linkedLocationDocId ?? this.linkedLocationDocId,
        dependsOnItemId: dependsOnItemId ?? this.dependsOnItemId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'startDateIso': startDateIso,
        'endDateIso': endDateIso,
        'inWorldDate': inWorldDate,
        'sequenceOrder': sequenceOrder,
        'track': track,
        'summary': summary,
        'linkedSceneDocId': linkedSceneDocId,
        'linkedCharacterDocIds': linkedCharacterDocIds,
        'linkedLocationDocId': linkedLocationDocId,
        'dependsOnItemId': dependsOnItemId,
      };
}

class ProjectDocument {
  const ProjectDocument({
    required this.id,
    required this.type,
    required this.name,
    this.folderId = '',
    this.order = 0,
    this.splitIntoEpisodes = false,
    this.episodeLabel = '',
    this.status = 'drafting',
    this.pov = '',
    this.locationTag = '',
    this.synopsis = '',
    this.wordTarget = 1500,
    this.contentText = '',
    this.screenplayLines = const [],
    this.comments = const [],
    this.titlePageAuthor = 'Author',
    this.titlePageContact = '',
    this.headerText = '',
    this.footerText = '',
    this.lockSceneNumbers = false,
    this.characterDetail,
    this.locationDetail,
    this.worldDetail,
    this.storyTimelineItems = const [],
    this.useInWorldCalendar = false,
    this.viewId = '',
    this.inRecycleBin = false,
    this.deletedAtIso = '',
    this.updatedAtIso = '',
  });

  factory ProjectDocument.fromJson(Map<String, dynamic> json) =>
      ProjectDocument(
        id: json['id']?.toString() ?? '',
        type: ProjectDocumentType.fromId(json['type']?.toString()),
        name: json['name']?.toString() ?? 'Untitled',
        folderId: json['folderId']?.toString() ?? '',
        order: (json['order'] as num?)?.toInt() ?? 0,
        splitIntoEpisodes: json['splitIntoEpisodes'] as bool? ?? false,
        episodeLabel: json['episodeLabel']?.toString() ?? '',
        status: json['status']?.toString() ?? 'drafting',
        pov: json['pov']?.toString() ?? '',
        locationTag: json['locationTag']?.toString() ?? '',
        synopsis: json['synopsis']?.toString() ?? '',
        wordTarget: (json['wordTarget'] as num?)?.toInt() ?? 1500,
        contentText: json['contentText']?.toString() ?? '',
        screenplayLines:
            (json['screenplayLines'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(ScreenplayBlockLine.fromJson)
                .toList(),
        comments: (json['comments'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ScriptCommentThread.fromJson)
            .toList(),
        titlePageAuthor: json['titlePageAuthor']?.toString() ?? 'Author',
        titlePageContact: json['titlePageContact']?.toString() ?? '',
        headerText: json['headerText']?.toString() ?? '',
        footerText: json['footerText']?.toString() ?? '',
        lockSceneNumbers: json['lockSceneNumbers'] as bool? ?? false,
        characterDetail: json['characterDetail'] is Map<String, dynamic>
            ? CharacterProfileDetail.fromJson(
                json['characterDetail'] as Map<String, dynamic>,
              )
            : null,
        locationDetail: json['locationDetail'] is Map<String, dynamic>
            ? LocationProfileDetail.fromJson(
                json['locationDetail'] as Map<String, dynamic>,
              )
            : null,
        worldDetail: json['worldDetail'] is Map<String, dynamic>
            ? WorldProfileDetail.fromJson(
                json['worldDetail'] as Map<String, dynamic>,
              )
            : null,
        storyTimelineItems:
            (json['storyTimelineItems'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(StoryTimelineItem.fromJson)
                .toList(),
        useInWorldCalendar: json['useInWorldCalendar'] as bool? ?? false,
        viewId: json['viewId']?.toString() ?? '',
        inRecycleBin: json['inRecycleBin'] as bool? ?? false,
        deletedAtIso: json['deletedAtIso']?.toString() ?? '',
        updatedAtIso: json['updatedAtIso']?.toString() ?? '',
      );

  final String id;
  final ProjectDocumentType type;
  final String name;
  final String folderId;
  final int order;
  final bool splitIntoEpisodes;
  final String episodeLabel;
  final String status;
  final String pov;
  final String locationTag;
  final String synopsis;
  final int wordTarget;
  final String contentText;
  final List<ScreenplayBlockLine> screenplayLines;
  final List<ScriptCommentThread> comments;
  final String titlePageAuthor;
  final String titlePageContact;
  final String headerText;
  final String footerText;
  final bool lockSceneNumbers;
  final CharacterProfileDetail? characterDetail;
  final LocationProfileDetail? locationDetail;
  final WorldProfileDetail? worldDetail;
  final List<StoryTimelineItem> storyTimelineItems;
  final bool useInWorldCalendar;
  final String viewId;
  final bool inRecycleBin;
  final String deletedAtIso;
  final String updatedAtIso;

  int get wordCount {
    if (screenplayLines.isNotEmpty) {
      final combined = screenplayLines
          .map((l) => '${l.text} ${l.secondDialogue}'.trim())
          .join(' ');
      return _countWordsFast(combined);
    }
    return _countWordsFast(contentText);
  }

  int get estimatedPages {
    if (screenplayLines.isNotEmpty) {
      // Industry rule of thumb: ~55 lines per US Letter screenplay page
      return math.max(1, (screenplayLines.length / 55).ceil());
    }
    return math.max(1, (wordCount / 250).ceil());
  }

  String effectivePlainText() {
    if (screenplayLines.isNotEmpty) {
      return screenplayLines.map((l) => l.text).join('\n');
    }
    return contentText;
  }

  ProjectDocument copyWith({
    ProjectDocumentType? type,
    String? name,
    String? folderId,
    int? order,
    bool? splitIntoEpisodes,
    String? episodeLabel,
    String? status,
    String? pov,
    String? locationTag,
    String? synopsis,
    int? wordTarget,
    String? contentText,
    List<ScreenplayBlockLine>? screenplayLines,
    List<ScriptCommentThread>? comments,
    String? titlePageAuthor,
    String? titlePageContact,
    String? headerText,
    String? footerText,
    bool? lockSceneNumbers,
    CharacterProfileDetail? characterDetail,
    LocationProfileDetail? locationDetail,
    WorldProfileDetail? worldDetail,
    List<StoryTimelineItem>? storyTimelineItems,
    bool? useInWorldCalendar,
    String? viewId,
    bool? inRecycleBin,
    String? deletedAtIso,
    String? updatedAtIso,
  }) =>
      ProjectDocument(
        id: id,
        type: type ?? this.type,
        name: name ?? this.name,
        folderId: folderId ?? this.folderId,
        order: order ?? this.order,
        splitIntoEpisodes: splitIntoEpisodes ?? this.splitIntoEpisodes,
        episodeLabel: episodeLabel ?? this.episodeLabel,
        status: status ?? this.status,
        pov: pov ?? this.pov,
        locationTag: locationTag ?? this.locationTag,
        synopsis: synopsis ?? this.synopsis,
        wordTarget: wordTarget ?? this.wordTarget,
        contentText: contentText ?? this.contentText,
        screenplayLines: screenplayLines ?? this.screenplayLines,
        comments: comments ?? this.comments,
        titlePageAuthor: titlePageAuthor ?? this.titlePageAuthor,
        titlePageContact: titlePageContact ?? this.titlePageContact,
        headerText: headerText ?? this.headerText,
        footerText: footerText ?? this.footerText,
        lockSceneNumbers: lockSceneNumbers ?? this.lockSceneNumbers,
        characterDetail: characterDetail ?? this.characterDetail,
        locationDetail: locationDetail ?? this.locationDetail,
        worldDetail: worldDetail ?? this.worldDetail,
        storyTimelineItems: storyTimelineItems ?? this.storyTimelineItems,
        useInWorldCalendar: useInWorldCalendar ?? this.useInWorldCalendar,
        viewId: viewId ?? this.viewId,
        inRecycleBin: inRecycleBin ?? this.inRecycleBin,
        deletedAtIso: deletedAtIso ?? this.deletedAtIso,
        updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.id,
        'name': name,
        'folderId': folderId,
        'order': order,
        'splitIntoEpisodes': splitIntoEpisodes,
        'episodeLabel': episodeLabel,
        'status': status,
        'pov': pov,
        'locationTag': locationTag,
        'synopsis': synopsis,
        'wordTarget': wordTarget,
        'contentText': contentText,
        'screenplayLines': screenplayLines.map((e) => e.toJson()).toList(),
        'comments': comments.map((c) => c.toJson()).toList(),
        'titlePageAuthor': titlePageAuthor,
        'titlePageContact': titlePageContact,
        'headerText': headerText,
        'footerText': footerText,
        'lockSceneNumbers': lockSceneNumbers,
        if (characterDetail != null)
          'characterDetail': characterDetail!.toJson(),
        if (locationDetail != null) 'locationDetail': locationDetail!.toJson(),
        if (worldDetail != null) 'worldDetail': worldDetail!.toJson(),
        'storyTimelineItems':
            storyTimelineItems.map((e) => e.toJson()).toList(),
        'useInWorldCalendar': useInWorldCalendar,
        'viewId': viewId,
        'inRecycleBin': inRecycleBin,
        'deletedAtIso': deletedAtIso,
        'updatedAtIso': updatedAtIso,
      };
}

enum GoalUnit {
  pages('pages', 'pages'),
  words('words', 'words'),
  scenes('scenes', 'scenes'),
  minutes('minutes', 'minutes');

  const GoalUnit(this.id, this.label);
  final String id;
  final String label;

  static GoalUnit fromId(String? v) {
    for (final u in GoalUnit.values) {
      if (u.id == v) return u;
    }
    return GoalUnit.words;
  }
}

enum GoalCadence {
  day('day', 'day'),
  week('week', 'week'),
  month('month', 'month');

  const GoalCadence(this.id, this.label);
  final String id;
  final String label;

  static GoalCadence fromId(String? v) {
    for (final c in GoalCadence.values) {
      if (c.id == v) return c;
    }
    return GoalCadence.day;
  }
}

class WritingGoalSpec {
  const WritingGoalSpec({
    this.targetCount = 500,
    this.unit = GoalUnit.words,
    this.cadence = GoalCadence.day,
    this.deadlineTarget = 50000,
    this.deadlineDateIso = '',
    this.skipWeekdays = const [], // ISO weekday numbers 1=Mon..7=Sun
    this.sessionTargetWords = 300,
  });

  factory WritingGoalSpec.fromJson(Map<String, dynamic> json) =>
      WritingGoalSpec(
        targetCount: (json['targetCount'] as num?)?.toInt() ?? 500,
        unit: GoalUnit.fromId(json['unit']?.toString()),
        cadence: GoalCadence.fromId(json['cadence']?.toString()),
        deadlineTarget: (json['deadlineTarget'] as num?)?.toInt() ?? 50000,
        deadlineDateIso: json['deadlineDateIso']?.toString() ?? '',
        skipWeekdays: (json['skipWeekdays'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        sessionTargetWords:
            (json['sessionTargetWords'] as num?)?.toInt() ?? 300,
      );

  final int targetCount;
  final GoalUnit unit;
  final GoalCadence cadence;
  final int deadlineTarget;
  final String deadlineDateIso;
  final List<int> skipWeekdays;
  final int sessionTargetWords;

  /// Computes required daily net-new writing amount to reach [deadlineTarget] by
  /// [deadlineDateIso], excluding any [skipWeekdays] (1=Mon..7=Sun), starting
  /// cleanly from [nowOverride]. Automatically adjusts upward if days are missed.
  int requiredDailyForDeadline({
    required int currentCompleted,
    DateTime? nowOverride,
  }) {
    if (deadlineDateIso.trim().isEmpty || deadlineTarget <= currentCompleted) {
      return 0;
    }
    final parsed = DateTime.tryParse(deadlineDateIso);
    if (parsed == null) return 0;
    final now = nowOverride ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(parsed.year, parsed.month, parsed.day);
    if (end.isBefore(today)) {
      return math.max(0, deadlineTarget - currentCompleted);
    }
    var activeDays = 0;
    var cursor = today;
    while (!cursor.isAfter(end)) {
      if (!skipWeekdays.contains(cursor.weekday)) {
        activeDays++;
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    final remaining = math.max(0, deadlineTarget - currentCompleted);
    if (activeDays <= 0) return remaining;
    return (remaining / activeDays).ceil();
  }

  WritingGoalSpec copyWith({
    int? targetCount,
    GoalUnit? unit,
    GoalCadence? cadence,
    int? deadlineTarget,
    String? deadlineDateIso,
    List<int>? skipWeekdays,
    int? sessionTargetWords,
  }) =>
      WritingGoalSpec(
        targetCount: targetCount ?? this.targetCount,
        unit: unit ?? this.unit,
        cadence: cadence ?? this.cadence,
        deadlineTarget: deadlineTarget ?? this.deadlineTarget,
        deadlineDateIso: deadlineDateIso ?? this.deadlineDateIso,
        skipWeekdays: skipWeekdays ?? this.skipWeekdays,
        sessionTargetWords: sessionTargetWords ?? this.sessionTargetWords,
      );

  Map<String, dynamic> toJson() => {
        'targetCount': targetCount,
        'unit': unit.id,
        'cadence': cadence.id,
        'deadlineTarget': deadlineTarget,
        'deadlineDateIso': deadlineDateIso,
        'skipWeekdays': skipWeekdays,
        'sessionTargetWords': sessionTargetWords,
      };
}

class DailyWritingLog {
  const DailyWritingLog({
    required this.dateKey,
    this.netNewWords = 0,
    this.netNewPages = 0,
    this.scenesAdded = 0,
    this.minutesActive = 0,
  });

  factory DailyWritingLog.fromJson(Map<String, dynamic> json) =>
      DailyWritingLog(
        dateKey: json['dateKey']?.toString() ?? '',
        netNewWords: (json['netNewWords'] as num?)?.toInt() ?? 0,
        netNewPages: (json['netNewPages'] as num?)?.toInt() ?? 0,
        scenesAdded: (json['scenesAdded'] as num?)?.toInt() ?? 0,
        minutesActive: (json['minutesActive'] as num?)?.toInt() ?? 0,
      );

  final String dateKey; // YYYY-MM-DD
  final int netNewWords;
  final int netNewPages;
  final int scenesAdded;
  final int minutesActive;

  DailyWritingLog add({
    int words = 0,
    int pages = 0,
    int scenes = 0,
    int minutes = 0,
  }) =>
      DailyWritingLog(
        dateKey: dateKey,
        netNewWords: netNewWords + math.max(0, words),
        netNewPages: netNewPages + math.max(0, pages),
        scenesAdded: scenesAdded + math.max(0, scenes),
        minutesActive: minutesActive + math.max(0, minutes),
      );

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'netNewWords': netNewWords,
        'netNewPages': netNewPages,
        'scenesAdded': scenesAdded,
        'minutesActive': minutesActive,
      };
}

/// **NET NEW WRITING RULE (Item 28):**
/// Goals track ONLY positive forward writing (`newCount > previousWatermark`).
/// Deleting or trimming text NEVER produces negative writing credit (`delta <= 0 -> 0`).
/// A per-document high-watermark (`documentWatermarks[docId]`) rises monotonically as new
/// net words are added; if text is deleted below the watermark, credit only resumes once
/// net word count exceeds the prior watermark (or when typing in new lines/scenes).
class NetNewWritingCalculator {
  const NetNewWritingCalculator._();

  static ({int netCredit, int updatedWatermark}) computeDelta({
    required int currentWordCount,
    required int previousWatermark,
  }) {
    if (currentWordCount <= previousWatermark) {
      return (netCredit: 0, updatedWatermark: previousWatermark);
    }
    return (
      netCredit: currentWordCount - previousWatermark,
      updatedWatermark: currentWordCount,
    );
  }
}

int _countWordsFast(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).length;
}
