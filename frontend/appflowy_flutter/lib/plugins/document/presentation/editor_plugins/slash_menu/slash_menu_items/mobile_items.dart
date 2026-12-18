import 'package:appflowy/generated/flowy_svgs.g.dart';
import 'package:appflowy/generated/locale_keys.g.dart';
import 'package:appflowy/mobile/presentation/selection_menu/mobile_selection_menu_item.dart';
import 'package:appflowy/plugins/calendar_meetings/calendar_meetings_block.dart';
import 'package:appflowy/plugins/productivity/productivity_blocks.dart';
import 'package:appflowy/plugins/spreadsheet/sheet_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/base/selectable_svg_widget.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/chart_embed_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/html_embed_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/mermaid_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/notely_media_blocks.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_blocks/tabbed_block_component.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/mind_map_canvas_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/notely_card_block.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/notely_studio/visual_wiki_board_block.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:easy_localization/easy_localization.dart';

import 'slash_menu_items.dart';

final List<SelectionMenuItem> mobileItems = [
  textStyleMobileSlashMenuItem,
  listMobileSlashMenuItem,
  toggleListMobileSlashMenuItem,
  fileAndMediaMobileSlashMenuItem,
  mobileTableSlashMenuItem,
  visualsMobileSlashMenuItem,
  dateOrReminderSlashMenuItem,
  buildSubpageSlashMenuItem(svg: FlowySvgs.type_page_m),
  advancedMobileSlashMenuItem,
];

final List<SelectionMenuItem> mobileItemsInTale = [
  textStyleMobileSlashMenuItem,
  listMobileSlashMenuItem,
  toggleListMobileSlashMenuItem,
  fileAndMediaMobileSlashMenuItem,
  visualsMobileSlashMenuItem,
  dateOrReminderSlashMenuItem,
  buildSubpageSlashMenuItem(svg: FlowySvgs.type_page_m),
  advancedMobileSlashMenuItem,
];

SelectionMenuItemHandler _handler = (_, __, ___) {};

MobileSelectionMenuItem textStyleMobileSlashMenuItem = MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_textStyle.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.slash_menu_icon_text_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    paragraphSlashMenuItem,
    heading1SlashMenuItem,
    heading2SlashMenuItem,
    heading3SlashMenuItem,
  ],
);

MobileSelectionMenuItem listMobileSlashMenuItem = MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_list.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.slash_menu_icon_bulleted_list_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    todoListSlashMenuItem,
    bulletedListSlashMenuItem,
    numberedListSlashMenuItem,
  ],
);

MobileSelectionMenuItem toggleListMobileSlashMenuItem = MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_toggle.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.slash_menu_icon_toggle_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    toggleListSlashMenuItem,
    toggleHeading1SlashMenuItem,
    toggleHeading2SlashMenuItem,
    toggleHeading3SlashMenuItem,
  ],
);

MobileSelectionMenuItem fileAndMediaMobileSlashMenuItem =
    MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_fileAndMedia.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.slash_menu_icon_file_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    buildImageSlashMenuItem(svg: FlowySvgs.slash_menu_image_m),
    photoGallerySlashMenuItem,
    fileSlashMenuItem,
    audioBlockSlashMenuItem,
    recordAudioSlashMenuItem,
    videoSlashMenuItem,
    recordVideoSlashMenuItem,
    webBookmarkSlashMenuItem,
  ],
);

MobileSelectionMenuItem visualsMobileSlashMenuItem = MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_visuals.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.slash_menu_icon_visuals_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    mindMapCanvasSlashMenuItem,
    visualWikiBoardSlashMenuItem,
    calloutSlashMenuItem,
    dividerSlashMenuItem,
    quoteSlashMenuItem,
  ],
);

MobileSelectionMenuItem advancedMobileSlashMenuItem = MobileSelectionMenuItem(
  getName: LocaleKeys.document_slashMenu_name_advanced.tr,
  handler: _handler,
  icon: (_, isSelected, style) => SelectableSvgWidget(
    data: FlowySvgs.drag_element_s,
    isSelected: isSelected,
    style: style,
  ),
  nameBuilder: slashMenuItemNameBuilder,
  children: [
    codeBlockSlashMenuItem,
    mathEquationSlashMenuItem,
    inlineMathSlashMenuItem,
    tabbedBlockSlashMenuItem,
    mermaidBlockSlashMenuItem,
    htmlEmbedSlashMenuItem,
    sheetSlashMenuItem,
    chartEmbedSlashMenuItem,
    calendarMeetingsSlashMenuItem,
    globalTasksSlashMenuItem,
    habitTrackerSlashMenuItem,
    counterBlockSlashMenuItem,
    cardSlashMenuItem,
    cardGroupSlashMenuItem,
  ],
);
