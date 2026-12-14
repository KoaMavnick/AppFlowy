import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/database/application/field/filter_entities.dart';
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

class MediaFilterChoicechip extends StatelessWidget {
  const MediaFilterChoicechip({
    super.key,
    required this.filterId,
  });

  final String filterId;

  @override
  Widget build(BuildContext context) {
    return AppFlowyPopover(
      constraints: BoxConstraints.loose(const Size(200, 76)),
      direction: PopoverDirection.bottomWithCenterAligned,
      popupBuilder: (_) {
        return BlocProvider.value(
          value: context.read<FilterEditorBloc>(),
          child: _MediaFilterEditor(filterId: filterId),
        );
      },
      child: SingleFilterBlocSelector<MediaFilter>(
        filterId: filterId,
        builder: (context, filter, field) {
          return ChoiceChipButton(
            fieldInfo: field,
            filterDesc: filter.conditionName,
          );
        },
      ),
    );
  }
}

class _MediaFilterEditor extends StatefulWidget {
  const _MediaFilterEditor({required this.filterId});

  final String filterId;

  @override
  State<_MediaFilterEditor> createState() => _MediaFilterEditorState();
}

class _MediaFilterEditorState extends State<_MediaFilterEditor> {
  final popoverMutex = PopoverMutex();

  @override
  void dispose() {
    popoverMutex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleFilterBlocSelector<MediaFilter>(
      filterId: widget.filterId,
      builder: (context, filter, field) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: FlowyText(
                    field.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const HSpace(4),
                PopoverActionList<_MediaConditionWrapper>(
                  asBarrier: true,
                  mutex: popoverMutex,
                  direction: PopoverDirection.bottomWithCenterAligned,
                  actions: [
                    _MediaConditionWrapper(MediaFilterConditionPB.MediaIsEmpty),
                    _MediaConditionWrapper(
                      MediaFilterConditionPB.MediaIsNotEmpty,
                    ),
                  ],
                  buildChild: (popover) {
                    return ConditionButton(
                      conditionName: filter.conditionName,
                      onTap: () => popover.show(),
                    );
                  },
                  onSelected: (action, controller) {
                    final newFilter =
                        filter.copyWith(condition: action.condition);
                    context.read<FilterEditorBloc>().add(
                          FilterEditorEvent.updateFilter(newFilter),
                        );
                    controller.close();
                  },
                ),
                const HSpace(4),
                DisclosureButton(
                  popoverMutex: popoverMutex,
                  onAction: (action) {
                    if (action == FilterDisclosureAction.delete) {
                      context
                          .read<FilterEditorBloc>()
                          .add(FilterEditorEvent.deleteFilter(filter.filterId));
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MediaConditionWrapper extends ActionCell {
  _MediaConditionWrapper(this.condition);

  final MediaFilterConditionPB condition;

  @override
  String get name => condition == MediaFilterConditionPB.MediaIsEmpty
      ? LocaleKeys.grid_textFilter_isEmpty.tr()
      : LocaleKeys.grid_textFilter_isNotEmpty.tr();

  @override
  Widget? leftIcon(Color iconColor) => null;
}
