import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/plugins/database/board/presentation/board_page.dart';
import 'package:appflowy/plugins/database/calendar/presentation/calendar_page.dart';
import 'package:appflowy/plugins/database/gallery/gallery_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/grid_page.dart';
import 'package:appflowy/plugins/database/grid/presentation/mobile_grid_page.dart';
import 'package:appflowy/plugins/database/list/list_page.dart';
import 'package:appflowy/plugins/database/tab_bar/tab_bar_view.dart';
import 'package:appflowy/plugins/database/timeline/timeline_page.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/setting_entities.pbenum.dart';
import 'package:appflowy_backend/protobuf/flowy-folder/view.pbenum.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:universal_platform/universal_platform.dart';

extension DatabaseLayoutExtension on DatabaseLayoutPB {
  String get layoutName {
    return switch (this) {
      DatabaseLayoutPB.Board => LocaleKeys.board_menuName.tr(),
      DatabaseLayoutPB.Calendar => LocaleKeys.calendar_menuName.tr(),
      DatabaseLayoutPB.Grid => LocaleKeys.grid_menuName.tr(),
      DatabaseLayoutPB.Gallery => 'Gallery',
      DatabaseLayoutPB.List_ => 'List',
      DatabaseLayoutPB.Timeline => 'Timeline',
      _ => "",
    };
  }

  ViewLayoutPB get layoutType {
    return switch (this) {
      DatabaseLayoutPB.Board => ViewLayoutPB.Board,
      DatabaseLayoutPB.Calendar => ViewLayoutPB.Calendar,
      DatabaseLayoutPB.Grid ||
      DatabaseLayoutPB.Gallery ||
      DatabaseLayoutPB.List_ ||
      DatabaseLayoutPB.Timeline =>
        ViewLayoutPB.Grid,
      _ => ViewLayoutPB.Grid,
    };
  }

  FlowySvgData get icon {
    return switch (this) {
      DatabaseLayoutPB.Board => FlowySvgs.board_s,
      DatabaseLayoutPB.Calendar => FlowySvgs.calendar_s,
      DatabaseLayoutPB.Grid => FlowySvgs.grid_s,
      DatabaseLayoutPB.Gallery => FlowySvgs.media_s,
      DatabaseLayoutPB.List_ => FlowySvgs.disorder_list_s,
      DatabaseLayoutPB.Timeline => FlowySvgs.time_s,
      _ => FlowySvgs.grid_s,
    };
  }

  DatabaseTabBarItemBuilder tabBarBuilder() => switch (this) {
        DatabaseLayoutPB.Board => BoardPageTabBarBuilderImpl(),
        DatabaseLayoutPB.Calendar => CalendarPageTabBarBuilderImpl(),
        DatabaseLayoutPB.Gallery => GalleryPageTabBarBuilderImpl(),
        DatabaseLayoutPB.List_ => ListPageTabBarBuilderImpl(),
        DatabaseLayoutPB.Timeline => TimelinePageTabBarBuilderImpl(),
        _ => UniversalPlatform.isMobile
            ? MobileGridTabBarBuilderImpl()
            : DesktopGridTabBarBuilderImpl(),
      };
}
