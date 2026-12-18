import 'dart:convert';
import 'dart:math';

import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';

const int notelyTemplateFormatVersion = 1;
const String notelyTemplateFileExtension = 'notelytpl';
final Random _rng = Random.secure();

String _generateUuidV4() {
  final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-'
      '${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-'
      '${hex.substring(20, 32)}';
}

class TemplateSelectOptionSpec {
  const TemplateSelectOptionSpec({
    required this.name,
    this.colorIndex = 0,
    this.statusGroup = 0,
  });

  factory TemplateSelectOptionSpec.fromJson(Map<String, dynamic> json) {
    return TemplateSelectOptionSpec(
      name: json['name'] as String? ?? 'Option',
      colorIndex: (json['colorIndex'] as num?)?.toInt() ?? 0,
      statusGroup: (json['statusGroup'] as num?)?.toInt() ?? 0,
    );
  }

  final String name;
  final int colorIndex;
  final int statusGroup;

  Map<String, dynamic> toJson() => {
        'name': name,
        'colorIndex': colorIndex,
        'statusGroup': statusGroup,
      };
}

class TemplateFieldSpec {
  const TemplateFieldSpec({
    required this.refId,
    required this.name,
    required this.fieldType,
    this.isPrimary = false,
    this.options = const [],
    this.relationTargetDbRef,
    this.relationTwoWay = false,
    this.rollupRelationFieldRef,
    this.rollupTargetFieldName,
    this.rollupFunction = 0,
    this.formulaExpression,
  });

  factory TemplateFieldSpec.fromJson(Map<String, dynamic> json) {
    return TemplateFieldSpec(
      refId: json['refId'] as String? ?? _generateUuidV4(),
      name: json['name'] as String? ?? 'Property',
      fieldType: (json['fieldType'] as num?)?.toInt() ?? FieldType.RichText.value,
      isPrimary: json['isPrimary'] == true,
      options: (json['options'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateSelectOptionSpec.fromJson)
          .toList(),
      relationTargetDbRef: json['relationTargetDbRef'] as String?,
      relationTwoWay: json['relationTwoWay'] == true,
      rollupRelationFieldRef: json['rollupRelationFieldRef'] as String?,
      rollupTargetFieldName: json['rollupTargetFieldName'] as String?,
      rollupFunction: (json['rollupFunction'] as num?)?.toInt() ?? 0,
      formulaExpression: json['formulaExpression'] as String?,
    );
  }

  final String refId;
  final String name;
  final int fieldType;
  final bool isPrimary;
  final List<TemplateSelectOptionSpec> options;
  final String? relationTargetDbRef;
  final bool relationTwoWay;
  final String? rollupRelationFieldRef;
  final String? rollupTargetFieldName;
  final int rollupFunction;
  final String? formulaExpression;

  Map<String, dynamic> toJson() => {
        'refId': refId,
        'name': name,
        'fieldType': fieldType,
        'isPrimary': isPrimary,
        'options': options.map((o) => o.toJson()).toList(),
        if (relationTargetDbRef != null)
          'relationTargetDbRef': relationTargetDbRef,
        if (relationTwoWay) 'relationTwoWay': relationTwoWay,
        if (rollupRelationFieldRef != null)
          'rollupRelationFieldRef': rollupRelationFieldRef,
        if (rollupTargetFieldName != null)
          'rollupTargetFieldName': rollupTargetFieldName,
        if (rollupFunction != 0) 'rollupFunction': rollupFunction,
        if (formulaExpression != null) 'formulaExpression': formulaExpression,
      };
}

class TemplateRowSpec {
  const TemplateRowSpec({
    this.refId = '',
    this.icon = '',
    this.cells = const {},
    this.relationLinks = const {},
    this.bodyKind = DatabaseRowBodyKind.custom,
    this.bodyNodes = const [],
  });

  factory TemplateRowSpec.fromJson(Map<String, dynamic> json) {
    final rawCells = json['cells'] as Map<String, dynamic>? ?? const {};
    final rawRelations =
        json['relationLinks'] as Map<String, dynamic>? ?? const {};
    final kindStr = json['bodyKind'] as String? ?? 'custom';
    final kind = DatabaseRowBodyKind.values.firstWhere(
      (k) => k.name == kindStr,
      orElse: () => DatabaseRowBodyKind.custom,
    );
    return TemplateRowSpec(
      refId: json['refId'] as String? ?? '',
      icon: json['icon'] as String? ?? '',
      cells: rawCells.map((k, v) => MapEntry(k, v.toString())),
      relationLinks: rawRelations.map(
        (k, v) => MapEntry(
          k,
          (v as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
        ),
      ),
      bodyKind: kind,
      bodyNodes: (json['bodyNodes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
    );
  }

  final String refId;
  final String icon;

  /// Keyed by [TemplateFieldSpec.refId] or `'primary'`.
  final Map<String, String> cells;

  /// Keyed by [TemplateFieldSpec.refId], valued with target [TemplateRowSpec.refId]s.
  final Map<String, List<String>> relationLinks;
  final DatabaseRowBodyKind bodyKind;
  final List<Map<String, dynamic>> bodyNodes;

  Map<String, dynamic> toJson() => {
        if (refId.isNotEmpty) 'refId': refId,
        if (icon.isNotEmpty) 'icon': icon,
        'cells': cells,
        if (relationLinks.isNotEmpty) 'relationLinks': relationLinks,
        if (bodyKind != DatabaseRowBodyKind.custom) 'bodyKind': bodyKind.name,
        if (bodyNodes.isNotEmpty) 'bodyNodes': bodyNodes,
      };
}

class TemplateLinkedViewSpec {
  const TemplateLinkedViewSpec({
    required this.refId,
    required this.parentPageRef,
    required this.name,
    required this.layout,
  });

  factory TemplateLinkedViewSpec.fromJson(Map<String, dynamic> json) {
    return TemplateLinkedViewSpec(
      refId: json['refId'] as String? ?? _generateUuidV4(),
      parentPageRef: json['parentPageRef'] as String? ?? '',
      name: json['name'] as String? ?? 'Linked View',
      layout: (json['layout'] as num?)?.toInt() ?? DatabaseLayoutPB.Grid.value,
    );
  }

  final String refId;
  final String parentPageRef;
  final String name;
  final int layout;

  Map<String, dynamic> toJson() => {
        'refId': refId,
        'parentPageRef': parentPageRef,
        'name': name,
        'layout': layout,
      };
}

class TemplateDatabaseSpec {
  const TemplateDatabaseSpec({
    required this.refId,
    required this.parentPageRef,
    required this.title,
    this.icon = '🗂️',
    this.defaultLayout = 0,
    this.fields = const [],
    this.linkedViews = const [],
    this.rows = const [],
    this.rowTemplates = const [],
  });

  factory TemplateDatabaseSpec.fromJson(Map<String, dynamic> json) {
    return TemplateDatabaseSpec(
      refId: json['refId'] as String? ?? _generateUuidV4(),
      parentPageRef: json['parentPageRef'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Database',
      icon: json['icon'] as String? ?? '🗂️',
      defaultLayout:
          (json['defaultLayout'] as num?)?.toInt() ?? DatabaseLayoutPB.Grid.value,
      fields: (json['fields'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateFieldSpec.fromJson)
          .toList(),
      linkedViews: (json['linkedViews'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateLinkedViewSpec.fromJson)
          .toList(),
      rows: (json['rows'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateRowSpec.fromJson)
          .toList(),
      rowTemplates: (json['rowTemplates'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(DatabaseRowTemplate.fromJson)
          .toList(),
    );
  }

  final String refId;
  final String parentPageRef;
  final String title;
  final String icon;
  final int defaultLayout;
  final List<TemplateFieldSpec> fields;
  final List<TemplateLinkedViewSpec> linkedViews;
  final List<TemplateRowSpec> rows;
  final List<DatabaseRowTemplate> rowTemplates;

  Map<String, dynamic> toJson() => {
        'refId': refId,
        'parentPageRef': parentPageRef,
        'title': title,
        'icon': icon,
        'defaultLayout': defaultLayout,
        'fields': fields.map((f) => f.toJson()).toList(),
        'linkedViews': linkedViews.map((v) => v.toJson()).toList(),
        'rows': rows.map((r) => r.toJson()).toList(),
        'rowTemplates': rowTemplates.map((t) => t.toJson()).toList(),
      };
}

class TemplatePageSpec {
  const TemplatePageSpec({
    required this.refId,
    this.parentRef,
    required this.title,
    this.icon = '',
    this.coverType,
    this.coverDetails,
    this.fullWidth = false,
    this.smallText = false,
    this.fontStyle = 'default',
    this.documentNodes = const [],
  });

  factory TemplatePageSpec.fromJson(Map<String, dynamic> json) {
    return TemplatePageSpec(
      refId: json['refId'] as String? ?? _generateUuidV4(),
      parentRef: json['parentRef'] as String?,
      title: json['title'] as String? ?? 'Untitled',
      icon: json['icon'] as String? ?? '',
      coverType: json['coverType'] as String?,
      coverDetails: json['coverDetails'] as String?,
      fullWidth: json['fullWidth'] == true,
      smallText: json['smallText'] == true,
      fontStyle: json['fontStyle'] as String? ?? 'default',
      documentNodes: (json['documentNodes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
    );
  }

  final String refId;
  final String? parentRef;
  final String title;
  final String icon;
  final String? coverType;
  final String? coverDetails;
  final bool fullWidth;
  final bool smallText;
  final String fontStyle;
  final List<Map<String, dynamic>> documentNodes;

  TemplatePageSpec copyWith({
    String? refId,
    String? parentRef,
    String? title,
    String? icon,
    String? coverType,
    String? coverDetails,
    bool? fullWidth,
    bool? smallText,
    String? fontStyle,
    List<Map<String, dynamic>>? documentNodes,
  }) {
    return TemplatePageSpec(
      refId: refId ?? this.refId,
      parentRef: parentRef ?? this.parentRef,
      title: title ?? this.title,
      icon: icon ?? this.icon,
      coverType: coverType ?? this.coverType,
      coverDetails: coverDetails ?? this.coverDetails,
      fullWidth: fullWidth ?? this.fullWidth,
      smallText: smallText ?? this.smallText,
      fontStyle: fontStyle ?? this.fontStyle,
      documentNodes: documentNodes ?? this.documentNodes,
    );
  }

  Map<String, dynamic> toJson() => {
        'refId': refId,
        if (parentRef != null) 'parentRef': parentRef,
        'title': title,
        if (icon.isNotEmpty) 'icon': icon,
        if (coverType != null && coverType!.isNotEmpty) 'coverType': coverType,
        if (coverDetails != null && coverDetails!.isNotEmpty)
          'coverDetails': coverDetails,
        if (fullWidth) 'fullWidth': fullWidth,
        if (smallText) 'smallText': smallText,
        if (fontStyle != 'default') 'fontStyle': fontStyle,
        'documentNodes': documentNodes,
      };
}

class TemplateSyncedBlockSpec {
  const TemplateSyncedBlockSpec({
    required this.refId,
    this.childrenNodes = const [],
  });

  factory TemplateSyncedBlockSpec.fromJson(Map<String, dynamic> json) {
    return TemplateSyncedBlockSpec(
      refId: json['refId'] as String? ?? _generateUuidV4(),
      childrenNodes: (json['childrenNodes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(),
    );
  }

  final String refId;
  final List<Map<String, dynamic>> childrenNodes;

  Map<String, dynamic> toJson() => {
        'refId': refId,
        'childrenNodes': childrenNodes,
      };
}

/// Complete offline workspace template bundle (`.notelytpl`), containing
/// nested pages, rich editor documents, databases, linked views, synced blocks,
/// and per-database row templates.
class TemplateBundle {
  const TemplateBundle({
    required this.id,
    required this.name,
    required this.description,
    this.icon = '📄',
    this.category = 'General',
    this.isBuiltIn = false,
    this.formatVersion = notelyTemplateFormatVersion,
    required this.rootRef,
    this.pages = const [],
    this.databases = const [],
    this.syncedBlocks = const [],
  });

  factory TemplateBundle.fromJson(Map<String, dynamic> json) {
    return TemplateBundle(
      id: json['id'] as String? ?? _generateUuidV4(),
      name: json['name'] as String? ?? 'Custom Template',
      description: json['description'] as String? ?? '',
      icon: json['icon'] as String? ?? '📄',
      category: json['category'] as String? ?? 'Custom',
      isBuiltIn: json['isBuiltIn'] == true,
      formatVersion:
          (json['formatVersion'] as num?)?.toInt() ?? notelyTemplateFormatVersion,
      rootRef: json['rootRef'] as String? ?? 'root',
      pages: (json['pages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplatePageSpec.fromJson)
          .toList(),
      databases: (json['databases'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateDatabaseSpec.fromJson)
          .toList(),
      syncedBlocks: (json['syncedBlocks'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TemplateSyncedBlockSpec.fromJson)
          .toList(),
    );
  }

  static TemplateBundle? tryParseJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TemplateBundle.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  final String id;
  final String name;
  final String description;
  final String icon;
  final String category;
  final bool isBuiltIn;
  final int formatVersion;
  final String rootRef;
  final List<TemplatePageSpec> pages;
  final List<TemplateDatabaseSpec> databases;
  final List<TemplateSyncedBlockSpec> syncedBlocks;

  TemplateBundle copyWith({
    String? id,
    String? name,
    String? description,
    String? icon,
    String? category,
    bool? isBuiltIn,
    List<TemplatePageSpec>? pages,
    List<TemplateDatabaseSpec>? databases,
    List<TemplateSyncedBlockSpec>? syncedBlocks,
  }) {
    return TemplateBundle(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      icon: icon ?? this.icon,
      category: category ?? this.category,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      formatVersion: formatVersion,
      rootRef: rootRef,
      pages: pages ?? this.pages,
      databases: databases ?? this.databases,
      syncedBlocks: syncedBlocks ?? this.syncedBlocks,
    );
  }

  Map<String, dynamic> toJson() => {
        'formatVersion': formatVersion,
        'id': id,
        'name': name,
        'description': description,
        'icon': icon,
        'category': category,
        'isBuiltIn': isBuiltIn,
        'rootRef': rootRef,
        'pages': pages.map((p) => p.toJson()).toList(),
        'databases': databases.map((d) => d.toJson()).toList(),
        'syncedBlocks': syncedBlocks.map((s) => s.toJson()).toList(),
      };

  String toPrettyJson() => const JsonEncoder.withIndent(
        '  ',
        _toJsonSafeEncodable,
      ).convert(toJson());
}

Object? _toJsonSafeEncodable(Object? value) {
  if (value is Enum) return value.name;
  return value?.toString();
}

Map<String, dynamic> _deepCloneJsonSafe(Map<String, dynamic> raw) {
  final encoded = jsonEncode(raw, toEncodable: _toJsonSafeEncodable);
  return Map<String, dynamic>.from(jsonDecode(encoded) as Map);
}

/// Generates a deterministic fresh UUID map for every page, database, linked
/// view, and synced block ref inside [bundle], plus remaps all symbolic refs inside
/// serialized document node JSON.
class TemplateIdRemapper {
  TemplateIdRemapper._(this.refToUuid);

  factory TemplateIdRemapper.allocate(
    TemplateBundle bundle, {
    String Function()? idGenerator,
    Map<String, String> refOverrides = const {},
  }) {
    final gen = idGenerator ?? _generateUuidV4;
    final map = <String, String>{};
    for (final p in bundle.pages) {
      map.putIfAbsent(p.refId, () => refOverrides[p.refId] ?? gen());
    }
    for (final db in bundle.databases) {
      map.putIfAbsent(db.refId, gen);
      for (final lv in db.linkedViews) {
        map.putIfAbsent(lv.refId, gen);
      }
    }
    for (final sb in bundle.syncedBlocks) {
      map.putIfAbsent(sb.refId, gen);
    }

    void collectSheetIds(Map<String, dynamic> node) {
      final type = node['type'] as String? ?? '';
      final attrs = (node['data'] as Map<String, dynamic>?) ??
          (node['attributes'] as Map<String, dynamic>?);
      if (type == 'notely_sheet' && attrs != null && attrs['data'] is String) {
        try {
          final parsed = jsonDecode(attrs['data'] as String);
          if (parsed is Map<String, dynamic>) {
            final sheetId = parsed['id']?.toString() ?? '';
            if (sheetId.isNotEmpty) {
              final cleanKey =
                  sheetId.startsWith('@ref:') ? sheetId.substring(5) : sheetId;
              map.putIfAbsent(cleanKey, () => 'sheet_${gen()}');
            }
          }
        } catch (_) {}
      }
      final children = node['children'];
      if (children is List) {
        for (final c in children.whereType<Map<String, dynamic>>()) {
          collectSheetIds(c);
        }
      }
    }

    for (final p in bundle.pages) {
      for (final n in p.documentNodes) {
        collectSheetIds(n);
      }
    }
    for (final sb in bundle.syncedBlocks) {
      for (final n in sb.childrenNodes) {
        collectSheetIds(n);
      }
    }
    return TemplateIdRemapper._(map);
  }

  final Map<String, String> refToUuid;

  String resolve(String refOrId) {
    if (refOrId.startsWith('@ref:')) {
      final key = refOrId.substring(5);
      return refToUuid[key] ?? refOrId;
    }
    return refToUuid[refOrId] ?? refOrId;
  }

  List<Map<String, dynamic>> remapNodes(List<Map<String, dynamic>> nodes) {
    return nodes.map(_remapNode).toList();
  }

  Map<String, dynamic> _remapNode(Map<String, dynamic> raw) {
    final copy = _deepCloneJsonSafe(raw);
    final type = copy['type'] as String? ?? '';
    final attrs = (copy['data'] as Map<String, dynamic>?) ??
        (copy['attributes'] as Map<String, dynamic>?);
    if (attrs != null) {
      for (final key in ['view_id', 'parent_id', 'viewId', 'sync_id']) {
        final v = attrs[key];
        if (v is String) {
          attrs[key] = resolve(v);
        }
      }
      if (type == 'notely_card' && attrs['target_id'] is String) {
        attrs['target_id'] = resolve(attrs['target_id'] as String);
      }
      if (type == 'action_button' && attrs['steps_json'] is String) {
        try {
          final steps = jsonDecode(attrs['steps_json'] as String) as List;
          for (final s in steps) {
            if (s is Map<String, dynamic> && s['targetViewId'] is String) {
              s['targetViewId'] = resolve(s['targetViewId'] as String);
            }
          }
          attrs['steps_json'] = jsonEncode(steps);
        } catch (_) {}
      }
      if (type == 'notely_sheet' && attrs['data'] is String) {
        try {
          final sheetJson = jsonDecode(attrs['data'] as String);
          if (sheetJson is Map<String, dynamic>) {
            final rawId = sheetJson['id']?.toString() ?? '';
            final resolvedId =
                rawId.isNotEmpty ? resolve(rawId) : 'sheet_${_generateUuidV4()}';
            sheetJson['id'] = resolvedId;
            attrs['data'] = jsonEncode(sheetJson);
            NotelySheetRegistry.instance.publishInMemory(
              NotelySheetDocument.fromJson(sheetJson),
            );
          }
        } catch (_) {}
      }
      if (type == 'notely_chart' && attrs['data'] is String) {
        try {
          final cfg = jsonDecode(attrs['data'] as String);
          if (cfg is Map<String, dynamic>) {
            for (final k in [
              'databaseViewId',
              'groupFieldId',
              'valueFieldId',
              'sheetId',
            ]) {
              if (cfg[k] is String && (cfg[k] as String).isNotEmpty) {
                cfg[k] = resolve(cfg[k] as String);
              }
            }
            attrs['data'] = jsonEncode(cfg);
          }
        } catch (_) {}
      }
      final delta = attrs['delta'];
      if (delta is List) {
        for (final op in delta) {
          if (op is Map<String, dynamic>) {
            final opAttrs = op['attributes'];
            if (opAttrs is Map<String, dynamic>) {
              final mention = opAttrs['mention'];
              if (mention is Map<String, dynamic> &&
                  mention['page_id'] is String) {
                mention['page_id'] = resolve(mention['page_id'] as String);
              }
            }
          }
        }
      }
    }

    final children = copy['children'];
    if (children is List) {
      copy['children'] = children
          .whereType<Map<String, dynamic>>()
          .map(_remapNode)
          .toList();
    }
    return copy;
  }
}

/// Substitutes simple dynamic placeholders (`{{date}}`, `{{time}}`, `{{title}}`)
/// inside instantiated page titles, row templates, and rich-text document nodes.
class TemplatePlaceholderResolver {
  const TemplatePlaceholderResolver._();

  static final RegExp _tokenPattern = RegExp(
    r'\{\{\s*(date|time|title)\s*\}\}',
    caseSensitive: false,
  );

  static String resolveString(
    String input, {
    required String title,
    DateTime? now,
  }) {
    if (!input.contains('{{')) return input;
    final current = now ?? DateTime.now();
    final dateStr = '${current.year.toString().padLeft(4, '0')}-'
        '${current.month.toString().padLeft(2, '0')}-'
        '${current.day.toString().padLeft(2, '0')}';
    final timeStr = '${current.hour.toString().padLeft(2, '0')}:'
        '${current.minute.toString().padLeft(2, '0')}';

    return input.replaceAllMapped(_tokenPattern, (match) {
      switch ((match.group(1) ?? '').toLowerCase()) {
        case 'date':
          return dateStr;
        case 'time':
          return timeStr;
        case 'title':
          return title;
        default:
          return match.group(0) ?? '';
      }
    });
  }

  static List<Map<String, dynamic>> resolveNodes(
    List<Map<String, dynamic>> nodes, {
    required String title,
    DateTime? now,
  }) {
    return nodes
        .map((n) => resolveNode(n, title: title, now: now))
        .toList();
  }

  static Map<String, dynamic> resolveNode(
    Map<String, dynamic> raw, {
    required String title,
    DateTime? now,
  }) {
    final copy = _deepCloneJsonSafe(raw);
    final attrs = (copy['data'] as Map<String, dynamic>?) ??
        (copy['attributes'] as Map<String, dynamic>?);
    if (attrs != null) {
      for (final key in ['title', 'description', 'text', 'caption']) {
        final v = attrs[key];
        if (v is String && v.contains('{{')) {
          attrs[key] = resolveString(v, title: title, now: now);
        }
      }
      final delta = attrs['delta'];
      if (delta is List) {
        for (final op in delta) {
          if (op is Map<String, dynamic> && op['insert'] is String) {
            final text = op['insert'] as String;
            if (text.contains('{{')) {
              op['insert'] = resolveString(text, title: title, now: now);
            }
          }
        }
      }
    }
    final children = copy['children'];
    if (children is List) {
      copy['children'] = children
          .whereType<Map<String, dynamic>>()
          .map((c) => resolveNode(c, title: title, now: now))
          .toList();
    }
    return copy;
  }
}
