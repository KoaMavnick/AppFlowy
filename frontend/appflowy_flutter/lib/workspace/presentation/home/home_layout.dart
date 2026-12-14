import 'dart:io' show Platform;
import 'dart:math';

import 'package:appflowy/workspace/application/home/home_setting_bloc.dart';
import 'package:flowy_infra/size.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
// ignore: import_of_legacy_library_into_null_safe
import 'package:sized_context/sized_context.dart';

import 'home_sizes.dart';

class HomeLayout {
  HomeLayout(BuildContext context) {
    final homeSetting = context.read<HomeSettingBloc>().state;
    showEditPanel = homeSetting.panelContext != null;

    final screenWidthPx = context.widthPx;
    final rawMenuWidth = max(
      HomeSizes.minimumSidebarWidth + homeSetting.resizeOffset,
      HomeSizes.minimumSidebarWidth,
    );

    context
        .read<HomeSettingBloc>()
        .add(HomeSettingEvent.checkScreenSize(screenWidthPx));

    showMenu = homeSetting.menuStatus == MenuStatus.expanded;
    menuIsDrawer = screenWidthPx <= PageBreaks.tabletPortrait;
    menuWidth = menuIsDrawer
        ? min(rawMenuWidth, max(240.0, screenWidthPx * 0.85))
        : min(rawMenuWidth, max(HomeSizes.minimumSidebarWidth, screenWidthPx * 0.45));

    showNotificationPanel = !homeSetting.isNotificationPanelCollapsed;

    homePageLOffset = (showMenu && !menuIsDrawer) ? menuWidth : 0.0;

    menuSpacing = !showMenu && Platform.isMacOS ? 80.0 : 0.0;
    animDuration = homeSetting.resizeType.duration();
    editPanelWidth = min(
      HomeSizes.editPanelWidth,
      max(280.0, screenWidthPx * 0.92),
    );
    notificationPanelWidth =
        max(0.0, screenWidthPx - (showEditPanel && !menuIsDrawer ? editPanelWidth : 0));
    homePageROffset = (showEditPanel && !menuIsDrawer) ? editPanelWidth : 0.0;
  }

  late bool showEditPanel;
  late double menuWidth;
  late bool showMenu;
  late bool menuIsDrawer;
  late bool showNotificationPanel;
  late double homePageLOffset;
  late double menuSpacing;
  late Duration animDuration;
  late double editPanelWidth;
  late double notificationPanelWidth;
  late double homePageROffset;
}
