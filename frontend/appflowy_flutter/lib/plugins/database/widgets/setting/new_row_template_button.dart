import 'dart:async';

import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/field/field_info.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/widgets/row/row_detail.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Notion-style split `New ▾` button for database toolbars.
///
/// Clicking `New` creates a row using the database's default template (or a
/// blank row). Clicking `▾` opens the database template menu to pick, set
/// default, edit, or create per-database templates (including Screenplay / Novel
/// / Mind Map starter pages).
class NewRowTemplateButton extends StatefulWidget {
  const NewRowTemplateButton({
    super.key,
    required this.controller,
  });

  final DatabaseController controller;

  @override
  State<NewRowTemplateButton> createState() => _NewRowTemplateButtonState();
}

class _NewRowTemplateButtonState extends State<NewRowTemplateButton> {
  final PopoverController _popoverController = PopoverController();
  String? _databaseId;
  List<DatabaseRowTemplate> _templates = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dbId = await DatabaseRowTemplateService.resolveDatabaseId(
      widget.controller.viewId,
    );
    await DatabaseRowTemplateService.processDueRecurringTemplates(
      databaseController: widget.controller,
    );
    final templates = await DatabaseRowTemplateService.loadTemplates(dbId);
    if (!mounted) return;
    setState(() {
      _databaseId = dbId;
      _templates = templates;
    });
  }

  Future<void> _createAndOpen([DatabaseRowTemplate? template]) async {
    final dbId = _databaseId ??
        await DatabaseRowTemplateService.resolveDatabaseId(
          widget.controller.viewId,
        );
    final chosen = template ??
        await DatabaseRowTemplateService.getDefaultTemplate(dbId);
    final created = await DatabaseRowTemplateService.createRowFromTemplate(
      databaseController: widget.controller,
      template: chosen,
    );
    if (!mounted || created == null) return;
    final rowController = RowController(
      viewId: widget.controller.viewId,
      rowMeta: created,
      rowCache: widget.controller.rowCache,
    );
    unawaited(
      FlowyOverlay.show(
        context: context,
        builder: (_) => BlocProvider.value(
          value: context.read<UserWorkspaceBloc>(),
          child: RowDetailPage(
            databaseController: widget.controller,
            rowController: rowController,
          ),
        ),
      ),
    );
  }

  Future<void> _openEditor([DatabaseRowTemplate? existing]) async {
    final dbId = _databaseId ??
        await DatabaseRowTemplateService.resolveDatabaseId(
          widget.controller.viewId,
        );
    if (!mounted) return;
    final edited = await showDialog<DatabaseRowTemplate>(
      context: context,
      builder: (_) => _RowTemplateEditorDialog(
        fields: widget.controller.fieldController.fieldInfos,
        initial: existing,
      ),
    );
    if (edited == null) return;
    final next = [..._templates];
    final idx = next.indexWhere((t) => t.id == edited.id);
    if (idx >= 0) {
      next[idx] = edited;
    } else {
      next.add(edited);
    }
    if (edited.isDefault) {
      for (int i = 0; i < next.length; i++) {
        if (next[i].id != edited.id && next[i].isDefault) {
          next[i] = next[i].copyWith(isDefault: false);
        }
      }
    }
    await DatabaseRowTemplateService.saveTemplates(dbId, next);
    if (!mounted) return;
    setState(() => _templates = next);
  }

  Future<void> _setDefault(DatabaseRowTemplate template) async {
    final dbId = _databaseId ??
        await DatabaseRowTemplateService.resolveDatabaseId(
          widget.controller.viewId,
        );
    final next = _templates
        .map(
          (t) => t.copyWith(
            isDefault: t.id == template.id ? !t.isDefault : false,
          ),
        )
        .toList();
    await DatabaseRowTemplateService.saveTemplates(dbId, next);
    if (!mounted) return;
    setState(() => _templates = next);
  }

  Future<void> _deleteTemplate(String templateId) async {
    final dbId = _databaseId ??
        await DatabaseRowTemplateService.resolveDatabaseId(
          widget.controller.viewId,
        );
    final next = _templates.where((t) => t.id != templateId).toList();
    await DatabaseRowTemplateService.saveTemplates(dbId, next);
    if (!mounted) return;
    setState(() => _templates = next);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => _createAndOpen(),
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(4)),
          child: Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: primary,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(4),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              'New',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: onPrimary,
              ),
            ),
          ),
        ),
        Container(
          width: 1,
          height: 22,
          color: onPrimary.withValues(alpha: 0.25),
        ),
        AppFlowyPopover(
          controller: _popoverController,
          direction: PopoverDirection.bottomWithRightAligned,
          constraints: const BoxConstraints(minWidth: 230, maxWidth: 280),
          popupBuilder: (_) => _buildPopoverContent(context),
          child: InkWell(
            onTap: () async {
              await _load();
              _popoverController.show();
            },
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(4),
            ),
            child: Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: primary,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(4),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: onPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPopoverContent(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: FlowyText.regular(
              'Database templates',
              fontSize: 11,
              color: Theme.of(context).hintColor,
            ),
          ),
          if (_templates.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: FlowyText.regular(
                'No templates yet',
                fontSize: 12,
                color: Theme.of(context).hintColor,
              ),
            )
          else
            ..._templates.map((t) {
              return Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () {
                          _popoverController.close();
                          _createAndOpen(t);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Text(
                                t.icon.isEmpty ? '📄' : t.icon,
                                style: const TextStyle(fontSize: 13),
                              ),
                              const HSpace(6),
                              Expanded(
                                child: FlowyText.regular(
                                  t.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (t.isDefault)
                                Container(
                                  margin: const EdgeInsets.only(left: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    'Default',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: t.isDefault ? 'Unset default' : 'Set as default',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      icon: Icon(
                        t.isDefault ? Icons.star_rounded : Icons.star_border,
                        size: 15,
                        color: t.isDefault
                            ? Colors.amber
                            : Theme.of(context).hintColor,
                      ),
                      onPressed: () => _setDefault(t),
                    ),
                    IconButton(
                      tooltip: 'Edit template',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      onPressed: () {
                        _popoverController.close();
                        _openEditor(t);
                      },
                    ),
                    IconButton(
                      tooltip: 'Delete template',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 14),
                      onPressed: () => _deleteTemplate(t.id),
                    ),
                  ],
                ),
              );
            }),
          const Divider(height: 10),
          SizedBox(
            height: 30,
            child: FlowyButton(
              leftIcon: const Icon(Icons.add_rounded, size: 15),
              text: const FlowyText.regular('New template'),
              onTap: () {
                _popoverController.close();
                _openEditor();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RowTemplateEditorDialog extends StatefulWidget {
  const _RowTemplateEditorDialog({
    required this.fields,
    this.initial,
  });

  final List<FieldInfo> fields;
  final DatabaseRowTemplate? initial;

  @override
  State<_RowTemplateEditorDialog> createState() =>
      _RowTemplateEditorDialogState();
}

class _RowTemplateEditorDialogState extends State<_RowTemplateEditorDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late final TextEditingController _iconController = TextEditingController(
    text: widget.initial?.icon ?? '📄',
  );
  late final TextEditingController _titleController = TextEditingController(
    text: widget.initial?.defaultTitle ?? '',
  );
  late final TextEditingController _bodyController = TextEditingController(
    text: widget.initial?.bodyText ?? '# Notes\n- [ ] ',
  );
  late DatabaseRowBodyKind _bodyKind =
      widget.initial?.bodyKind ?? DatabaseRowBodyKind.custom;
  late TemplateRecurrence _recurrence =
      widget.initial?.recurrence ?? TemplateRecurrence.none;
  late bool _isDefault = widget.initial?.isDefault ?? false;
  late final Map<String, String> _cellValues = {
    ...(widget.initial?.cellValues ?? const {}),
  };

  @override
  void dispose() {
    _nameController.dispose();
    _iconController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  List<SelectOptionPB> _selectOptionsForField(FieldInfo field) {
    try {
      if (field.fieldType == FieldType.SingleSelect) {
        return SingleSelectTypeOptionDataParser()
            .fromBuffer(field.field.typeOptionData)
            .options;
      }
      if (field.fieldType == FieldType.MultiSelect) {
        return MultiSelectTypeOptionDataParser()
            .fromBuffer(field.field.typeOptionData)
            .options;
      }
      if (field.fieldType == FieldType.Status) {
        return StatusTypeOptionDataParser()
            .fromBuffer(field.field.typeOptionData)
            .options;
      }
    } catch (_) {}
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final editableFields = widget.fields.where((f) {
      return !f.isPrimary &&
          const [
            FieldType.RichText,
            FieldType.Number,
            FieldType.URL,
            FieldType.Email,
            FieldType.Phone,
            FieldType.SingleSelect,
            FieldType.Status,
            FieldType.Checkbox,
          ].contains(f.fieldType);
    }).toList();

    return Dialog(
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FlowyText.semibold(
                  widget.initial == null
                      ? 'Create database template'
                      : 'Edit database template',
                  fontSize: 16,
                ),
                const VSpace(12),
                Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: _iconController,
                        textAlign: TextAlign.center,
                        decoration: const InputDecoration(
                          labelText: 'Icon',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const HSpace(10),
                    Expanded(
                      child: TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Template name',
                          hintText: 'e.g. Bug Report / Episode / Chapter',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const VSpace(10),
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Default page title',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const VSpace(10),
                DropdownButtonFormField<DatabaseRowBodyKind>(
                  value: _bodyKind,
                  decoration: const InputDecoration(
                    labelText: 'Starter page type',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: DatabaseRowBodyKind.custom,
                      child: Text('Custom markdown outline'),
                    ),
                    DropdownMenuItem(
                      value: DatabaseRowBodyKind.screenplay,
                      child: Text('Screenplay format'),
                    ),
                    DropdownMenuItem(
                      value: DatabaseRowBodyKind.novel,
                      child: Text('Novel / Manuscript format'),
                    ),
                    DropdownMenuItem(
                      value: DatabaseRowBodyKind.mindMap,
                      child: Text('Whiteboard canvas'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _bodyKind = v);
                  },
                ),
                if (editableFields.isNotEmpty) ...[
                  const VSpace(12),
                  FlowyText.semibold(
                    'Default properties',
                    fontSize: 12,
                    color: Theme.of(context).hintColor,
                  ),
                  const VSpace(6),
                  ...editableFields.map((field) {
                    if (field.fieldType == FieldType.SingleSelect ||
                        field.fieldType == FieldType.Status) {
                      final options = _selectOptionsForField(field);
                      final current = _cellValues[field.id];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DropdownButtonFormField<String>(
                          value: options.any((o) => o.id == current)
                              ? current
                              : '',
                          decoration: InputDecoration(
                            labelText: field.name,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('None'),
                            ),
                            ...options.map(
                              (opt) => DropdownMenuItem(
                                value: opt.id,
                                child: Text(opt.name),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            setState(() {
                              if (v == null || v.isEmpty) {
                                _cellValues.remove(field.id);
                              } else {
                                _cellValues[field.id] = v;
                              }
                            });
                          },
                        ),
                      );
                    }
                    if (field.fieldType == FieldType.Checkbox) {
                      final checked = _cellValues[field.id] == 'Yes';
                      return SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: FlowyText.regular(field.name),
                        value: checked,
                        onChanged: (val) => setState(
                          () => _cellValues[field.id] = val ? 'Yes' : 'No',
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextFormField(
                        initialValue: _cellValues[field.id] ?? '',
                        decoration: InputDecoration(
                          labelText: field.name,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (val) {
                          if (val.isEmpty) {
                            _cellValues.remove(field.id);
                          } else {
                            _cellValues[field.id] = val;
                          }
                        },
                      ),
                    );
                  }),
                ],
                if (_bodyKind == DatabaseRowBodyKind.custom) ...[
                  const VSpace(10),
                  TextField(
                    controller: _bodyController,
                    minLines: 3,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Starter page content (# headings, - bullets, - [ ] tasks)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                DropdownButtonFormField<TemplateRecurrence>(
                  // ignore: deprecated_member_use
                  value: _recurrence,
                  decoration: const InputDecoration(
                    labelText: 'Recurring schedule (auto-creates row)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: TemplateRecurrence.values
                      .map(
                        (r) => DropdownMenuItem(
                          value: r,
                          child: Text(r.label),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _recurrence = v);
                  },
                ),
                const VSpace(6),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const FlowyText.regular(
                    'Use as default template when clicking New',
                  ),
                  value: _isDefault,
                  onChanged: (v) => setState(() => _isDefault = v ?? false),
                ),
                const VSpace(10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const HSpace(8),
                    FilledButton(
                      onPressed: () {
                        final name = _nameController.text.trim();
                        if (name.isEmpty) return;
                        Navigator.of(context).pop(
                          DatabaseRowTemplate(
                            id: widget.initial?.id ??
                                'tpl_${DateTime.now().microsecondsSinceEpoch}',
                            name: name,
                            icon: _iconController.text.trim(),
                            defaultTitle: _titleController.text.trim(),
                            cellValues: _cellValues,
                            bodyText: _bodyController.text,
                            bodyKind: _bodyKind,
                            isDefault: _isDefault,
                            recurrence: _recurrence,
                            lastRunMs: widget.initial?.lastRunMs ?? 0,
                          ),
                        );
                      },
                      style: ButtonStyle(
                        backgroundColor: WidgetStateProperty.all(
                          AFThemeExtension.of(context).tint1,
                        ),
                      ),
                      child: const Text('Save template'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
