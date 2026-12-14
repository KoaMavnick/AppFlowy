import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/database/grid/presentation/layout/sizes.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:collection/collection.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:protobuf/protobuf.dart';

import 'builder.dart';

/// Type-option editor for [FieldType.Rollup]: picks the source Relation
/// column in this database, a target property from the linked database,
/// and the aggregation function to compute.
class RollupTypeOptionEditorFactory implements TypeOptionEditorFactory {
  const RollupTypeOptionEditorFactory();

  @override
  Widget? build({
    required BuildContext context,
    required String viewId,
    required FieldPB field,
    required PopoverMutex popoverMutex,
    required TypeOptionDataCallback onTypeOptionUpdated,
  }) {
    final typeOption = RollupTypeOptionDataParser().fromBuffer(
      field.typeOptionData,
    );
    return _RollupTypeOptionEditor(
      viewId: viewId,
      typeOption: typeOption,
      popoverMutex: popoverMutex,
      onTypeOptionUpdated: onTypeOptionUpdated,
    );
  }
}

class _RollupTypeOptionEditor extends StatefulWidget {
  const _RollupTypeOptionEditor({
    required this.viewId,
    required this.typeOption,
    required this.popoverMutex,
    required this.onTypeOptionUpdated,
  });

  final String viewId;
  final RollupTypeOptionPB typeOption;
  final PopoverMutex popoverMutex;
  final TypeOptionDataCallback onTypeOptionUpdated;

  @override
  State<_RollupTypeOptionEditor> createState() =>
      _RollupTypeOptionEditorState();
}

class _RollupTypeOptionEditorState extends State<_RollupTypeOptionEditor> {
  List<FieldPB> _relationFields = [];
  List<FieldPB> _targetFields = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadFields();
  }

  @override
  void didUpdateWidget(covariant _RollupTypeOptionEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.typeOption != widget.typeOption ||
        oldWidget.viewId != widget.viewId) {
      _loadFields();
    }
  }

  Future<void> _loadFields() async {
    final fields = await FieldBackendService.getFields(
      viewId: widget.viewId,
    ).fold<List<FieldPB>>((s) => s, (_) => []);

    final relationFields = fields
        .where((f) => f.fieldType == FieldType.Relation)
        .toList();

    List<FieldPB> targetFields = [];
    final selectedRelation = relationFields.firstWhereOrNull(
      (f) => f.id == widget.typeOption.relationFieldId,
    );
    if (selectedRelation != null) {
      final relOpt = RelationTypeOptionDataParser().fromBuffer(
        selectedRelation.typeOptionData,
      );
      if (relOpt.databaseId.isNotEmpty) {
        final metas = await DatabaseEventGetDatabases()
            .send()
            .fold<List<DatabaseMetaPB>>((s) => s.items, (_) => []);
        final targetMeta = metas.firstWhereOrNull(
          (m) => m.databaseId == relOpt.databaseId,
        );
        if (targetMeta != null && targetMeta.viewId.isNotEmpty) {
          targetFields = await FieldBackendService.getFields(
            viewId: targetMeta.viewId,
          ).fold<List<FieldPB>>((s) => s, (_) => []);
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _relationFields = relationFields;
      _targetFields = targetFields;
      _loading = false;
    });
  }

  void _emitUpdate({
    String? relationFieldId,
    String? targetFieldId,
    RollupFunctionPB? function,
  }) {
    widget.typeOption.freeze();
    final updated = widget.typeOption.rebuild((b) {
      if (relationFieldId != null) {
        b.relationFieldId = relationFieldId;
      }
      if (targetFieldId != null) {
        b.targetFieldId = targetFieldId;
      }
      if (function != null) {
        b.function = function;
      }
    });
    widget.onTypeOptionUpdated(updated.writeToBuffer());
  }

  @override
  Widget build(BuildContext context) {
    final currentRelation = _relationFields.firstWhereOrNull(
      (f) => f.id == widget.typeOption.relationFieldId,
    );
    final currentTarget = _targetFields.firstWhereOrNull(
      (f) => f.id == widget.typeOption.targetFieldId,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SectionLabel(label: 'Relation'),
        _PickerRow(
          mutex: widget.popoverMutex,
          label: currentRelation?.name ??
              (_loading
                  ? 'Loading...'
                  : _relationFields.isEmpty
                      ? 'No relation column'
                      : 'Select relation'),
          isPlaceholder: currentRelation == null,
          popupBuilder: (popoverContext) {
            if (_relationFields.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: FlowyText.regular(
                  'Add a Relation property to this database first.',
                  maxLines: 3,
                ),
              );
            }
            return _MenuList(
              items: _relationFields.map((f) => (f.id, f.name)).toList(),
              selectedId: widget.typeOption.relationFieldId,
              onSelect: (id) {
                _emitUpdate(relationFieldId: id, targetFieldId: '');
                PopoverContainer.of(popoverContext).close();
              },
            );
          },
        ),
        _SectionLabel(label: 'Property'),
        _PickerRow(
          mutex: widget.popoverMutex,
          label: currentTarget?.name ??
              (currentRelation == null ? 'Pick a relation first' : 'Select property'),
          isPlaceholder: currentTarget == null,
          popupBuilder: (popoverContext) {
            if (_targetFields.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: FlowyText.regular(
                  'Select a configured Relation property first.',
                  maxLines: 3,
                ),
              );
            }
            return _MenuList(
              items: _targetFields.map((f) => (f.id, f.name)).toList(),
              selectedId: widget.typeOption.targetFieldId,
              onSelect: (id) {
                _emitUpdate(targetFieldId: id);
                PopoverContainer.of(popoverContext).close();
              },
            );
          },
        ),
        _SectionLabel(label: 'Calculate'),
        _PickerRow(
          mutex: widget.popoverMutex,
          label: _rollupFunctionLabel(widget.typeOption.function),
          isPlaceholder: false,
          popupBuilder: (popoverContext) {
            return _MenuList(
              items: RollupFunctionPB.values
                  .map((fn) => (fn.name, _rollupFunctionLabel(fn)))
                  .toList(),
              selectedId: widget.typeOption.function.name,
              onSelect: (name) {
                final fn = RollupFunctionPB.values.firstWhere(
                  (e) => e.name == name,
                  orElse: () => RollupFunctionPB.RollupShowOriginal,
                );
                _emitUpdate(function: fn);
                PopoverContainer.of(popoverContext).close();
              },
            );
          },
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 14, right: 8),
      height: GridSize.popoverItemHeight,
      alignment: Alignment.centerLeft,
      child: FlowyText.regular(
        label,
        color: Theme.of(context).hintColor,
        fontSize: 11,
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.mutex,
    required this.label,
    required this.isPlaceholder,
    required this.popupBuilder,
  });

  final PopoverMutex mutex;
  final String label;
  final bool isPlaceholder;
  final Widget Function(BuildContext) popupBuilder;

  @override
  Widget build(BuildContext context) {
    return AppFlowyPopover(
      mutex: mutex,
      triggerActions: PopoverTriggerFlags.hover | PopoverTriggerFlags.click,
      offset: const Offset(6, 0),
      popupBuilder: popupBuilder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        height: GridSize.popoverItemHeight,
        child: FlowyButton(
          text: FlowyText(
            label,
            lineHeight: 1.0,
            color: isPlaceholder ? Theme.of(context).hintColor : null,
            overflow: TextOverflow.ellipsis,
          ),
          rightIcon: const FlowySvg(FlowySvgs.more_s),
        ),
      ),
    );
  }
}

class _MenuList extends StatelessWidget {
  const _MenuList({
    required this.items,
    required this.selectedId,
    required this.onSelect,
  });

  final List<(String id, String label)> items;
  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 280),
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        separatorBuilder: (_, __) => VSpace(GridSize.typeOptionSeparatorHeight),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final (id, label) = items[index];
          return SizedBox(
            height: GridSize.popoverItemHeight,
            child: FlowyButton(
              onTap: () => onSelect(id),
              text: FlowyText(
                label,
                lineHeight: 1.0,
                overflow: TextOverflow.ellipsis,
              ),
              rightIcon: id == selectedId
                  ? const FlowySvg(FlowySvgs.check_s)
                  : null,
            ),
          );
        },
      ),
    );
  }
}

String _rollupFunctionLabel(RollupFunctionPB fn) {
  return switch (fn) {
    RollupFunctionPB.RollupShowOriginal => 'Show original',
    RollupFunctionPB.RollupCountAll => 'Count all',
    RollupFunctionPB.RollupCountValues => 'Count values',
    RollupFunctionPB.RollupCountUniqueValues => 'Count unique values',
    RollupFunctionPB.RollupCountEmpty => 'Count empty',
    RollupFunctionPB.RollupCountNotEmpty => 'Count not empty',
    RollupFunctionPB.RollupPercentEmpty => 'Percent empty',
    RollupFunctionPB.RollupPercentNotEmpty => 'Percent not empty',
    RollupFunctionPB.RollupSum => 'Sum',
    RollupFunctionPB.RollupAverage => 'Average',
    RollupFunctionPB.RollupMedian => 'Median',
    RollupFunctionPB.RollupMin => 'Min',
    RollupFunctionPB.RollupMax => 'Max',
    RollupFunctionPB.RollupEarliestDate => 'Earliest date',
    RollupFunctionPB.RollupLatestDate => 'Latest date',
    RollupFunctionPB.RollupDateRange => 'Date range',
    _ => 'Show original',
  };
}
