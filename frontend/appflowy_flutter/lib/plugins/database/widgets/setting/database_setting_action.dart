import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/database/application/database_controller.dart';
import 'package:appflowy/plugins/database/application/notely_database_view_prefs.dart';
import 'package:appflowy/plugins/database/calendar/presentation/toolbar/calendar_layout_setting.dart';
import 'package:appflowy/plugins/database/grid/presentation/layout/sizes.dart';
import 'package:appflowy/plugins/database/widgets/group/database_group.dart';
import 'package:appflowy/plugins/database/widgets/setting/database_layout_selector.dart';
import 'package:appflowy/plugins/database/widgets/setting/setting_property_list.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flowy_infra/theme_extension.dart';
import 'package:flowy_infra_ui/flowy_infra_ui.dart';
import 'package:flutter/material.dart';

enum DatabaseSettingAction {
  showProperties,
  showLayout,
  showGroup,
  showCalendarLayout,
  showRowOpenMode,
}

extension DatabaseSettingActionExtension on DatabaseSettingAction {
  FlowySvgData iconData() {
    switch (this) {
      case DatabaseSettingAction.showProperties:
        return FlowySvgs.multiselect_s;
      case DatabaseSettingAction.showLayout:
        return FlowySvgs.database_layout_s;
      case DatabaseSettingAction.showGroup:
        return FlowySvgs.group_s;
      case DatabaseSettingAction.showCalendarLayout:
        return FlowySvgs.calendar_layout_s;
      case DatabaseSettingAction.showRowOpenMode:
        return FlowySvgs.full_view_s;
    }
  }

  String title() {
    switch (this) {
      case DatabaseSettingAction.showProperties:
        return LocaleKeys.grid_settings_properties.tr();
      case DatabaseSettingAction.showLayout:
        return LocaleKeys.grid_settings_databaseLayout.tr();
      case DatabaseSettingAction.showGroup:
        return LocaleKeys.grid_settings_group.tr();
      case DatabaseSettingAction.showCalendarLayout:
        return LocaleKeys.calendar_settings_name.tr();
      case DatabaseSettingAction.showRowOpenMode:
        return 'Open pages in';
    }
  }

  Widget build(
    BuildContext context,
    DatabaseController databaseController,
    PopoverMutex popoverMutex,
  ) {
    final popover = switch (this) {
      DatabaseSettingAction.showLayout => DatabaseLayoutSelector(
          viewId: databaseController.viewId,
          databaseController: databaseController,
        ),
      DatabaseSettingAction.showGroup => DatabaseGroupList(
          viewId: databaseController.viewId,
          databaseController: databaseController,
          onDismissed: () {},
        ),
      DatabaseSettingAction.showProperties => DatabasePropertyList(
          viewId: databaseController.viewId,
          fieldController: databaseController.fieldController,
        ),
      DatabaseSettingAction.showCalendarLayout => CalendarLayoutSetting(
          databaseController: databaseController,
        ),
      DatabaseSettingAction.showRowOpenMode => _RowOpenModeSelector(
          viewId: databaseController.viewId,
        ),
    };

    return AppFlowyPopover(
      triggerActions: PopoverTriggerFlags.hover | PopoverTriggerFlags.click,
      direction: PopoverDirection.leftWithTopAligned,
      mutex: popoverMutex,
      margin: EdgeInsets.zero,
      offset: const Offset(-14, 0),
      child: SizedBox(
        height: GridSize.popoverItemHeight,
        child: FlowyButton(
          hoverColor: AFThemeExtension.of(context).lightGreyHover,
          text: FlowyText(
            title(),
            lineHeight: 1.0,
            color: AFThemeExtension.of(context).textColor,
          ),
          leftIcon: FlowySvg(
            iconData(),
            color: Theme.of(context).iconTheme.color,
          ),
          rightIcon: FlowySvg(FlowySvgs.database_settings_arrow_right_s),
        ),
      ),
      popupBuilder: (context) => popover,
    );
  }
}

class _RowOpenModeSelector extends StatefulWidget {
  const _RowOpenModeSelector({required this.viewId});

  final String viewId;

  @override
  State<_RowOpenModeSelector> createState() => _RowOpenModeSelectorState();
}

class _RowOpenModeSelectorState extends State<_RowOpenModeSelector> {
  DatabaseRowOpenMode _mode = DatabaseRowOpenMode.centerPeek;

  @override
  void initState() {
    super.initState();
    NotelyDatabaseViewPrefs.getRowOpenMode(widget.viewId).then((m) {
      if (mounted) setState(() => _mode = m);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: DatabaseRowOpenMode.values.map((m) {
          final selected = m == _mode;
          return SizedBox(
            height: 30,
            child: FlowyButton(
              hoverColor: AFThemeExtension.of(context).lightGreyHover,
              leftIcon: Icon(
                switch (m) {
                  DatabaseRowOpenMode.sidePeek => Icons.view_sidebar_outlined,
                  DatabaseRowOpenMode.centerPeek =>
                    Icons.center_focus_strong_outlined,
                  DatabaseRowOpenMode.fullPage => Icons.open_in_full_rounded,
                },
                size: 15,
              ),
              text: FlowyText(
                m.label,
                lineHeight: 1.0,
                color: AFThemeExtension.of(context).textColor,
              ),
              rightIcon: selected ? const FlowySvg(FlowySvgs.check_s) : null,
              onTap: () async {
                await NotelyDatabaseViewPrefs.setRowOpenMode(widget.viewId, m);
                if (mounted) setState(() => _mode = m);
              },
            ),
          );
        }).toList(),
      ),
    );
  }
}
