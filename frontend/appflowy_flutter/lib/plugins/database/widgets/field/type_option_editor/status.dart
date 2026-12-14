import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/widgets/cell_editor/extension.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:nanoid/nanoid.dart';
import 'package:protobuf/protobuf.dart';

import 'builder.dart';

class StatusTypeOptionEditorFactory implements TypeOptionEditorFactory {
  const StatusTypeOptionEditorFactory();

  @override
  Widget? build({
    required BuildContext context,
    required String viewId,
    required FieldPB field,
    required PopoverMutex popoverMutex,
    required TypeOptionDataCallback onTypeOptionUpdated,
  }) {
    final typeOption =
        StatusTypeOptionDataParser().fromBuffer(field.typeOptionData);
    return _StatusTypeOptionEditor(
      initialTypeOption: typeOption,
      onTypeOptionUpdated: onTypeOptionUpdated,
    );
  }
}

class _StatusTypeOptionEditor extends StatefulWidget {
  const _StatusTypeOptionEditor({
    required this.initialTypeOption,
    required this.onTypeOptionUpdated,
  });

  final StatusTypeOptionPB initialTypeOption;
  final TypeOptionDataCallback onTypeOptionUpdated;

  @override
  State<_StatusTypeOptionEditor> createState() =>
      _StatusTypeOptionEditorState();
}

class _StatusTypeOptionEditorState extends State<_StatusTypeOptionEditor> {
  late StatusTypeOptionPB _typeOption;
  StatusGroupPB? _addingToGroup;
  final TextEditingController _newOptionCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _typeOption = widget.initialTypeOption.deepCopy();
  }

  @override
  void dispose() {
    _newOptionCtrl.dispose();
    super.dispose();
  }

  StatusGroupPB _groupFor(String optionId) {
    return _typeOption.optionGroups
            .where((e) => e.optionId == optionId)
            .firstOrNull
            ?.group ??
        StatusGroupPB.ToDo;
  }

  void _commit() {
    widget.onTypeOptionUpdated(_typeOption.writeToBuffer());
  }

  void _addOption(StatusGroupPB group) {
    final name = _newOptionCtrl.text.trim();
    if (name.isEmpty) return;
    if (_typeOption.options.any((o) => o.name.toLowerCase() == name.toLowerCase())) {
      return;
    }
    final defaultColor = switch (group) {
      StatusGroupPB.ToDo => SelectOptionColorPB.Purple,
      StatusGroupPB.InProgress => SelectOptionColorPB.Blue,
      StatusGroupPB.Complete => SelectOptionColorPB.Green,
      _ => SelectOptionColorPB.Purple,
    };
    final newOpt = SelectOptionPB()
      ..id = nanoid(4)
      ..name = name
      ..color = defaultColor;
    setState(() {
      _typeOption.options.add(newOpt);
      _typeOption.optionGroups.add(
        StatusOptionGroupPB()
          ..optionId = newOpt.id
          ..group = group,
      );
      if (_typeOption.defaultOptionId.isEmpty) {
        _typeOption.defaultOptionId = newOpt.id;
      }
      _newOptionCtrl.clear();
      _addingToGroup = null;
    });
    _commit();
  }

  void _setGroup(String optionId, StatusGroupPB group) {
    setState(() {
      _typeOption.optionGroups.removeWhere((e) => e.optionId == optionId);
      _typeOption.optionGroups.add(
        StatusOptionGroupPB()
          ..optionId = optionId
          ..group = group,
      );
    });
    _commit();
  }

  void _deleteOption(String optionId) {
    setState(() {
      _typeOption.options.removeWhere((o) => o.id == optionId);
      _typeOption.optionGroups.removeWhere((g) => g.optionId == optionId);
      if (_typeOption.defaultOptionId == optionId) {
        _typeOption.defaultOptionId =
            _typeOption.options.firstOrNull?.id ?? '';
      }
    });
    _commit();
  }

  @override
  Widget build(BuildContext context) {
    const groups = [
      (StatusGroupPB.ToDo, 'To-do'),
      (StatusGroupPB.InProgress, 'In progress'),
      (StatusGroupPB.Complete, 'Complete'),
    ];

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 360),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (groupEnum, label) in groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: FlowyText.medium(
                        label,
                        fontSize: 11,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        setState(() {
                          _addingToGroup = _addingToGroup == groupEnum
                              ? null
                              : groupEnum;
                          _newOptionCtrl.clear();
                        });
                      },
                      child: Icon(
                        Icons.add,
                        size: 14,
                        color: Theme.of(context).hintColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (_addingToGroup == groupEnum) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: FlowyTextField(
                    controller: _newOptionCtrl,
                    hintText: 'Add status option...',
                    onSubmitted: (_) => _addOption(groupEnum),
                  ),
                ),
              ],
              ..._typeOption.options
                  .where((opt) => _groupFor(opt.id) == groupEnum)
                  .map((opt) {
                final isDefault = _typeOption.defaultOptionId == opt.id;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: opt.color.toColor(context),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: FlowyText.regular(
                                  opt.name,
                                  fontSize: 12,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (isDefault) ...[
                                const HSpace(4),
                                FlowyText.regular(
                                  'Default',
                                  fontSize: 10,
                                  color: Theme.of(context).hintColor,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Option actions',
                        icon: Icon(
                          Icons.more_horiz,
                          size: 15,
                          color: Theme.of(context).hintColor,
                        ),
                        onSelected: (value) {
                          if (value == 'default') {
                            setState(() {
                              _typeOption.defaultOptionId = opt.id;
                            });
                            _commit();
                          } else if (value == 'delete') {
                            _deleteOption(opt.id);
                          } else if (value == 'todo') {
                            _setGroup(opt.id, StatusGroupPB.ToDo);
                          } else if (value == 'progress') {
                            _setGroup(opt.id, StatusGroupPB.InProgress);
                          } else if (value == 'complete') {
                            _setGroup(opt.id, StatusGroupPB.Complete);
                          }
                        },
                        itemBuilder: (context) => [
                          if (!isDefault)
                            const PopupMenuItem(
                              value: 'default',
                              child: Text('Set as default'),
                            ),
                          const PopupMenuItem(
                            value: 'todo',
                            child: Text('Move to To-do'),
                          ),
                          const PopupMenuItem(
                            value: 'progress',
                            child: Text('Move to In progress'),
                          ),
                          const PopupMenuItem(
                            value: 'complete',
                            child: Text('Move to Complete'),
                          ),
                          if (_typeOption.options.length > 1)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete option'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
