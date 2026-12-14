import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/mobile/presentation/database/card/card.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/field/field_info.dart';
import 'package:appflowy/plugins/database/application/row/row_cache.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_service.dart';
import 'package:appflowy/plugins/database/grid/application/grid_bloc.dart';
import 'package:appflowy/plugins/database/grid/presentation/grid_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/widgets/toolbar/grid_setting_bar.dart';
import 'package:appflowy/plugins/database/tab_bar/desktop/setting_menu.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_builder.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_style_maps/desktop_board_card_cell_style.dart';
import 'package:appflowy/plugins/database/widgets/row/row_detail.dart';
import 'package:appflowy/shared/flowy_error_page.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:universal_platform/universal_platform.dart';

class ListPageTabBarBuilderImpl extends DatabaseTabBarItemBuilder {
  final _toggleExtension = ToggleExtensionNotifier();

  @override
  Widget content(
    BuildContext context,
    ViewPB view,
    DatabaseController controller,
    bool shrinkWrap,
    String? initialRowId,
  ) {
    return ListPage(
      key: ValueKey('list_${controller.viewId}'),
      view: view,
      databaseController: controller,
      shrinkWrap: shrinkWrap,
    );
  }

  @override
  Widget settingBar(BuildContext context, DatabaseController controller) {
    return GridSettingBar(
      key: ValueKey('list_bar_${controller.viewId}'),
      controller: controller,
      toggleExtension: _toggleExtension,
    );
  }

  @override
  Widget settingBarExtension(
    BuildContext context,
    DatabaseController controller,
  ) {
    return DatabaseViewSettingExtension(
      key: ValueKey('list_ext_${controller.viewId}'),
      viewId: controller.viewId,
      databaseController: controller,
      toggleExtension: _toggleExtension,
    );
  }

  @override
  void dispose() {
    _toggleExtension.dispose();
    super.dispose();
  }
}

class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.view,
    required this.databaseController,
    this.shrinkWrap = false,
  });

  final ViewPB view;
  final DatabaseController databaseController;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<GridBloc>(
      create: (_) => GridBloc(
        view: view,
        databaseController: databaseController,
        shrinkWrapped: shrinkWrap,
      )..add(const GridEvent.initial()),
      child: BlocBuilder<GridBloc, GridState>(
        builder: (context, state) {
          return state.loadingState.when(
            idle: () => const Center(child: CircularProgressIndicator.adaptive()),
            loading: () =>
                const Center(child: CircularProgressIndicator.adaptive()),
            finish: (result) => result.fold(
              (_) => _buildList(context, state),
              (err) => AppFlowyErrorPage(error: err),
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(BuildContext context, GridState state) {
    final bloc = context.read<GridBloc>();
    final databaseSize = context.read<DatabasePluginWidgetBuilderSize?>();
    final horizontalPadding = databaseSize?.horizontalPadding ?? 24.0;
    final paddingLeft = shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;

    final primaryField = state.fields.cast<FieldInfo?>().firstWhere(
          (f) => f?.isPrimary == true,
          orElse: () => state.fields.isNotEmpty ? state.fields.first : null,
        );
    final secondaryFields = state.fields
        .where(
          (f) =>
              !f.isPrimary &&
              f.fieldSettings?.visibility != FieldVisibility.AlwaysHidden,
        )
        .toList();
    final cardCellBuilder = CardCellBuilder(
      databaseController: databaseController,
    );
    final styleMap = desktopBoardCardCellStyleMap(context);

    final children = state.rowInfos.map((rowInfo) {
      return _ListDatabaseRow(
        key: ValueKey('list_row_${rowInfo.rowId}'),
        rowInfo: rowInfo,
        primaryField: primaryField,
        secondaryFields: secondaryFields,
        databaseController: databaseController,
        cellBuilder: cardCellBuilder,
        styleMap: styleMap,
        onTap: () => _openRow(context, rowInfo.rowId, bloc),
        onDelete: () => RowBackendService.deleteRows(
          databaseController.viewId,
          [rowInfo.rowId],
        ),
        onDuplicate: () => RowBackendService.duplicateRow(
          databaseController.viewId,
          rowInfo.rowId,
        ),
      );
    }).toList();

    final listContent = Padding(
      padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        children: [
          ...children,
          const VSpace(4),
          InkWell(
            onTap: () => bloc.add(const GridEvent.createRow(openRowDetail: true)),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: Theme.of(context).hintColor,
                  ),
                  const HSpace(8),
                  FlowyText.regular(
                    'New',
                    color: Theme.of(context).hintColor,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (shrinkWrap) {
      return listContent;
    }
    return SingleChildScrollView(child: listContent);
  }

  void _openRow(BuildContext context, String rowId, GridBloc bloc) {
    final rowMeta = bloc.rowCache.getRow(rowId)?.rowMeta;
    if (rowMeta == null) return;

    if (UniversalPlatform.isMobile) {
      context.push(
        MobileRowDetailPage.routeName,
        extra: {
          MobileRowDetailPage.argRowId: rowId,
          MobileRowDetailPage.argDatabaseController: bloc.databaseController,
        },
      );
      return;
    }

    final rowController = RowController(
      viewId: view.id,
      rowMeta: rowMeta,
      rowCache: bloc.rowCache,
    );
    FlowyOverlay.show(
      context: context,
      builder: (_) => BlocProvider.value(
        value: context.read<UserWorkspaceBloc>(),
        child: RowDetailPage(
          databaseController: bloc.databaseController,
          rowController: rowController,
          userProfile: bloc.userProfile,
        ),
      ),
    );
  }
}

class _ListDatabaseRow extends StatefulWidget {
  const _ListDatabaseRow({
    super.key,
    required this.rowInfo,
    required this.primaryField,
    required this.secondaryFields,
    required this.databaseController,
    required this.cellBuilder,
    required this.styleMap,
    required this.onTap,
    required this.onDelete,
    required this.onDuplicate,
  });

  final RowInfo rowInfo;
  final FieldInfo? primaryField;
  final List<FieldInfo> secondaryFields;
  final DatabaseController databaseController;
  final CardCellBuilder cellBuilder;
  final CardCellStyleMap styleMap;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;

  @override
  State<_ListDatabaseRow> createState() => _ListDatabaseRowState();
}

class _ListDatabaseRowState extends State<_ListDatabaseRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final iconUrl = widget.rowInfo.rowMeta.icon;
    final hasCustomIcon = iconUrl.isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: _hover ? Theme.of(context).hoverColor : null,
            border: Border(
              bottom: BorderSide(
                color: AFThemeExtension.of(context)
                    .borderColor
                    .withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Row(
            children: [
              if (hasCustomIcon)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FlowyText(iconUrl, fontSize: 15),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FlowySvg(
                    FlowySvgs.document_s,
                    size: const Size.square(15),
                    color: Theme.of(context).hintColor,
                  ),
                ),
              Expanded(
                flex: 3,
                child: widget.primaryField != null
                    ? widget.cellBuilder.build(
                        cellContext: CellContext(
                          fieldId: widget.primaryField!.id,
                          rowId: widget.rowInfo.rowId,
                        ),
                        styleMap: widget.styleMap,
                        hasNotes: !widget.rowInfo.rowMeta.isDocumentEmpty,
                      )
                    : const FlowyText.medium('Untitled'),
              ),
              const HSpace(12),
              Flexible(
                flex: 4,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: widget.secondaryFields.take(6).map((field) {
                    return widget.cellBuilder.build(
                      cellContext: CellContext(
                        fieldId: field.id,
                        rowId: widget.rowInfo.rowId,
                      ),
                      styleMap: widget.styleMap,
                      hasNotes: false,
                    );
                  }).toList(),
                ),
              ),
              if (_hover) ...[
                const HSpace(8),
                FlowyIconButton(
                  width: 24,
                  height: 24,
                  icon: const FlowySvg(FlowySvgs.duplicate_s),
                  onPressed: widget.onDuplicate,
                ),
                FlowyIconButton(
                  width: 24,
                  height: 24,
                  icon: const FlowySvg(FlowySvgs.delete_s),
                  onPressed: widget.onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
