import 'dart:async';

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller_builder.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/grid/presentation/layout/sizes.dart';
import 'package:appflowy/plugins/database/widgets/cell/editable_cell_builder.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Read-only computed cell for [FieldType.Formula] in Grid and Row Detail views.
class EditableFormulaCell extends EditableCellWidget {
  EditableFormulaCell({
    super.key,
    required this.databaseController,
    required this.cellContext,
    this.style = EditableCellStyle.desktopGrid,
  });

  final DatabaseController databaseController;
  final CellContext cellContext;
  final EditableCellStyle style;

  @override
  GridCellState<EditableFormulaCell> createState() =>
      _EditableFormulaCellState();
}

class _EditableFormulaCellState extends GridCellState<EditableFormulaCell> {
  late final FormulaCellController _cellController = makeCellController(
    widget.databaseController,
    widget.cellContext,
  ).as();

  VoidCallback? _cellListener;
  FormulaCellDataPB? _data;

  @override
  void initState() {
    super.initState();
    _data = _cellController.getCellData();
    _cellListener = _cellController.addListener(
      onCellChanged: (data) {
        if (!mounted) return;
        setState(() {
          _data = data;
        });
      },
    );
  }

  @override
  void dispose() {
    if (_cellListener != null) {
      _cellController.removeListener(onCellChanged: _cellListener!);
    }
    unawaited(_cellController.dispose());
    super.dispose();
  }

  String get _display => _data?.display ?? '';

  @override
  void onRequestFocus() {
    widget.cellContainerNotifier.isFocus = true;
  }

  @override
  String? onCopy() => _display;

  @override
  Widget build(BuildContext context) {
    final isRowDetail = widget.style == EditableCellStyle.desktopRowDetail ||
        widget.style == EditableCellStyle.mobileRowDetail;

    return ValueListenableBuilder<bool>(
      valueListenable: widget.databaseController.compactModeNotifier,
      builder: (context, compactMode, _) {
        final padding = isRowDetail
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 6)
            : compactMode
                ? GridSize.compactCellContentInsets
                : GridSize.cellContentInsets;

        final text = _display;
        final hasError = (_data?.error ?? '').isNotEmpty;
        final isNumeric = _data?.hasNumeric ?? false;

        Widget content = text.isEmpty
            ? FlowyText.regular(
                'Empty',
                color: Theme.of(context).hintColor.withValues(alpha: 0.45),
                fontSize: isRowDetail ? 14 : 13,
              )
            : Text(
                text,
                overflow: TextOverflow.ellipsis,
                maxLines: isRowDetail ? 4 : 1,
                style:
                    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
                        .copyWith(
                  fontSize: isRowDetail ? 14 : 13,
                  color: hasError ? Theme.of(context).colorScheme.error : null,
                  fontFeatures: isNumeric
                      ? const [FontFeature.tabularFigures()]
                      : null,
                ),
              );

        if (hasError) {
          content = Tooltip(
            message: _data!.error,
            child: content,
          );
        }

        return InkWell(
          onTap: () {
            widget.cellContainerNotifier.isFocus = true;
          },
          onLongPress: text.isEmpty
              ? null
              : () => Clipboard.setData(ClipboardData(text: text)),
          child: Container(
            padding: padding,
            alignment: AlignmentDirectional.centerStart,
            constraints: BoxConstraints(
              minHeight: compactMode
                  ? GridSize.headerHeight - 4
                  : GridSize.headerHeight,
            ),
            child: content,
          ),
        );
      },
    );
  }
}
