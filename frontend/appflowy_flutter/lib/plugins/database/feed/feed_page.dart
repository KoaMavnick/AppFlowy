import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/field/field_info.dart';
import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/application/row/row_cache.dart';
import 'package:appflowy/plugins/database/application/row/row_controller.dart';
import 'package:appflowy/plugins/database/grid/application/grid_bloc.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_builder.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_style_maps/desktop_board_card_cell_style.dart';
import 'package:appflowy/plugins/database/widgets/cell/card_cell_style_maps/mobile_board_card_cell_style.dart';
import 'package:appflowy/shared/flowy_error_page.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:universal_platform/universal_platform.dart';

/// Notion-style Database Feed View showing rows as clean chronological cards
/// with property pills and quick open/create controls.
class DatabaseFeedPage extends StatefulWidget {
  const DatabaseFeedPage({
    super.key,
    required this.view,
    required this.databaseController,
    this.shrinkWrap = false,
  });

  final ViewPB view;
  final DatabaseController databaseController;
  final bool shrinkWrap;

  @override
  State<DatabaseFeedPage> createState() => _DatabaseFeedPageState();
}

class _DatabaseFeedPageState extends State<DatabaseFeedPage> {
  String _searchQuery = '';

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
              (_) => _buildFeed(context, state),
              (err) => AppFlowyErrorPage(error: err),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeed(BuildContext context, GridState state) {
    final bloc = context.read<GridBloc>();
    final theme = Theme.of(context);
    final afTheme = AFThemeExtension.of(context);
    final primaryField = state.fields.cast<FieldInfo?>().firstWhere(
          (f) => f?.isPrimary == true,
          orElse: () => state.fields.isNotEmpty ? state.fields.first : null,
        );
    final nonPrimaryFields = state.fields
        .where((f) => f.id != primaryField?.id)
        .take(5)
        .toList();
    final cellBuilder = CardCellBuilder(
      databaseController: widget.databaseController,
    );
    final styleMap = UniversalPlatform.isDesktop
        ? desktopBoardCardCellStyleMap(context)
        : mobileBoardCardCellStyleMap(context);

    final databaseSize = context.read<DatabasePluginWidgetBuilderSize?>();
    final horizontalPadding = databaseSize?.horizontalPadding ?? 24.0;
    final paddingLeft = widget.shrinkWrap
        ? (databaseSize?.paddingLeft ?? horizontalPadding)
        : horizontalPadding;

    final filteredRows = state.rowInfos.where((r) {
      if (_searchQuery.trim().isEmpty) return true;
      return r.rowId.toLowerCase().contains(_searchQuery.trim().toLowerCase());
    }).toList();

    final listContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.rss_feed_rounded, size: 16, color: theme.hintColor),
                const SizedBox(width: 6),
                Text(
                  'Feed (${filteredRows.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: afTheme.onBackground,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 190,
                  height: 30,
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: const TextStyle(fontSize: 12),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Filter rows...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 14),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () =>
                      bloc.add(const GridEvent.createRow(openRowDetail: true)),
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('New post', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (filteredRows.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: afTheme.borderColor),
            ),
            child: Center(
              child: Text(
                'No entries in this feed yet.',
                style: TextStyle(color: theme.hintColor),
              ),
            ),
          )
        else ...[
          for (final row in filteredRows)
            _FeedEntryCard(
              rowInfo: row,
              primaryField: primaryField,
              fields: nonPrimaryFields,
              cellBuilder: cellBuilder,
              styleMap: styleMap,
              onOpen: () async {
                final meta =
                    bloc.rowCache.getRow(row.rowId)?.rowMeta ?? row.rowMeta;
                final rowController = RowController(
                  viewId: widget.view.id,
                  rowMeta: meta,
                  rowCache: bloc.rowCache,
                );
                await NotelyDatabaseViewPrefs.openRowDetail(
                  context,
                  databaseController: widget.databaseController,
                  rowController: rowController,
                  userProfile: bloc.userProfile,
                );
              },
            ),
        ],
      ],
    );

    if (widget.shrinkWrap) {
      return Padding(
        padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 16),
        child: listContent,
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(paddingLeft, 8, horizontalPadding, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: listContent,
        ),
      ),
    );
  }
}

class _FeedEntryCard extends StatelessWidget {
  const _FeedEntryCard({
    required this.rowInfo,
    required this.primaryField,
    required this.fields,
    required this.cellBuilder,
    required this.styleMap,
    required this.onOpen,
  });

  final RowInfo rowInfo;
  final FieldInfo? primaryField;
  final List<FieldInfo> fields;
  final CardCellBuilder cellBuilder;
  final CardCellStyleMap styleMap;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final afTheme = AFThemeExtension.of(context);
    final icon = rowInfo.rowMeta.icon;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: afTheme.borderColor),
      ),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon.isNotEmpty) ...[
                    Text(icon, style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 8),
                  ] else ...[
                    Icon(
                      Icons.article_outlined,
                      size: 16,
                      color: theme.hintColor,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: primaryField != null
                        ? DefaultTextStyle.merge(
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                            child: cellBuilder.build(
                              cellContext: CellContext(
                                fieldId: primaryField!.id,
                                rowId: rowInfo.rowId,
                              ),
                              styleMap: styleMap,
                              hasNotes: !rowInfo.rowMeta.isDocumentEmpty,
                            ),
                          )
                        : const Text(
                            'Untitled',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                  if (!rowInfo.rowMeta.isDocumentEmpty)
                    Icon(Icons.notes_rounded, size: 14, color: theme.hintColor),
                ],
              ),
              if (fields.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    for (final field in fields)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${field.name}: ',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: theme.hintColor,
                              ),
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: cellBuilder.build(
                                cellContext: CellContext(
                                  rowId: rowInfo.rowId,
                                  fieldId: field.id,
                                ),
                                styleMap: styleMap,
                                hasNotes: !rowInfo.rowMeta.isDocumentEmpty,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
