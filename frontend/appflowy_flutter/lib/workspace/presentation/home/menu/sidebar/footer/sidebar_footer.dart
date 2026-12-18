import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/productivity/productivity_blocks.dart';
import 'package:appflowy/shared/feature_flags.dart';
import 'package:appflowy/shared/sync/sync_settings_view.dart';
import 'package:appflowy/startup/plugin/plugin.dart';
import 'package:appflowy/startup/startup.dart';
import 'package:appflowy/workspace/application/sidebar/sidebar_customization_service.dart';
import 'package:appflowy/workspace/application/tabs/tabs_bloc.dart';
import 'package:appflowy/workspace/presentation/home/menu/menu_shared_state.dart';
import 'package:appflowy/workspace/presentation/home/menu/sidebar/footer/sidebar_toast.dart';
import 'package:appflowy/workspace/presentation/settings/widgets/setting_appflowy_cloud.dart';
import 'package:appflowy/workspace/presentation/templates/template_gallery_dialog.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flutter/material.dart';

import 'sidebar_footer_button.dart';

class SidebarFooter extends StatelessWidget {
  const SidebarFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (FeatureFlag.planBilling.isOn)
          BillingGateGuard(
            builder: (context) {
              return const SidebarToast();
            },
          ),
        ValueListenableBuilder<SidebarCustomizationConfig>(
          valueListenable: SidebarCustomizationService.instance.notifier,
          builder: (context, cfg, _) {
            final showTrash = cfg.isVisible(SidebarSectionId.trash);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const NotelySyncStatusBadge(),
                const SizedBox(height: 6),
                SidebarFooterButton(
                  leftIconSize: const Size.square(16.0),
                  leftIcon: Icon(
                    Icons.checklist_rtl_rounded,
                    size: 16,
                    color: Theme.of(context).iconTheme.color,
                  ),
                  text: 'Tasks & Habits Mini',
                  onTap: () => openDesktopMiniTasksWindow(context),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Expanded(child: SidebarTemplateButton()),
                    if (showTrash) ...[
                      _buildVerticalDivider(context),
                      const Expanded(child: SidebarTrashButton()),
                    ],
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildVerticalDivider(BuildContext context) {
    return Container(
      width: 1.0,
      height: 14,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: AFThemeExtension.of(context).borderColor,
    );
  }
}

class SidebarTemplateButton extends StatelessWidget {
  const SidebarTemplateButton({super.key});

  @override
  Widget build(BuildContext context) {
    return SidebarFooterButton(
      leftIconSize: const Size.square(16.0),
      leftIcon: const FlowySvg(
        FlowySvgs.icon_template_s,
      ),
      text: LocaleKeys.template_label.tr(),
      onTap: () => showTemplateGalleryDialog(context),
    );
  }
}

class SidebarTrashButton extends StatelessWidget {
  const SidebarTrashButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: getIt<MenuSharedState>().notifier,
      builder: (context, value, child) {
        return SidebarFooterButton(
          leftIconSize: const Size.square(18.0),
          leftIcon: const FlowySvg(
            FlowySvgs.icon_delete_s,
          ),
          text: LocaleKeys.trash_text.tr(),
          onTap: () {
            getIt<MenuSharedState>().latestOpenView = null;
            getIt<TabsBloc>().add(
              TabsEvent.openPlugin(
                plugin: makePlugin(pluginType: PluginType.trash),
              ),
            );
          },
        );
      },
    );
  }
}

class SidebarWidgetButton extends StatelessWidget {
  const SidebarWidgetButton({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () {},
        child: const FlowySvg(FlowySvgs.sidebar_footer_widget_s),
      ),
    );
  }
}
