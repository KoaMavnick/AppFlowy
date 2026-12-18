import 'package:appflowy/workspace/application/settings/appearance/custom_theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 4 - Accent Colour & WCAG AA Contrast', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      CustomThemeService.instance.clearMemoryCache();
    });

    test('parses #RRGGBB / RRGGBB / 0xAARRGGBB hex codes and formats RGB', () {
      expect(CustomThemeService.tryParseHex('#2383E2'), const Color(0xFF2383E2));
      expect(CustomThemeService.tryParseHex('1a6dc4'), const Color(0xFF1A6DC4));
      expect(
        CustomThemeService.toHexRgb(const Color(0xFF2383E2)),
        '#2383E2',
      );
      expect(CustomThemeService.tryParseHex('invalid'), isNull);
    });

    test('ensureWcagAaAccent adjusts low-contrast colors to >= 4.5:1 on light & dark',
        () {
      // Pale yellow fails contrast on white and dark gray fails on black.
      const paleYellow = Color(0xFFFFFF99);
      const lightSurface = Color(0xFFFCFBF8);
      final adjustedLight = CustomThemeService.ensureWcagAaAccent(
        paleYellow,
        background: lightSurface,
      );
      expect(
        CustomThemeService.contrastRatio(adjustedLight, lightSurface),
        greaterThanOrEqualTo(4.5),
      );

      const deepNavy = Color(0xFF111133);
      const darkSurface = Color(0xFF0E0E0E);
      final adjustedDark = CustomThemeService.ensureWcagAaAccent(
        deepNavy,
        background: darkSurface,
      );
      expect(
        CustomThemeService.contrastRatio(adjustedDark, darkSurface),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('applyAccentOverride injects WCAG AA accent tokens into AppTheme', () {
      final base = CustomThemeService.curatedPresets.first.toAppTheme();
      final updated = CustomThemeService.instance.applyAccentOverride(
        base,
        const Color(0xFFCCCCCC),
      );

      expect(
        CustomThemeService.contrastRatio(
          updated.lightTheme.primary,
          updated.lightTheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        CustomThemeService.contrastRatio(
          updated.darkTheme.primary,
          updated.darkTheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(updated.lightTheme.primary, equals(updated.lightTheme.main1));
    });
  });
}
