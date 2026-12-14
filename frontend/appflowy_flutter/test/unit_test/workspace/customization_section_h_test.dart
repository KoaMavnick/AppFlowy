import 'dart:io';

import 'package:appflowy/workspace/application/settings/appearance/custom_font_service.dart';
import 'package:appflowy/workspace/application/settings/appearance/custom_theme_service.dart';
import 'package:appflowy/workspace/application/sidebar/sidebar_customization_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Sidebar customization toggles, reorders & persists sections and icon style', () async {
    final svc = SidebarCustomizationService.instance;
    await svc.resetDefaults();
    await svc.toggleVisibility(SidebarSectionId.trash, false);
    await svc.moveOrder(1, 0); // promote Recent above Favorites
    await svc.setIconStyle(SidebarIconStyle.outline);

    final reloaded = await svc.load();
    expect(reloaded.isVisible(SidebarSectionId.trash), isFalse);
    expect(reloaded.order.first, SidebarSectionId.recent);
    expect(reloaded.iconStyle, SidebarIconStyle.outline);
  });

  test('System font fc-list parser & custom font file upload persist locally', () async {
    final families = CustomFontService.parseFcListFamilies(
      'Inter,Inter SemiBold\nLora\n"JetBrains Mono"\nInter\n',
    );
    expect(families, containsAll(['Inter', 'JetBrains Mono', 'Lora']));
    expect(CustomFontService.filterFonts(families, 'jet'), ['JetBrains Mono']);

    expect(CustomFontService.isSupportedFontFile('my_font.ttf'), isTrue);
    expect(CustomFontService.isSupportedFontFile('my_font.otf'), isTrue);
    expect(CustomFontService.isSupportedFontFile('my_font.woff2'), isTrue);
    expect(CustomFontService.isSupportedFontFile('readme.txt'), isFalse);

    final tmpDir = await Directory.systemTemp.createTemp('notely_fonts_test');
    final fakeFont = File('${tmpDir.path}/StorySerif.ttf');
    await fakeFont.writeAsBytes([0, 1, 0, 0]);
    final entry = await CustomFontService.instance.uploadCustomFontFile(
      fakeFont.path,
      storageDirOverride: tmpDir,
    );
    expect(entry, isNotNull);
    expect(entry!.family, 'StorySerif');
    expect(File(entry.filePath).existsSync(), isTrue);

    await CustomFontService.instance.setPageFont('page_123', 'StorySerif');
    expect(
      await CustomFontService.instance.getPageFont('page_123'),
      'StorySerif',
    );
    await tmpDir.delete(recursive: true);
  });

  test('Curated accent choice persists locally', () async {
    await CustomThemeService.instance.setCuratedAccent(const Color(0xFF2F6F5E));
    final loaded = await CustomThemeService.instance.loadCuratedAccent();
    expect(loaded, const Color(0xFF2F6F5E));
  });
}
