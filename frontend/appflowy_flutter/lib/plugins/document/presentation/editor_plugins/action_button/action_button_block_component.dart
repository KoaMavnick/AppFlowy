import 'dart:convert';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/document/application/document_bloc.dart';
import 'package:appflowy/plugins/document/application/document_data_pb_extension.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_page_templates.dart';
import 'package:appflowy/plugins/productivity/notely_notifications_scheduler.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/templates/template_engine_service.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

class ActionButtonBlockKeys {
  const ActionButtonBlockKeys._();

  static const String type = 'action_button';
  static const String label = 'label';
  static const String icon = 'icon';
  static const String style = 'style';
  static const String variant = 'variant';
  static const String size = 'size';
  static const String alignment = 'alignment';
  static const String widthPx = 'width_px';
  static const String stepsJson = 'steps_json';
}

enum ActionStepType {
  insertBlocks('insert_blocks', 'Insert blocks below'),
  addDbRow('add_db_row', 'Add row to database'),
  editDbRow('edit_db_row', 'Edit database row'),
  createSubpage('create_subpage', 'Create subpage'),
  createFromTemplate('create_from_template', 'Create page from template'),
  openPage('open_page', 'Open page'),
  openUrl('open_url', 'Open URL'),
  incrementCounter('increment_counter', 'Increment counter'),
  resetCounter('reset_counter', 'Reset counter to 0'),
  toggleTodo('toggle_todo', 'Toggle to-do task'),
  showNotification('show_notification', 'Show notification'),
  copyText('copy_text', 'Copy text to clipboard');

  const ActionStepType(this.key, this.label);
  final String key;
  final String label;

  static ActionStepType fromKey(String? key) {
    return ActionStepType.values.firstWhere(
      (t) => t.key == key,
      orElse: () => ActionStepType.insertBlocks,
    );
  }
}

class ActionButtonStep {
  const ActionButtonStep({
    required this.type,
    this.title = '',
    this.content = '',
    this.targetViewId = '',
    this.targetLabel = '',
    this.templateId = '',
    this.pageKind = 'blank',
    this.openAfter = false,
  });

  factory ActionButtonStep.fromJson(Map<String, dynamic> json) {
    return ActionButtonStep(
      type: ActionStepType.fromKey(json['type'] as String?),
      title: json['title'] as String? ?? '',
      content: json['content'] as String? ?? '',
      targetViewId: json['targetViewId'] as String? ?? '',
      targetLabel: json['targetLabel'] as String? ?? '',
      templateId: json['templateId'] as String? ?? '',
      pageKind: json['pageKind'] as String? ?? 'blank',
      openAfter: json['openAfter'] == true,
    );
  }

  final ActionStepType type;
  final String title;
  final String content;
  final String targetViewId;
  final String targetLabel;
  final String templateId;
  final String pageKind;
  final bool openAfter;

  ActionButtonStep copyWith({
    ActionStepType? type,
    String? title,
    String? content,
    String? targetViewId,
    String? targetLabel,
    String? templateId,
    String? pageKind,
    bool? openAfter,
  }) {
    return ActionButtonStep(
      type: type ?? this.type,
      title: title ?? this.title,
      content: content ?? this.content,
      targetViewId: targetViewId ?? this.targetViewId,
      targetLabel: targetLabel ?? this.targetLabel,
      templateId: templateId ?? this.templateId,
      pageKind: pageKind ?? this.pageKind,
      openAfter: openAfter ?? this.openAfter,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.key,
        'title': title,
        'content': content,
        'targetViewId': targetViewId,
        'targetLabel': targetLabel,
        'templateId': templateId,
        'pageKind': pageKind,
        'openAfter': openAfter,
      };
}

Node actionButtonBlockNode({
  String label = 'New Item',
  String icon = '⚡',
  String style = 'primary',
  String variant = 'outlined',
  String size = 'medium',
  String alignment = 'left',
  double? widthPx,
  List<ActionButtonStep>? steps,
}) {
  final effectiveSteps = steps ??
      const [
        ActionButtonStep(
          type: ActionStepType.insertBlocks,
          content: '- [ ] New task',
        ),
      ];
  return Node(
    type: ActionButtonBlockKeys.type,
    attributes: {
      ActionButtonBlockKeys.label: label,
      ActionButtonBlockKeys.icon: icon,
      ActionButtonBlockKeys.style: style,
      ActionButtonBlockKeys.variant: variant,
      ActionButtonBlockKeys.size: size,
      ActionButtonBlockKeys.alignment: alignment,
      if (widthPx != null) ActionButtonBlockKeys.widthPx: widthPx,
      ActionButtonBlockKeys.stepsJson: jsonEncode(
        effectiveSteps.map((s) => s.toJson()).toList(),
      ),
    },
  );
}

SelectionMenuItem actionButtonSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Button',
  iconData: Icons.smart_button_rounded,
  keywords: ['button', 'action', 'automation', 'quick add', 'template'],
  nodeBuilder: (_, __) => actionButtonBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class ActionButtonBlockComponentBuilder extends BlockComponentBuilder {
  ActionButtonBlockComponentBuilder({
    super.configuration,
  });

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return ActionButtonBlockWidget(
      key: node.key,
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) => actionBuilder(
        blockComponentContext,
        state,
      ),
      actionTrailingBuilder: (context, state) => actionTrailingBuilder(
        blockComponentContext,
        state,
      ),
    );
  }

  @override
  BlockComponentValidate get validate => (node) => node.children.isEmpty;
}

class ActionButtonBlockWidget extends BlockComponentStatefulWidget {
  const ActionButtonBlockWidget({
    super.key,
    required super.node,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  @override
  State<ActionButtonBlockWidget> createState() =>
      _ActionButtonBlockWidgetState();
}

class _ActionButtonBlockWidgetState extends State<ActionButtonBlockWidget>
    with
        BlockComponentConfigurable,
        BlockComponentTextDirectionMixin,
        DefaultSelectableMixin,
        SelectableMixin {
  @override
  BlockComponentConfiguration get configuration => widget.configuration;

  @override
  Node get node => widget.node;

  @override
  late EditorState editorState = context.read<EditorState>();

  @override
  GlobalKey<State<StatefulWidget>> blockComponentKey = GlobalKey(
    debugLabel: ActionButtonBlockKeys.type,
  );

  @override
  GlobalKey<State<StatefulWidget>> get containerKey => widget.node.key;

  @override
  GlobalKey<State<StatefulWidget>> get forwardKey => widget.node.key;

  bool _running = false;
  bool _hovered = false;

  String get _label =>
      node.attributes[ActionButtonBlockKeys.label] as String? ?? 'New Item';

  String get _icon =>
      node.attributes[ActionButtonBlockKeys.icon] as String? ?? '⚡';

  String get _style =>
      node.attributes[ActionButtonBlockKeys.style] as String? ?? 'primary';

  String get _variant =>
      node.attributes[ActionButtonBlockKeys.variant] as String? ?? 'outlined';

  String get _size =>
      node.attributes[ActionButtonBlockKeys.size] as String? ?? 'medium';

  String get _alignment =>
      node.attributes[ActionButtonBlockKeys.alignment] as String? ?? 'left';

  double? get _widthPx =>
      (node.attributes[ActionButtonBlockKeys.widthPx] as num?)?.toDouble();

  double? _dragWidthPx;

  List<ActionButtonStep> get _steps {
    final raw = node.attributes[ActionButtonBlockKeys.stepsJson] as String?;
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(ActionButtonStep.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  void _openView(ViewPB view) {
    if (getIt.isRegistered<TabsBloc>()) {
      getIt<TabsBloc>().openTab(view);
      return;
    }
    try {
      context.read<TabsBloc>().openTab(view);
    } catch (_) {}
  }

  NotelyPageKind _parsePageKind(String key) {
    return NotelyPageKind.values.firstWhere(
      (k) => k.name == key,
      orElse: () => NotelyPageKind.blank,
    );
  }

  Future<void> _executeSteps() async {
    if (_running) return;
    final steps = _steps;
    if (steps.isEmpty) {
      await _configure();
      return;
    }

    setState(() => _running = true);
    try {
      int executed = 0;
      for (final step in steps) {
        switch (step.type) {
          case ActionStepType.insertBlocks:
            final nodes = DatabaseRowTemplateService.parseMarkdownLinesToNodes(
              step.content.isEmpty ? '- [ ] Task item' : step.content,
            );
            if (nodes.isNotEmpty) {
              final txn = editorState.transaction
                ..insertNodes(node.path.next, nodes);
              await editorState.apply(txn);
              executed++;
            }
            break;

          case ActionStepType.addDbRow:
            if (step.targetViewId.isEmpty) break;
            DatabaseRowTemplate? tpl;
            if (step.templateId.isNotEmpty) {
              final dbId = await DatabaseRowTemplateService.resolveDatabaseId(
                step.targetViewId,
              );
              final templates = await DatabaseRowTemplateService.loadTemplates(
                dbId,
              );
              for (final t in templates) {
                if (t.id == step.templateId) {
                  tpl = t;
                  break;
                }
              }
            }
            final row = await DatabaseRowTemplateService.createRowInDatabaseView(
              databaseViewId: step.targetViewId,
              titleOverride: step.title,
              template: tpl,
            );
            if (row != null) {
              executed++;
              if (step.openAfter && row.documentId.isNotEmpty) {
                final docView =
                    await ViewBackendService.getView(row.documentId).fold<ViewPB?>(
                  (v) => v,
                  (_) => null,
                );
                if (docView != null) _openView(docView);
              }
            }
            break;

          case ActionStepType.editDbRow:
            if (step.targetViewId.isEmpty) break;
            final fields =
                await FieldBackendService.getFields(viewId: step.targetViewId)
                    .fold<List<FieldPB>>((f) => f, (_) => const []);
            if (fields.isEmpty) break;
            final primaryField =
                fields.where((f) => f.isPrimary).firstOrNull ?? fields.first;
            final targetField = step.targetLabel.trim().isNotEmpty
                ? (fields
                        .where(
                          (f) =>
                              f.name.toLowerCase() ==
                              step.targetLabel.trim().toLowerCase(),
                        )
                        .firstOrNull ??
                    primaryField)
                : primaryField;
            final db = await DatabaseEventGetDatabase(
              DatabaseViewIdPB()..value = step.targetViewId,
            ).send().fold<DatabasePB?>((d) => d, (_) => null);
            if (db == null || db.rows.isEmpty) break;
            RowMetaPB? matchRow;
            final query = step.title.trim().toLowerCase();
            if (query.isEmpty) {
              matchRow = db.rows.first;
            } else {
              for (final r in db.rows) {
                if (r.id == step.title.trim()) {
                  matchRow = r;
                  break;
                }
                final cell = await CellBackendService.getCell(
                  viewId: step.targetViewId,
                  cellContext:
                      CellContext(fieldId: primaryField.id, rowId: r.id),
                ).fold<CellPB?>((c) => c, (_) => null);
                if (cell != null &&
                    utf8
                        .decode(cell.data, allowMalformed: true)
                        .toLowerCase()
                        .contains(query)) {
                  matchRow = r;
                  break;
                }
              }
            }
            if (matchRow != null) {
              await CellBackendService.updateCell(
                viewId: step.targetViewId,
                cellContext: CellContext(
                  fieldId: targetField.id,
                  rowId: matchRow.id,
                ),
                data: step.content,
              );
              executed++;
            }
            break;

          case ActionStepType.createSubpage:
            String? parentViewId;
            try {
              parentViewId = context.read<DocumentBloc?>()?.documentId;
            } catch (_) {}
            if (parentViewId == null || parentViewId.isEmpty) break;
            final kind = _parsePageKind(step.pageKind);
            final title = step.title.trim().isEmpty
                ? 'Untitled Page'
                : step.title.trim();
            final doc = NotelyPageTemplates.documentFor(kind);
            final docBytes = DocumentDataPBFromTo.fromDocument(doc)?.writeToBuffer();
            final created = await ViewBackendService.createView(
              layoutType: ViewLayoutPB.Document,
              parentViewId: parentViewId,
              name: title,
              openAfterCreate: step.openAfter,
              initialDataBytes: docBytes,
            ).fold<ViewPB?>((v) => v, (_) => null);
            if (created != null) {
              executed++;
              if (step.openAfter) _openView(created);
            }
            break;

          case ActionStepType.createFromTemplate:
            String parentViewId = step.targetViewId;
            if (parentViewId.isEmpty) {
              try {
                parentViewId = context.read<DocumentBloc?>()?.documentId ?? '';
              } catch (_) {}
            }
            if (parentViewId.isEmpty) {
              final views = await ViewBackendService.getAllViews()
                  .fold<List<ViewPB>>((s) => s.items, (_) => const []);
              if (views.isNotEmpty) parentViewId = views.first.id;
            }
            final templates =
                await TemplateEngineService.instance.listAllTemplates();
            final bundle = templates
                .where((t) => t.id == step.templateId)
                .firstOrNull;
            if (bundle != null && parentViewId.isNotEmpty) {
              final created =
                  await TemplateEngineService.instance.instantiateBundle(
                bundle: bundle,
                parentViewId: parentViewId,
                titleOverride:
                    step.title.trim().isEmpty ? null : step.title.trim(),
              );
              if (created != null) {
                executed++;
                if (step.openAfter) _openView(created);
              }
            }
            break;

          case ActionStepType.openPage:
            if (step.targetViewId.isEmpty) break;
            final target =
                await ViewBackendService.getView(step.targetViewId).fold<ViewPB?>(
              (v) => v,
              (_) => null,
            );
            if (target != null) {
              _openView(target);
              executed++;
            }
            break;

          case ActionStepType.openUrl:
            final rawUrl = step.content.trim();
            if (rawUrl.isNotEmpty) {
              await afLaunchUrlString(rawUrl);
              executed++;
            }
            break;

          case ActionStepType.incrementCounter:
            final counters = await ProductivityStore.instance.loadCounters();
            final targetId = step.targetViewId.isNotEmpty
                ? step.targetViewId
                : counters.firstOrNull?.id ?? '';
            if (targetId.isNotEmpty) {
              final delta = int.tryParse(step.content.trim());
              final updated = await ProductivityStore.instance.incrementCounter(
                targetId,
                deltaOverride: delta,
              );
              if (updated != null) executed++;
            }
            break;

          case ActionStepType.resetCounter:
            final counters = await ProductivityStore.instance.loadCounters();
            final targetId = step.targetViewId.isNotEmpty
                ? step.targetViewId
                : counters.firstOrNull?.id ?? '';
            final match = counters.where((c) => c.id == targetId).firstOrNull;
            if (match != null) {
              await ProductivityStore.instance.upsertCounter(
                match.copyWith(
                  value: match.clampVal(0),
                  historyMs: [
                    ...match.historyMs.take(199),
                    DateTime.now().millisecondsSinceEpoch,
                  ],
                ),
              );
              executed++;
            }
            break;

          case ActionStepType.toggleTodo:
            final tasks = await ProductivityStore.instance.loadQuickTasks();
            final match = tasks
                .where(
                  (t) =>
                      t.id == step.targetViewId ||
                      (step.title.isNotEmpty &&
                          t.title.toLowerCase() ==
                              step.title.trim().toLowerCase()),
                )
                .firstOrNull;
            if (match != null) {
              await ProductivityStore.instance.updateQuickTask(
                match.copyWith(done: !match.done),
              );
              executed++;
            }
            break;

          case ActionStepType.showNotification:
            final msg =
                step.content.trim().isEmpty ? _label : step.content.trim();
            await NotelyNotificationsScheduler.instance
                .fireImmediateNotification(
              title: step.title.trim().isEmpty ? _label : step.title.trim(),
              body: msg,
              id: 'btn_${node.id}',
            );
            executed++;
            break;

          case ActionStepType.copyText:
            await Clipboard.setData(ClipboardData(text: step.content));
            executed++;
            break;
        }
      }

      if (mounted && executed > 0) {
        try {
          showToastNotification(
            message:
                'Ran "$_label" ($executed action${executed == 1 ? '' : 's'})',
          );
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _configure() async {
    final result = await showDialog<_ActionButtonConfigResult>(
      context: context,
      builder: (_) => _ActionButtonConfigDialog(
        initialLabel: _label,
        initialIcon: _icon,
        initialStyle: _style,
        initialVariant: _variant,
        initialSize: _size,
        initialAlignment: _alignment,
        initialSteps: _steps,
      ),
    );
    if (result == null) return;

    final txn = editorState.transaction
      ..updateNode(node, {
        ActionButtonBlockKeys.label: result.label,
        ActionButtonBlockKeys.icon: result.icon,
        ActionButtonBlockKeys.style: result.style,
        ActionButtonBlockKeys.variant: result.variant,
        ActionButtonBlockKeys.size: result.size,
        ActionButtonBlockKeys.alignment: result.alignment,
        ActionButtonBlockKeys.stepsJson: jsonEncode(
          result.steps.map((s) => s.toJson()).toList(),
        ),
      });
    await editorState.apply(txn);
    if (mounted) setState(() {});
  }

  Future<void> _saveWidth(double? nextWidth) async {
    final txn = editorState.transaction
      ..updateNode(node, {
        ActionButtonBlockKeys.widthPx: nextWidth,
      });
    await editorState.apply(txn);
    if (mounted) setState(() => _dragWidthPx = null);
  }

  Color _accentColor(ThemeData theme) {
    return switch (_style) {
      'green' => const Color(0xFF16A34A),
      'amber' => const Color(0xFFD97706),
      'rose' => const Color(0xFFE11D48),
      'neutral' => theme.textTheme.bodyMedium?.color ?? theme.colorScheme.onSurface,
      _ => theme.colorScheme.primary,
    };
  }

  AlignmentGeometry _resolveAlignment() {
    return switch (_alignment) {
      'center' => Alignment.center,
      'right' => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };
  }

  EdgeInsets _resolvePadding() {
    return switch (_size) {
      'compact' => EdgeInsets.symmetric(
          horizontal: 10,
          vertical: UniversalPlatform.isMobile ? 9 : 4,
        ),
      'large' => EdgeInsets.symmetric(
          horizontal: 18,
          vertical: UniversalPlatform.isMobile ? 13 : 10,
        ),
      _ => EdgeInsets.symmetric(
          horizontal: 12,
          vertical: UniversalPlatform.isMobile ? 10 : 7,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _accentColor(theme);
    final stepsCount = _steps.length;
    final effectiveWidth = _dragWidthPx ?? _widthPx;
    final isFilled = _variant == 'filled';
    final isPlain = _variant == 'plain';
    final filledFg = ThemeData.estimateBrightnessForColor(accent) ==
            Brightness.dark
        ? Colors.white
        : const Color(0xFF111827);
    final fgColor = isFilled ? filledFg : theme.colorScheme.onSurface;
    final bgColor = isFilled
        ? (_hovered ? accent.withValues(alpha: 0.88) : accent)
        : isPlain
            ? (_hovered
                ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
                : Colors.transparent)
            : (_hovered
                ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7)
                : theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.35));
    final borderColor = isFilled
        ? accent
        : isPlain
            ? (_hovered
                ? theme.dividerColor.withValues(alpha: 0.35)
                : Colors.transparent)
            : (_style == 'primary'
                ? accent.withValues(alpha: 0.45)
                : theme.dividerColor.withValues(alpha: 0.45));
    final fontSize = _size == 'compact'
        ? 12.5
        : _size == 'large'
            ? 14.5
            : 13.5;

    final Widget buttonBody = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _executeSteps,
      child: Container(
        width: effectiveWidth,
        constraints: BoxConstraints(
          minHeight: UniversalPlatform.isMobile
              ? 44
              : (_size == 'large' ? 42 : 0),
        ),
        padding: _resolvePadding(),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: bgColor,
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize:
              effectiveWidth == null ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_running)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: fgColor,
                ),
              )
            else if (_icon.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  _icon,
                  style: TextStyle(fontSize: fontSize + 0.5, color: fgColor),
                ),
              ),
            Flexible(
              child: Text(
                _label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w500,
                  color: fgColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    Widget child = MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: Align(
        alignment: _resolveAlignment(),
        child: Container(
          key: blockComponentKey,
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Tooltip(
                  message:
                      '$_label ($stepsCount ${stepsCount == 1 ? 'action' : 'actions'})',
                  waitDuration: const Duration(milliseconds: 500),
                  child: buttonBody,
                ),
              ),
              MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) {
                    setState(() {
                      final cur = _dragWidthPx ?? _widthPx ?? 160.0;
                      _dragWidthPx = (cur + d.delta.dx).clamp(110.0, 680.0);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    if (_dragWidthPx != null) {
                      _saveWidth(_dragWidthPx);
                    }
                  },
                  onDoubleTap: () => _saveWidth(null),
                  child: Tooltip(
                    message: 'Drag to resize width (double-click to reset)',
                    child: SizedBox(
                      width: 12,
                      height: 30,
                      child: Center(
                        child: Container(
                          width: 3,
                          height: 16,
                          decoration: BoxDecoration(
                            color: _hovered || _dragWidthPx != null
                                ? theme.dividerColor
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Configure button actions',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.tune_rounded,
                  size: 16,
                  color: _hovered ? theme.iconTheme.color : theme.hintColor,
                ),
                onPressed: _configure,
              ),
            ],
          ),
        ),
      ),
    );

    child = Padding(padding: padding, child: child);

    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      selectionAboveBlock: true,
      supportTypes: const [BlockSelectionType.block],
      child: child,
    );

    if (UniversalPlatform.isDesktopOrWeb &&
        widget.showActions &&
        widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }

    return child;
  }
}

class _ActionButtonConfigResult {
  const _ActionButtonConfigResult({
    required this.label,
    required this.icon,
    required this.style,
    required this.variant,
    required this.size,
    required this.alignment,
    required this.steps,
  });

  final String label;
  final String icon;
  final String style;
  final String variant;
  final String size;
  final String alignment;
  final List<ActionButtonStep> steps;
}

class _ViewOption {
  const _ViewOption({
    required this.viewId,
    required this.name,
  });

  final String viewId;
  final String name;
}

class _ActionButtonConfigDialog extends StatefulWidget {
  const _ActionButtonConfigDialog({
    required this.initialLabel,
    required this.initialIcon,
    required this.initialStyle,
    required this.initialVariant,
    required this.initialSize,
    required this.initialAlignment,
    required this.initialSteps,
  });

  final String initialLabel;
  final String initialIcon;
  final String initialStyle;
  final String initialVariant;
  final String initialSize;
  final String initialAlignment;
  final List<ActionButtonStep> initialSteps;

  @override
  State<_ActionButtonConfigDialog> createState() =>
      _ActionButtonConfigDialogState();
}

class _ActionButtonConfigDialogState extends State<_ActionButtonConfigDialog> {
  late final TextEditingController _labelCtrl =
      TextEditingController(text: widget.initialLabel);
  late final TextEditingController _iconCtrl =
      TextEditingController(text: widget.initialIcon);
  late String _style = widget.initialStyle;
  late String _variant = widget.initialVariant;
  late String _size = widget.initialSize;
  late String _alignment = widget.initialAlignment;
  late final List<ActionButtonStep> _steps = List.of(widget.initialSteps);

  List<_ViewOption> _databases = [];
  List<_ViewOption> _pages = [];
  List<TemplateBundle> _templates = [];
  List<NotelyCounterItem> _counters = [];
  List<GlobalTaskItem> _tasks = [];

  @override
  void initState() {
    super.initState();
    _loadWorkspaceOptions();
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _iconCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspaceOptions() async {
    var dbList = <_ViewOption>[];
    var pageList = <_ViewOption>[];
    try {
      final metas = await DatabaseEventGetDatabases()
          .send()
          .fold<List<DatabaseMetaPB>>((s) => s.items, (_) => []);
      dbList = await Future.wait(
        metas.map((meta) async {
          final name =
              await ViewBackendService.getView(meta.viewId).fold<String>(
            (v) => v.name.isEmpty ? 'Untitled Database' : v.name,
            (_) => 'Untitled Database',
          );
          return _ViewOption(viewId: meta.viewId, name: name);
        }),
      );
      final allViews = await ViewBackendService.getAllViews()
          .fold<List<ViewPB>>((s) => s.items, (_) => []);
      pageList = allViews
          .where((v) => v.layout == ViewLayoutPB.Document)
          .map(
            (v) => _ViewOption(
              viewId: v.id,
              name: v.name.isEmpty ? 'Untitled Page' : v.name,
            ),
          )
          .toList();
    } catch (_) {}

    final templates = await TemplateEngineService.instance.listAllTemplates();
    final counters = await ProductivityStore.instance.loadCounters();
    final tasks = await ProductivityStore.instance.loadQuickTasks();

    if (!mounted) return;
    setState(() {
      _databases = dbList;
      _pages = pageList;
      _templates = templates;
      _counters = counters;
      _tasks = tasks;
    });
  }

  void _moveStep(int index, int delta) {
    final nextIndex = index + delta;
    if (nextIndex < 0 || nextIndex >= _steps.length) return;
    setState(() {
      final item = _steps.removeAt(index);
      _steps.insert(nextIndex, item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Configure Button'),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: _iconCtrl,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(labelText: 'Icon'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(labelText: 'Label'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<String>(
                      value: _style,
                      decoration: const InputDecoration(labelText: 'Color'),
                      items: const [
                        DropdownMenuItem(value: 'primary', child: Text('Accent')),
                        DropdownMenuItem(value: 'neutral', child: Text('Neutral')),
                        DropdownMenuItem(value: 'green', child: Text('Green')),
                        DropdownMenuItem(value: 'amber', child: Text('Amber')),
                        DropdownMenuItem(value: 'rose', child: Text('Rose')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _style = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _variant,
                      decoration: const InputDecoration(labelText: 'Style'),
                      items: const [
                        DropdownMenuItem(value: 'plain', child: Text('Plain')),
                        DropdownMenuItem(
                          value: 'outlined',
                          child: Text('Outlined'),
                        ),
                        DropdownMenuItem(value: 'filled', child: Text('Filled')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _variant = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _size,
                      decoration: const InputDecoration(labelText: 'Size'),
                      items: const [
                        DropdownMenuItem(
                          value: 'compact',
                          child: Text('Compact'),
                        ),
                        DropdownMenuItem(
                          value: 'medium',
                          child: Text('Medium'),
                        ),
                        DropdownMenuItem(value: 'large', child: Text('Large')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _size = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _alignment,
                      decoration: const InputDecoration(labelText: 'Align'),
                      items: const [
                        DropdownMenuItem(value: 'left', child: Text('Left')),
                        DropdownMenuItem(
                          value: 'center',
                          child: Text('Center'),
                        ),
                        DropdownMenuItem(value: 'right', child: Text('Right')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _alignment = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(
                    'Action Steps',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _steps.add(
                          const ActionButtonStep(
                            type: ActionStepType.insertBlocks,
                            content: '- [ ] New item',
                          ),
                        );
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add step'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (int i = 0; i < _steps.length; i++)
                _buildStepEditor(i, _steps[i]),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(
              _ActionButtonConfigResult(
                label: _labelCtrl.text.trim().isEmpty
                    ? 'New Item'
                    : _labelCtrl.text.trim(),
                icon: _iconCtrl.text.trim(),
                style: _style,
                variant: _variant,
                size: _size,
                alignment: _alignment,
                steps: _steps,
              ),
            );
          },
          child: const Text('Save Button'),
        ),
      ],
    );
  }

  Widget _buildStepEditor(int index, ActionButtonStep step) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Step ${index + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<ActionStepType>(
                  isExpanded: true,
                  value: step.type,
                  items: ActionStepType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.label, style: const TextStyle(fontSize: 13)),
                        ),
                      )
                      .toList(),
                  onChanged: (nextType) {
                    if (nextType == null) return;
                    setState(() {
                      _steps[index] = step.copyWith(
                        type: nextType,
                        targetViewId: '',
                      );
                    });
                  },
                ),
              ),
              IconButton(
                tooltip: 'Move step up',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_upward_rounded, size: 15),
                onPressed: index > 0 ? () => _moveStep(index, -1) : null,
              ),
              IconButton(
                tooltip: 'Move step down',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_downward_rounded, size: 15),
                onPressed: index < _steps.length - 1
                    ? () => _moveStep(index, 1)
                    : null,
              ),
              IconButton(
                tooltip: 'Remove step',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                onPressed: () => setState(() => _steps.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (step.type == ActionStepType.insertBlocks)
            TextFormField(
              key: ValueKey('insert_${index}_${step.type.key}'),
              initialValue: step.content,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Markdown blocks (# Heading, - [ ] Todo, text)',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => _steps[index] = step.copyWith(content: v),
            ),
          if (step.type == ActionStepType.addDbRow) ...[
            DropdownButtonFormField<String>(
              value: _databases.any((d) => d.viewId == step.targetViewId)
                  ? step.targetViewId
                  : null,
              decoration: const InputDecoration(labelText: 'Target database'),
              items: _databases
                  .map(
                    (d) => DropdownMenuItem(
                      value: d.viewId,
                      child: Text(d.name),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _steps[index] = step.copyWith(targetViewId: v);
                  });
                }
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('row_title_$index'),
              initialValue: step.title,
              decoration: const InputDecoration(labelText: 'New row title'),
              onChanged: (v) => _steps[index] = step.copyWith(title: v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Open row page after adding'),
              value: step.openAfter,
              onChanged: (v) => setState(
                () => _steps[index] = step.copyWith(openAfter: v ?? false),
              ),
            ),
          ],
          if (step.type == ActionStepType.editDbRow) ...[
            DropdownButtonFormField<String>(
              value: _databases.any((d) => d.viewId == step.targetViewId)
                  ? step.targetViewId
                  : null,
              decoration: const InputDecoration(labelText: 'Target database'),
              items: _databases
                  .map(
                    (d) => DropdownMenuItem(
                      value: d.viewId,
                      child: Text(d.name),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _steps[index] = step.copyWith(targetViewId: v);
                  });
                }
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('edit_match_$index'),
              initialValue: step.title,
              decoration: const InputDecoration(
                labelText: 'Row match title/ID (blank = first row)',
              ),
              onChanged: (v) => _steps[index] = step.copyWith(title: v),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('edit_field_$index'),
              initialValue: step.targetLabel,
              decoration: const InputDecoration(
                labelText: 'Field name (blank = primary column)',
              ),
              onChanged: (v) => _steps[index] = step.copyWith(targetLabel: v),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('edit_val_$index'),
              initialValue: step.content,
              decoration: const InputDecoration(labelText: 'New cell value'),
              onChanged: (v) => _steps[index] = step.copyWith(content: v),
            ),
          ],
          if (step.type == ActionStepType.createFromTemplate) ...[
            DropdownButtonFormField<String>(
              value: _templates.any((t) => t.id == step.templateId)
                  ? step.templateId
                  : null,
              decoration: const InputDecoration(labelText: 'Template bundle'),
              items: _templates
                  .map(
                    (t) => DropdownMenuItem(
                      value: t.id,
                      child: Text('${t.icon} ${t.name}'.trim()),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() => _steps[index] = step.copyWith(templateId: v));
                }
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('tpl_title_$index'),
              initialValue: step.title,
              decoration: const InputDecoration(
                labelText: 'Optional page title override',
              ),
              onChanged: (v) => _steps[index] = step.copyWith(title: v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Open created page'),
              value: step.openAfter,
              onChanged: (v) => setState(
                () => _steps[index] = step.copyWith(openAfter: v ?? false),
              ),
            ),
          ],
          if (step.type == ActionStepType.createSubpage) ...[
            TextFormField(
              key: ValueKey('subpage_title_$index'),
              initialValue: step.title,
              decoration: const InputDecoration(labelText: 'Subpage title'),
              onChanged: (v) => _steps[index] = step.copyWith(title: v),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: const [
                'blank',
                'screenplay',
                'novel',
                'mindMap',
                'visualWiki',
              ].contains(step.pageKind)
                  ? step.pageKind
                  : 'blank',
              decoration: const InputDecoration(labelText: 'Page format'),
              items: const [
                DropdownMenuItem(value: 'blank', child: Text('Blank Note')),
                DropdownMenuItem(
                  value: 'screenplay',
                  child: Text('Screenplay'),
                ),
                DropdownMenuItem(
                  value: 'novel',
                  child: Text('Novel / Manuscript'),
                ),
                DropdownMenuItem(value: 'mindMap', child: Text('Whiteboard')),
                DropdownMenuItem(
                  value: 'visualWiki',
                  child: Text('Visual Wiki Board'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => _steps[index] = step.copyWith(pageKind: v));
                }
              },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Open subpage after creating'),
              value: step.openAfter,
              onChanged: (v) => setState(
                () => _steps[index] = step.copyWith(openAfter: v ?? false),
              ),
            ),
          ],
          if (step.type == ActionStepType.openPage)
            DropdownButtonFormField<String>(
              value: _pages.any((p) => p.viewId == step.targetViewId)
                  ? step.targetViewId
                  : null,
              decoration: const InputDecoration(labelText: 'Target page'),
              items: _pages
                  .map(
                    (p) => DropdownMenuItem(
                      value: p.viewId,
                      child: Text(p.name),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _steps[index] = step.copyWith(targetViewId: v);
                  });
                }
              },
            ),
          if (step.type == ActionStepType.openUrl)
            TextFormField(
              key: ValueKey('url_$index'),
              initialValue: step.content,
              decoration: const InputDecoration(
                labelText: 'URL (https://...)',
              ),
              onChanged: (v) => _steps[index] = step.copyWith(content: v),
            ),
          if (step.type == ActionStepType.incrementCounter ||
              step.type == ActionStepType.resetCounter) ...[
            DropdownButtonFormField<String>(
              value: _counters.any((c) => c.id == step.targetViewId)
                  ? step.targetViewId
                  : null,
              decoration: const InputDecoration(labelText: 'Counter'),
              items: _counters
                  .map(
                    (c) => DropdownMenuItem(
                      value: c.id,
                      child: Text('${c.label} (${c.value})'),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() => _steps[index] = step.copyWith(targetViewId: v));
                }
              },
            ),
            if (step.type == ActionStepType.incrementCounter) ...[
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('ctr_delta_$index'),
                initialValue: step.content,
                decoration: const InputDecoration(
                  labelText: 'Delta override (blank = counter step)',
                ),
                onChanged: (v) => _steps[index] = step.copyWith(content: v),
              ),
            ],
          ],
          if (step.type == ActionStepType.toggleTodo)
            DropdownButtonFormField<String>(
              value: _tasks.any((t) => t.id == step.targetViewId)
                  ? step.targetViewId
                  : null,
              decoration: const InputDecoration(labelText: 'To-do task'),
              items: _tasks
                  .map(
                    (t) => DropdownMenuItem(
                      value: t.id,
                      child: Text(t.title),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() => _steps[index] = step.copyWith(targetViewId: v));
                }
              },
            ),
          if (step.type == ActionStepType.showNotification) ...[
            TextFormField(
              key: ValueKey('notif_title_$index'),
              initialValue: step.title,
              decoration: const InputDecoration(
                labelText: 'Notification title (blank = button label)',
              ),
              onChanged: (v) => _steps[index] = step.copyWith(title: v),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('notif_body_$index'),
              initialValue: step.content,
              decoration: const InputDecoration(labelText: 'Notification message'),
              onChanged: (v) => _steps[index] = step.copyWith(content: v),
            ),
          ],
          if (step.type == ActionStepType.copyText)
            TextFormField(
              key: ValueKey('copy_$index'),
              initialValue: step.content,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Text to copy to clipboard',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => _steps[index] = step.copyWith(content: v),
            ),
        ],
      ),
    );
  }
}
