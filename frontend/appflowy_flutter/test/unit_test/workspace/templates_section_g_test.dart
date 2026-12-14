import 'dart:convert';

import 'package:appflowy/workspace/application/templates/built_in_template_bundles.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('All 8 required built-in template bundles serialize cleanly & remap refs', () {
    final ids = BuiltInTemplateBundles.all.map((b) => b.id).toList();
    expect(
      ids,
      containsAll([
        'wiki',
        'personal_dashboard',
        'project_tracker',
        'finance_tracker',
        'crm',
        'habit_tracker',
        'writing_hub',
        'blank',
      ]),
    );

    for (final bundle in BuiltInTemplateBundles.all) {
      final raw = bundle.toPrettyJson();
      final reparsed = TemplateBundle.tryParseJson(raw);
      expect(reparsed, isNotNull, reason: 'Failed roundtrip for ${bundle.id}');
      expect(reparsed!.id, bundle.id);
      expect(reparsed.pages, isNotEmpty);
    }
  });

  test('TemplateIdRemapper resolves @ref chart database targets cleanly', () {
    final crm = BuiltInTemplateBundles.crm;
    final remapper = TemplateIdRemapper.allocate(crm);
    final resolvedNodes = remapper.remapNodes(crm.pages.first.documentNodes);
    final raw = jsonEncode(resolvedNodes);
    expect(raw, isNot(contains('@ref:db_crm_deals')));
  });
}
