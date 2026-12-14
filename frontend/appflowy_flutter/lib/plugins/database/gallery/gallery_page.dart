import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/row/row_cache.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/grid/application/grid_bloc.dart';
import 'package:appflowy/plugins/database/grid/presentation/grid_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/widgets/toolbar/grid_setting_bar.dart';
import 'package:appflowy/plugins/database/tab_bar/desktop/setting_menu.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/database/widgets/card/card.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_builder.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_style_maps/desktop_board_card_cell_style.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_style_maps/mobile_board_card_cell_style.dart';
import 'package:appflowy/plugins/database/widgets/row/row_detail.dart';
import 'package:appflowy/mobile/presentation/database/card/card.dart';
import 'package:appflowy/shared/flowy_error_page.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flowy_infra_ui/style_widget/hover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:universal_platform/universal_platform.dart';

enum GalleryCardSize { small, medium, large }

class GalleryPageTabBarBuilderImpl extends DatabaseTabBarItemBuilder {
  final _toggleExtension = ToggleExtensionNotifier();

  @override
  Widget content(
    BuildContext context,
    ViewPB view,
    DatabaseController controller,
    bool shrinkWrap,
    String? initialRowId,
  ) {
    return GalleryPage(
      key: ValueKey('gallery_${controller.viewId}'),
      view: view,
      databaseController: controller,
      shrinkWrap: shrinkWrap,
    );
  }

  @override
  Widget settingBar(BuildContext context, DatabaseController controller) {
    return GridSettingBar(
      key: ValueKey('gallery_bar_${controller.viewId}'),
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
      key: ValueKey('gallery_ext_${controller.viewId}'),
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

class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.view,
    required this.databaseController,
    this.shrinkWrap = false,
  });

  final ViewPB view;
  final DatabaseController databaseController;
  final bool shrinkWrap;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  GalleryCardSize _cardSize = GalleryCardSize.medium;
  String? _editingRowId;

  double get _targetCardWidth => switch (_cardSize) {
        GalleryCardSize.small => 210,
        GalleryCardSize.medium => 268,
        GalleryCardSize.large => 340,
      };

  @override
  Widget build(BuildContext context) {
    return BlocProvider<GridBloc>(
      create: (_) => GridBloc(
        view: widget.view,
        databaseController: widget.databaseController,
        shrinkWrapped: widget.shrinkWrap,
      )..add(const GridEvent.initial()),
      child: BlocBuilder<GridBloc, GridState>(
        builder: (context, state) {
          return state.loadingState.when(
            idle: () => const Center(child: CircularProgressIndicator.adaptive()),
            loading: () =>
                const Center(child: CircularProgressIndicator.adaptive()),
            finish: (result) => result.fold(
              (_) => _buildContent(context, state),
              (err) => AppFlowyErrorPage(error: err),
            ),
          );
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, GridState state) {
    final bloc = context.read<GridBloc>();
    final databaseSize = context.read<DatabasePluginWidgetBuilderSize?>();
    final horizontalPadding = databaseSize?.horizontalPadding ?? 24.0;
    final paddingLeft = widget.shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;
    final cardCellBuilder = CardCellBuilder(
      databaseController: widget.databaseController,
    );

    final styleConfig = RowCardStyleConfiguration(
      cellStyleMap: UniversalPlatform.isDesktop
          ? desktopBoardCardCellStyleMap(context)
          : mobileBoardCardCellStyleMap(context),
      hoverStyle: HoverStyle(
        hoverColor: Theme.of(context).brightness == Brightness.light
            ? const Color(0x0F1F2329)
            : const Color(0x0FEFF4FB),
        foregroundColorOnHover: AFThemeExtension.of(context).onBackground,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth =
            (constraints.maxWidth - paddingLeft - horizontalPadding)
                .clamp(200.0, 2400.0);
        const spacing = 14.0;
        final columns =
            ((availableWidth + spacing) / (_targetCardWidth + spacing))
                .floor()
                .clamp(1, 6);
        final cardWidth =
            ((availableWidth - (columns - 1) * spacing) / columns)
                .clamp(180.0, 460.0);

        final cards = state.rowInfos.map<Widget>((rowInfo) {
          return _GalleryCardTile(
            key: ValueKey('gallery_card_${rowInfo.rowId}'),
            width: cardWidth,
            rowInfo: rowInfo,
            databaseController: widget.databaseController,
            viewId: bloc.viewId,
            isEditing: _editingRowId == rowInfo.rowId,
            cellBuilder: cardCellBuilder,
            styleConfiguration: styleConfig,
            bloc: bloc,
            onTap: (ctx) => _openRow(ctx, rowInfo.rowId, bloc),
            onStartEditing: () => setState(() => _editingRowId = rowInfo.rowId),
            onEndEditing: () => setState(() => _editingRowId = null),
          );
        }).toList();

        cards.add(
          _NewGalleryCardButton(
            width: cardWidth,
            onTap: () => bloc.add(const GridEvent.createRow(openRowDetail: true)),
          ),
        );

        final body = Padding(
          padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize:
                widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SegmentedButton<GalleryCardSize>(
                    segments: const [
                      ButtonSegment(
                        value: GalleryCardSize.small,
                        label: Text('S', style: TextStyle(fontSize: 11)),
                      ),
                      ButtonSegment(
                        value: GalleryCardSize.medium,
                        label: Text('M', style: TextStyle(fontSize: 11)),
                      ),
                      ButtonSegment(
                        value: GalleryCardSize.large,
                        label: Text('L', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                    selected: {_cardSize},
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: WidgetStateProperty.all(
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      ),
                    ),
                    onSelectionChanged: (sel) {
                      if (sel.isNotEmpty) {
                        setState(() => _cardSize = sel.first);
                      }
                    },
                  ),
                ],
              ),
              const VSpace(10),
              Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: cards,
              ),
            ],
          ),
        );

        if (widget.shrinkWrap) {
          return body;
        }
        return SingleChildScrollView(child: body);
      },
    );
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
      viewId: widget.view.id,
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

class _GalleryCardTile extends StatelessWidget {
  const _GalleryCardTile({
    super.key,
    required this.width,
    required this.rowInfo,
    required this.databaseController,
    required this.viewId,
    required this.isEditing,
    required this.cellBuilder,
    required this.styleConfiguration,
    required this.bloc,
    required this.onTap,
    required this.onStartEditing,
    required this.onEndEditing,
  });

  final double width;
  final RowInfo rowInfo;
  final DatabaseController databaseController;
  final String viewId;
  final bool isEditing;
  final CardCellBuilder cellBuilder;
  final RowCardStyleConfiguration styleConfiguration;
  final GridBloc bloc;
  final void Function(BuildContext) onTap;
  final VoidCallback onStartEditing;
  final VoidCallback onEndEditing;

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    return SizedBox(
      width: width,
      child: Container(
        decoration: BoxDecoration(
          color: isLight ? Colors.white : const Color(0xFF252525),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: AFThemeExtension.of(context).borderColor.withValues(alpha: 0.7),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: RowCard(
          fieldController: databaseController.fieldController,
          rowMeta: rowInfo.rowMeta,
          viewId: viewId,
          rowCache: bloc.rowCache,
          isEditing: isEditing,
          cellBuilder: cellBuilder,
          styleConfiguration: styleConfiguration,
          onTap: (ctx) => onTap(context),
          onStartEditing: onStartEditing,
          onEndEditing: onEndEditing,
          userProfile: bloc.userProfile,
          isCompact: width < 230,
        ),
      ),
    );
  }
}

class _NewGalleryCardButton extends StatelessWidget {
  const _NewGalleryCardButton({
    required this.width,
    required this.onTap,
  });

  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 112,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AFThemeExtension.of(context).borderColor.withValues(alpha: 0.6),
            ),
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: Theme.of(context).hintColor,
                ),
                const HSpace(6),
                FlowyText.regular(
                  'New page',
                  color: Theme.of(context).hintColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
