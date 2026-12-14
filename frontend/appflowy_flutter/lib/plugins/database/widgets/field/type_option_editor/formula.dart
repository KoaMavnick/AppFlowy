import 'dart:async';

import 'package:appflowy/plugins/database/application/field/type_option/type_option_data_parser.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';

import 'builder.dart';

/// Type-option editor for [FieldType.Formula] with property insertion chips,
/// quick function snippets, and live backend syntax/value preview.
class FormulaTypeOptionEditorFactory implements TypeOptionEditorFactory {
  const FormulaTypeOptionEditorFactory();

  @override
  Widget? build({
    required BuildContext context,
    required String viewId,
    required FieldPB field,
    required PopoverMutex popoverMutex,
    required TypeOptionDataCallback onTypeOptionUpdated,
  }) {
    final typeOption = FormulaTypeOptionDataParser().fromBuffer(
      field.typeOptionData,
    );
    return _FormulaTypeOptionEditor(
      viewId: viewId,
      fieldId: field.id,
      typeOption: typeOption,
      onTypeOptionUpdated: onTypeOptionUpdated,
    );
  }
}

class _FormulaTypeOptionEditor extends StatefulWidget {
  const _FormulaTypeOptionEditor({
    required this.viewId,
    required this.fieldId,
    required this.typeOption,
    required this.onTypeOptionUpdated,
  });

  final String viewId;
  final String fieldId;
  final FormulaTypeOptionPB typeOption;
  final TypeOptionDataCallback onTypeOptionUpdated;

  @override
  State<_FormulaTypeOptionEditor> createState() =>
      _FormulaTypeOptionEditorState();
}

class _FormulaTypeOptionEditorState extends State<_FormulaTypeOptionEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.typeOption.expression,
  );
  Timer? _debounce;
  List<FieldPB> _fields = [];
  FormulaPreviewPB? _preview;

  @override
  void initState() {
    super.initState();
    _loadFields();
    _evaluatePreview(widget.typeOption.expression);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadFields() async {
    final fields = await FieldBackendService.getFields(
      viewId: widget.viewId,
    ).fold<List<FieldPB>>((s) => s, (_) => []);
    if (!mounted) return;
    setState(() {
      _fields = fields.where((f) => f.id != widget.fieldId).toList();
    });
  }

  void _onExpressionChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      _evaluatePreview(value);
    });
  }

  Future<void> _evaluatePreview(String expr) async {
    final res = await DatabaseEventEvaluateFormula(
      EvaluateFormulaPayloadPB(
        viewId: widget.viewId,
        expression: expr,
      ),
    ).send();
    if (!mounted) return;
    res.fold(
      (preview) => setState(() => _preview = preview),
      (_) {},
    );
  }

  void _insertSnippet(String snippet) {
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final updated = text.replaceRange(start, end, snippet);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _onExpressionChanged(updated);
  }

  void _apply() {
    final updated = FormulaTypeOptionPB(
      expression: _controller.text.trim(),
      numberFormat: widget.typeOption.numberFormat,
    );
    widget.onTypeOptionUpdated(updated.writeToBuffer());
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final hasExpr = _controller.text.trim().isNotEmpty;

    return Container(
      width: 300,
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FlowyText.regular(
            'Formula expression',
            fontSize: 11,
            color: Theme.of(context).hintColor,
          ),
          const VSpace(6),
          TextField(
            controller: _controller,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              hintText: 'e.g. prop("Price") * prop("Qty")',
              isDense: true,
              contentPadding: const EdgeInsets.all(8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            onChanged: _onExpressionChanged,
          ),
          if (hasExpr && preview != null) ...[
            const VSpace(6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: preview.valid
                    ? Colors.green.withValues(alpha: 0.12)
                    : Theme.of(context).colorScheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                preview.valid
                    ? 'Preview: ${preview.result.isEmpty ? "(empty)" : preview.result}'
                    : preview.error,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: preview.valid
                      ? Colors.green.shade400
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ],
          if (_fields.isNotEmpty) ...[
            const VSpace(8),
            FlowyText.regular(
              'Properties',
              fontSize: 11,
              color: Theme.of(context).hintColor,
            ),
            const VSpace(4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: _fields.take(10).map((f) {
                return InkWell(
                  onTap: () => _insertSnippet('prop("${f.name}")'),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).hoverColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: FlowyText.regular(f.name, fontSize: 11),
                  ),
                );
              }).toList(),
            ),
          ],
          const VSpace(8),
          FlowyText.regular(
            'Functions',
            fontSize: 11,
            color: Theme.of(context).hintColor,
          ),
          const VSpace(4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: const [
              ('if()', 'if(cond, "yes", "no")'),
              ('concat()', 'concat(a, b)'),
              ('round()', 'round(n, 2)'),
              ('empty()', 'empty(val)'),
              ('dateBetween()', 'dateBetween(a, b, "days")'),
              ('dateAdd()', 'dateAdd(now(), 7, "days")'),
              ('formatDate()', 'formatDate(now(), "YYYY-MM-DD")'),
              ('contains()', 'contains(text, "sub")'),
            ].map((pair) {
              return InkWell(
                onTap: () => _insertSnippet(pair.$2),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    pair.$1,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                ),
              );
            }).toList(),
          ),
          const VSpace(10),
          SizedBox(
            height: 30,
            child: ElevatedButton(
              onPressed: _apply,
              child: const Text('Apply Formula'),
            ),
          ),
        ],
      ),
    );
  }
}
