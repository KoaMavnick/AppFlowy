import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_data_loader.dart';
import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/application/row/row_service.dart';
import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/database_view_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/database/domain/layout_service.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/application/document_service.dart';
import 'package:appflowy/plugins/document/application/page_appearance_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/header/document_cover_widget.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/synced_block/synced_block_store.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/settings/application_data_storage.dart';
import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:collection/collection.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:nanoid/nanoid.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CreatedDbRuntime {
  _CreatedDbRuntime({
    required this.spec,
    required this.realViewId,
    required this.databaseId,
    required this.fieldsByRef,
    required this.optionNameToId,
    required this.rowIdsByRef,
  });

  final TemplateDatabaseSpec spec;
  final String realViewId;
  final String databaseId;
  final Map<String, FieldPB> fieldsByRef;
  final Map<String, Map<String, String>> optionNameToId;
  final Map<String, String> rowIdsByRef;
}

/// Offline template engine for listing, instantiating, saving, importing,
/// and exporting `.notelytpl` workspace bundles.
class TemplateEngineService {
  TemplateEngineService._();

  static final TemplateEngineService instance = TemplateEngineService._();

  static const String _customTemplatesKey = 'notely_custom_templates_v1';

  Future<List<TemplateBundle>> listAllTemplates() async {
    final custom = await loadCustomTemplates();
    return [...BuiltInTemplateBundles.all, ...custom];
  }

  Future<List<TemplateBundle>> loadCustomTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customTemplatesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(TemplateBundle.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCustomTemplate(TemplateBundle bundle) async {
    final custom = await loadCustomTemplates();
    final updated = [
      ...custom.where((t) => t.id != bundle.id),
      bundle.copyWith(isBuiltIn: false),
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _customTemplatesKey,
      jsonEncode(
        updated.map((t) => t.toJson()).toList(),
        toEncodable: (v) => v is Enum ? v.name : v.toString(),
      ),
    );
  }

  Future<void> deleteCustomTemplate(String templateId) async {
    final custom = await loadCustomTemplates();
    final updated = custom.where((t) => t.id != templateId).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _customTemplatesKey,
      jsonEncode(
        updated.map((t) => t.toJson()).toList(),
        toEncodable: (v) => v is Enum ? v.name : v.toString(),
      ),
    );
  }

  /// Replaces the root document nodes of an already-open untitled page in
  /// place without creating a duplicate view.
  Future<void> applyRootNodesInPlace({
    required EditorState editorState,
    required List<Map<String, dynamic>> resolvedNodes,
    String? coverType,
    String? coverDetails,
  }) async {
    final parsedDoc = Document.fromJson({
      'document': {
        'type': 'page',
        'children': resolvedNodes.isEmpty
            ? [paragraphNode().toJson()]
            : resolvedNodes,
      },
    });
    final List<Node> replacement = parsedDoc.root.children.isEmpty
        ? <Node>[paragraphNode()]
        : parsedDoc.root.children
            .map<Node>((n) => Node.fromJson(n.toJson()))
            .toList();
    final existing = List<Node>.from(editorState.document.root.children);
    final txn = editorState.transaction;
    if (existing.isNotEmpty) {
      txn.insertNodes([0], replacement);
      for (final old in existing) {
        txn.deleteNode(old);
      }
    } else {
      txn.insertNodes([0], replacement);
    }
    if (coverType != null && coverType.isNotEmpty) {
      txn.updateNode(editorState.document.root, {
        DocumentHeaderBlockKeys.coverType: coverType,
        if (coverDetails != null)
          DocumentHeaderBlockKeys.coverDetails: coverDetails,
      });
    }
    await editorState.apply(txn);
  }

  /// Instantiates a complete [TemplateBundle] (pages, nested hierarchy,
  /// databases, relations, rollups, formulas, linked views, rows, synced blocks)
  /// offline under [parentViewId]. When [existingRootViewId] and
  /// [existingRootEditorState] are passed, the root page is applied **in place**
  /// inside that opened page without creating a duplicate page.
  Future<ViewPB?> instantiateBundle({
    required TemplateBundle bundle,
    required String parentViewId,
    ViewSectionPB? section,
    String? titleOverride,
    DateTime? nowOverride,
    String? existingRootViewId,
    EditorState? existingRootEditorState,
  }) async {
    final inPlaceRoot =
        existingRootViewId != null &&
        existingRootViewId.isNotEmpty &&
        existingRootEditorState != null;
    final remapper = TemplateIdRemapper.allocate(
      bundle,
      refOverrides: inPlaceRoot
          ? {bundle.rootRef: existingRootViewId}
          : const {},
    );
    final now = nowOverride ?? DateTime.now();

    // 1. Seed synced blocks in store upfront with fresh UUID sync_ids
    for (final sb in bundle.syncedBlocks) {
      final realSyncId = remapper.resolve(sb.refId);
      final resolvedChildren = TemplatePlaceholderResolver.resolveNodes(
        remapper.remapNodes(sb.childrenNodes),
        title: titleOverride ?? bundle.name,
        now: now,
      );
      await SyncedBlockStore.instance.save(
        syncId: realSyncId,
        childrenJson: resolvedChildren,
        bumpRevision: false,
      );
    }

    // 2. Topologically order pages so parent pages are created before subpages
    final orderedPages = _sortPagesTopologically(bundle.pages);
    ViewPB? createdRootView;

    for (final page in orderedPages) {
      final realPageId = remapper.resolve(page.refId);
      final realParentId = resolveTemplatePageParentId(
        page: page,
        rootRef: bundle.rootRef,
        rootParentViewId: parentViewId,
        resolveRef: remapper.resolve,
      );

      final rawTitle = (page.refId == bundle.rootRef &&
              titleOverride != null &&
              titleOverride.trim().isNotEmpty)
          ? titleOverride.trim()
          : page.title;
      final pageTitle = TemplatePlaceholderResolver.resolveString(
        rawTitle,
        title: rawTitle.contains('{{title}}') ? bundle.name : rawTitle,
        now: now,
      );

      final resolvedNodes = TemplatePlaceholderResolver.resolveNodes(
        remapper.remapNodes(page.documentNodes),
        title: pageTitle,
        now: now,
      );

      if (inPlaceRoot && page.refId == bundle.rootRef) {
        await applyRootNodesInPlace(
          editorState: existingRootEditorState,
          resolvedNodes: resolvedNodes,
          coverType: page.coverType,
          coverDetails: page.coverDetails,
        );
        ViewPB? existingView;
        try {
          existingView = await ViewBackendService.updateView(
            viewId: existingRootViewId,
            name: pageTitle,
          ).fold<ViewPB?>((v) => v, (_) => null);
          existingView ??= await ViewBackendService.getView(existingRootViewId)
              .fold<ViewPB?>((v) => v, (_) => null);
          if (existingView != null && page.icon.isNotEmpty) {
            await ViewBackendService.updateViewIcon(
              view: existingView,
              viewIcon: EmojiIconData.emoji(page.icon),
            );
          }
        } catch (_) {}
        createdRootView = existingView ?? ViewPB(id: existingRootViewId, name: pageTitle);
        if (page.fullWidth || page.smallText || page.fontStyle != 'default') {
          await PageAppearanceService.instance.update(
            existingRootViewId,
            PageAppearanceSettings(
              fullWidth: page.fullWidth,
              smallText: page.smallText,
              fontStyle: PageFontStyle.fromStorage(page.fontStyle),
            ),
          );
        }
        continue;
      }

      final doc = Document.fromJson({
        'document': {
          'type': 'page',
          'children': resolvedNodes.isEmpty
              ? [paragraphNode().toJson()]
              : resolvedNodes,
        },
      });
      if (page.coverType != null && page.coverType!.isNotEmpty) {
        doc.root.updateAttributes({
          DocumentHeaderBlockKeys.coverType: page.coverType,
          if (page.coverDetails != null)
            DocumentHeaderBlockKeys.coverDetails: page.coverDetails,
        });
      }
      final docBytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();

      final result = await ViewBackendService.createView(
        viewId: realPageId,
        layoutType: ViewLayoutPB.Document,
        parentViewId: realParentId,
        name: pageTitle,
        initialDataBytes: docBytes,
        section: realParentId == parentViewId ? section : null,
      );

      final created = result.fold<ViewPB?>((v) => v, (_) => null);
      if (created == null) continue;

      if (page.refId == bundle.rootRef) {
        createdRootView = created;
      } else {
        createdRootView ??= created;
      }

      if (page.icon.isNotEmpty) {
        await ViewBackendService.updateViewIcon(
          view: created,
          viewIcon: EmojiIconData.emoji(page.icon),
        );
      }

      if (page.fullWidth || page.smallText || page.fontStyle != 'default') {
        await PageAppearanceService.instance.update(
          created.id,
          PageAppearanceSettings(
            fullWidth: page.fullWidth,
            smallText: page.smallText,
            fontStyle: PageFontStyle.fromStorage(page.fontStyle),
          ),
        );
      }
    }

    // Fallback: if bundle had no pages, instantiate a blank root container page
    createdRootView ??= await ViewBackendService.createView(
      layoutType: ViewLayoutPB.Document,
      parentViewId: parentViewId,
      name: bundle.name,
      section: section,
    ).fold<ViewPB?>((v) => v, (_) => null);

    if (createdRootView == null) return null;

    // 3. Create primary databases & basic (non-relation/rollup/formula) fields
    final dbRuntimes = <String, _CreatedDbRuntime>{};
    for (final db in bundle.databases) {
      final realDbViewId = remapper.resolve(db.refId);
      final realDbParentId = db.parentPageRef.isEmpty
          ? createdRootView.id
          : remapper.resolve(db.parentPageRef);
      final dbLayout =
          DatabaseLayoutPB.valueOf(db.defaultLayout) ?? DatabaseLayoutPB.Grid;

      final dbViewRes = await ViewBackendService.createView(
        viewId: realDbViewId,
        layoutType: viewLayoutFromDatabaseLayout(dbLayout),
        parentViewId: realDbParentId,
        name: db.title,
        ext: {'database_layout': '${dbLayout.value}'},
      );
      final dbView = dbViewRes.fold<ViewPB?>((v) => v, (_) => null);
      if (dbView == null) continue;

      if (db.icon.isNotEmpty) {
        await ViewBackendService.updateViewIcon(
          view: dbView,
          viewIcon: EmojiIconData.emoji(db.icon),
        );
      }

      final databaseId = await DatabaseViewBackendService(viewId: dbView.id)
          .getDatabaseId()
          .fold((id) => id, (_) => dbView.id);

      final existingFields = await FieldBackendService.getFields(
        viewId: dbView.id,
      ).fold<List<FieldPB>>((list) => list, (_) => []);

      final primarySpec = db.fields.firstWhereOrNull((f) => f.isPrimary);
      final existingPrimary =
          existingFields.firstWhereOrNull((f) => f.isPrimary);
      final fieldsByRef = <String, FieldPB>{};
      final optionNameToId = <String, Map<String, String>>{};

      if (existingPrimary != null && primarySpec != null) {
        await FieldBackendService(
          viewId: dbView.id,
          fieldId: existingPrimary.id,
        ).updateField(name: primarySpec.name);
        fieldsByRef[primarySpec.refId] = existingPrimary;
      }

      // Remove default non-primary fields before creating template schema cleanly
      for (final f in existingFields) {
        if (!f.isPrimary) {
          await FieldBackendService.deleteField(
            viewId: dbView.id,
            fieldId: f.id,
          );
        }
      }

      for (final fieldSpec in db.fields) {
        if (fieldSpec.isPrimary) continue;
        final ft =
            FieldType.valueOf(fieldSpec.fieldType) ?? FieldType.RichText;
        if (ft == FieldType.Relation ||
            ft == FieldType.Rollup ||
            ft == FieldType.Formula) {
          continue;
        }
        final built = _buildSelectOptionTypeOption(fieldSpec, ft);
        if (built.$2.isNotEmpty) {
          optionNameToId[fieldSpec.refId] = built.$2;
        }
        final createdField = await FieldBackendService.createField(
          viewId: dbView.id,
          fieldType: ft,
          fieldName: fieldSpec.name,
          typeOptionData: built.$1,
        ).fold<FieldPB?>((f) => f, (_) => null);
        if (createdField != null) {
          fieldsByRef[fieldSpec.refId] = createdField;
        }
      }

      dbRuntimes[db.refId] = _CreatedDbRuntime(
        spec: db,
        realViewId: dbView.id,
        databaseId: databaseId,
        fieldsByRef: fieldsByRef,
        optionNameToId: optionNameToId,
        rowIdsByRef: {},
      );
    }

    // 4. Create Relation fields (now that every databaseId exists)
    for (final runtime in dbRuntimes.values) {
      for (final fieldSpec in runtime.spec.fields) {
        if (fieldSpec.fieldType != FieldType.Relation.value) continue;
        final targetRuntime = dbRuntimes[fieldSpec.relationTargetDbRef];
        if (targetRuntime == null) continue;
        final opt = RelationTypeOptionPB(
          databaseId: targetRuntime.databaseId,
          twoWay: fieldSpec.relationTwoWay,
        );
        final createdField = await FieldBackendService.createField(
          viewId: runtime.realViewId,
          fieldType: FieldType.Relation,
          fieldName: fieldSpec.name,
          typeOptionData: opt.writeToBuffer(),
        ).fold<FieldPB?>((f) => f, (_) => null);
        if (createdField != null) {
          runtime.fieldsByRef[fieldSpec.refId] = createdField;
        }
      }
    }

    // 5. Create Rollup and Formula fields (now that relations & base fields exist)
    for (final runtime in dbRuntimes.values) {
      for (final fieldSpec in runtime.spec.fields) {
        if (fieldSpec.fieldType == FieldType.Rollup.value) {
          final relField = runtime.fieldsByRef[fieldSpec.rollupRelationFieldRef];
          if (relField == null) continue;
          final relSpec = runtime.spec.fields.firstWhereOrNull(
            (f) => f.refId == fieldSpec.rollupRelationFieldRef,
          );
          final targetDb =
              relSpec != null ? dbRuntimes[relSpec.relationTargetDbRef] : null;
          final targetField = targetDb?.fieldsByRef.values.firstWhereOrNull(
            (f) => f.name == fieldSpec.rollupTargetFieldName,
          );
          final fn = RollupFunctionPB.valueOf(fieldSpec.rollupFunction) ??
              RollupFunctionPB.RollupCountAll;
          final opt = RollupTypeOptionPB(
            relationFieldId: relField.id,
            targetFieldId: targetField?.id ?? '',
            function: fn,
          );
          final created = await FieldBackendService.createField(
            viewId: runtime.realViewId,
            fieldType: FieldType.Rollup,
            fieldName: fieldSpec.name,
            typeOptionData: opt.writeToBuffer(),
          ).fold<FieldPB?>((f) => f, (_) => null);
          if (created != null) {
            runtime.fieldsByRef[fieldSpec.refId] = created;
          }
        } else if (fieldSpec.fieldType == FieldType.Formula.value) {
          final opt = FormulaTypeOptionPB(
            expression: fieldSpec.formulaExpression ?? '',
          );
          final created = await FieldBackendService.createField(
            viewId: runtime.realViewId,
            fieldType: FieldType.Formula,
            fieldName: fieldSpec.name,
            typeOptionData: opt.writeToBuffer(),
          ).fold<FieldPB?>((f) => f, (_) => null);
          if (created != null) {
            runtime.fieldsByRef[fieldSpec.refId] = created;
          }
        }
      }
    }

    // 6. Save per-DB Row Templates & create Linked Views
    for (final runtime in dbRuntimes.values) {
      if (runtime.spec.rowTemplates.isNotEmpty) {
        await DatabaseRowTemplateService.saveTemplates(
          runtime.databaseId,
          runtime.spec.rowTemplates,
        );
      }
      for (final lv in runtime.spec.linkedViews) {
        final realLvId = remapper.resolve(lv.refId);
        final realParentId = lv.parentPageRef.isEmpty
            ? createdRootView.id
            : remapper.resolve(lv.parentPageRef);
        final lvLayout =
            DatabaseLayoutPB.valueOf(lv.layout) ?? DatabaseLayoutPB.Grid;
        await ViewBackendService.createView(
          viewId: realLvId,
          layoutType: viewLayoutFromDatabaseLayout(lvLayout),
          parentViewId: realParentId,
          name: lv.name,
          ext: {
            'database_id': runtime.databaseId,
            'database_layout': '${lvLayout.value}',
          },
        );
      }
    }

    // 7. Populate Rows & Row Documents
    final primaryFieldRefByDb = <String, String>{};
    for (final runtime in dbRuntimes.values) {
      final primarySpec =
          runtime.spec.fields.firstWhereOrNull((f) => f.isPrimary);
      if (primarySpec != null) {
        primaryFieldRefByDb[runtime.spec.refId] = primarySpec.refId;
      }
    }

    for (final runtime in dbRuntimes.values) {
      final primaryRef = primaryFieldRefByDb[runtime.spec.refId];
      for (final rowSpec in runtime.spec.rows) {
        final createdRow = await RowBackendService.createRow(
          viewId: runtime.realViewId,
          withCells: (builder) {
            for (final entry in rowSpec.cells.entries) {
              final targetRef =
                  entry.key == 'primary' ? primaryRef : entry.key;
              if (targetRef == null) continue;
              final fieldPb = runtime.fieldsByRef[targetRef];
              if (fieldPb == null) continue;
              final rawValue = entry.value;
              final encoded = _encodeCellValueForField(
                fieldPb: fieldPb,
                rawValue: rawValue,
                optionNameToId: runtime.optionNameToId[targetRef] ?? const {},
              );
              if (encoded.isNotEmpty) {
                builder.build()[fieldPb.id] = encoded;
              }
            }
          },
        ).fold<RowMetaPB?>((r) => r, (_) => null);

        if (createdRow == null) continue;
        if (rowSpec.refId.isNotEmpty) {
          runtime.rowIdsByRef[rowSpec.refId] = createdRow.id;
        }

        final hasCustomNodes = rowSpec.bodyNodes.isNotEmpty;
        final hasSpecialKind = rowSpec.bodyKind != DatabaseRowBodyKind.custom;
        if ((hasCustomNodes || hasSpecialKind) &&
            createdRow.documentId.isNotEmpty) {
          final Document? rowDoc;
          if (hasCustomNodes) {
            rowDoc = Document.fromJson({
              'document': {
                'type': 'page',
                'children': remapper.remapNodes(rowSpec.bodyNodes),
              },
            });
          } else {
            rowDoc = DatabaseRowTemplateService.buildDocumentForBodyKind(
              rowSpec.bodyKind,
            );
          }
          if (rowDoc != null) {
            final bytes =
                DocumentDataPBFromTo.fromDocument(rowDoc)?.writeToBuffer();
            await ViewBackendService.createOrphanView(
              viewId: createdRow.documentId,
              layoutType: ViewLayoutPB.Document,
              name: rowSpec.cells['primary'] ?? 'Untitled',
              desc: '',
              initialDataBytes: bytes,
            );
          }
        }

        if (rowSpec.icon.isNotEmpty || hasCustomNodes || hasSpecialKind) {
          await RowBackendService(viewId: runtime.realViewId).updateMeta(
            rowId: createdRow.id,
            iconURL: rowSpec.icon.isNotEmpty ? rowSpec.icon : null,
            isDocumentEmpty:
                (hasCustomNodes || hasSpecialKind) ? false : null,
          );
        }
      }
    }

    // 8. Wire Relation cell links now that all rows exist
    final rowIdLookup = <String, String>{};
    for (final runtime in dbRuntimes.values) {
      rowIdLookup.addAll(runtime.rowIdsByRef);
    }

    for (final runtime in dbRuntimes.values) {
      for (final rowSpec in runtime.spec.rows) {
        if (rowSpec.relationLinks.isEmpty || rowSpec.refId.isEmpty) continue;
        final sourceRowId = runtime.rowIdsByRef[rowSpec.refId];
        if (sourceRowId == null) continue;

        for (final linkEntry in rowSpec.relationLinks.entries) {
          // Resolve relation field either in source DB or paired target DB
          var relationField = runtime.fieldsByRef[linkEntry.key];
          if (relationField == null) {
            // Find any relation field on source DB targeting the linked row's DB
            final targetRowId =
                linkEntry.value.isNotEmpty ? rowIdLookup[linkEntry.value.first] : null;
            if (targetRowId != null) {
              for (final f in runtime.fieldsByRef.values) {
                if (f.fieldType == FieldType.Relation) {
                  relationField = f;
                  break;
                }
              }
            }
          }
          // Even if the spec key lived on the opposite side of a two-way relation,
          // locate target DB runtime and apply the link from whichever side owns the field.
          final targetIds = linkEntry.value
              .map((ref) => rowIdLookup[ref])
              .whereType<String>()
              .toList();
          if (targetIds.isEmpty) continue;

          if (relationField != null) {
            await DatabaseEventUpdateRelationCell(
              RelationCellChangesetPB(
                viewId: runtime.realViewId,
                cellId: CellIdPB(
                  viewId: runtime.realViewId,
                  fieldId: relationField.id,
                  rowId: sourceRowId,
                ),
                insertedRowIds: targetIds,
              ),
            ).send();
          } else {
            for (final otherRuntime in dbRuntimes.values) {
              final otherField = otherRuntime.fieldsByRef[linkEntry.key];
              if (otherField != null) {
                for (final targetRowId in targetIds) {
                  await DatabaseEventUpdateRelationCell(
                    RelationCellChangesetPB(
                      viewId: otherRuntime.realViewId,
                      cellId: CellIdPB(
                        viewId: otherRuntime.realViewId,
                        fieldId: otherField.id,
                        rowId: targetRowId,
                      ),
                      insertedRowIds: [sourceRowId],
                    ),
                  ).send();
                }
                break;
              }
            }
          }
        }
      }
    }

    return createdRootView;
  }

  /// Exports a workspace page (or database) and its entire nested subtree into
  /// a portable offline [TemplateBundle].
  Future<TemplateBundle> exportViewSubtreeAsBundle({
    required ViewPB rootView,
    required String name,
    String description = '',
    String icon = '📄',
    String category = 'Custom',
    bool includeDatabaseRows = true,
  }) async {
    final allViews = <ViewPB>[];
    final visited = <String>{};

    Future<void> collectTree(ViewPB v) async {
      if (!visited.add(v.id)) return;
      allViews.add(v);
      final children = await ViewBackendService.getChildViews(viewId: v.id)
          .fold<List<ViewPB>>((list) => list, (_) => []);
      for (final child in children) {
        final full = await ViewBackendService.getView(child.id)
            .fold<ViewPB>((s) => s, (_) => child);
        await collectTree(full);
      }
    }

    await collectTree(rootView);

    final idToRef = <String, String>{};
    for (int i = 0; i < allViews.length; i++) {
      final v = allViews[i];
      idToRef[v.id] = v.id == rootView.id ? 'root' : 'view_$i';
    }

    final docService = DocumentService();
    final pages = <TemplatePageSpec>[];
    final databases = <TemplateDatabaseSpec>[];
    final syncedIdsSeen = <String>{};
    final syncedBlocks = <TemplateSyncedBlockSpec>[];
    final databaseIdToPrimaryRef = <String, String>{};

    // First pass: register primary databases so linked views can attach cleanly
    for (final v in allViews) {
      if (v.layout == ViewLayoutPB.Document) continue;
      final metaId = await DatabaseViewBackendService(viewId: v.id)
          .getDatabaseId()
          .fold((id) => id, (_) => v.id);
      if (!databaseIdToPrimaryRef.containsKey(metaId)) {
        databaseIdToPrimaryRef[metaId] = idToRef[v.id]!;
      }
    }

    String remapString(String value) {
      final ref = idToRef[value];
      return ref != null ? '@ref:$ref' : value;
    }

    void collectSheetRefs(Map<String, dynamic> raw) {
      final type = raw['type'] as String? ?? '';
      final attrs = (raw['data'] as Map<String, dynamic>?) ??
          (raw['attributes'] as Map<String, dynamic>?);
      if (type == 'notely_sheet' && attrs != null && attrs['data'] is String) {
        try {
          final sheet = jsonDecode(attrs['data'] as String);
          if (sheet is Map<String, dynamic>) {
            final sid = sheet['id']?.toString() ?? '';
            if (sid.isNotEmpty) {
              idToRef.putIfAbsent(sid, () => 'sheet_${idToRef.length}');
            }
          }
        } catch (_) {}
      }
      final children = raw['children'];
      if (children is List) {
        for (final c in children.whereType<Map<String, dynamic>>()) {
          collectSheetRefs(c);
        }
      }
    }

    Map<String, dynamic> normalizeNode(Map<String, dynamic> raw) {
      final copy = Map<String, dynamic>.from(
        jsonDecode(
          jsonEncode(raw, toEncodable: (v) => v is Enum ? v.name : v.toString()),
        ) as Map,
      );
      final type = copy['type'] as String? ?? '';
      final attrs = (copy['data'] as Map<String, dynamic>?) ??
          (copy['attributes'] as Map<String, dynamic>?);
      if (attrs != null) {
        for (final key in ['view_id', 'parent_id', 'viewId']) {
          final val = attrs[key];
          if (val is String && idToRef.containsKey(val)) {
            attrs[key] = '@ref:${idToRef[val]}';
          }
        }
        if (type == SyncedBlockKeys.type && attrs['sync_id'] is String) {
          final syncId = attrs['sync_id'] as String;
          syncedIdsSeen.add(syncId);
          attrs['sync_id'] = '@ref:sync_$syncId';
        }
        if (type == 'notely_card' &&
            attrs['target_id'] is String &&
            idToRef.containsKey(attrs['target_id'])) {
          attrs['target_id'] = '@ref:${idToRef[attrs['target_id']]}';
        }
        if (type == 'notely_sheet' && attrs['data'] is String) {
          try {
            final sheet = jsonDecode(attrs['data'] as String);
            if (sheet is Map<String, dynamic> && sheet['id'] is String) {
              sheet['id'] = remapString(sheet['id'] as String);
              attrs['data'] = jsonEncode(sheet);
            }
          } catch (_) {}
        }
        if (type == 'notely_chart' && attrs['data'] is String) {
          try {
            final cfg = jsonDecode(attrs['data'] as String);
            if (cfg is Map<String, dynamic> &&
                cfg['sheetId'] is String &&
                (cfg['sheetId'] as String).isNotEmpty) {
              cfg['sheetId'] = remapString(cfg['sheetId'] as String);
              attrs['data'] = jsonEncode(cfg);
            }
          } catch (_) {}
        }
        if (type == 'action_button' && attrs['steps_json'] is String) {
          try {
            final steps = jsonDecode(attrs['steps_json'] as String) as List;
            for (final s in steps) {
              if (s is Map<String, dynamic> && s['targetViewId'] is String) {
                s['targetViewId'] = remapString(s['targetViewId'] as String);
              }
            }
            attrs['steps_json'] = jsonEncode(steps);
          } catch (_) {}
        }
      }
      final children = copy['children'];
      if (children is List) {
        copy['children'] = children
            .whereType<Map<String, dynamic>>()
            .map(normalizeNode)
            .toList();
      }
      return copy;
    }

    for (final v in allViews) {
      final refId = idToRef[v.id]!;
      final parentRef =
          v.id == rootView.id ? null : (idToRef[v.parentViewId] ?? 'root');

      if (v.layout == ViewLayoutPB.Document) {
        final docData = await docService
            .getDocument(documentId: v.id)
            .fold<Document?>((pb) => pb.toDocument(), (_) => null);
        if (docData != null) {
          for (final n in docData.root.children) {
            collectSheetRefs(n.toJson());
          }
        }
        final nodes = docData == null
            ? <Map<String, dynamic>>[]
            : docData.root.children
                .map((n) => normalizeNode(n.toJson()))
                .toList();
        final pageAppearance = await PageAppearanceService.instance.load(v.id);
        final rootAttrs = docData?.root.attributes;
        final coverType =
            rootAttrs?[DocumentHeaderBlockKeys.coverType]?.toString();
        final coverDetails =
            rootAttrs?[DocumentHeaderBlockKeys.coverDetails]?.toString();

        pages.add(
          TemplatePageSpec(
            refId: refId,
            parentRef: parentRef,
            title: v.name.isEmpty ? 'Untitled' : v.name,
            icon: v.icon.value,
            coverType: (coverType != null && coverType != 'CoverType.none')
                ? coverType
                : null,
            coverDetails: coverDetails,
            fullWidth: pageAppearance.fullWidth,
            smallText: pageAppearance.smallText,
            fontStyle: pageAppearance.fontStyle.storageKey,
            documentNodes: nodes,
          ),
        );
      } else {
        final dbId = await DatabaseViewBackendService(viewId: v.id)
            .getDatabaseId()
            .fold((id) => id, (_) => v.id);
        final isPrimaryDb = databaseIdToPrimaryRef[dbId] == refId;
        if (!isPrimaryDb) {
          continue;
        }
        final dbSpec = await _exportDatabaseSpec(
          view: v,
          refId: refId,
          parentRef: parentRef ?? 'root',
          databaseId: dbId,
          allViews: allViews,
          idToRef: idToRef,
          includeRows: includeDatabaseRows,
        );
        databases.add(dbSpec);
      }
    }

    for (final syncId in syncedIdsSeen) {
      final record = await SyncedBlockStore.instance.load(syncId);
      if (record != null) {
        syncedBlocks.add(
          TemplateSyncedBlockSpec(
            refId: 'sync_$syncId',
            childrenNodes: record.childrenJson.map(normalizeNode).toList(),
          ),
        );
      }
    }

    return TemplateBundle(
      id: nanoid(12),
      name: name.trim().isEmpty ? rootView.nameOrDefault : name.trim(),
      description: description.trim().isEmpty
          ? 'Saved from "${rootView.nameOrDefault}"'
          : description.trim(),
      icon: icon.isEmpty ? '📄' : icon,
      category: category,
      rootRef: idToRef[rootView.id] ?? 'root',
      pages: pages,
      databases: databases,
      syncedBlocks: syncedBlocks,
    );
  }

  Future<String?> exportBundleToFile(TemplateBundle bundle) async {
    final safeName = bundle.name
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp('^_+|_+\$'), '');
    final fileName =
        '${safeName.isEmpty ? 'template' : safeName}.$notelyTemplateFileExtension';
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: 'Export Notely Template (.notelytpl)',
      fileName: fileName,
    );
    if (path == null || path.isEmpty) return null;
    final targetPath = path.endsWith('.$notelyTemplateFileExtension')
        ? path
        : '$path.$notelyTemplateFileExtension';
    await File(targetPath).writeAsString(bundle.toPrettyJson());
    return targetPath;
  }

  Future<TemplateBundle?> importBundleFromFile() async {
    final res = await getIt<FilePickerService>().pickFiles(
      dialogTitle: 'Import Notely Template (.notelytpl)',
    );
    final filePath = res?.files.firstOrNull?.path;
    if (filePath == null || filePath.isEmpty) return null;
    final raw = await File(filePath).readAsString();
    final parsed = TemplateBundle.tryParseJson(raw);
    if (parsed == null) return null;
    final imported = parsed.copyWith(id: nanoid(12), isBuiltIn: false);
    await saveCustomTemplate(imported);
    await mirrorCustomTemplatesToBackupFile();
    return imported;
  }

  /// Captures a selected group of editor blocks (preserving synced blocks &
  /// embedded database view references) as a reusable user [TemplateBundle].
  Future<TemplateBundle> exportSelectedBlocksAsBundle({
    required List<Node> selectedNodes,
    required String name,
    String description = '',
    String icon = '🧩',
    String category = 'Custom',
    String? coverType,
    String? coverDetails,
    bool includeDatabaseRows = true,
  }) async {
    final normalizedNodes = <Map<String, dynamic>>[];
    final syncedIds = <String>{};
    final embeddedViewIds = <String>{};

    void scanAndNormalize(Map<String, dynamic> nodeMap) {
      final type = nodeMap['type'] as String? ?? '';
      final attrs = (nodeMap['data'] as Map<String, dynamic>?) ??
          (nodeMap['attributes'] as Map<String, dynamic>?);
      if (attrs != null) {
        if (type == SyncedBlockKeys.type && attrs['sync_id'] is String) {
          final syncId = attrs['sync_id'] as String;
          syncedIds.add(syncId);
          attrs['sync_id'] = '@ref:sync_$syncId';
        }
        for (final key in ['view_id', 'viewId']) {
          final vId = attrs[key];
          if (vId is String && vId.isNotEmpty) {
            embeddedViewIds.add(vId);
            attrs[key] = '@ref:db_$vId';
          }
        }
      }
      final children = nodeMap['children'];
      if (children is List) {
        for (final child in children.whereType<Map<String, dynamic>>()) {
          scanAndNormalize(child);
        }
      }
    }

    for (final node in selectedNodes) {
      final copy = Map<String, dynamic>.from(
        jsonDecode(
          jsonEncode(
            node.toJson(),
            toEncodable: (v) => v is Enum ? v.name : v.toString(),
          ),
        ) as Map,
      );
      scanAndNormalize(copy);
      normalizedNodes.add(copy);
    }

    final databases = <TemplateDatabaseSpec>[];
    final seenDbIds = <String>{};
    for (final viewId in embeddedViewIds) {
      final v = await ViewBackendService.getView(viewId)
          .then((r) => r.fold<ViewPB?>((s) => s, (_) => null));
      if (v == null || v.layout == ViewLayoutPB.Document) continue;
      final dbId = await DatabaseViewBackendService(viewId: v.id)
          .getDatabaseId()
          .fold((id) => id, (_) => v.id);
      if (!seenDbIds.add(dbId)) continue;
      final dbSpec = await _exportDatabaseSpec(
        view: v,
        refId: 'db_${v.id}',
        parentRef: 'root',
        databaseId: dbId,
        allViews: [v],
        idToRef: {v.id: 'db_${v.id}'},
        includeRows: includeDatabaseRows,
      );
      databases.add(dbSpec);
    }

    final syncedBlocks = <TemplateSyncedBlockSpec>[];
    for (final syncId in syncedIds) {
      final record = await SyncedBlockStore.instance.load(syncId);
      if (record != null) {
        final normalizedChildren = record.childrenJson.map((c) {
          final cloned = Map<String, dynamic>.from(
            jsonDecode(jsonEncode(c)) as Map,
          );
          scanAndNormalize(cloned);
          return cloned;
        }).toList();
        syncedBlocks.add(
          TemplateSyncedBlockSpec(
            refId: 'sync_$syncId',
            childrenNodes: normalizedChildren,
          ),
        );
      }
    }

    final cleanName = name.trim().isEmpty ? 'Block Snippet Template' : name.trim();
    return TemplateBundle(
      id: nanoid(12),
      name: cleanName,
      description: description.trim().isEmpty
          ? 'Saved from selected editor blocks'
          : description.trim(),
      icon: icon.isEmpty ? '🧩' : icon,
      category: category,
      rootRef: 'root',
      pages: [
        TemplatePageSpec(
          refId: 'root',
          title: cleanName,
          icon: icon.isEmpty ? '🧩' : icon,
          coverType: coverType,
          coverDetails: coverDetails,
          documentNodes: normalizedNodes,
        ),
      ],
      databases: databases,
      syncedBlocks: syncedBlocks,
    );
  }

  Future<TemplateBundle?> renameCustomTemplate(
    String templateId,
    String newName,
  ) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return null;
    final all = await loadCustomTemplates();
    final idx = all.indexWhere((t) => t.id == templateId);
    if (idx < 0) return null;
    final updated = all[idx].copyWith(name: trimmed);
    await saveCustomTemplate(updated);
    await mirrorCustomTemplatesToBackupFile();
    return updated;
  }

  Future<TemplateBundle> duplicateTemplate(
    TemplateBundle source, {
    String? newName,
  }) async {
    final copyName = (newName != null && newName.trim().isNotEmpty)
        ? newName.trim()
        : '${source.name} (Copy)';
    final duplicated = source.copyWith(
      id: nanoid(12),
      name: copyName,
      isBuiltIn: false,
      category: source.isBuiltIn ? 'Custom' : source.category,
    );
    await saveCustomTemplate(duplicated);
    await mirrorCustomTemplatesToBackupFile();
    return duplicated;
  }

  /// Updates the root page of a saved custom [template] from an edited
  /// [document] WITHOUT touching any workspace pages previously created from it.
  Future<TemplateBundle> updateCustomTemplateFromEditorDocument({
    required TemplateBundle template,
    required String title,
    required String icon,
    required Document document,
  }) async {
    final nodesJson = document.root.children
        .map(
          (n) => Map<String, dynamic>.from(
            jsonDecode(
              jsonEncode(
                n.toJson(),
                toEncodable: (v) => v is Enum ? v.name : v.toString(),
              ),
            ) as Map,
          ),
        )
        .toList();
    final rootAttrs = document.root.attributes;
    final coverType = rootAttrs[DocumentHeaderBlockKeys.coverType]?.toString();
    final coverDetails =
        rootAttrs[DocumentHeaderBlockKeys.coverDetails]?.toString();

    final pages = List<TemplatePageSpec>.from(template.pages);
    final rootIndex = pages.indexWhere((p) => p.refId == template.rootRef);
    final existingRoot = rootIndex >= 0
        ? pages[rootIndex]
        : TemplatePageSpec(
            refId: template.rootRef,
            title: template.name,
            icon: template.icon,
          );
    final updatedRoot = existingRoot.copyWith(
      title: title.trim().isEmpty ? existingRoot.title : title.trim(),
      icon: icon.isEmpty ? existingRoot.icon : icon,
      coverType: (coverType != null && coverType != 'CoverType.none')
          ? coverType
          : null,
      coverDetails: coverDetails,
      documentNodes: nodesJson,
    );
    if (rootIndex >= 0) {
      pages[rootIndex] = updatedRoot;
    } else {
      pages.insert(0, updatedRoot);
    }

    final updatedBundle = template.copyWith(
      name: updatedRoot.title,
      icon: updatedRoot.icon,
      isBuiltIn: false,
      pages: pages,
    );
    await saveCustomTemplate(updatedBundle);
    await mirrorCustomTemplatesToBackupFile();
    return updatedBundle;
  }

  static String encodeUserTemplatesBackupJson(List<TemplateBundle> templates) {
    return const JsonEncoder.withIndent('  ').convert({
      'formatVersion': notelyTemplateFormatVersion,
      'kind': 'notely_user_templates_backup',
      'exportedAtIso': DateTime.now().toIso8601String(),
      'templates': templates.map((t) => t.toJson()).toList(),
    });
  }

  static List<TemplateBundle> decodeUserTemplatesBackupJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final list = decoded['templates'];
        if (list is List) {
          return list
              .whereType<Map<String, dynamic>>()
              .map((j) => TemplateBundle.fromJson(j).copyWith(isBuiltIn: false))
              .toList();
        }
        // Also support single .notelytpl JSON file passed into restore
        final single = TemplateBundle.tryParseJson(raw);
        if (single != null) {
          return [single.copyWith(isBuiltIn: false)];
        }
      } else if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map((j) => TemplateBundle.fromJson(j).copyWith(isBuiltIn: false))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<String?> mirrorCustomTemplatesToBackupFile({
    Directory? backupDir,
  }) async {
    try {
      final custom = await loadCustomTemplates();
      Directory? targetDir = backupDir;
      if (targetDir == null && getIt.isRegistered<ApplicationDataStorage>()) {
        final path = await getIt<ApplicationDataStorage>().getPath();
        targetDir = Directory(path);
      }
      if (targetDir == null) return null;
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final file = File('${targetDir.path}/notely_templates_backup.json');
      await file.writeAsString(encodeUserTemplatesBackupJson(custom));
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> exportAllUserTemplatesBackupToFile() async {
    final custom = await loadCustomTemplates();
    final path = await getIt<FilePickerService>().saveFile(
      dialogTitle: 'Backup All User Templates (.json)',
      fileName: 'notely_user_templates_backup.json',
    );
    if (path == null || path.isEmpty) return null;
    final targetPath = path.endsWith('.json') ? path : '$path.json';
    await File(targetPath).writeAsString(
      encodeUserTemplatesBackupJson(custom),
    );
    return targetPath;
  }

  Future<int> importUserTemplatesBackupFromFile() async {
    final res = await getIt<FilePickerService>().pickFiles(
      dialogTitle: 'Restore User Templates Backup (.json / .notelytpl)',
    );
    final filePath = res?.files.firstOrNull?.path;
    if (filePath == null || filePath.isEmpty) return 0;
    final raw = await File(filePath).readAsString();
    final parsed = decodeUserTemplatesBackupJson(raw);
    for (final tpl in parsed) {
      await saveCustomTemplate(tpl);
    }
    if (parsed.isNotEmpty) {
      await mirrorCustomTemplatesToBackupFile();
    }
    return parsed.length;
  }

  Future<TemplateDatabaseSpec> _exportDatabaseSpec({
    required ViewPB view,
    required String refId,
    required String parentRef,
    required String databaseId,
    required List<ViewPB> allViews,
    required Map<String, String> idToRef,
    bool includeRows = true,
  }) async {
    final dbPb = await DatabaseViewBackendService(viewId: view.id)
        .openDatabase()
        .fold<DatabasePB?>((d) => d, (_) => null);
    final fields = await FieldBackendService.getFields(viewId: view.id)
        .fold<List<FieldPB>>((f) => f, (_) => []);

    final fieldSpecs = <TemplateFieldSpec>[];
    final optionIdToName = <String, Map<String, String>>{};
    for (final f in fields) {
      final opts = <TemplateSelectOptionSpec>[];
      final map = <String, String>{};
      if (f.fieldType == FieldType.SingleSelect) {
        final parsed = SingleSelectTypeOptionDataParser().fromBuffer(
          f.typeOptionData,
        );
        for (final o in parsed.options) {
          opts.add(
            TemplateSelectOptionSpec(
              name: o.name,
              colorIndex: o.color.value,
            ),
          );
          map[o.id] = o.name;
        }
      } else if (f.fieldType == FieldType.MultiSelect) {
        final parsed = MultiSelectTypeOptionDataParser().fromBuffer(
          f.typeOptionData,
        );
        for (final o in parsed.options) {
          opts.add(
            TemplateSelectOptionSpec(
              name: o.name,
              colorIndex: o.color.value,
            ),
          );
          map[o.id] = o.name;
        }
      } else if (f.fieldType == FieldType.Status) {
        final parsed = StatusTypeOptionDataParser().fromBuffer(
          f.typeOptionData,
        );
        for (final o in parsed.options) {
          final grp = parsed.optionGroups
              .firstWhereOrNull((g) => g.optionId == o.id)
              ?.group
              .value;
          opts.add(
            TemplateSelectOptionSpec(
              name: o.name,
              colorIndex: o.color.value,
              statusGroup: grp ?? 0,
            ),
          );
          map[o.id] = o.name;
        }
      }
      if (map.isNotEmpty) {
        optionIdToName[f.id] = map;
      }

      String? formulaExpr;
      if (f.fieldType == FieldType.Formula) {
        formulaExpr = FormulaTypeOptionDataParser()
            .fromBuffer(f.typeOptionData)
            .expression;
      }

      fieldSpecs.add(
        TemplateFieldSpec(
          refId: f.id,
          name: f.name,
          fieldType: f.fieldType.value,
          isPrimary: f.isPrimary,
          options: opts,
          formulaExpression: formulaExpr,
        ),
      );
    }

    final rows = <TemplateRowSpec>[];
    if (includeRows && dbPb != null) {
      for (final rowMeta in dbPb.rows) {
        final cells = <String, String>{};
        for (final f in fields) {
          if (f.fieldType == FieldType.Formula ||
              f.fieldType == FieldType.Rollup ||
              f.fieldType == FieldType.Relation ||
              f.fieldType == FieldType.CreatedTime ||
              f.fieldType == FieldType.LastEditedTime) {
            continue;
          }
          final cellPb = await CellBackendService.getCell(
            viewId: view.id,
            cellContext: CellContext(rowId: rowMeta.id, fieldId: f.id),
          ).fold<CellPB?>((c) => c, (_) => null);
          if (cellPb == null || cellPb.data.isEmpty) continue;
          final key = f.isPrimary ? 'primary' : f.id;
          final val = _decodeCellValueForExport(
            fieldPb: f,
            data: cellPb.data,
            optionIdToName: optionIdToName[f.id] ?? const {},
          );
          if (val.isNotEmpty) {
            cells[key] = val;
          }
        }
        rows.add(
          TemplateRowSpec(
            refId: rowMeta.id,
            icon: rowMeta.icon,
            cells: cells,
          ),
        );
      }
    }

    final rowTemplates =
        await DatabaseRowTemplateService.loadTemplates(databaseId);

    final linkedViews = <TemplateLinkedViewSpec>[];
    for (final v in allViews) {
      if (v.id == view.id || v.layout == ViewLayoutPB.Document) continue;
      final otherDbId = await DatabaseViewBackendService(viewId: v.id)
          .getDatabaseId()
          .fold((id) => id, (_) => '');
      if (otherDbId == databaseId) {
        linkedViews.add(
          TemplateLinkedViewSpec(
            refId: idToRef[v.id] ?? v.id,
            parentPageRef: idToRef[v.parentViewId] ?? parentRef,
            name: v.name,
            layout: v.layout.databaseLayout.value,
          ),
        );
      }
    }

    return TemplateDatabaseSpec(
      refId: refId,
      parentPageRef: parentRef,
      title: view.name.isEmpty ? 'Untitled Database' : view.name,
      icon: view.icon.value.isEmpty ? '🗂️' : view.icon.value,
      defaultLayout: view.layout.databaseLayout.value,
      fields: fieldSpecs,
      linkedViews: linkedViews,
      rows: rows,
      rowTemplates: rowTemplates,
    );
  }

  List<TemplatePageSpec> _sortPagesTopologically(List<TemplatePageSpec> pages) {
    final result = <TemplatePageSpec>[];
    final visited = <String>{};
    final byRef = {for (final p in pages) p.refId: p};

    void visit(TemplatePageSpec page) {
      if (!visited.add(page.refId)) return;
      final pRef = page.parentRef;
      if (pRef != null && byRef.containsKey(pRef)) {
        visit(byRef[pRef]!);
      }
      result.add(page);
    }

    for (final p in pages) {
      visit(p);
    }
    return result;
  }

  (Uint8List?, Map<String, String>) _buildSelectOptionTypeOption(
    TemplateFieldSpec spec,
    FieldType ft,
  ) {
    if (spec.options.isEmpty) return (null, const {});
    final options = <SelectOptionPB>[];
    final nameToId = <String, String>{};
    for (final opt in spec.options) {
      final id = nanoid(6);
      final color = SelectOptionColorPB
          .values[opt.colorIndex % SelectOptionColorPB.values.length];
      options.add(SelectOptionPB(id: id, name: opt.name, color: color));
      nameToId[opt.name.toLowerCase()] = id;
    }

    if (ft == FieldType.SingleSelect) {
      final pb = SingleSelectTypeOptionPB()..options.addAll(options);
      return (pb.writeToBuffer(), nameToId);
    }
    if (ft == FieldType.MultiSelect) {
      final pb = MultiSelectTypeOptionPB()..options.addAll(options);
      return (pb.writeToBuffer(), nameToId);
    }
    if (ft == FieldType.Status) {
      final groups = <StatusOptionGroupPB>[];
      for (int i = 0; i < spec.options.length; i++) {
        final grpIdx = spec.options[i].statusGroup;
        final grp = StatusGroupPB.valueOf(grpIdx) ?? StatusGroupPB.ToDo;
        groups.add(
          StatusOptionGroupPB()
            ..optionId = options[i].id
            ..group = grp,
        );
      }
      final pb = StatusTypeOptionPB()
        ..options.addAll(options)
        ..optionGroups.addAll(groups)
        ..defaultOptionId = options.first.id;
      return (pb.writeToBuffer(), nameToId);
    }
    return (null, const {});
  }

  String _encodeCellValueForField({
    required FieldPB fieldPb,
    required String rawValue,
    required Map<String, String> optionNameToId,
  }) {
    if (fieldPb.fieldType == FieldType.SingleSelect ||
        fieldPb.fieldType == FieldType.Status) {
      return optionNameToId[rawValue.toLowerCase()] ?? rawValue;
    }
    if (fieldPb.fieldType == FieldType.MultiSelect) {
      final ids = rawValue
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .map((name) => optionNameToId[name.toLowerCase()] ?? name)
          .toList();
      return ids.join(',');
    }
    if (fieldPb.fieldType == FieldType.DateTime) {
      final dt = DateTime.tryParse(rawValue);
      if (dt != null) {
        return (dt.millisecondsSinceEpoch ~/ 1000).toString();
      }
    }
    if (fieldPb.fieldType == FieldType.Checkbox) {
      final lower = rawValue.toLowerCase();
      return (lower == 'true' || lower == 'yes' || lower == '1')
          ? 'Yes'
          : 'No';
    }
    return rawValue;
  }

  String _decodeCellValueForExport({
    required FieldPB fieldPb,
    required List<int> data,
    required Map<String, String> optionIdToName,
  }) {
    if (fieldPb.fieldType == FieldType.Checkbox) {
      final parsed = CheckboxCellDataParser().parserData(data);
      return (parsed?.isChecked ?? false) ? 'Yes' : 'No';
    }
    if (fieldPb.fieldType == FieldType.DateTime) {
      final parsed = DateCellDataParser().parserData(data);
      final ts = parsed?.timestamp.toInt() ?? 0;
      if (ts > 0) {
        return DateTime.fromMillisecondsSinceEpoch(ts * 1000).toIso8601String();
      }
      return '';
    }
    final raw = StringCellDataParser().parserData(data) ?? '';
    if (fieldPb.fieldType == FieldType.SingleSelect ||
        fieldPb.fieldType == FieldType.Status) {
      return optionIdToName[raw] ?? raw;
    }
    if (fieldPb.fieldType == FieldType.MultiSelect) {
      return raw
          .split(',')
          .map((id) => optionIdToName[id.trim()] ?? id.trim())
          .where((s) => s.isNotEmpty)
          .join(',');
    }
    return raw;
  }

  /// Ensures only the template root attaches to [rootParentViewId]; any
  /// child subpage with missing/empty `parentRef` nests strictly under the
  /// template root instead of leaking to top-level Space root.
  static String resolveTemplatePageParentId({
    required TemplatePageSpec page,
    required String rootRef,
    required String rootParentViewId,
    required String Function(String ref) resolveRef,
  }) {
    if (page.refId == rootRef) {
      return rootParentViewId;
    }
    final parentRef = page.parentRef;
    if (parentRef != null && parentRef.isNotEmpty) {
      return resolveRef(parentRef);
    }
    if (rootRef.isNotEmpty) {
      return resolveRef(rootRef);
    }
    return rootParentViewId;
  }
}

extension ViewLayoutExtensionHelper on ViewLayoutPB {
  DatabaseLayoutPB get databaseLayout => switch (this) {
        ViewLayoutPB.Board => DatabaseLayoutPB.Board,
        ViewLayoutPB.Calendar => DatabaseLayoutPB.Calendar,
        _ => DatabaseLayoutPB.Grid,
      };
}
