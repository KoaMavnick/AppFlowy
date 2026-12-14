import 'dart:async';

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller_builder.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flutter/material.dart';

import 'card_cell.dart';

class FormulaCardCellStyle extends CardCellStyle {
  const FormulaCardCellStyle({
    required super.padding,
    required this.textStyle,
  });

  final TextStyle textStyle;
}

class FormulaCardCell extends CardCell<FormulaCardCellStyle> {
  const FormulaCardCell({
    super.key,
    required super.style,
    required this.databaseController,
    required this.cellContext,
  });

  final DatabaseController databaseController;
  final CellContext cellContext;

  @override
  State<FormulaCardCell> createState() => _FormulaCardCellState();
}

class _FormulaCardCellState extends State<FormulaCardCell> {
  late final FormulaCellController _cellController = makeCellController(
    widget.databaseController,
    widget.cellContext,
  ).as();

  VoidCallback? _listener;
  FormulaCellDataPB? _data;

  @override
  void initState() {
    super.initState();
    _data = _cellController.getCellData();
    _listener = _cellController.addListener(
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
    if (_listener != null) {
      _cellController.removeListener(onCellChanged: _listener!);
    }
    unawaited(_cellController.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final display = _data?.display ?? '';
    if (display.isEmpty) {
      return const SizedBox.shrink();
    }
    final hasError = (_data?.error ?? '').isNotEmpty;
    return Container(
      alignment: AlignmentDirectional.centerStart,
      padding: widget.style.padding,
      child: Text(
        display,
        style: hasError
            ? widget.style.textStyle.copyWith(
                color: Theme.of(context).colorScheme.error,
              )
            : widget.style.textStyle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
