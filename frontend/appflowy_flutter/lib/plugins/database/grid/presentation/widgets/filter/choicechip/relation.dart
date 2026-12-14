import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/database/application/cell/bloc/relation_row_search_bloc.dart';
import 'package:appflowy/plugins/database/application/field/filter_entities.dart';
import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/grid/application/filter/filter_editor_bloc.dart';
import 'package:appflowy/workspace/presentation/widgets/pop_up_action.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../condition_button.dart';
import '../disclosure_button.dart';
import 'choicechip.dart';

class RelationFilterChoicechip extends StatelessWidget {
  const RelationFilterChoicechip({
    super.key,
    required this.filterId,
  });

  final String filterId;

  @override
  Widget build(BuildContext context) {
    return AppFlowyPopover(
      constraints: BoxConstraints.loose(const Size(240, 260)),
      direction: PopoverDirection.bottomWithCenterAligned,
      popupBuilder: (_) {
        return BlocProvider.value(
          value: context.read<FilterEditorBloc>(),
          child: _RelationFilterEditor(filterId: filterId),
        );
      },
      child: SingleFilterBlocSelector<RelationFilter>(
        filterId: filterId,
        builder: (context, filter, field) {
          return ChoiceChipButton(
            fieldInfo: field,
            filterDesc: filter.getContentDescription(field),
          );
        },
      ),
    );
  }
}

class _RelationFilterEditor extends StatefulWidget {
  const _RelationFilterEditor({required this.filterId});

  final String filterId;

  @override
  State<_RelationFilterEditor> createState() => _RelationFilterEditorState();
}

class _RelationFilterEditorState extends State<_RelationFilterEditor> {
  final popoverMutex = PopoverMutex();

  @override
  void dispose() {
    popoverMutex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleFilterBlocSelector<RelationFilter>(
      filterId: widget.filterId,
      builder: (context, filter, field) {
        final targetDatabaseId = RelationTypeOptionDataParser()
            .fromBuffer(field.field.typeOptionData)
            .databaseId;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    Expanded(
                      child: FlowyText(
                        field.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const HSpace(4),
                    PopoverActionList<_RelationConditionWrapper>(
                      asBarrier: true,
                      mutex: popoverMutex,
                      direction: PopoverDirection.bottomWithCenterAligned,
                      actions: [
                        _RelationConditionWrapper(
                          RelationFilterConditionPB.RelationIsEmpty,
                        ),
                        _RelationConditionWrapper(
                          RelationFilterConditionPB.RelationIsNotEmpty,
                        ),
                        _RelationConditionWrapper(
                          RelationFilterConditionPB.RelationContains,
                        ),
                        _RelationConditionWrapper(
                          RelationFilterConditionPB.RelationDoesNotContain,
                        ),
                      ],
                      buildChild: (popover) {
                        return ConditionButton(
                          conditionName: filter.conditionName,
                          onTap: () => popover.show(),
                        );
                      },
                      onSelected: (action, controller) {
                        final newFilter = filter.copyWith(
                          condition: action.condition,
                        );
                        context
                            .read<FilterEditorBloc>()
                            .add(FilterEditorEvent.updateFilter(newFilter));
                        controller.close();
                      },
                    ),
                    const HSpace(4),
                    DisclosureButton(
                      popoverMutex: popoverMutex,
                      onAction: (action) {
                        if (action == FilterDisclosureAction.delete) {
                          context.read<FilterEditorBloc>().add(
                                FilterEditorEvent.deleteFilter(filter.filterId),
                              );
                        }
                      },
                    ),
                  ],
                ),
              ),
              if (filter.canAttachContent && targetDatabaseId.isNotEmpty) ...[
                const VSpace(6),
                Flexible(
                  child: BlocProvider(
                    create: (_) =>
                        RelationRowSearchBloc(databaseId: targetDatabaseId),
                    child: BlocBuilder<RelationRowSearchBloc,
                        RelationRowSearchState>(
                      builder: (context, searchState) {
                        if (searchState.filteredRows.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: FlowyText.regular(
                              'No related rows',
                              fontSize: 12,
                              color: Theme.of(context).hintColor,
                            ),
                          );
                        }
                        return ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: searchState.filteredRows.length,
                            itemBuilder: (context, index) {
                              final row = searchState.filteredRows[index];
                              final selected =
                                  filter.rowIds.contains(row.rowId);
                              return SizedBox(
                                height: 28,
                                child: FlowyButton(
                                  leftIcon: Icon(
                                    selected
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank,
                                    size: 16,
                                  ),
                                  text: FlowyText.regular(
                                    row.name.isEmpty
                                        ? LocaleKeys.grid_row_titlePlaceholder
                                            .tr()
                                        : row.name,
                                    fontSize: 12,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () {
                                    final updated =
                                        List<String>.from(filter.rowIds);
                                    if (selected) {
                                      updated.remove(row.rowId);
                                    } else {
                                      updated.add(row.rowId);
                                    }
                                    context.read<FilterEditorBloc>().add(
                                          FilterEditorEvent.updateFilter(
                                            filter.copyWith(rowIds: updated),
                                          ),
                                        );
                                  },
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _RelationConditionWrapper extends ActionCell {
  _RelationConditionWrapper(this.condition);

  final RelationFilterConditionPB condition;

  @override
  String get name => switch (condition) {
        RelationFilterConditionPB.RelationIsEmpty => 'Is empty',
        RelationFilterConditionPB.RelationIsNotEmpty => 'Is not empty',
        RelationFilterConditionPB.RelationContains => 'Contains',
        RelationFilterConditionPB.RelationDoesNotContain => 'Does not contain',
        _ => 'Contains',
      };

  @override
  Widget? leftIcon(Color iconColor) => null;
}
