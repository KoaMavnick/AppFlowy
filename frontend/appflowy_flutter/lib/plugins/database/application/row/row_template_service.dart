import 'dart:convert';

import 'package:appflowy/core/config/kv.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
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

enum TemplateRecurrence {
  none('None'),
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly');

  const TemplateRecurrence(this.label);
  final String label;

  static TemplateRecurrence fromName(String? raw) {
    return TemplateRecurrence.values.firstWhere(
      (r) => r.name == raw,
      orElse: () => TemplateRecurrence.none,
    );
  }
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
    this.recurrence = TemplateRecurrence.none,
    this.lastRunMs = 0,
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
      recurrence: TemplateRecurrence.fromName(json['recurrence'] as String?),
      lastRunMs: (json['lastRunMs'] as num?)?.toInt() ?? 0,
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
  final TemplateRecurrence recurrence;
  final int lastRunMs;

  DatabaseRowTemplate copyWith({
    String? id,
    String? name,
    String? icon,
    String? defaultTitle,
    Map<String, String>? cellValues,
    String? bodyText,
    DatabaseRowBodyKind? bodyKind,
    bool? isDefault,
    TemplateRecurrence? recurrence,
    int? lastRunMs,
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
      recurrence: recurrence ?? this.recurrence,
      lastRunMs: lastRunMs ?? this.lastRunMs,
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
        'recurrence': recurrence.name,
        'lastRunMs': lastRunMs,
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

  static bool isRecurringTemplateDue(
    DatabaseRowTemplate template,
    DateTime now,
  ) {
    if (template.recurrence == TemplateRecurrence.none) return false;
    if (template.lastRunMs <= 0) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(template.lastRunMs);
    final elapsed = now.difference(last);
    return switch (template.recurrence) {
      TemplateRecurrence.none => false,
      TemplateRecurrence.daily => elapsed >= const Duration(hours: 23),
      TemplateRecurrence.weekly => elapsed >= const Duration(days: 7),
      TemplateRecurrence.monthly => elapsed >= const Duration(days: 28),
    };
  }

  /// Generates rows for any recurring template whose cadence has elapsed.
  static Future<int> processDueRecurringTemplates({
    required DatabaseController databaseController,
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final dbId = await resolveDatabaseId(databaseController.viewId);
    final templates = await loadTemplates(dbId);
    var generated = 0;
    final updated = <DatabaseRowTemplate>[];
    for (final tpl in templates) {
      if (isRecurringTemplateDue(tpl, now)) {
        final stamp =
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final datedTitle = tpl.defaultTitle.isNotEmpty
            ? '${tpl.defaultTitle} ($stamp)'
            : '${tpl.name} ($stamp)';
        await _createAndPopulateRow(
          viewId: databaseController.viewId,
          primaryFieldId: databaseController.fieldController.fieldInfos
              .where((f) => f.isPrimary)
              .firstOrNull
              ?.id,
          titleOverride: datedTitle,
          template: tpl,
        );
        updated.add(tpl.copyWith(lastRunMs: now.millisecondsSinceEpoch));
        generated++;
      } else {
        updated.add(tpl);
      }
    }
    if (generated > 0) {
      await saveTemplates(dbId, updated);
    }
    return generated;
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

    return _createAndPopulateRow(
      viewId: databaseController.viewId,
      primaryFieldId: primaryField?.id,
      template: template,
      position: position,
      targetRowId: targetRowId,
      groupId: groupId,
    );
  }

  /// Creates a row directly inside [databaseViewId] offline even when no UI
  /// [DatabaseController] is mounted (used by dashboard Action Buttons).
  static Future<RowMetaPB?> createRowInDatabaseView({
    required String databaseViewId,
    String? titleOverride,
    DatabaseRowTemplate? template,
  }) async {
    final fields = await FieldBackendService.getFields(viewId: databaseViewId);
    final primaryFieldId = fields.fold<String?>(
      (list) => list.where((f) => f.isPrimary).firstOrNull?.id,
      (_) => null,
    );
    return _createAndPopulateRow(
      viewId: databaseViewId,
      primaryFieldId: primaryFieldId,
      titleOverride: titleOverride,
      template: template,
    );
  }

  static Future<RowMetaPB?> _createAndPopulateRow({
    required String viewId,
    required String? primaryFieldId,
    String? titleOverride,
    DatabaseRowTemplate? template,
    OrderObjectPositionTypePB? position,
    String? targetRowId,
    String? groupId,
  }) async {
    final now = DateTime.now();
    final rawTitle = (titleOverride != null && titleOverride.isNotEmpty)
        ? titleOverride
        : (template?.defaultTitle ?? '');
    final baseTitleForToken = rawTitle.contains('{{title}}')
        ? (template?.name ?? 'Untitled')
        : rawTitle;
    final effectiveTitle = TemplatePlaceholderResolver.resolveString(
      rawTitle,
      title: baseTitleForToken,
      now: now,
    );

    final result = await RowBackendService.createRow(
      viewId: viewId,
      groupId: groupId,
      position: position,
      targetRowId: targetRowId,
      withCells: (builder) {
        if (primaryFieldId != null && effectiveTitle.isNotEmpty) {
          builder.build()[primaryFieldId] = effectiveTitle;
        }
        if (template == null) return;
        for (final entry in template.cellValues.entries) {
          if (entry.value.isNotEmpty) {
            builder.build()[entry.key] =
                TemplatePlaceholderResolver.resolveString(
              entry.value,
              title: effectiveTitle,
              now: now,
            );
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
      final resolvedTemplate = template.copyWith(
        bodyText: TemplatePlaceholderResolver.resolveString(
          template.bodyText,
          title: effectiveTitle.isNotEmpty ? effectiveTitle : template.name,
          now: now,
        ),
      );
      final doc = _buildDocumentForTemplate(resolvedTemplate);
      final bytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
      await ViewBackendService.createOrphanView(
        viewId: createdRow.documentId,
        layoutType: ViewLayoutPB.Document,
        name: effectiveTitle.isNotEmpty ? effectiveTitle : template.name,
        desc: '',
        initialDataBytes: bytes,
      );
    }

    if (template.icon.isNotEmpty || hasBody) {
      await RowBackendService(viewId: viewId).updateMeta(
        rowId: createdRow.id,
        iconURL: template.icon.isNotEmpty ? template.icon : null,
        isDocumentEmpty: hasBody ? false : null,
      );
    }

    return createdRow;
  }

  static List<Node> parseMarkdownLinesToNodes(String text) {
    final lines = text.split('\n');
    final nodes = <Node>[];
    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.startsWith('### ')) {
        nodes.add(headingNode(level: 3, text: line.substring(4)));
      } else if (line.startsWith('## ')) {
        nodes.add(headingNode(level: 2, text: line.substring(3)));
      } else if (line.startsWith('# ')) {
        nodes.add(headingNode(level: 1, text: line.substring(2)));
      } else if (line.startsWith('- [ ] ')) {
        nodes.add(todoListNode(checked: false, text: line.substring(6)));
      } else if (line.startsWith('- [x] ')) {
        nodes.add(todoListNode(checked: true, text: line.substring(6)));
      } else if (line.startsWith('- ')) {
        nodes.add(bulletedListNode(text: line.substring(2)));
      } else {
        nodes.add(paragraphNode(text: line));
      }
    }
    return nodes;
  }

  static Document? buildDocumentForBodyKind(DatabaseRowBodyKind kind) {
    switch (kind) {
      case DatabaseRowBodyKind.screenplay:
        return NotelyPageTemplates.documentFor(NotelyPageKind.screenplay);
      case DatabaseRowBodyKind.novel:
        return NotelyPageTemplates.documentFor(NotelyPageKind.novel);
      case DatabaseRowBodyKind.mindMap:
        return NotelyPageTemplates.documentFor(NotelyPageKind.mindMap);
      case DatabaseRowBodyKind.custom:
        return null;
    }
  }

  static Document _buildDocumentForTemplate(DatabaseRowTemplate template) {
    final special = buildDocumentForBodyKind(template.bodyKind);
    if (special != null) return special;
    final doc = Document.blank();
    final nodes = parseMarkdownLinesToNodes(template.bodyText);
    if (nodes.isNotEmpty) {
      doc.insert([0], nodes);
    }
    return doc;
  }
}
