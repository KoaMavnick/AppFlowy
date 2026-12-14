import 'dart:async';

import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller_builder.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flutter/material.dart';

import 'card_cell.dart';

class RollupCardCellStyle extends CardCellStyle {
  const RollupCardCellStyle({
    required super.padding,
    required this.textStyle,
  });

  final TextStyle textStyle;
}

class RollupCardCell extends CardCell<RollupCardCellStyle> {
  const RollupCardCell({
    super.key,
    required super.style,
    required this.databaseController,
    required this.cellContext,
  });

  final DatabaseController databaseController;
  final CellContext cellContext;

  @override
  State<RollupCardCell> createState() => _RollupCardCellState();
}

class _RollupCardCellState extends State<RollupCardCell> {
  late final RollupCellController _cellController = makeCellController(
    widget.databaseController,
    widget.cellContext,
  ).as();

  VoidCallback? _listener;
  RollupCellDataPB? _data;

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
    return Container(
      alignment: AlignmentDirectional.centerStart,
      padding: widget.style.padding,
      child: Text(
        display,
        style: widget.style.textStyle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
