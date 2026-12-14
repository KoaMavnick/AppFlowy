import 'dart:math' as math;
import 'dart:ui';

import 'package:appflowy/workspace/application/settings/appearance/semantic_theme_bridge.dart';
import 'package:flowy_infra/colorscheme/default_colorscheme.dart';
import 'package:flowy_infra/theme.dart';
import 'package:flutter_test/flutter_test.dart';

double _channelLuminance(double c) {
  return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color c) {
  return 0.2126 * _channelLuminance(c.r) +
      0.7152 * _channelLuminance(c.g) +
      0.0722 * _channelLuminance(c.b);
}

Color _alphaComposite(Color fg, Color bg) {
  final a = fg.a;
  if (a >= 0.999) return fg;
  return Color.from(
    alpha: 1.0,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}

double _contrastRatio(Color fg, Color bg) {
  final effectiveFg = _alphaComposite(fg, bg);
  final l1 = _relativeLuminance(effectiveFg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('Items 4 & 5 - Neutral color cleanup & WCAG AA (4.5:1) contrast audit', () {
    test('Light mode DefaultColorScheme + semantic tokens meet WCAG AA >= 4.5:1', () {
      const light = DefaultColorScheme.light();
      final theme = NotelySemanticThemeBridge.build(
        appTheme: AppTheme.fallback,
        brightness: Brightness.light,
      );

      final surfaces = [light.surface, light.sidebarBg, light.hover, light.input];
      final texts = [
        theme.textColorScheme.primary,
        theme.textColorScheme.secondary,
        theme.textColorScheme.tertiary,
        theme.textColorScheme.action,
        theme.textColorScheme.success,
        theme.textColorScheme.warning,
        theme.textColorScheme.error,
      ];

      for (final bg in surfaces) {
        for (final fg in texts) {
          expect(
            _contrastRatio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'Light fg $fg on bg $bg failed WCAG AA 4.5:1',
          );
        }
      }

      // White text on primary CTA buttons
      expect(
        _contrastRatio(theme.textColorScheme.onFill, theme.fillColorScheme.themeThick),
        greaterThanOrEqualTo(4.5),
      );

      // Muted Notion-style select/tag fills with body text
      final tints = [
        light.tint1,
        light.tint2,
        light.tint3,
        light.tint4,
        light.tint5,
        light.tint6,
        light.tint7,
        light.tint8,
        light.tint9,
      ];
      for (final tint in tints) {
        expect(
          _contrastRatio(light.text, tint),
          greaterThanOrEqualTo(4.5),
          reason: 'Light text on tint pill $tint failed WCAG AA 4.5:1',
        );
      }
    });

    test('Dark mode DefaultColorScheme + semantic tokens meet WCAG AA >= 4.5:1', () {
      const dark = DefaultColorScheme.dark();
      final theme = NotelySemanticThemeBridge.build(
        appTheme: AppTheme.fallback,
        brightness: Brightness.dark,
      );

      final surfaces = [dark.surface, dark.sidebarBg, dark.input, dark.hover];
      final texts = [
        theme.textColorScheme.primary,
        theme.textColorScheme.secondary,
        theme.textColorScheme.tertiary,
        theme.textColorScheme.action,
        theme.textColorScheme.success,
        theme.textColorScheme.warning,
        theme.textColorScheme.error,
      ];

      for (final bg in surfaces) {
        for (final fg in texts) {
          expect(
            _contrastRatio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'Dark fg $fg on bg $bg failed WCAG AA 4.5:1',
          );
        }
      }

      // White text on primary CTA buttons
      expect(
        _contrastRatio(theme.textColorScheme.onFill, theme.fillColorScheme.themeThick),
        greaterThanOrEqualTo(4.5),
      );

      // Muted dark select/tag fills (alpha-composited on surface) with body text
      final tints = [
        dark.tint1,
        dark.tint2,
        dark.tint3,
        dark.tint4,
        dark.tint5,
        dark.tint6,
        dark.tint7,
        dark.tint8,
        dark.tint9,
      ];
      for (final tint in tints) {
        final compositeBg = _alphaComposite(tint, dark.surface);
        expect(
          _contrastRatio(dark.text, compositeBg),
          greaterThanOrEqualTo(4.5),
          reason: 'Dark text on tint pill $tint failed WCAG AA 4.5:1',
        );
      }
    });
  });
}
