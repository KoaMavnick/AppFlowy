import 'package:appflowy/workspace/application/settings/appearance/custom_theme_service.dart';
import 'package:appflowy/workspace/application/settings/appearance/semantic_theme_bridge.dart';
import 'package:flowy_infra/colorscheme/default_colorscheme.dart';
import 'package:flowy_infra/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 4 - Unified Semantic Theme Tokens & Custom Themes', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CustomThemeService.instance.clearMemoryCache();
    });

    test('Default Light and Dark schemes match Notion-inspired neutral tokens',
        () {
      const light = DefaultColorScheme.light();
      const dark = DefaultColorScheme.dark();

      expect(light.surface, const Color(0xFFFFFFFF));
      expect(light.sidebarBg, const Color(0xFFF7F7F5));
      expect(light.borderColor, const Color(0xFFE9E9E7));
      expect(light.text, const Color(0xFF37352F));

      expect(dark.surface, const Color(0xFF191919));
      expect(dark.sidebarBg, const Color(0xFF202020));
      expect(dark.input, const Color(0xFF252525));
      expect(dark.borderColor, const Color(0xFF2F2F2F));
      expect(dark.text, const Color(0xFFEBEBEB));
      expect(dark.secondaryText, const Color(0xFFA1A09D));
    });

    test('NotelySemanticThemeBridge synchronizes AppFlowyThemeData tokens', () {
      final lightUi = NotelySemanticThemeBridge.build(
        appTheme: AppTheme.fallback,
        brightness: Brightness.light,
      );
      expect(lightUi.surfaceColorScheme.primary, const Color(0xFFFFFFFF));
      expect(lightUi.surfaceColorScheme.layer01, const Color(0xFFF7F7F5));

      final darkUi = NotelySemanticThemeBridge.build(
        appTheme: AppTheme.fallback,
        brightness: Brightness.dark,
      );
      expect(darkUi.surfaceColorScheme.primary, const Color(0xFF191919));
      expect(darkUi.surfaceColorScheme.layer01, const Color(0xFF202020));
      expect(darkUi.textColorScheme.primary, const Color(0xFFEBEBEB));
    });

    test('CustomThemeService saves, resolves, and deletes custom themes offline',
        () async {
      final def = CustomThemeService.curatedPresets.first;
      final saved = CustomThemeDefinition(
        name: 'Custom Obsidian Gray',
        light: def.light,
        dark: def.dark.copyWith(accent: const Color(0xFF16A34A)),
      );
      await CustomThemeService.instance.saveCustomTheme(saved);
      CustomThemeService.instance.clearMemoryCache();

      final resolved = await CustomThemeService.instance
          .resolveThemeByName('Custom Obsidian Gray');
      expect(resolved, isNotNull);
      expect(resolved!.darkTheme.primary, const Color(0xFF16A34A));

      await CustomThemeService.instance
          .deleteCustomTheme('Custom Obsidian Gray');
      final afterDelete = await CustomThemeService.instance
          .resolveThemeByName('Custom Obsidian Gray');
      expect(afterDelete, isNull);
    });
  });
}
