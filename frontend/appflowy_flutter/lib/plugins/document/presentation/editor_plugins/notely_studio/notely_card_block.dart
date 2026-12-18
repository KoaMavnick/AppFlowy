import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/mobile/application/mobile_router.dart';
import 'package:appflowy/plugins/database/application/cell/cell_controller.dart';
import 'package:appflowy/plugins/database/domain/cell_service.dart';
import 'package:appflowy/plugins/database/domain/field_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/mention/mention_page_block.dart';
import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy/plugins/writing/writing_project_store.dart';
import 'package:appflowy/shared/icon_emoji_picker/notely_view_icon.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:universal_platform/universal_platform.dart';

enum NotelyCardEmbedMode {
  none('none', 'Link card only'),
  pageProperties('page_properties', 'Live page properties'),
  databaseView('database_view', 'Live database preview'),
  counter('counter', 'Live counter widget'),
  todoList('todo_list', 'Live to-do list'),
  button('button', 'Live action button');

  const NotelyCardEmbedMode(this.key, this.label);
  final String key;
  final String label;

  static NotelyCardEmbedMode fromKey(String? raw) {
    return NotelyCardEmbedMode.values.firstWhere(
      (m) => m.key == raw,
      orElse: () => NotelyCardEmbedMode.none,
    );
  }
}

enum NotelyCardTargetType {
  none,
  page,
  database,
  whiteboard,
  writingDoc,
  url,
  file;

  static NotelyCardTargetType fromId(String? raw) {
    return NotelyCardTargetType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => NotelyCardTargetType.none,
    );
  }

  static NotelyCardTargetType fromView(ViewPB view) {
    return view.layout == ViewLayoutPB.Document
        ? NotelyCardTargetType.page
        : NotelyCardTargetType.database;
  }

  String get badgeLabel => switch (this) {
        none => 'Unlinked',
        page => 'Page',
        database => 'Database',
        whiteboard => 'Whiteboard',
        writingDoc => 'Writing',
        url => 'Web URL',
        file => 'File',
      };

  IconData get fallbackIcon => switch (this) {
        none => Icons.credit_card_outlined,
        page => Icons.description_outlined,
        database => Icons.table_chart_outlined,
        whiteboard => Icons.draw_outlined,
        writingDoc => Icons.menu_book_outlined,
        url => Icons.link_rounded,
        file => Icons.attach_file_rounded,
      };
}

class NotelyCardBlockKeys {
  const NotelyCardBlockKeys._();

  static const String type = 'notely_card';
  static const String title = 'title';
  static const String description = 'description';
  static const String icon = 'icon';
  static const String iconImagePath = 'icon_image_path';
  static const String coverImage = 'cover_image';
  static const String targetType = 'target_type';
  static const String targetId = 'target_id';
  static const String targetProjectId = 'target_project_id';
  static const String widthPx = 'width_px';
  static const String heightPx = 'height_px';
  static const String embedMode = 'embed_mode';
  static const String embedConfig = 'embed_config';
}

class NotelyCardGroupBlockKeys {
  const NotelyCardGroupBlockKeys._();

  static const String type = 'notely_card_group';
  static const String columns = 'columns';
}

Node notelyCardNode({
  String title = 'Untitled Card',
  String description = '',
  String icon = '',
  String iconImagePath = '',
  String coverImage = '',
  NotelyCardTargetType targetType = NotelyCardTargetType.none,
  String targetId = '',
  String targetProjectId = '',
  double? widthPx,
  double? heightPx,
  NotelyCardEmbedMode embedMode = NotelyCardEmbedMode.none,
  String embedConfig = '',
}) {
  return Node(
    type: NotelyCardBlockKeys.type,
    attributes: {
      NotelyCardBlockKeys.title: title,
      if (description.isNotEmpty) NotelyCardBlockKeys.description: description,
      if (icon.isNotEmpty) NotelyCardBlockKeys.icon: icon,
      if (iconImagePath.isNotEmpty)
        NotelyCardBlockKeys.iconImagePath: iconImagePath,
      if (coverImage.isNotEmpty) NotelyCardBlockKeys.coverImage: coverImage,
      NotelyCardBlockKeys.targetType: targetType.name,
      if (targetId.isNotEmpty) NotelyCardBlockKeys.targetId: targetId,
      if (targetProjectId.isNotEmpty)
        NotelyCardBlockKeys.targetProjectId: targetProjectId,
      if (widthPx != null) NotelyCardBlockKeys.widthPx: widthPx,
      if (heightPx != null) NotelyCardBlockKeys.heightPx: heightPx,
      if (embedMode != NotelyCardEmbedMode.none)
        NotelyCardBlockKeys.embedMode: embedMode.key,
      if (embedConfig.isNotEmpty) NotelyCardBlockKeys.embedConfig: embedConfig,
    },
  );
}

Node notelyCardGroupNode({
  int columns = 2,
  List<Node>? cards,
}) {
  return Node(
    type: NotelyCardGroupBlockKeys.type,
    attributes: {
      NotelyCardGroupBlockKeys.columns: columns.clamp(2, 4),
    },
    children: cards ??
        [
          notelyCardNode(title: 'Card 1'),
          notelyCardNode(title: 'Card 2'),
        ],
  );
}

final SelectionMenuItem cardSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Card',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.crop_16_9_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['card', 'link card', 'page card', 'bookmark'],
  nodeBuilder: (_, __) => notelyCardNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

final SelectionMenuItem cardGroupSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Card Grid / Group',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.grid_view_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['card group', 'card grid', 'cards', 'grid'],
  nodeBuilder: (_, __) => notelyCardGroupNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class ResolvedCardTarget {
  const ResolvedCardTarget({
    required this.title,
    required this.icon,
    required this.isMissing,
    this.view,
  });

  final String title;
  final String icon;
  final bool isMissing;
  final ViewPB? view;
}

class NotelyCardTargetResolver {
  const NotelyCardTargetResolver._();

  static Future<ResolvedCardTarget> resolve(
    Map<String, dynamic> attributes,
  ) async {
    final rawFallbackTitle =
        attributes[NotelyCardBlockKeys.title]?.toString() ?? 'Untitled Card';
    final rawFallbackIcon =
        attributes[NotelyCardBlockKeys.icon]?.toString() ?? '';
    final parsedFallback = NotelyViewIconHelper.extractIconAndTitle(
      rawFallbackTitle,
      existingIcon: rawFallbackIcon,
      fallbackTitle: 'Untitled Card',
    );
    final fallbackTitle = parsedFallback.title;
    final fallbackIcon = rawFallbackIcon.isNotEmpty
        ? rawFallbackIcon
        : parsedFallback.icon.emoji;
    final type = NotelyCardTargetType.fromId(
      attributes[NotelyCardBlockKeys.targetType]?.toString(),
    );
    final targetId =
        attributes[NotelyCardBlockKeys.targetId]?.toString() ?? '';

    if (type == NotelyCardTargetType.none || targetId.isEmpty) {
      return ResolvedCardTarget(
        title: fallbackTitle,
        icon: fallbackIcon,
        isMissing: false,
      );
    }

    if (type == NotelyCardTargetType.page ||
        type == NotelyCardTargetType.database ||
        type == NotelyCardTargetType.whiteboard) {
      final view = await ViewBackendService.getView(targetId)
          .then((r) => r.fold((v) => v, (_) => null));
      if (view == null) {
        return ResolvedCardTarget(
          title: fallbackTitle,
          icon: fallbackIcon,
          isMissing: true,
        );
      }
      return ResolvedCardTarget(
        title: view.name.isNotEmpty ? view.nameOrDefault : fallbackTitle,
        icon: view.icon.value.isNotEmpty ? view.icon.value : fallbackIcon,
        isMissing: false,
        view: view,
      );
    }

    if (type == NotelyCardTargetType.writingDoc) {
      final projectId =
          attributes[NotelyCardBlockKeys.targetProjectId]?.toString() ?? '';
      final project = await WritingProjectStore.instance.getById(projectId);
      final doc = project?.documents
          .where((d) => d.id == targetId && !d.inRecycleBin)
          .firstOrNull;
      if (project == null || doc == null) {
        return ResolvedCardTarget(
          title: fallbackTitle,
          icon: fallbackIcon,
          isMissing: true,
        );
      }
      return ResolvedCardTarget(
        title: doc.name,
        icon: fallbackIcon,
        isMissing: false,
      );
    }

    if (type == NotelyCardTargetType.file) {
      final exists = File(targetId).existsSync();
      return ResolvedCardTarget(
        title: fallbackTitle,
        icon: fallbackIcon,
        isMissing: !exists,
      );
    }

    return ResolvedCardTarget(
      title: fallbackTitle,
      icon: fallbackIcon,
      isMissing: false,
    );
  }
}

class NotelyCardBlockComponentBuilder extends BlockComponentBuilder {
  NotelyCardBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return NotelyCardBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class NotelyCardBlockWidget extends BlockComponentStatefulWidget {
  const NotelyCardBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<NotelyCardBlockWidget> createState() => _NotelyCardBlockWidgetState();
}

class _NotelyCardBlockWidgetState extends State<NotelyCardBlockWidget> {
  bool _hovered = false;
  double? _dragWidthPx;
  double? _dragHeightPx;

  Future<void> _saveSize(EditorState editorState, double? w, double? h) async {
    final txn = editorState.transaction
      ..updateNode(widget.node, {
        NotelyCardBlockKeys.widthPx: w,
        NotelyCardBlockKeys.heightPx: h,
      });
    await editorState.apply(txn);
    if (mounted) {
      setState(() {
        _dragWidthPx = null;
        _dragHeightPx = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editorState = context.read<EditorState>();
    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: FutureBuilder<ResolvedCardTarget>(
        future: NotelyCardTargetResolver.resolve(widget.node.attributes),
        builder: (context, snapshot) {
          final targetType = NotelyCardTargetType.fromId(
            widget.node.attributes[NotelyCardBlockKeys.targetType]?.toString(),
          );
          final resolved = snapshot.data ??
              ResolvedCardTarget(
                title: widget.node.attributes[NotelyCardBlockKeys.title]
                        ?.toString() ??
                    'Untitled Card',
                icon: widget.node.attributes[NotelyCardBlockKeys.icon]
                        ?.toString() ??
                    '',
                isMissing: false,
              );
          return _buildCardSurface(
            context,
            editorState,
            targetType,
            resolved,
          );
        },
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }

  Widget _buildCardSurface(
    BuildContext context,
    EditorState editorState,
    NotelyCardTargetType targetType,
    ResolvedCardTarget resolved,
  ) {
    final theme = Theme.of(context);
    final attrs = widget.node.attributes;
    final desc = attrs[NotelyCardBlockKeys.description]?.toString() ?? '';
    final iconImagePath =
        attrs[NotelyCardBlockKeys.iconImagePath]?.toString() ?? '';
    final coverImage = attrs[NotelyCardBlockKeys.coverImage]?.toString() ?? '';
    final targetId = attrs[NotelyCardBlockKeys.targetId]?.toString() ?? '';
    final storedW =
        (attrs[NotelyCardBlockKeys.widthPx] as num?)?.toDouble();
    final storedH =
        (attrs[NotelyCardBlockKeys.heightPx] as num?)?.toDouble();
    final effectiveW = _dragWidthPx ?? storedW;
    final effectiveH = _dragHeightPx ?? storedH;
    final embedMode = NotelyCardEmbedMode.fromKey(
      attrs[NotelyCardBlockKeys.embedMode]?.toString(),
    );
    final embedConfig =
        attrs[NotelyCardBlockKeys.embedConfig]?.toString() ?? '';

    final canConvertToMention = targetId.isNotEmpty &&
        (targetType == NotelyCardTargetType.page ||
            targetType == NotelyCardTargetType.database ||
            targetType == NotelyCardTargetType.whiteboard);

    final innerContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (coverImage.isNotEmpty) _buildCover(coverImage, theme),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildIcon(
                theme: theme,
                iconStr: resolved.icon,
                iconImagePath: iconImagePath,
                targetType: targetType,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Tooltip(
                          message: resolved.title,
                          waitDuration: const Duration(milliseconds: 500),
                          child: Text(
                            resolved.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              color: resolved.isMissing
                                  ? theme.colorScheme.error
                                      .withValues(alpha: 0.12)
                                  : theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.65),
                            ),
                            child: Text(
                              resolved.isMissing
                                  ? 'Missing'
                                  : targetType.badgeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                color: resolved.isMissing
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (resolved.isMissing) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Target deleted or moved — click to re-link',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                    if (embedMode != NotelyCardEmbedMode.none) ...[
                      const SizedBox(height: 8),
                      _CardLiveEmbedSection(
                        mode: embedMode,
                        targetId: targetId,
                        embedConfig: embedConfig,
                        resolvedTarget: resolved,
                      ),
                    ],
                  ],
                ),
              ),
              if (_hovered && !UniversalPlatform.isMobile) ...[
                const SizedBox(width: 4),
                IconButton(
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Edit card & link',
                  onPressed: () =>
                      showCardConfigDialog(context, editorState, widget.node),
                  icon: const Icon(Icons.edit_outlined),
                ),
                if (canConvertToMention)
                  IconButton(
                    iconSize: 15,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Convert to page mention',
                    onPressed: () => _convertToMention(
                      editorState,
                      widget.node,
                      targetId,
                    ),
                    icon: const Icon(Icons.alternate_email_rounded),
                  ),
                IconButton(
                  iconSize: 15,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Delete card',
                  onPressed: () => _deleteCard(editorState, widget.node),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final showResizeChrome =
        _hovered || _dragWidthPx != null || _dragHeightPx != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxAvailableW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 640.0;
        final minW = math.min(160.0, maxAvailableW);
        final constrainedW = effectiveW?.clamp(minW, maxAvailableW);

        return Align(
          alignment: Alignment.centerLeft,
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openOrLink(
                    context,
                    editorState,
                    targetType,
                    resolved,
                  ),
                  onLongPress: () => _showMobileActionSheet(
                    context,
                    editorState,
                    targetType,
                    canConvertToMention,
                  ),
                  child: Container(
                    width: constrainedW,
                    height: effectiveH,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: _hovered
                          ? theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.42)
                          : theme.cardColor,
                      border: Border.all(
                        color: resolved.isMissing
                            ? theme.colorScheme.error.withValues(alpha: 0.55)
                            : theme.dividerColor.withValues(alpha: 0.5),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: effectiveH != null
                        ? SingleChildScrollView(child: innerContent)
                        : innerContent,
                  ),
                ),
                // Right-edge width resize handle
                Positioned(
                  right: 0,
                  top: 8,
                  bottom: 14,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (d) {
                        setState(() {
                          final cur =
                              _dragWidthPx ?? storedW ?? maxAvailableW;
                          _dragWidthPx =
                              (cur + d.delta.dx).clamp(minW, maxAvailableW);
                        });
                      },
                      onHorizontalDragEnd: (_) => _saveSize(
                        editorState,
                        _dragWidthPx ?? storedW,
                        storedH,
                      ),
                      onDoubleTap: () => _saveSize(editorState, null, storedH),
                      child: Tooltip(
                        message: 'Resize card width (double-click to reset)',
                        child: Center(
                          child: Container(
                            width: 3,
                            height: 22,
                            decoration: BoxDecoration(
                              color: showResizeChrome
                                  ? theme.dividerColor
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Bottom-edge height resize handle
                Positioned(
                  left: 12,
                  right: 16,
                  bottom: 0,
                  height: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragUpdate: (d) {
                        setState(() {
                          final cur = _dragHeightPx ?? storedH ?? 120.0;
                          _dragHeightPx = (cur + d.delta.dy).clamp(76.0, 720.0);
                        });
                      },
                      onVerticalDragEnd: (_) => _saveSize(
                        editorState,
                        storedW,
                        _dragHeightPx ?? storedH,
                      ),
                      onDoubleTap: () => _saveSize(editorState, storedW, null),
                      child: Tooltip(
                        message: 'Resize card height (double-click to reset)',
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 3,
                            decoration: BoxDecoration(
                              color: showResizeChrome
                                  ? theme.dividerColor
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Bottom-right corner diagonal resize handle
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: 14,
                  height: 14,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeUpLeftDownRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) {
                        setState(() {
                          final curW =
                              _dragWidthPx ?? storedW ?? maxAvailableW;
                          final curH = _dragHeightPx ?? storedH ?? 120.0;
                          _dragWidthPx =
                              (curW + d.delta.dx).clamp(minW, maxAvailableW);
                          _dragHeightPx =
                              (curH + d.delta.dy).clamp(76.0, 720.0);
                        });
                      },
                      onPanEnd: (_) => _saveSize(
                        editorState,
                        _dragWidthPx ?? storedW,
                        _dragHeightPx ?? storedH,
                      ),
                      onDoubleTap: () => _saveSize(editorState, null, null),
                      child: Tooltip(
                        message: 'Resize card (double-click to reset)',
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 11,
                            color: showResizeChrome
                                ? theme.hintColor
                                : Colors.transparent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCover(String cover, ThemeData theme) {
    final isUrl = cover.startsWith('http://') || cover.startsWith('https://');
    final file = File(cover);
    return SizedBox(
      height: 68,
      child: isUrl
          ? Image.network(
              cover,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  ColoredBox(color: theme.colorScheme.surfaceContainerHighest),
            )
          : (file.existsSync()
              ? Image.file(file, fit: BoxFit.cover)
              : ColoredBox(color: theme.colorScheme.surfaceContainerHighest)),
    );
  }

  Widget _buildIcon({
    required ThemeData theme,
    required String iconStr,
    required String iconImagePath,
    required NotelyCardTargetType targetType,
  }) {
    if (iconImagePath.isNotEmpty && File(iconImagePath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(iconImagePath),
          width: 28,
          height: 28,
          fit: BoxFit.cover,
        ),
      );
    }
    final parsedIcon = NotelyViewIconHelper.parseRawIcon(iconStr);
    if (parsedIcon.isNotEmpty) {
      return SizedBox(
        width: 28,
        height: 28,
        child: Center(
          child: NotelyViewIcon(
            iconData: parsedIcon,
            size: 20,
            fallbackIcon: targetType.fallbackIcon,
            fallbackColor: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
      ),
      child: Icon(
        targetType.fallbackIcon,
        size: 16,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Future<void> _openOrLink(
    BuildContext context,
    EditorState editorState,
    NotelyCardTargetType targetType,
    ResolvedCardTarget resolved,
  ) async {
    final attrs = widget.node.attributes;
    final targetId = attrs[NotelyCardBlockKeys.targetId]?.toString() ?? '';
    if (targetType == NotelyCardTargetType.none ||
        targetId.isEmpty ||
        resolved.isMissing) {
      await showCardConfigDialog(context, editorState, widget.node);
      return;
    }

    if (resolved.view != null) {
      if (UniversalPlatform.isMobile) {
        if (context.mounted) await context.pushView(resolved.view!);
      } else {
        getIt<TabsBloc>().add(
          TabsEvent.openTab(
            plugin: resolved.view!.plugin(),
            view: resolved.view!,
          ),
        );
      }
      return;
    }

    if (targetType == NotelyCardTargetType.writingDoc) {
      final projectId =
          attrs[NotelyCardBlockKeys.targetProjectId]?.toString() ?? '';
      final project = await WritingProjectStore.instance.getById(projectId);
      if (project != null && project.rootViewId.isNotEmpty) {
        WritingProjectStore.instance.focusDocument(projectId, targetId);
        final v = await ViewBackendService.getView(project.rootViewId)
            .then((r) => r.fold((v) => v, (_) => null));
        if (v != null && context.mounted) {
          if (UniversalPlatform.isMobile) {
            await context.pushView(v);
          } else {
            getIt<TabsBloc>().add(TabsEvent.openTab(plugin: v.plugin(), view: v));
          }
        }
      }
      return;
    }

    if (targetType == NotelyCardTargetType.url) {
      final uri = Uri.tryParse(targetId);
      if (uri != null) await afLaunchUri(uri);
      return;
    }

    if (targetType == NotelyCardTargetType.file) {
      await OpenFilex.open(targetId);
    }
  }

  Future<void> _showMobileActionSheet(
    BuildContext context,
    EditorState editorState,
    NotelyCardTargetType targetType,
    bool canConvertToMention,
  ) async {
    final targetId =
        widget.node.attributes[NotelyCardBlockKeys.targetId]?.toString() ?? '';
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit card / Link target'),
              onTap: () async {
                Navigator.pop(ctx);
                await showCardConfigDialog(context, editorState, widget.node);
              },
            ),
            if (canConvertToMention)
              ListTile(
                leading: const Icon(Icons.alternate_email_rounded),
                title: const Text('Convert to inline page link'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _convertToMention(editorState, widget.node, targetId);
                },
              ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(ctx).colorScheme.error,
              ),
              title: Text(
                'Delete card',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                await _deleteCard(editorState, widget.node);
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _deleteCard(EditorState editorState, Node node) async {
  final txn = editorState.transaction..deleteNode(node);
  await editorState.apply(txn);
}

Future<void> _convertToMention(
  EditorState editorState,
  Node node,
  String viewId,
) async {
  final txn = editorState.transaction
    ..insertNode(node.path, pageMentionNode(viewId))
    ..deleteNode(node);
  await editorState.apply(txn);
}

/// Interactive Card editor + searchable Link-to picker across workspace pages,
/// databases, whiteboards, writing-project docs, web URLs, and local files.
Future<void> showCardConfigDialog(
  BuildContext context,
  EditorState editorState,
  Node cardNode,
) async {
  final attrs = Map<String, dynamic>.from(cardNode.attributes);
  final titleCtrl = TextEditingController(
    text: attrs[NotelyCardBlockKeys.title]?.toString() ?? '',
  );
  final descCtrl = TextEditingController(
    text: attrs[NotelyCardBlockKeys.description]?.toString() ?? '',
  );
  final iconCtrl = TextEditingController(
    text: attrs[NotelyCardBlockKeys.icon]?.toString() ?? '',
  );
  final urlCtrl = TextEditingController();
  var targetType = NotelyCardTargetType.fromId(
    attrs[NotelyCardBlockKeys.targetType]?.toString(),
  );
  var targetId = attrs[NotelyCardBlockKeys.targetId]?.toString() ?? '';
  var targetProjectId =
      attrs[NotelyCardBlockKeys.targetProjectId]?.toString() ?? '';
  var iconImagePath =
      attrs[NotelyCardBlockKeys.iconImagePath]?.toString() ?? '';
  var coverImage = attrs[NotelyCardBlockKeys.coverImage]?.toString() ?? '';
  var embedMode = NotelyCardEmbedMode.fromKey(
    attrs[NotelyCardBlockKeys.embedMode]?.toString(),
  );
  final embedConfigCtrl = TextEditingController(
    text: attrs[NotelyCardBlockKeys.embedConfig]?.toString() ?? '',
  );
  if (targetType == NotelyCardTargetType.url) {
    urlCtrl.text = targetId;
  }

  List<ViewPB> allViews = const [];
  try {
    allViews = await ViewBackendService.getAllViews()
        .then((r) => r.fold((s) => s.items, (_) => <ViewPB>[]));
  } catch (_) {}
  final projectsMap = await WritingProjectStore.instance.loadAll();
  final counters = await ProductivityStore.instance.loadCounters();
  final writingDocs = <({String projectId, String projectTitle, String docId, String docTitle})>[];
  for (final p in projectsMap.values) {
    for (final d in p.activeDocuments) {
      writingDocs.add((
        projectId: p.id,
        projectTitle: p.title,
        docId: d.id,
        docTitle: d.name,
      ),);
    }
  }

  if (!context.mounted) return;
  final searchCtrl = TextEditingController();

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final q = searchCtrl.text.trim().toLowerCase();
        final filteredViews = allViews
            .where((v) => q.isEmpty || v.name.toLowerCase().contains(q))
            .take(25)
            .toList();
        final filteredDocs = writingDocs
            .where(
              (d) =>
                  q.isEmpty ||
                  d.docTitle.toLowerCase().contains(q) ||
                  d.projectTitle.toLowerCase().contains(q),
            )
            .take(15)
            .toList();

        return AlertDialog(
          title: const Text('Configure Card'),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: TextField(
                          controller: iconCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Icon/Emoji',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: titleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Card Title',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<NotelyCardEmbedMode>(
                    value: embedMode,
                    decoration: const InputDecoration(
                      labelText: 'Embedded card content',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: NotelyCardEmbedMode.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => embedMode = v);
                    },
                  ),
                  if (embedMode == NotelyCardEmbedMode.counter &&
                      counters.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: counters.any((c) => c.id == targetId)
                          ? targetId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'Select counter',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: counters
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text('${c.label} (${c.value})'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setLocal(() => targetId = v);
                      },
                    ),
                  ],
                  if (embedMode == NotelyCardEmbedMode.todoList ||
                      embedMode == NotelyCardEmbedMode.button) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: embedConfigCtrl,
                      decoration: InputDecoration(
                        labelText: embedMode == NotelyCardEmbedMode.todoList
                            ? 'List group filter (blank = all tasks)'
                            : 'Button action label / URL',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.image_outlined, size: 15),
                        label: Text(
                          iconImagePath.isEmpty
                              ? 'Icon image'
                              : 'Change icon image',
                        ),
                        onPressed: () async {
                          final picked = await getIt<FilePickerService>()
                              .pickFiles(type: FileType.image);
                          final path = picked?.files.firstOrNull?.path;
                          if (path != null) {
                            setLocal(() => iconImagePath = path);
                          }
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.panorama_outlined, size: 15),
                        label: Text(
                          coverImage.isEmpty ? 'Add cover' : 'Change cover',
                        ),
                        onPressed: () async {
                          final picked = await getIt<FilePickerService>()
                              .pickFiles(type: FileType.image);
                          final path = picked?.files.firstOrNull?.path;
                          if (path != null) {
                            setLocal(() => coverImage = path);
                          }
                        },
                      ),
                      if (coverImage.isNotEmpty)
                        TextButton(
                          onPressed: () => setLocal(() => coverImage = ''),
                          child: const Text('Remove cover'),
                        ),
                    ],
                  ),
                  const Divider(height: 20),
                  Text(
                    'Link to (${targetType.badgeLabel})',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Search pages, databases, whiteboards, docs...',
                      prefixIcon: Icon(Icons.search, size: 16),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: urlCtrl,
                          decoration: const InputDecoration(
                            hintText: 'Or paste https:// web URL',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: () {
                          final u = urlCtrl.text.trim();
                          if (u.isEmpty) return;
                          setLocal(() {
                            targetType = NotelyCardTargetType.url;
                            targetId = u;
                            targetProjectId = '';
                            if (titleCtrl.text.trim().isEmpty ||
                                titleCtrl.text == 'Untitled Card') {
                              titleCtrl.text = Uri.tryParse(u)?.host ?? u;
                            }
                          });
                        },
                        child: const Text('Use URL'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: () async {
                          final picked =
                              await getIt<FilePickerService>().pickFiles();
                          final f = picked?.files.firstOrNull;
                          if (f?.path != null) {
                            setLocal(() {
                              targetType = NotelyCardTargetType.file;
                              targetId = f!.path!;
                              targetProjectId = '';
                              if (titleCtrl.text.trim().isEmpty ||
                                  titleCtrl.text == 'Untitled Card') {
                                titleCtrl.text = f.name;
                              }
                            });
                          }
                        },
                        child: const Text('Pick File'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 190),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final v in filteredViews)
                          ListTile(
                            dense: true,
                            selected: targetId == v.id,
                            leading: Icon(
                              v.layout == ViewLayoutPB.Document
                                  ? Icons.description_outlined
                                  : Icons.table_chart_outlined,
                              size: 17,
                            ),
                            title: Text(
                              v.name.isEmpty ? 'Untitled' : v.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              v.layout == ViewLayoutPB.Document
                                  ? 'Page'
                                  : 'Database / View',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () => setLocal(() {
                              targetType = NotelyCardTargetType.fromView(v);
                              targetId = v.id;
                              targetProjectId = '';
                              titleCtrl.text = v.nameOrDefault;
                              if (v.icon.value.isNotEmpty) {
                                final editable =
                                    NotelyViewIconHelper.editableIconString(
                                  v.icon.value,
                                );
                                iconCtrl.text = editable;
                              }
                            }),
                          ),
                        for (final wd in filteredDocs)
                          ListTile(
                            dense: true,
                            selected: targetId == wd.docId,
                            leading: const Icon(
                              Icons.menu_book_outlined,
                              size: 17,
                            ),
                            title: Text(
                              wd.docTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              'Writing · ${wd.projectTitle}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () => setLocal(() {
                              targetType = NotelyCardTargetType.writingDoc;
                              targetId = wd.docId;
                              targetProjectId = wd.projectId;
                              titleCtrl.text = wd.docTitle;
                            }),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final nextAttrs = <String, dynamic>{
                  NotelyCardBlockKeys.title: titleCtrl.text.trim().isEmpty
                      ? 'Untitled Card'
                      : titleCtrl.text.trim(),
                  if (descCtrl.text.trim().isNotEmpty)
                    NotelyCardBlockKeys.description: descCtrl.text.trim(),
                  if (iconCtrl.text.trim().isNotEmpty)
                    NotelyCardBlockKeys.icon: iconCtrl.text.trim(),
                  if (iconImagePath.isNotEmpty)
                    NotelyCardBlockKeys.iconImagePath: iconImagePath,
                  if (coverImage.isNotEmpty)
                    NotelyCardBlockKeys.coverImage: coverImage,
                  NotelyCardBlockKeys.targetType: targetType.name,
                  if (targetId.isNotEmpty)
                    NotelyCardBlockKeys.targetId: targetId,
                  if (targetProjectId.isNotEmpty)
                    NotelyCardBlockKeys.targetProjectId: targetProjectId,
                  NotelyCardBlockKeys.embedMode: embedMode.key,
                  NotelyCardBlockKeys.embedConfig: embedConfigCtrl.text.trim(),
                };
                final txn = editorState.transaction
                  ..updateNode(cardNode, nextAttrs);
                await editorState.apply(txn);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );

  titleCtrl.dispose();
  descCtrl.dispose();
  iconCtrl.dispose();
  urlCtrl.dispose();
  searchCtrl.dispose();
  embedConfigCtrl.dispose();
}

class NotelyCardGroupBlockComponentBuilder extends BlockComponentBuilder {
  NotelyCardGroupBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return NotelyCardGroupBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class NotelyCardGroupBlockWidget extends BlockComponentStatefulWidget {
  const NotelyCardGroupBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<NotelyCardGroupBlockWidget> createState() =>
      _NotelyCardGroupBlockWidgetState();
}

class _NotelyCardGroupBlockWidgetState
    extends State<NotelyCardGroupBlockWidget> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final editorState = context.read<EditorState>();
    final theme = Theme.of(context);
    final configuredCols =
        ((widget.node.attributes[NotelyCardGroupBlockKeys.columns] as num?)
                    ?.toInt() ??
                2)
            .clamp(2, 4);

    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedOpacity(
              opacity: (_hovered || UniversalPlatform.isMobile) ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 140),
              child: Row(
                children: [
                  Text(
                    'Card Grid',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  for (final count in [2, 3, 4])
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(28, 24),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: () {
                        final txn = editorState.transaction
                          ..updateNode(widget.node, {
                            ...widget.node.attributes,
                            NotelyCardGroupBlockKeys.columns: count,
                          });
                        editorState.apply(txn);
                      },
                      child: Text(
                        '${count}x',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: configuredCols == count
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  IconButton(
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Add card to grid',
                    onPressed: () {
                      final path = [
                        ...widget.node.path,
                        widget.node.children.length,
                      ];
                      final txn = editorState.transaction
                        ..insertNode(
                          path,
                          notelyCardNode(
                            title: 'Card ${widget.node.children.length + 1}',
                          ),
                        );
                      editorState.apply(txn);
                    },
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 320.0;
                final effectiveCols = maxW < 420
                    ? 1
                    : maxW < 680
                        ? configuredCols.clamp(2, 2)
                        : configuredCols;
                const gap = 10.0;
                final rawItemW =
                    (maxW - gap * (effectiveCols - 1)) / effectiveCols;
                final minCardW = math.min(140.0, maxW);
                final itemWidth = rawItemW.clamp(minCardW, maxW);

                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: widget.node.children.map((cardChild) {
                    return SizedBox(
                      width: itemWidth,
                      child: editorState.renderer.build(context, cardChild),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}

class _CardLiveEmbedSection extends StatelessWidget {
  const _CardLiveEmbedSection({
    required this.mode,
    required this.targetId,
    required this.embedConfig,
    required this.resolvedTarget,
  });

  final NotelyCardEmbedMode mode;
  final String targetId;
  final String embedConfig;
  final ResolvedCardTarget resolvedTarget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.45)),
      ),
      child: switch (mode) {
        NotelyCardEmbedMode.pageProperties => _buildPageProperties(theme),
        NotelyCardEmbedMode.databaseView => _buildDatabasePreview(theme),
        NotelyCardEmbedMode.counter => _buildLiveCounter(theme),
        NotelyCardEmbedMode.todoList => _buildLiveTodos(theme),
        NotelyCardEmbedMode.button => _buildInlineButton(theme),
        NotelyCardEmbedMode.none => const SizedBox.shrink(),
      },
    );
  }

  Widget _buildPageProperties(ThemeData theme) {
    final view = resolvedTarget.view;
    final layoutLabel = view == null
        ? 'Offline reference'
        : (view.layout == ViewLayoutPB.Document ? 'Document' : view.layout.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Type: $layoutLabel',
          style: TextStyle(fontSize: 11.5, color: theme.hintColor),
        ),
        if (view != null)
          Text(
            'Created: ${DateTime.fromMillisecondsSinceEpoch(view.createTime.toInt() * 1000).toLocal().toString().split(' ').first}${view.isFavorite ? ' · Favorite' : ''}',
            style: TextStyle(fontSize: 11, color: theme.hintColor),
          ),
      ],
    );
  }

  Widget _buildDatabasePreview(ThemeData theme) {
    if (targetId.isEmpty) {
      return Text(
        'Link a database to preview rows.',
        style: TextStyle(fontSize: 11.5, color: theme.hintColor),
      );
    }
    return FutureBuilder<({int rowCount, List<String> preview})>(
      future: _loadDatabaseSummary(),
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) {
          return Text(
            'Loading database preview...',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${data.rowCount} row${data.rowCount == 1 ? '' : 's'}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: theme.hintColor,
              ),
            ),
            for (final title in data.preview)
              Text(
                '• $title',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
          ],
        );
      },
    );
  }

  Future<({int rowCount, List<String> preview})> _loadDatabaseSummary() async {
    try {
      final fields = await FieldBackendService.getFields(viewId: targetId)
          .fold<List<FieldPB>>((f) => f, (_) => const []);
      final primary = fields.where((f) => f.isPrimary).firstOrNull;
      final db = await DatabaseEventGetDatabase(
        DatabaseViewIdPB()..value = targetId,
      ).send().fold<DatabasePB?>((d) => d, (_) => null);
      if (db == null) return (rowCount: 0, preview: const <String>[]);
      final preview = <String>[];
      for (final row in db.rows.take(3)) {
        if (primary == null) {
          preview.add(row.id);
        } else {
          final cell = await CellBackendService.getCell(
            viewId: targetId,
            cellContext: CellContext(fieldId: primary.id, rowId: row.id),
          ).fold<CellPB?>((c) => c, (_) => null);
          final text = cell == null
              ? 'Untitled'
              : utf8.decode(cell.data, allowMalformed: true);
          preview.add(text.isEmpty ? 'Untitled' : text);
        }
      }
      return (rowCount: db.rows.length, preview: preview);
    } catch (_) {
      return (rowCount: 0, preview: const <String>[]);
    }
  }

  Widget _buildLiveCounter(ThemeData theme) {
    return ValueListenableBuilder<List<NotelyCounterItem>>(
      valueListenable: ProductivityStore.instance.countersNotifier,
      builder: (context, list, _) {
        final counter = list.where((c) => c.id == targetId).firstOrNull ??
            list.firstOrNull;
        if (counter == null) {
          return Text(
            'No counter linked yet.',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          );
        }
        return Row(
          children: [
            Expanded(
              child: Text(
                '${counter.label}: ${counter.value}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Decrement card counter',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove_rounded, size: 17),
              onPressed: () => ProductivityStore.instance.incrementCounter(
                counter.id,
                deltaOverride: -counter.step,
              ),
            ),
            IconButton(
              tooltip: 'Increment card counter',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_rounded, size: 17),
              onPressed: () => ProductivityStore.instance.incrementCounter(
                counter.id,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLiveTodos(ThemeData theme) {
    return ValueListenableBuilder<List<GlobalTaskItem>>(
      valueListenable: ProductivityStore.instance.tasksNotifier,
      builder: (context, tasks, _) {
        final filter = embedConfig.trim().toLowerCase();
        final shown = tasks
            .where(
              (t) =>
                  filter.isEmpty || t.listGroup.toLowerCase() == filter,
            )
            .take(4)
            .toList();
        if (shown.isEmpty) {
          return Text(
            filter.isEmpty ? 'No tasks yet.' : 'No tasks in "$embedConfig".',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final task in shown)
              InkWell(
                onTap: () => ProductivityStore.instance.updateQuickTask(
                  task.copyWith(done: !task.done),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        task.done
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 16,
                        color: task.done
                            ? theme.colorScheme.primary
                            : theme.hintColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          task.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            decoration: task.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildInlineButton(ThemeData theme) {
    final label = embedConfig.trim().isEmpty
        ? (resolvedTarget.title.isEmpty ? 'Run Action' : resolvedTarget.title)
        : embedConfig.trim();
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        onPressed: () {
          if (targetId.startsWith('http')) {
            afLaunchUrlString(targetId);
          } else if (targetId.isNotEmpty) {
            ProductivityStore.instance.incrementCounter(targetId);
          }
        },
        child: Text(label),
      ),
    );
  }
}
