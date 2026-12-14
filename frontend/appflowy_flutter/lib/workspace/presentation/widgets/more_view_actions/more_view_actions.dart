import 'package:appflowy/features/page_access_level/logic/page_access_level_bloc.dart';
import 'package:appflowy/features/share_tab/data/models/share_access_level.dart';
import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy/plugins/security/security_widgets.dart';
import 'package:appflowy/workspace/application/settings/appearance/appearance_cubit.dart';
import 'package:appflowy/workspace/application/sidebar/space/space_bloc.dart';
import 'package:appflowy/workspace/application/view/view_bloc.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view_info/view_info_bloc.dart';
import 'package:appflowy/workspace/presentation/home/menu/view/view_action_type.dart';
import 'package:appflowy/workspace/presentation/templates/template_gallery_dialog.dart';
import 'package:appflowy/workspace/presentation/widgets/more_view_actions/widgets/common_view_action.dart';
import 'package:appflowy/workspace/presentation/widgets/more_view_actions/widgets/font_size_action.dart';
import 'package:appflowy/workspace/presentation/widgets/more_view_actions/widgets/lock_page_action.dart';
import 'package:appflowy/workspace/presentation/widgets/more_view_actions/widgets/page_appearance_actions.dart';
import 'package:appflowy/workspace/presentation/widgets/more_view_actions/widgets/view_meta_info.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flowy_infra_ui/style_widget/hover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class MoreViewActions extends StatefulWidget {
  const MoreViewActions({
    super.key,
    required this.view,
    this.customActions = const [],
  });

  /// The view to show the actions for.
  ///
  final ViewPB view;

  /// Custom actions to show in the popover, will be laid out at the top.
  ///
  final List<Widget> customActions;

  @override
  State<MoreViewActions> createState() => _MoreViewActionsState();
}

class _MoreViewActionsState extends State<MoreViewActions> {
  final popoverMutex = PopoverMutex();

  @override
  void dispose() {
    popoverMutex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ViewInfoBloc, ViewInfoState>(
      builder: (context, state) {
        return AppFlowyPopover(
          mutex: popoverMutex,
          constraints: const BoxConstraints(maxWidth: 245),
          direction: PopoverDirection.bottomWithRightAligned,
          offset: const Offset(0, 12),
          popupBuilder: (_) => _buildPopup(state),
          child: const _ThreeDots(),
        );
      },
    );
  }

  Widget _buildPopup(ViewInfoState viewInfoState) {
    final userWorkspaceBloc = context.read<UserWorkspaceBloc>();
    final userProfile = userWorkspaceBloc.state.userProfile;
    final workspaceId =
        userWorkspaceBloc.state.currentWorkspace?.workspaceId ?? '';

    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => ViewBloc(view: widget.view)
            ..add(
              const ViewEvent.initial(),
            ),
        ),
        BlocProvider(
          create: (context) => SpaceBloc(
            userProfile: userProfile,
            workspaceId: workspaceId,
          )..add(
              const SpaceEvent.initial(openFirstPage: false),
            ),
        ),
        BlocProvider.value(
          value: context.read<PageAccessLevelBloc>(),
        ),
      ],
      child: BlocBuilder<ViewBloc, ViewState>(
        builder: (context, viewState) {
          return BlocBuilder<SpaceBloc, SpaceState>(
            builder: (context, state) {
              if (state.spaces.isEmpty &&
                  userProfile.workspaceType == WorkspaceTypePB.ServerW) {
                return const SizedBox.shrink();
              }

              final actions = _buildActions(
                context,
                viewInfoState,
              );
              return ListView.builder(
                key: ValueKey(state.spaces.hashCode),
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: actions.length,
                physics: StyledScrollPhysics(),
                itemBuilder: (_, index) => actions[index],
              );
            },
          );
        },
      ),
    );
  }

  List<Widget> _buildActions(BuildContext context, ViewInfoState state) {
    final pageAccessLevelBloc = context.watch<PageAccessLevelBloc>();
    final pageAccessLevelState = pageAccessLevelBloc.state;
    final view = pageAccessLevelState.view;

    final appearanceSettings = context.watch<AppearanceSettingsCubit>().state;
    final dateFormat = appearanceSettings.dateFormat;
    final timeFormat = appearanceSettings.timeFormat;

    final viewMoreActionTypes = switch (pageAccessLevelState.accessLevel) {
      ShareAccessLevel.readOnly => [],
      _ => [
          if (widget.view.layout != ViewLayoutPB.Chat)
            ViewMoreActionType.duplicate,
          ViewMoreActionType.moveTo,
          ViewMoreActionType.delete,
          ViewMoreActionType.divider,
        ],
    };

    final actions = [
      ...widget.customActions,
      if (widget.view.isDocument) ...[
        PageAppearanceActions(viewId: view.id),
        const FontSizeAction(),
        ViewAction(
          type: ViewMoreActionType.divider,
          view: view,
          mutex: popoverMutex,
        ),
      ],
      if ((widget.view.isDocument || widget.view.isDatabase) &&
          !pageAccessLevelState.isReadOnly) ...[
        LockPageAction(
          view: view,
        ),
        Container(
          height: 34,
          padding: const EdgeInsets.symmetric(vertical: 2.0),
          child: FlowyIconTextButton(
            margin: const EdgeInsets.symmetric(horizontal: 6),
            onTap: () {
              PopoverContainer.of(context).close();
              if (SecurityVaultService.instance.isViewLocked(view.id)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Unlock encrypted page before exporting as template.',
                    ),
                  ),
                );
                return;
              }
              showSaveAsTemplateDialog(context, view: view);
            },
            leftIconBuilder: (_) => Icon(
              Icons.bookmark_add_outlined,
              size: 16,
              color: Theme.of(context).iconTheme.color,
            ),
            iconPadding: 10.0,
            textBuilder: (_) => const FlowyText(
              'Save as template...',
              figmaLineHeight: 18.0,
            ),
          ),
        ),
        if (widget.view.isDocument)
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(vertical: 2.0),
            child: FlowyIconTextButton(
              margin: const EdgeInsets.symmetric(horizontal: 6),
              onTap: () {
                PopoverContainer.of(context).close();
                showPageEncryptionDialog(context, view: view);
              },
              leftIconBuilder: (_) => Icon(
                SecurityVaultService.instance.isViewLocked(view.id)
                    ? Icons.lock_open_rounded
                    : Icons.enhanced_encryption_outlined,
                size: 16,
                color: Theme.of(context).iconTheme.color,
              ),
              iconPadding: 10.0,
              textBuilder: (_) => FlowyText(
                SecurityVaultService.instance.isViewLocked(view.id)
                    ? 'Unlock encrypted page...'
                    : 'Encrypt & lock page...',
                figmaLineHeight: 18.0,
              ),
            ),
          ),
        ViewAction(
          type: ViewMoreActionType.divider,
          view: view,
          mutex: popoverMutex,
        ),
      ],
      ...viewMoreActionTypes.map(
        (type) => ViewAction(
          type: type,
          view: view,
          mutex: popoverMutex,
        ),
      ),
      if (state.documentCounters != null || state.createdAt != null) ...[
        ViewMetaInfo(
          dateFormat: dateFormat,
          timeFormat: timeFormat,
          documentCounters: state.documentCounters,
          titleCounters: state.titleCounters,
          createdAt: state.createdAt,
        ),
        const VSpace(4.0),
      ],
    ];
    return actions;
  }
}

class _ThreeDots extends StatelessWidget {
  const _ThreeDots();

  @override
  Widget build(BuildContext context) {
    return FlowyTooltip(
      message: LocaleKeys.moreAction_moreOptions.tr(),
      child: FlowyHover(
        style: HoverStyle(
          foregroundColorOnHover: Theme.of(context).colorScheme.onPrimary,
        ),
        builder: (context, isHovering) => Padding(
          padding: const EdgeInsets.all(6),
          child: FlowySvg(
            FlowySvgs.three_dots_s,
            size: const Size.square(18),
            color: isHovering
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).iconTheme.color,
          ),
        ),
      ),
    );
  }
}
