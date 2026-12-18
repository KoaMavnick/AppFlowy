import 'dart:async';

import 'package:appflowy/features/workspace/logic/workspace_bloc.dart';
import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/document/application/document_appearance_cubit.dart';
import 'package:appflowy/plugins/document/presentation/editor_style.dart';
import 'package:appflowy/shared/af_role_pb_extension.dart';
import 'package:appflowy/shared/google_fonts_extension.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/util/font_family_extension.dart';
import 'package:appflowy/workspace/application/appearance_defaults.dart';
import 'package:appflowy/workspace/application/settings/appearance/appearance_cubit.dart';
import 'package:appflowy/workspace/application/settings/appearance/base_appearance.dart';
import 'package:appflowy/workspace/application/settings/appearance/custom_font_service.dart';
import 'package:appflowy/workspace/application/settings/appearance/custom_theme_service.dart';
import 'package:appflowy/workspace/application/settings/date_time/date_format_ext.dart';
import 'package:appflowy/workspace/application/settings/date_time/time_format_ext.dart';
import 'package:appflowy/workspace/application/settings/startup_page_service.dart';
import 'package:appflowy/workspace/application/settings/workspace/workspace_settings_bloc.dart';
import 'package:appflowy/workspace/application/sidebar/sidebar_customization_service.dart';
import 'package:flowy_infra/file_picker/file_picker_service.dart';
import 'package:appflowy/workspace/application/view/view_ext.dart';
import 'package:appflowy/workspace/application/view/view_service.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pb.dart'
    show ViewPB;
import 'package:appflowy/workspace/presentation/home/menu/sidebar/space/shared_widget.dart';
import 'package:appflowy/workspace/presentation/home/menu/sidebar/workspace/_sidebar_workspace_icon.dart';
import 'package:appflowy/workspace/presentation/home/toast.dart';
import 'package:appflowy/workspace/presentation/settings/shared/af_dropdown_menu_entry.dart';
import 'package:appflowy/workspace/presentation/settings/shared/document_color_setting_button.dart';
import 'package:appflowy/workspace/presentation/settings/shared/setting_action.dart';
import 'package:appflowy/workspace/presentation/settings/shared/setting_list_tile.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_body.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_category_spacer.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_dashed_divider.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_dropdown.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_input_field.dart';
import 'package:appflowy/workspace/presentation/settings/shared/settings_radio_select.dart';
import 'package:appflowy/workspace/presentation/settings/shared/single_setting_action.dart';
import 'package:appflowy/workspace/presentation/settings/widgets/custom_theme_editor_dialog.dart';
import 'package:appflowy/workspace/presentation/settings/widgets/theme_upload/theme_upload_view.dart';
import 'package:appflowy/workspace/presentation/widgets/dialogs.dart';
import 'package:appflowy/workspace/presentation/widgets/toggle/toggle.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra/language.dart';
import 'package:flowy_infra/plugins/bloc/dynamic_plugin_bloc.dart';
import 'package:flowy_infra/plugins/bloc/dynamic_plugin_event.dart';
import 'package:flowy_infra/plugins/bloc/dynamic_plugin_state.dart';
import 'package:flowy_infra/size.dart';
import 'package:flowy_infra/theme.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flowy_infra_ui/style_widget/hover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

class SettingsWorkspaceView extends StatelessWidget {
  const SettingsWorkspaceView({
    super.key,
    required this.userProfile,
    this.currentWorkspaceMemberRole,
  });

  final UserProfilePB userProfile;
  final AFRolePB? currentWorkspaceMemberRole;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<WorkspaceSettingsBloc>(
      create: (context) => WorkspaceSettingsBloc()
        ..add(WorkspaceSettingsEvent.initial(userProfile: userProfile)),
      child: BlocConsumer<WorkspaceSettingsBloc, WorkspaceSettingsState>(
        listener: (context, state) {
          if (state.deleteWorkspace) {
            context.read<UserWorkspaceBloc>().add(
                  UserWorkspaceEvent.deleteWorkspace(
                    workspaceId: state.workspace!.workspaceId,
                  ),
                );
            Navigator.of(context).pop();
          }
          if (state.leaveWorkspace) {
            context.read<UserWorkspaceBloc>().add(
                  UserWorkspaceEvent.leaveWorkspace(
                    workspaceId: state.workspace!.workspaceId,
                  ),
                );
            Navigator.of(context).pop();
          }
        },
        builder: (context, state) {
          return SettingsBody(
            title: LocaleKeys.settings_workspacePage_title.tr(),
            description: LocaleKeys.settings_workspacePage_description.tr(),
            autoSeparate: false,
            children: [
              // We don't allow changing workspace name/icon for local/offline
              if (userProfile.workspaceType != WorkspaceTypePB.LocalW) ...[
                SettingsCategory(
                  title: LocaleKeys.settings_workspacePage_workspaceName_title
                      .tr(),
                  children: [
                    _WorkspaceNameSetting(
                      currentWorkspaceMemberRole: currentWorkspaceMemberRole,
                    ),
                  ],
                ),
                const SettingsCategorySpacer(),
                SettingsCategory(
                  title: LocaleKeys.settings_workspacePage_workspaceIcon_title
                      .tr(),
                  description: LocaleKeys
                      .settings_workspacePage_workspaceIcon_description
                      .tr(),
                  children: [
                    _WorkspaceIconSetting(
                      enableEdit: currentWorkspaceMemberRole?.isOwner ?? false,
                      workspace: state.workspace,
                    ),
                  ],
                ),
                const SettingsCategorySpacer(),
              ],
              SettingsCategory(
                title: LocaleKeys.settings_workspacePage_appearance_title.tr(),
                children: const [AppearanceSelector()],
              ),
              const VSpace(16),
              // const SettingsCategorySpacer(),
              SettingsCategory(
                title: LocaleKeys.settings_workspacePage_theme_title.tr(),
                description:
                    LocaleKeys.settings_workspacePage_theme_description.tr(),
                children: const [
                  _ThemeDropdown(),
                  _CuratedAccentSetting(),
                  _FontScaleSetting(),
                  _DocumentCursorColorSetting(),
                  _DocumentSelectionColorSetting(),
                  DocumentPaddingSetting(),
                ],
              ),
              const SettingsCategorySpacer(),
              SettingsCategory(
                title:
                    LocaleKeys.settings_workspacePage_workspaceFont_title.tr(),
                children: [
                  _FontSelectorDropdown(
                    currentFont:
                        context.read<AppearanceSettingsCubit>().state.font,
                  ),
                  const VSpace(10),
                  const _CustomFontAndPageFontSetting(),
                  SettingsDashedDivider(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  SettingsCategory(
                    title: LocaleKeys.settings_workspacePage_textDirection_title
                        .tr(),
                    children: const [
                      TextDirectionSelect(),
                      EnableRTLItemsSwitcher(),
                    ],
                  ),
                ],
              ),
              const VSpace(16),
              SettingsCategory(
                title: LocaleKeys.settings_workspacePage_layoutDirection_title
                    .tr(),
                children: const [_LayoutDirectionSelect()],
              ),
              const SettingsCategorySpacer(),

              SettingsCategory(
                title: LocaleKeys.settings_workspacePage_dateTime_title.tr(),
                children: [
                  const _DateTimeFormatLabel(),
                  const _TimeFormatSwitcher(),
                  SettingsDashedDivider(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const _DateFormatDropdown(),
                ],
              ),
              const SettingsCategorySpacer(),

              SettingsCategory(
                title: LocaleKeys.settings_workspacePage_language_title.tr(),
                children: const [LanguageDropdown()],
              ),
              const SettingsCategorySpacer(),

              const SettingsCategory(
                title: 'Startup Page',
                description:
                    'Choose which page Notely opens automatically when launching.',
                children: [_StartupPageSetting()],
              ),
              const SettingsCategorySpacer(),

              const SettingsCategory(
                title: 'Sidebar Customization',
                description:
                    'Toggle, reorder, and style sidebar sections (Favorites, Recent, Projects, Wikis, Trash).',
                children: [_SidebarCustomizationSetting()],
              ),
              const SettingsCategorySpacer(),

              if (userProfile.workspaceType != WorkspaceTypePB.LocalW) ...[
                SingleSettingAction(
                  label: LocaleKeys.settings_workspacePage_manageWorkspace_title
                      .tr(),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  onPressed: () => showConfirmDialog(
                    context: context,
                    title: currentWorkspaceMemberRole?.isOwner ?? false
                        ? LocaleKeys
                            .settings_workspacePage_deleteWorkspacePrompt_title
                            .tr()
                        : LocaleKeys
                            .settings_workspacePage_leaveWorkspacePrompt_title
                            .tr(),
                    description: currentWorkspaceMemberRole?.isOwner ?? false
                        ? LocaleKeys
                            .settings_workspacePage_deleteWorkspacePrompt_content
                            .tr()
                        : LocaleKeys
                            .settings_workspacePage_leaveWorkspacePrompt_content
                            .tr(),
                    style: ConfirmPopupStyle.cancelAndOk,
                    onConfirm: (_) => context.read<WorkspaceSettingsBloc>().add(
                          currentWorkspaceMemberRole?.isOwner ?? false
                              ? const WorkspaceSettingsEvent.deleteWorkspace()
                              : const WorkspaceSettingsEvent.leaveWorkspace(),
                        ),
                  ),
                  buttonType: SingleSettingsButtonType.danger,
                  buttonLabel: currentWorkspaceMemberRole?.isOwner ?? false
                      ? LocaleKeys
                          .settings_workspacePage_manageWorkspace_deleteWorkspace
                          .tr()
                      : LocaleKeys
                          .settings_workspacePage_manageWorkspace_leaveWorkspace
                          .tr(),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _WorkspaceNameSetting extends StatefulWidget {
  const _WorkspaceNameSetting({
    this.currentWorkspaceMemberRole,
  });

  final AFRolePB? currentWorkspaceMemberRole;

  @override
  State<_WorkspaceNameSetting> createState() => _WorkspaceNameSettingState();
}

class _WorkspaceNameSettingState extends State<_WorkspaceNameSetting> {
  final TextEditingController workspaceNameController = TextEditingController();
  final focusNode = FocusNode();

  Timer? debounce;
  bool isSaving = false;

  @override
  void dispose() {
    focusNode.dispose();
    workspaceNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<WorkspaceSettingsBloc, WorkspaceSettingsState>(
      listener: (_, state) {
        if (isSaving) {
          return;
        }

        final newName = state.workspace?.name;
        if (newName != null && newName != workspaceNameController.text) {
          workspaceNameController.text = newName;
        }
      },
      builder: (_, state) {
        if (widget.currentWorkspaceMemberRole == null ||
            !widget.currentWorkspaceMemberRole!.isOwner) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: FlowyText.regular(
              workspaceNameController.text,
              fontSize: 14,
            ),
          );
        }

        return Flexible(
          child: SettingsInputField(
            textController: workspaceNameController,
            value: workspaceNameController.text,
            focusNode: focusNode,
            onSave: (_) =>
                _saveWorkspaceName(name: workspaceNameController.text),
            onChanged: _debounceSaveName,
            hideActions: true,
          ),
        );
      },
    );
  }

  void _debounceSaveName(String name) {
    isSaving = true;

    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 300),
      () {
        _saveWorkspaceName(name: name);
        isSaving = false;
      },
    );
  }

  void _saveWorkspaceName({required String name}) {
    if (name.isNotEmpty) {
      context
          .read<WorkspaceSettingsBloc>()
          .add(WorkspaceSettingsEvent.updateWorkspaceName(name));
    }
  }
}

@visibleForTesting
class LanguageDropdown extends StatelessWidget {
  const LanguageDropdown({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppearanceSettingsCubit, AppearanceSettingsState>(
      builder: (context, state) {
        return SettingsDropdown<Locale>(
          key: const Key('LanguageDropdown'),
          expandWidth: false,
          onChanged: (locale) => context
              .read<AppearanceSettingsCubit>()
              .setLocale(context, locale),
          selectedOption: state.locale,
          options: EasyLocalization.of(context)!
              .supportedLocales
              .map(
                (locale) => buildDropdownMenuEntry<Locale>(
                  context,
                  selectedValue: state.locale,
                  value: locale,
                  label: languageFromLocale(locale),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _WorkspaceIconSetting extends StatelessWidget {
  const _WorkspaceIconSetting({
    required this.enableEdit,
    this.workspace,
  });

  final bool enableEdit;
  final UserWorkspacePB? workspace;

  @override
  Widget build(BuildContext context) {
    if (workspace == null) {
      return const SizedBox(
        height: 64,
        width: 64,
        child: CircularProgressIndicator(),
      );
    }

    Widget child = WorkspaceIcon(
      workspaceIcon: workspace!.icon,
      workspaceName: workspace!.name,
      iconSize: 64.0,
      emojiSize: 24.0,
      fontSize: 24.0,
      figmaLineHeight: 26.0,
      borderRadius: 18.0,
      isEditable: true,
      onSelected: (r) => context
          .read<WorkspaceSettingsBloc>()
          .add(WorkspaceSettingsEvent.updateWorkspaceIcon(r.emoji)),
    );

    if (!enableEdit) {
      child = IgnorePointer(
        child: child,
      );
    }

    return child;
  }
}

@visibleForTesting
class TextDirectionSelect extends StatelessWidget {
  const TextDirectionSelect({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppearanceSettingsCubit, AppearanceSettingsState>(
      builder: (context, state) {
        final selectedItem = state.textDirection;

        return SettingsRadioSelect<AppFlowyTextDirection>(
          onChanged: (item) {
            context
                .read<AppearanceSettingsCubit>()
                .setTextDirection(item.value);
            context
                .read<DocumentAppearanceCubit>()
                .syncDefaultTextDirection(item.value.name);
          },
          items: [
            SettingsRadioItem(
              value: AppFlowyTextDirection.ltr,
              icon: const FlowySvg(FlowySvgs.textdirection_ltr_m),
              label: LocaleKeys.settings_workspacePage_textDirection_leftToRight
                  .tr(),
              isSelected: selectedItem == AppFlowyTextDirection.ltr,
            ),
            SettingsRadioItem(
              value: AppFlowyTextDirection.rtl,
              icon: const FlowySvg(FlowySvgs.textdirection_rtl_m),
              label: LocaleKeys.settings_workspacePage_textDirection_rightToLeft
                  .tr(),
              isSelected: selectedItem == AppFlowyTextDirection.rtl,
            ),
            SettingsRadioItem(
              value: AppFlowyTextDirection.auto,
              icon: const FlowySvg(FlowySvgs.textdirection_auto_m),
              label: LocaleKeys.settings_workspacePage_textDirection_auto.tr(),
              isSelected: selectedItem == AppFlowyTextDirection.auto,
            ),
          ],
        );
      },
    );
  }
}

@visibleForTesting
class EnableRTLItemsSwitcher extends StatelessWidget {
  const EnableRTLItemsSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FlowyText.regular(
            LocaleKeys.settings_workspacePage_textDirection_enableRTLItems.tr(),
            fontSize: 16,
          ),
        ),
        const HSpace(16),
        Toggle(
          value: context
              .watch<AppearanceSettingsCubit>()
              .state
              .enableRtlToolbarItems,
          onChanged: (value) => context
              .read<AppearanceSettingsCubit>()
              .setEnableRTLToolbarItems(value),
        ),
      ],
    );
  }
}

class _LayoutDirectionSelect extends StatelessWidget {
  const _LayoutDirectionSelect();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppearanceSettingsCubit, AppearanceSettingsState>(
      builder: (context, state) {
        return SettingsRadioSelect<LayoutDirection>(
          onChanged: (item) => context
              .read<AppearanceSettingsCubit>()
              .setLayoutDirection(item.value),
          items: [
            SettingsRadioItem(
              value: LayoutDirection.ltrLayout,
              icon: const FlowySvg(FlowySvgs.textdirection_ltr_m),
              label: LocaleKeys
                  .settings_workspacePage_layoutDirection_leftToRight
                  .tr(),
              isSelected: state.layoutDirection == LayoutDirection.ltrLayout,
            ),
            SettingsRadioItem(
              value: LayoutDirection.rtlLayout,
              icon: const FlowySvg(FlowySvgs.textdirection_rtl_m),
              label: LocaleKeys
                  .settings_workspacePage_layoutDirection_rightToLeft
                  .tr(),
              isSelected: state.layoutDirection == LayoutDirection.rtlLayout,
            ),
          ],
        );
      },
    );
  }
}

class _DateFormatDropdown extends StatelessWidget {
  const _DateFormatDropdown();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppearanceSettingsCubit, AppearanceSettingsState>(
      builder: (context, state) {
        return Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FlowyText.regular(
                LocaleKeys.settings_workspacePage_dateTime_dateFormat_label
                    .tr(),
                fontSize: 16,
              ),
              const VSpace(8),
              SettingsDropdown<UserDateFormatPB>(
                key: const Key('DateFormatDropdown'),
                expandWidth: false,
                onChanged: (format) => context
                    .read<AppearanceSettingsCubit>()
                    .setDateFormat(format),
                selectedOption: state.dateFormat,
                options: UserDateFormatPB.values
                    .map(
                      (format) => buildDropdownMenuEntry<UserDateFormatPB>(
                        context,
                        value: format,
                        label: _formatLabel(format),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatLabel(UserDateFormatPB format) => switch (format) {
        UserDateFormatPB.Locally =>
          LocaleKeys.settings_workspacePage_dateTime_dateFormat_local.tr(),
        UserDateFormatPB.US =>
          LocaleKeys.settings_workspacePage_dateTime_dateFormat_us.tr(),
        UserDateFormatPB.ISO =>
          LocaleKeys.settings_workspacePage_dateTime_dateFormat_iso.tr(),
        UserDateFormatPB.Friendly =>
          LocaleKeys.settings_workspacePage_dateTime_dateFormat_friendly.tr(),
        UserDateFormatPB.DayMonthYear =>
          LocaleKeys.settings_workspacePage_dateTime_dateFormat_dmy.tr(),
        _ => "Unknown format",
      };
}

class _DateTimeFormatLabel extends StatelessWidget {
  const _DateTimeFormatLabel();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    return BlocBuilder<AppearanceSettingsCubit, AppearanceSettingsState>(
      builder: (context, state) {
        return FlowyText.regular(
          LocaleKeys.settings_workspacePage_dateTime_example.tr(
            args: [
              state.dateFormat.formatDate(now, false),
              state.timeFormat.formatTime(now),
              now.timeZoneName,
            ],
          ),
          maxLines: 2,
          fontSize: 16,
          color: AFThemeExtension.of(context).secondaryTextColor,
        );
      },
    );
  }
}

class _TimeFormatSwitcher extends StatelessWidget {
  const _TimeFormatSwitcher();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FlowyText.regular(
            LocaleKeys.settings_workspacePage_dateTime_24HourTime.tr(),
            fontSize: 16,
          ),
        ),
        const HSpace(16),
        Toggle(
          value: context.watch<AppearanceSettingsCubit>().state.timeFormat ==
              UserTimeFormatPB.TwentyFourHour,
          onChanged: (value) =>
              context.read<AppearanceSettingsCubit>().setTimeFormat(
                    value
                        ? UserTimeFormatPB.TwentyFourHour
                        : UserTimeFormatPB.TwelveHour,
                  ),
        ),
      ],
    );
  }
}

class _ThemeDropdown extends StatelessWidget {
  const _ThemeDropdown();

  @override
  Widget build(BuildContext context) {
    return BlocProvider<DynamicPluginBloc>(
      create: (context) => DynamicPluginBloc()..add(DynamicPluginEvent.load()),
      child: BlocBuilder<DynamicPluginBloc, DynamicPluginState>(
        buildWhen: (_, current) => current is Ready,
        builder: (context, state) {
          final appearance = context.watch<AppearanceSettingsCubit>().state;
          final isLightMode = Theme.of(context).brightness == Brightness.light;

          final customThemes = state.whenOrNull(
            ready: (ps) => ps.map((p) => p.theme).whereType<AppTheme>(),
          );

          return FutureBuilder<List<CustomThemeDefinition>>(
            future: CustomThemeService.instance.loadCustomThemes(),
            builder: (context, snapshot) {
              final userThemes = snapshot.data ?? const <CustomThemeDefinition>[];
              final allOfflineCustom = [
                ...CustomThemeService.curatedPresets,
                ...userThemes,
              ];

              return SettingsDropdown<String>(
                key: const Key('ThemeSelectorDropdown'),
                actions: [
                  SettingAction(
                    tooltip: 'Create or customize theme',
                    icon: const Icon(Icons.palette_outlined, size: 19),
                    onPressed: () {
                      final activeDef = allOfflineCustom
                          .where(
                            (d) => d.name == appearance.appTheme.themeName,
                          )
                          .firstOrNull;
                      showCustomThemeEditorDialog(
                        context,
                        initial: activeDef,
                      );
                    },
                  ),
                  SettingAction(
                    tooltip: LocaleKeys
                        .settings_workspacePage_theme_uploadCustomThemeTooltip
                        .tr(),
                    icon: const FlowySvg(FlowySvgs.folder_m, size: Size.square(20)),
                    onPressed: () => Dialogs.show(
                      context,
                      child: BlocProvider<DynamicPluginBloc>.value(
                        value: context.read<DynamicPluginBloc>(),
                        child: const FlowyDialog(
                          constraints: BoxConstraints(maxHeight: 300),
                          child: ThemeUploadWidget(),
                        ),
                      ),
                    ).then((val) {
                      if (val != null && context.mounted) {
                        showSnackBarMessage(
                          context,
                          LocaleKeys
                              .settings_appearance_themeUpload_uploadSuccess
                              .tr(),
                        );
                      }
                    }),
                  ),
                  SettingAction(
                    icon: const FlowySvg(
                      FlowySvgs.restore_s,
                      size: Size.square(20),
                    ),
                    label: LocaleKeys.settings_common_reset.tr(),
                    onPressed: () => context
                        .read<AppearanceSettingsCubit>()
                        .setTheme(AppTheme.builtins.first.themeName),
                  ),
                ],
                onChanged: (theme) =>
                    context.read<AppearanceSettingsCubit>().setTheme(theme),
                selectedOption: appearance.appTheme.themeName,
                options: [
                  ...AppTheme.builtins.map(
                    (t) {
                      final theme = isLightMode ? t.lightTheme : t.darkTheme;

                      return buildDropdownMenuEntry<String>(
                        context,
                        selectedValue: appearance.appTheme.themeName,
                        value: t.themeName,
                        label: t.themeName,
                        leadingWidget: _ThemeLeading(color: theme.sidebarBg),
                      );
                    },
                  ),
                  ...CustomThemeService.curatedPresets.map((def) {
                    final appT = def.toAppTheme();
                    final theme = isLightMode ? appT.lightTheme : appT.darkTheme;
                    return buildDropdownMenuEntry<String>(
                      context,
                      selectedValue: appearance.appTheme.themeName,
                      value: def.name,
                      label: def.name,
                      leadingWidget: _ThemeLeading(color: theme.sidebarBg),
                    );
                  }),
                  ...userThemes.map((def) {
                    final appT = def.toAppTheme();
                    final theme = isLightMode ? appT.lightTheme : appT.darkTheme;
                    return buildDropdownMenuEntry<String>(
                      context,
                      selectedValue: appearance.appTheme.themeName,
                      value: def.name,
                      label: '${def.name} (Custom)',
                      leadingWidget: _ThemeLeading(color: theme.sidebarBg),
                      trailingWidget: FlowyIconButton(
                        icon: const FlowySvg(FlowySvgs.delete_s),
                        iconColorOnHover:
                            Theme.of(context).colorScheme.onSurface,
                        onPressed: () async {
                          await CustomThemeService.instance
                              .deleteCustomTheme(def.name);
                          if (context.mounted &&
                              appearance.appTheme.themeName == def.name) {
                            await context
                                .read<AppearanceSettingsCubit>()
                                .setTheme(AppTheme.builtins.first.themeName);
                          }
                        },
                      ),
                    );
                  }),
                  ...?customThemes?.map(
                    (t) {
                      final theme = isLightMode ? t.lightTheme : t.darkTheme;

                      return buildDropdownMenuEntry<String>(
                        context,
                        selectedValue: appearance.appTheme.themeName,
                        value: t.themeName,
                        label: t.themeName,
                        leadingWidget: _ThemeLeading(color: theme.sidebarBg),
                        trailingWidget: FlowyIconButton(
                          icon: const FlowySvg(FlowySvgs.delete_s),
                          iconColorOnHover:
                              Theme.of(context).colorScheme.onSurface,
                          onPressed: () {
                            context.read<DynamicPluginBloc>().add(
                                  DynamicPluginEvent.removePlugin(
                                    name: t.themeName,
                                  ),
                                );

                            if (appearance.appTheme.themeName == t.themeName) {
                              context
                                  .read<AppearanceSettingsCubit>()
                                  .setTheme(AppTheme.builtins.first.themeName);
                            }
                          },
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _ThemeLeading extends StatelessWidget {
  const _ThemeLeading({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: color,
        borderRadius: Corners.s4Border,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}

@visibleForTesting
class AppearanceSelector extends StatelessWidget {
  const AppearanceSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.read<AppearanceSettingsCubit>().state.themeMode;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...ThemeMode.values.map(
          (t) => Padding(
            padding: const EdgeInsets.only(right: 16),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  context.read<AppearanceSettingsCubit>().setThemeMode(t),
              child: FlowyHover(
                style: HoverStyle.transparent(
                  foregroundColorOnHover:
                      AFThemeExtension.of(context).textColor,
                ),
                child: Column(
                  children: [
                    Container(
                      width: 88,
                      height: 72,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: t == themeMode
                              ? Theme.of(context).colorScheme.onSecondary
                              : Theme.of(context).colorScheme.outline,
                        ),
                        borderRadius: Corners.s4Border,
                        image: DecorationImage(
                          fit: BoxFit.cover,
                          image: AssetImage(
                            'assets/images/appearance/${t.name.toLowerCase()}.png',
                          ),
                        ),
                      ),
                      child: t != themeMode
                          ? null
                          : const _SelectedModeIndicator(),
                    ),
                    const VSpace(6),
                    FlowyText.regular(getLabel(t), textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String getLabel(ThemeMode t) => switch (t) {
        ThemeMode.system =>
          LocaleKeys.settings_workspacePage_appearance_options_system.tr(),
        ThemeMode.light =>
          LocaleKeys.settings_workspacePage_appearance_options_light.tr(),
        ThemeMode.dark =>
          LocaleKeys.settings_workspacePage_appearance_options_dark.tr(),
      };
}

class _SelectedModeIndicator extends StatelessWidget {
  const _SelectedModeIndicator();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 4,
          left: 4,
          child: Material(
            shape: const CircleBorder(),
            elevation: 2,
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
              ),
              height: 16,
              width: 16,
              child: const FlowySvg(
                FlowySvgs.settings_selected_theme_m,
                size: Size.square(16),
                blendMode: BlendMode.dstIn,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FontSelectorDropdown extends StatefulWidget {
  const _FontSelectorDropdown({required this.currentFont});

  final String currentFont;

  @override
  State<_FontSelectorDropdown> createState() => _FontSelectorDropdownState();
}

class _FontSelectorDropdownState extends State<_FontSelectorDropdown> {
  late List<String> _options = [
    defaultFontFamily,
    ...CustomFontService.fallbackSystemFamilies,
    ...GoogleFonts.asMap().keys,
  ];
  final _focusNode = FocusNode();
  final _controller = PopoverController();
  late final ScrollController _scrollController;
  final _textController = TextEditingController();

  @override
  void initState() {
    super.initState();
    const itemExtent = 32;
    final index = _options.indexOf(widget.currentFont);
    final newPosition = (index * itemExtent).toDouble();
    _scrollController = ScrollController(
      initialScrollOffset: newPosition < 0 ? 0 : newPosition,
    );
    _loadExtraFonts();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _textController.text = context
          .read<AppearanceSettingsCubit>()
          .state
          .font
          .fontFamilyDisplayName;
    });
  }

  Future<void> _loadExtraFonts() async {
    final sys = await CustomFontService.instance.enumerateSystemFonts();
    final custom = await CustomFontService.instance.loadCustomFonts();
    final merged = <String>{
      defaultFontFamily,
      ...custom.map((c) => c.family),
      ...sys,
      ...GoogleFonts.asMap().keys,
    }.toList();
    if (mounted) {
      setState(() => _options = merged);
    }
  }

  @override
  void dispose() {
    _controller.close();
    _focusNode.dispose();
    _scrollController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceSettingsCubit>().state;
    return LayoutBuilder(
      builder: (context, constraints) => AppFlowyPopover(
        margin: EdgeInsets.zero,
        controller: _controller,
        skipTraversal: true,
        triggerActions: PopoverTriggerFlags.none,
        onClose: () {
          _focusNode.unfocus();
          setState(() {});
        },
        direction: PopoverDirection.bottomWithLeftAligned,
        constraints: BoxConstraints(
          maxHeight: 150,
          maxWidth: constraints.maxWidth - 90,
        ),
        borderRadius: const BorderRadius.all(Radius.circular(4.0)),
        popupBuilder: (_) => _FontListPopup(
          currentFont: appearance.font,
          scrollController: _scrollController,
          controller: _controller,
          options: _options,
          textController: _textController,
          focusNode: _focusNode,
        ),
        child: Row(
          children: [
            Expanded(
              child: TapRegion(
                behavior: HitTestBehavior.translucent,
                onTapOutside: (_) {
                  _focusNode.unfocus();
                  setState(() {});
                },
                child: Listener(
                  onPointerDown: (_) {
                    _focusNode.requestFocus();
                    setState(() {});
                    _controller.show();
                  },
                  child: FlowyTextField(
                    autoFocus: false,
                    focusNode: _focusNode,
                    controller: _textController,
                    decoration: InputDecoration(
                      suffixIcon: const MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Icon(Icons.arrow_drop_down),
                      ),
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 18,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        borderRadius: Corners.s8Border,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        borderRadius: Corners.s8Border,
                      ),
                      errorBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        borderRadius: Corners.s8Border,
                      ),
                      focusedErrorBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        borderRadius: Corners.s8Border,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const HSpace(16),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context
                  .read<AppearanceSettingsCubit>()
                  .setFontFamily(defaultFontFamily),
              child: SizedBox(
                height: 26,
                child: FlowyHover(
                  resetHoverOnRebuild: false,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      children: [
                        const FlowySvg(
                          FlowySvgs.restore_s,
                          size: Size.square(20),
                        ),
                        const HSpace(4),
                        FlowyText.regular(
                          LocaleKeys.settings_common_reset.tr(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FontListPopup extends StatefulWidget {
  const _FontListPopup({
    required this.controller,
    required this.scrollController,
    required this.options,
    required this.currentFont,
    required this.textController,
    required this.focusNode,
  });

  final ScrollController scrollController;
  final List<String> options;
  final String currentFont;
  final TextEditingController textController;
  final FocusNode focusNode;
  final PopoverController controller;

  @override
  State<_FontListPopup> createState() => _FontListPopupState();
}

class _FontListPopupState extends State<_FontListPopup> {
  late List<String> _filteredOptions = widget.options;

  @override
  void initState() {
    super.initState();
    widget.textController.addListener(_onTextFieldChanged);
  }

  void _onTextFieldChanged() {
    final value = widget.textController.text;

    if (value.trim().isEmpty) {
      _filteredOptions = widget.options;
    } else {
      if (value.fontFamilyDisplayName ==
          widget.currentFont.fontFamilyDisplayName) {
        return;
      }

      _filteredOptions = widget.options
          .where(
            (f) =>
                f.toLowerCase().contains(value.trim().toLowerCase()) ||
                f.fontFamilyDisplayName
                    .toLowerCase()
                    .contains(value.trim().fontFamilyDisplayName.toLowerCase()),
          )
          .toList();

      // Default font family is "", but the display name is "System",
      // which means it's hard compared to other font families to find this one.
      if (!_filteredOptions.contains(defaultFontFamily) &&
          'system'.contains(value.trim().toLowerCase())) {
        _filteredOptions.insert(0, defaultFontFamily);
      }
    }

    setState(() {});
  }

  @override
  void dispose() {
    widget.textController.removeListener(_onTextFieldChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_filteredOptions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: FlowyText.medium(
                LocaleKeys.settings_workspacePage_workspaceFont_noFontHint.tr(),
              ),
            ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: _filteredOptions.length < 10,
              controller: widget.scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              itemCount: _filteredOptions.length,
              separatorBuilder: (_, __) => const VSpace(6),
              itemBuilder: (context, index) {
                final font = _filteredOptions[index];
                final isSelected = widget.currentFont == font;
                return SizedBox(
                  height: 29,
                  child: ListTile(
                    minVerticalPadding: 0,
                    selected: isSelected,
                    dense: true,
                    hoverColor: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.12),
                    selectedTileColor: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.12),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    minTileHeight: 0,
                    onTap: () {
                      context
                          .read<AppearanceSettingsCubit>()
                          .setFontFamily(font);

                      widget.textController.text = font.fontFamilyDisplayName;

                      // This is a workaround such that when dialog rebuilds due
                      // to font changing, the font selector won't retain focus.
                      widget.focusNode.parent?.requestFocus();

                      widget.controller.close();
                    },
                    title: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        font.fontFamilyDisplayName,
                        style: TextStyle(
                          color: AFThemeExtension.of(context).textColor,
                          fontFamily: getGoogleFontSafely(font).fontFamily,
                        ),
                      ),
                    ),
                    trailing:
                        isSelected ? const FlowySvg(FlowySvgs.check_s) : null,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentCursorColorSetting extends StatelessWidget {
  const _DocumentCursorColorSetting();

  @override
  Widget build(BuildContext context) {
    final label =
        LocaleKeys.settings_appearance_documentSettings_cursorColor.tr();
    return BlocBuilder<DocumentAppearanceCubit, DocumentAppearance>(
      builder: (context, state) {
        return SettingListTile(
          label: label,
          resetButtonKey: const Key('DocumentCursorColorResetButton'),
          onResetRequested: () {
            showConfirmDialog(
              context: context,
              title:
                  LocaleKeys.settings_workspacePage_resetCursorColor_title.tr(),
              description: LocaleKeys
                  .settings_workspacePage_resetCursorColor_description
                  .tr(),
              style: ConfirmPopupStyle.cancelAndOk,
              confirmLabel: LocaleKeys.settings_common_reset.tr(),
              onConfirm: (_) => context
                ..read<AppearanceSettingsCubit>().resetDocumentCursorColor()
                ..read<DocumentAppearanceCubit>().syncCursorColor(null),
            );
          },
          trailing: [
            DocumentColorSettingButton(
              key: const Key('DocumentCursorColorSettingButton'),
              currentColor: state.cursorColor ??
                  DefaultAppearanceSettings.getDefaultCursorColor(context),
              previewWidgetBuilder: (color) => _CursorColorValueWidget(
                cursorColor: color ??
                    DefaultAppearanceSettings.getDefaultCursorColor(context),
              ),
              dialogTitle: label,
              onApply: (color) => context
                ..read<AppearanceSettingsCubit>().setDocumentCursorColor(color)
                ..read<DocumentAppearanceCubit>().syncCursorColor(color),
            ),
          ],
        );
      },
    );
  }
}

class _CursorColorValueWidget extends StatelessWidget {
  const _CursorColorValueWidget({required this.cursorColor});

  final Color cursorColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(color: cursorColor, width: 2, height: 16),
        FlowyText(
          LocaleKeys.appName.tr(),
          // To avoid the text color changes when it is hovered in dark mode
          color: AFThemeExtension.of(context).onBackground,
        ),
      ],
    );
  }
}

class _DocumentSelectionColorSetting extends StatelessWidget {
  const _DocumentSelectionColorSetting();

  @override
  Widget build(BuildContext context) {
    final label =
        LocaleKeys.settings_appearance_documentSettings_selectionColor.tr();

    return BlocBuilder<DocumentAppearanceCubit, DocumentAppearance>(
      builder: (context, state) {
        return SettingListTile(
          label: label,
          resetButtonKey: const Key('DocumentSelectionColorResetButton'),
          onResetRequested: () {
            showConfirmDialog(
              context: context,
              title: LocaleKeys.settings_workspacePage_resetSelectionColor_title
                  .tr(),
              description: LocaleKeys
                  .settings_workspacePage_resetSelectionColor_description
                  .tr(),
              style: ConfirmPopupStyle.cancelAndOk,
              confirmLabel: LocaleKeys.settings_common_reset.tr(),
              onConfirm: (_) => context
                ..read<AppearanceSettingsCubit>().resetDocumentSelectionColor()
                ..read<DocumentAppearanceCubit>().syncSelectionColor(null),
            );
          },
          trailing: [
            DocumentColorSettingButton(
              currentColor: state.selectionColor ??
                  DefaultAppearanceSettings.getDefaultSelectionColor(context),
              previewWidgetBuilder: (color) => _SelectionColorValueWidget(
                selectionColor: color ??
                    DefaultAppearanceSettings.getDefaultSelectionColor(context),
              ),
              dialogTitle: label,
              onApply: (c) => context
                ..read<AppearanceSettingsCubit>().setDocumentSelectionColor(c)
                ..read<DocumentAppearanceCubit>().syncSelectionColor(c),
            ),
          ],
        );
      },
    );
  }
}

class _SelectionColorValueWidget extends StatelessWidget {
  const _SelectionColorValueWidget({required this.selectionColor});

  final Color selectionColor;

  @override
  Widget build(BuildContext context) {
    // To avoid the text color changes when it is hovered in dark mode
    final textColor = AFThemeExtension.of(context).onBackground;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          color: selectionColor,
          child: FlowyText(
            LocaleKeys.settings_appearance_documentSettings_app.tr(),
            color: textColor,
          ),
        ),
        FlowyText(
          LocaleKeys.settings_appearance_documentSettings_flowy.tr(),
          color: textColor,
        ),
      ],
    );
  }
}

class DocumentPaddingSetting extends StatelessWidget {
  const DocumentPaddingSetting({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocumentAppearanceCubit, DocumentAppearance>(
      builder: (context, state) {
        return Column(
          children: [
            Row(
              children: [
                FlowyText.medium(
                  LocaleKeys.settings_appearance_documentSettings_width.tr(),
                ),
                const Spacer(),
                SettingsResetButton(
                  onResetRequested: () =>
                      context.read<DocumentAppearanceCubit>().syncWidth(null),
                ),
              ],
            ),
            const VSpace(6),
            Container(
              height: 32,
              padding: const EdgeInsets.only(right: 4),
              child: _DocumentPaddingSlider(
                onPaddingChanged: (value) {
                  context.read<DocumentAppearanceCubit>().syncWidth(value);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DocumentPaddingSlider extends StatefulWidget {
  const _DocumentPaddingSlider({
    required this.onPaddingChanged,
  });

  final void Function(double) onPaddingChanged;

  @override
  State<_DocumentPaddingSlider> createState() => _DocumentPaddingSliderState();
}

class _DocumentPaddingSliderState extends State<_DocumentPaddingSlider> {
  late double width;

  @override
  void initState() {
    super.initState();

    width = context.read<DocumentAppearanceCubit>().state.width;
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DocumentAppearanceCubit, DocumentAppearance>(
      builder: (context, state) {
        if (state.width != width) {
          width = state.width;
        }
        return SliderTheme(
          data: Theme.of(context).sliderTheme.copyWith(
                showValueIndicator: ShowValueIndicator.never,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 8,
                ),
                overlayShape: SliderComponentShape.noThumb,
              ),
          child: Slider(
            value: width.clamp(
              EditorStyleCustomizer.minDocumentWidth,
              EditorStyleCustomizer.maxDocumentWidth,
            ),
            min: EditorStyleCustomizer.minDocumentWidth,
            max: EditorStyleCustomizer.maxDocumentWidth,
            divisions: 10,
            onChanged: (value) {
              setState(() => width = value);

              widget.onPaddingChanged(value);
            },
          ),
        );
      },
    );
  }
}

class _StartupPageSetting extends StatefulWidget {
  const _StartupPageSetting();

  @override
  State<_StartupPageSetting> createState() => _StartupPageSettingState();
}

class _StartupPageSettingState extends State<_StartupPageSetting> {
  StartupPageSettings _settings = const StartupPageSettings();
  List<ViewPB> _views = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await StartupPagePreferenceService.instance.load();
    final viewsRes = await ViewBackendService.getAllViews();
    final views = viewsRes.fold(
      (repeated) => repeated.items
          .where((v) => !v.isSpace && v.name.trim().isNotEmpty)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      (_) => <ViewPB>[],
    );
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _views = views;
      _loading = false;
    });
  }

  Future<void> _update(StartupPageSettings next) async {
    setState(() => _settings = next);
    await StartupPagePreferenceService.instance.save(next);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<StartupPageMode>(
          value: _settings.mode,
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'On launch open',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final mode in StartupPageMode.values)
              DropdownMenuItem(value: mode, child: Text(mode.label)),
          ],
          onChanged: (mode) {
            if (mode == null) return;
            var next = _settings.copyWith(mode: mode);
            if (mode == StartupPageMode.specificPage &&
                next.specificViewId.isEmpty &&
                _views.isNotEmpty) {
              next = next.copyWith(
                specificViewId: _views.first.id,
                specificViewName: _views.first.name,
              );
            }
            _update(next);
          },
        ),
        if (_settings.mode == StartupPageMode.specificPage) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _views.any((v) => v.id == _settings.specificViewId)
                ? _settings.specificViewId
                : (_views.isNotEmpty ? _views.first.id : null),
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Default page',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final v in _views)
                DropdownMenuItem(
                  value: v.id,
                  child: Text(
                    v.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              if (id == null) return;
              final match = _views.firstWhere((v) => v.id == id);
              _update(
                _settings.copyWith(
                  specificViewId: match.id,
                  specificViewName: match.name,
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _CuratedAccentSetting extends StatefulWidget {
  const _CuratedAccentSetting();

  @override
  State<_CuratedAccentSetting> createState() => _CuratedAccentSettingState();
}

class _CuratedAccentSettingState extends State<_CuratedAccentSetting> {
  Color? _selectedAccent;
  final TextEditingController _hexCtrl = TextEditingController();
  String? _hexError;

  @override
  void initState() {
    super.initState();
    CustomThemeService.instance.loadCuratedAccent().then((c) {
      if (mounted) {
        setState(() {
          _selectedAccent = c;
          _hexCtrl.text = c != null ? CustomThemeService.toHexRgb(c) : '';
        });
      }
    });
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectAccent(Color? color) async {
    final cubit = context.read<AppearanceSettingsCubit?>();
    if (cubit != null) {
      await cubit.setAccentColor(color);
    } else {
      await CustomThemeService.instance.setCuratedAccent(color);
    }
    if (!mounted) return;
    setState(() {
      _selectedAccent = color;
      _hexError = null;
      _hexCtrl.text = color != null ? CustomThemeService.toHexRgb(color) : '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = _selectedAccent;
    final lightBg =
        context.read<AppearanceSettingsCubit?>()?.state.appTheme.lightTheme.surface ??
            const Color(0xFFFCFBF8);
    final darkBg =
        context.read<AppearanceSettingsCubit?>()?.state.appTheme.darkTheme.surface ??
            const Color(0xFF0E0E0E);

    final lightRatio = active != null
        ? CustomThemeService.contrastRatio(active, lightBg)
        : null;
    final darkRatio = active != null
        ? CustomThemeService.contrastRatio(active, darkBg)
        : null;
    final adjustedLight = active != null
        ? (lightRatio! < 4.5)
        : false;
    final adjustedDark = active != null
        ? (darkRatio! < 4.5)
        : false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingListTile(
          label: 'Accent color',
          trailing: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...CustomThemeService.curatedAccents.map((entry) {
                  final (name, color) = entry;
                  final isSelected = active != null &&
                      ThemePaletteTokens.colorToInt(active) ==
                          ThemePaletteTokens.colorToInt(color);
                  return Tooltip(
                    message: name,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _selectAccent(color),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? theme.colorScheme.onSurface
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _hexCtrl,
                    decoration: InputDecoration(
                      hintText: '#2383E2',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      border: const OutlineInputBorder(),
                      errorText: _hexError,
                    ),
                    style: const TextStyle(fontSize: 12),
                    onSubmitted: (raw) {
                      final parsed = CustomThemeService.tryParseHex(raw);
                      if (parsed == null) {
                        setState(() => _hexError = 'Use #RRGGBB');
                        return;
                      }
                      _selectAccent(parsed);
                    },
                  ),
                ),
                TextButton(
                  onPressed: () {
                    final parsed = CustomThemeService.tryParseHex(_hexCtrl.text);
                    if (parsed == null) {
                      setState(() => _hexError = 'Use #RRGGBB');
                      return;
                    }
                    _selectAccent(parsed);
                  },
                  child: const Text('Apply'),
                ),
                if (active != null)
                  TextButton(
                    onPressed: () => _selectAccent(null),
                    child: const Text('Reset'),
                  ),
              ],
            ),
          ],
        ),
        if (active != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              (adjustedLight || adjustedDark)
                  ? 'Low contrast (${lightRatio!.toStringAsFixed(1)}:1 light, ${darkRatio!.toStringAsFixed(1)}:1 dark) — auto-adjusted for WCAG AA (4.5:1) readability.'
                  : 'WCAG AA contrast OK (${lightRatio!.toStringAsFixed(1)}:1 light · ${darkRatio!.toStringAsFixed(1)}:1 dark).',
              style: TextStyle(
                fontSize: 11.5,
                color: (adjustedLight || adjustedDark)
                    ? theme.colorScheme.error
                    : theme.hintColor,
              ),
            ),
          ),
      ],
    );
  }
}

class _FontScaleSetting extends StatelessWidget {
  const _FontScaleSetting();

  @override
  Widget build(BuildContext context) {
    final scale = context.watch<AppearanceSettingsCubit>().state.textScaleFactor;
    return SettingListTile(
      label: 'UI & Editor font scale (${(scale * 100).round()}%)',
      trailing: [
        SizedBox(
          width: 170,
          child: Slider(
            value: scale.clamp(0.75, 1.0),
            min: 0.75,
            divisions: 5,
            onChanged: (v) =>
                context.read<AppearanceSettingsCubit>().setTextScaleFactor(v),
          ),
        ),
      ],
    );
  }
}

class _CustomFontAndPageFontSetting extends StatefulWidget {
  const _CustomFontAndPageFontSetting();

  @override
  State<_CustomFontAndPageFontSetting> createState() =>
      _CustomFontAndPageFontSettingState();
}

class _CustomFontAndPageFontSettingState
    extends State<_CustomFontAndPageFontSetting> {
  List<CustomFontEntry> _customFonts = const [];
  List<ViewPB> _views = const [];
  String? _selectedViewId;
  String? _selectedPageFont;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final fonts = await CustomFontService.instance.loadCustomFonts(
      loadEngine: false,
    );
    final views = await ViewBackendService.getAllViews()
        .then((r) => r.fold((s) => s.items, (_) => <ViewPB>[]));
    if (!mounted) return;
    setState(() {
      _customFonts = fonts;
      _views = views;
      _selectedViewId = views.isNotEmpty ? views.first.id : null;
    });
    if (_selectedViewId != null) {
      final pf = await CustomFontService.instance.getPageFont(_selectedViewId!);
      if (mounted) setState(() => _selectedPageFont = pf);
    }
  }

  Future<void> _uploadFont() async {
    final res = await getIt<FilePickerService>().pickFiles(
      dialogTitle: 'Upload Font (.ttf, .otf, .woff2)',
    );
    final path = res?.files.firstOrNull?.path;
    if (path == null || path.isEmpty) return;
    final entry = await CustomFontService.instance.uploadCustomFontFile(path);
    if (entry != null && mounted) {
      context.read<AppearanceSettingsCubit>().setFontFamily(entry.family);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _uploadFont,
              icon: const Icon(Icons.upload_file_rounded, size: 15),
              label: const Text(
                'Upload Custom Font (.ttf / .otf / .woff2)',
                style: TextStyle(fontSize: 12),
              ),
            ),
            for (final cf in _customFonts)
              InputChip(
                label: Text(cf.family, style: const TextStyle(fontSize: 11.5)),
                onPressed: () =>
                    context.read<AppearanceSettingsCubit>().setFontFamily(
                          cf.family,
                        ),
                onDeleted: () async {
                  await CustomFontService.instance.removeCustomFont(cf.family);
                  await _load();
                },
              ),
          ],
        ),
        if (_views.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  // ignore: deprecated_member_use
                  value: _selectedViewId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Per-page font override (page)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: _views
                      .take(40)
                      .map(
                        (v) => DropdownMenuItem(
                          value: v.id,
                          child: Text(
                            v.name.isEmpty ? 'Untitled' : v.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (id) async {
                    if (id == null) return;
                    final pf = await CustomFontService.instance.getPageFont(id);
                    if (mounted) {
                      setState(() {
                        _selectedViewId = id;
                        _selectedPageFont = pf;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  // ignore: deprecated_member_use
                  value: _selectedPageFont ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Page font',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Use workspace font'),
                    ),
                    ...{
                      ..._customFonts.map((f) => f.family),
                      ...CustomFontService.fallbackSystemFamilies,
                    }.map(
                      (f) => DropdownMenuItem(
                        value: f,
                        child: Text(f, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (font) async {
                    if (_selectedViewId == null) return;
                    await CustomFontService.instance.setPageFont(
                      _selectedViewId!,
                      (font == null || font.isEmpty) ? null : font,
                    );
                    if (mounted) {
                      setState(
                        () => _selectedPageFont =
                            (font == null || font.isEmpty) ? null : font,
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SidebarCustomizationSetting extends StatefulWidget {
  const _SidebarCustomizationSetting();

  @override
  State<_SidebarCustomizationSetting> createState() =>
      _SidebarCustomizationSettingState();
}

class _SidebarCustomizationSettingState
    extends State<_SidebarCustomizationSetting> {
  @override
  void initState() {
    super.initState();
    SidebarCustomizationService.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SidebarCustomizationConfig>(
      valueListenable: SidebarCustomizationService.instance.notifier,
      builder: (context, cfg, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<SidebarIconStyle>(
              // ignore: deprecated_member_use
              value: cfg.iconStyle,
              decoration: const InputDecoration(
                labelText: 'Sidebar icon style',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: SidebarIconStyle.values
                  .map(
                    (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                  )
                  .toList(),
              onChanged: (s) {
                if (s != null) {
                  SidebarCustomizationService.instance.setIconStyle(s);
                }
              },
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < cfg.order.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(cfg.order[i].label),
                leading: Checkbox(
                  value: cfg.isVisible(cfg.order[i]),
                  onChanged: (v) => SidebarCustomizationService.instance
                      .toggleVisibility(cfg.order[i], v ?? true),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      iconSize: 16,
                      onPressed: i > 0
                          ? () => SidebarCustomizationService.instance
                              .moveOrder(i, i - 1)
                          : null,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                    IconButton(
                      iconSize: 16,
                      onPressed: i < cfg.order.length - 1
                          ? () => SidebarCustomizationService.instance
                              .moveOrder(i, i + 1)
                          : null,
                      icon: const Icon(Icons.arrow_downward_rounded),
                    ),
                  ],
                ),
              ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Show Trash in sidebar footer'),
              value: cfg.isVisible(SidebarSectionId.trash),
              onChanged: (v) => SidebarCustomizationService.instance
                  .toggleVisibility(SidebarSectionId.trash, v ?? true),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: SidebarCustomizationService.instance.resetDefaults,
                child: const Text('Reset sidebar defaults'),
              ),
            ),
          ],
        );
      },
    );
  }
}
