import 'dart:async';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/plugins/database/application/cell/bloc/text_cell_bloc.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller_builder.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/grid/presentation/layout/sizes.dart';
import 'package:appflowy/plugins/database/widgets/cell/editable_cell_builder.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flowy_infra_ui/style_widget/hover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Shared editable grid/row-detail cell for [FieldType.Email] and
/// [FieldType.Phone], reusing [TextCellBloc] while adding validation and
/// one-click `mailto:` / `tel:` launch + copy actions.
class EditableContactCell extends EditableCellWidget {
  EditableContactCell({
    super.key,
    required this.databaseController,
    required this.cellContext,
    required this.fieldType,
    this.isRowDetail = false,
  }) : assert(fieldType == FieldType.Email || fieldType == FieldType.Phone);

  final DatabaseController databaseController;
  final CellContext cellContext;
  final FieldType fieldType;
  final bool isRowDetail;

  @override
  GridEditableTextCell<EditableContactCell> createState() =>
      _EditableContactCellState();
}

class _EditableContactCellState
    extends GridEditableTextCell<EditableContactCell> {
  late final TextEditingController _textEditingController;
  late final TextCellBloc cellBloc = TextCellBloc(
    cellController: makeCellController(
      widget.databaseController,
      widget.cellContext,
    ).as(),
  );

  @override
  SingleListenerFocusNode focusNode = SingleListenerFocusNode();

  static final RegExp _emailRegex =
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final RegExp _phoneRegex = RegExp(r'^[+\d()\s.-]{5,25}$');

  bool get _isEmail => widget.fieldType == FieldType.Email;

  bool _isValidContact(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return true;
    return _isEmail
        ? _emailRegex.hasMatch(trimmed)
        : _phoneRegex.hasMatch(trimmed);
  }

  @override
  void initState() {
    super.initState();
    _textEditingController =
        TextEditingController(text: cellBloc.state.content);
  }

  @override
  void dispose() {
    _textEditingController.dispose();
    cellBloc.close();
    super.dispose();
  }

  Future<void> _launchContact(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    final uri = _isEmail
        ? Uri(scheme: 'mailto', path: trimmed)
        : Uri(scheme: 'tel', path: trimmed.replaceAll(RegExp(r'\s+'), ''));
    await afLaunchUri(uri);
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: cellBloc,
      child: BlocConsumer<TextCellBloc, TextCellState>(
        listenWhen: (previous, current) => previous.content != current.content,
        listener: (context, state) {
          if (!focusNode.hasFocus) {
            _textEditingController.text = state.content ?? '';
          }
        },
        builder: (context, state) {
          final currentText = state.content ?? '';
          final isValid = _isValidContact(currentText);
          final compact = widget.databaseController.compactModeNotifier.value;
          final padding = widget.isRowDetail
              ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
              : (compact
                  ? GridSize.compactCellContentInsets
                  : GridSize.cellContentInsets);

          return Padding(
            padding: padding,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textEditingController,
                    focusNode: focusNode,
                    maxLines: state.wrap ? null : 1,
                    keyboardType: _isEmail
                        ? TextInputType.emailAddress
                        : TextInputType.phone,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: !isValid
                              ? Theme.of(context).colorScheme.error
                              : (_isEmail && currentText.isNotEmpty
                                  ? Theme.of(context).colorScheme.primary
                                  : null),
                        ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      isCollapsed: true,
                      hintText: _isEmail ? 'name@example.com' : '+1 555-0100',
                      hintStyle: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Theme.of(context).hintColor),
                    ),
                    onSubmitted: (value) {
                      cellBloc.add(TextCellEvent.updateText(value.trim()));
                    },
                    onTapOutside: (_) => focusNode.unfocus(),
                  ),
                ),
                if (currentText.isNotEmpty) ...[
                  const HSpace(4),
                  FlowyTooltip(
                    message: _isEmail ? 'Send email' : 'Call number',
                    child: FlowyHover(
                      child: GestureDetector(
                        onTap: () => _launchContact(currentText),
                        child: Icon(
                          _isEmail ? Icons.mail_outline : Icons.phone_outlined,
                          size: 14,
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ),
                  ),
                  const HSpace(4),
                  FlowyTooltip(
                    message: 'Copy',
                    child: FlowyHover(
                      child: GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: currentText));
                          showMessageToast('Copied to clipboard');
                        },
                        child: FlowySvg(
                          FlowySvgs.copy_s,
                          size: const Size.square(14),
                          color: Theme.of(context).hintColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  void onRequestFocus() {
    focusNode.requestFocus();
  }

  @override
  String? onCopy() => cellBloc.state.content;

  @override
  Future<void> focusChanged() {
    if (mounted &&
        !cellBloc.isClosed &&
        cellBloc.state.content != _textEditingController.text.trim()) {
      cellBloc.add(TextCellEvent.updateText(_textEditingController.text.trim()));
    }
    return super.focusChanged();
  }
}
