import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flutter/material.dart';

import 'choicechip/checkbox.dart';
import 'choicechip/checklist.dart';
import 'choicechip/date.dart';
import 'choicechip/media.dart';
import 'choicechip/number.dart';
import 'choicechip/relation.dart';
import 'choicechip/select_option/select_option.dart';
import 'choicechip/text.dart';
import 'choicechip/time.dart';
import 'choicechip/url.dart';

class FilterMenuItem extends StatelessWidget {
  const FilterMenuItem({
    super.key,
    required this.fieldType,
    required this.filterId,
  });

  final FieldType fieldType;
  final String filterId;

  @override
  Widget build(BuildContext context) {
    return switch (fieldType) {
      FieldType.RichText ||
      FieldType.Email ||
      FieldType.Phone ||
      FieldType.Rollup ||
      FieldType.Formula =>
        TextFilterChoicechip(filterId: filterId),
      FieldType.Number => NumberFilterChoiceChip(filterId: filterId),
      FieldType.URL => URLFilterChoicechip(filterId: filterId),
      FieldType.Checkbox => CheckboxFilterChoicechip(filterId: filterId),
      FieldType.Checklist => ChecklistFilterChoicechip(filterId: filterId),
      FieldType.DateTime ||
      FieldType.LastEditedTime ||
      FieldType.CreatedTime =>
        DateFilterChoicechip(filterId: filterId),
      FieldType.SingleSelect ||
      FieldType.MultiSelect ||
      FieldType.Status =>
        SelectOptionFilterChoicechip(filterId: filterId),
      FieldType.Time => TimeFilterChoiceChip(filterId: filterId),
      FieldType.Media => MediaFilterChoicechip(filterId: filterId),
      FieldType.Relation => RelationFilterChoicechip(filterId: filterId),
      _ => const SizedBox.shrink(),
    };
  }
}
