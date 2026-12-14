import 'dart:convert';

import 'package:appflowy/core/config/kv.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';

enum DatabaseRowBodyKind {
  custom,
  screenplay,
  novel,
  mindMap,
}

class DatabaseRowTemplate {
  const DatabaseRowTemplate({
    required this.id,
    required this.name,
    this.icon = '',
    this.defaultTitle = '',
    this.cellValues = const {},
    this.bodyText = '',
    this.bodyKind = DatabaseRowBodyKind.custom,
    this.isDefault = false,
  });

  factory DatabaseRowTemplate.fromJson(Map<String, dynamic> json) {
    final rawCells = json['cellValues'] as Map<String, dynamic>? ?? const {};
    final kindStr = json['bodyKind'] as String? ?? 'custom';
    final kind = DatabaseRowBodyKind.values.firstWhere(
      (k) => k.name == kindStr,
      orElse: () => DatabaseRowBodyKind.custom,
    );
    return DatabaseRowTemplate(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled template',
      icon: json['icon'] as String? ?? '',
      defaultTitle: json['defaultTitle'] as String? ?? '',
      cellValues: rawCells.map((k, v) => MapEntry(k, v.toString())),
      bodyText: json['bodyText'] as String? ?? '',
      bodyKind: kind,
      isDefault: json['isDefault'] as bool? ?? false,
    );
  }

  final String id;
  final String name;
  final String icon;
  final String defaultTitle;
  final Map<String, String> cellValues;
  final String bodyText;
  final DatabaseRowBodyKind bodyKind;
  final bool isDefault;

  DatabaseRowTemplate copyWith({
    String? id,
    String? name,
    String? icon,
    String? defaultTitle,
    Map<String, String>? cellValues,
    String? bodyText,
    DatabaseRowBodyKind? bodyKind,
    bool? isDefault,
  }) {
    return DatabaseRowTemplate(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      defaultTitle: defaultTitle ?? this.defaultTitle,
      cellValues: cellValues ?? this.cellValues,
      bodyText: bodyText ?? this.bodyText,
      bodyKind: bodyKind ?? this.bodyKind,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'defaultTitle': defaultTitle,
        'cellValues': cellValues,
        'bodyText': bodyText,
        'bodyKind': bodyKind.name,
        'isDefault': isDefault,
      };
}

/// Offline persistence and instantiation for per-database row templates ("New ▾").
class DatabaseRowTemplateService {
  const DatabaseRowTemplateService._();

  static String _storageKey(String databaseId) =>
      'notely_db_row_templates_$databaseId';

  static Future<String> resolveDatabaseId(String viewId) async {
    final res = await DatabaseViewBackendService(viewId: viewId).getDatabaseId();
    return res.fold((id) => id, (_) => viewId);
  }

  static Future<List<DatabaseRowTemplate>> loadTemplates(
    String databaseId,
  ) async {
    final raw = await getIt<KeyValueStorage>().get(_storageKey(databaseId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(DatabaseRowTemplate.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveTemplates(
    String databaseId,
    List<DatabaseRowTemplate> templates,
  ) async {
    await getIt<KeyValueStorage>().set(
      _storageKey(databaseId),
      jsonEncode(templates.map((t) => t.toJson()).toList()),
    );
  }

  static Future<DatabaseRowTemplate?> getDefaultTemplate(
    String databaseId,
  ) async {
    final templates = await loadTemplates(databaseId);
    for (final t in templates) {
      if (t.isDefault) return t;
    }
    return null;
  }

  /// Instantiates a new row in [databaseController] using [template] (if non-null),
  /// pre-populating cells, icon, and starter row document blocks locally offline.
  static Future<RowMetaPB?> createRowFromTemplate({
    required DatabaseController databaseController,
    DatabaseRowTemplate? template,
    OrderObjectPositionTypePB? position,
    String? targetRowId,
    String? groupId,
  }) async {
    final primaryField = databaseController.fieldController.fieldInfos
        .where((f) => f.isPrimary)
        .firstOrNull;

    final result = await RowBackendService.createRow(
      viewId: databaseController.viewId,
      groupId: groupId,
      position: position,
      targetRowId: targetRowId,
      withCells: (builder) {
        if (template == null) return;
        if (primaryField != null && template.defaultTitle.isNotEmpty) {
          builder.build()[primaryField.id] = template.defaultTitle;
        }
        for (final entry in template.cellValues.entries) {
          if (entry.value.isNotEmpty) {
            builder.build()[entry.key] = entry.value;
          }
        }
      },
    );

    final createdRow = result.fold((row) => row, (_) => null);
    if (createdRow == null || template == null) {
      return createdRow;
    }

    final hasBody = template.bodyKind != DatabaseRowBodyKind.custom ||
        template.bodyText.trim().isNotEmpty;

    if (hasBody && createdRow.documentId.isNotEmpty) {
      final doc = _buildDocumentForTemplate(template);
      final bytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
      await ViewBackendService.createOrphanView(
        viewId: createdRow.documentId,
        layoutType: ViewLayoutPB.Document,
        name: template.defaultTitle.isNotEmpty
            ? template.defaultTitle
            : template.name,
        desc: '',
        initialDataBytes: bytes,
      );
    }

    if (template.icon.isNotEmpty || hasBody) {
      await RowBackendService(viewId: databaseController.viewId).updateMeta(
        rowId: createdRow.id,
        iconURL: template.icon.isNotEmpty ? template.icon : null,
        isDocumentEmpty: hasBody ? false : null,
      );
    }

    return createdRow;
  }

  static Document _buildDocumentForTemplate(DatabaseRowTemplate template) {
    switch (template.bodyKind) {
      case DatabaseRowBodyKind.screenplay:
        return NotelyPageTemplates.documentFor(NotelyPageKind.screenplay);
      case DatabaseRowBodyKind.novel:
        return NotelyPageTemplates.documentFor(NotelyPageKind.novel);
      case DatabaseRowBodyKind.mindMap:
        return NotelyPageTemplates.documentFor(NotelyPageKind.mindMap);
      case DatabaseRowBodyKind.custom:
        final doc = Document.blank();
        final lines = template.bodyText.split('\n');
        final nodes = <Node>[];
        for (final rawLine in lines) {
          final line = rawLine.trimRight();
          if (line.startsWith('### ')) {
            nodes.add(
              headingNode(level: 3, text: line.substring(4)),
            );
          } else if (line.startsWith('## ')) {
            nodes.add(
              headingNode(level: 2, text: line.substring(3)),
            );
          } else if (line.startsWith('# ')) {
            nodes.add(
              headingNode(level: 1, text: line.substring(2)),
            );
          } else if (line.startsWith('- [ ] ')) {
            nodes.add(
              todoListNode(checked: false, text: line.substring(6)),
            );
          } else if (line.startsWith('- [x] ')) {
            nodes.add(
              todoListNode(checked: true, text: line.substring(6)),
            );
          } else if (line.startsWith('- ')) {
            nodes.add(bulletedListNode(text: line.substring(2)));
          } else {
            nodes.add(paragraphNode(text: line));
          }
        }
        if (nodes.isNotEmpty) {
          doc.insert([0], nodes);
        }
        return doc;
    }
  }
}
