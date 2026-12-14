import 'dart:convert';

import 'package:flowy_infra/colorscheme/colorscheme.dart';
import 'package:flowy_infra/colorscheme/default_colorscheme.dart';
import 'package:flowy_infra/theme.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemePaletteTokens {
  const ThemePaletteTokens({
    required this.surface,
    required this.sidebarBg,
    required this.cardBg,
    required this.border,
    required this.hover,
    required this.text,
    required this.mutedText,
    required this.accent,
  });

  factory ThemePaletteTokens.fromJson(Map<String, dynamic> json) {
    return ThemePaletteTokens(
      surface: Color((json['surface'] as num?)?.toInt() ?? 0xFF191919),
      sidebarBg: Color((json['sidebarBg'] as num?)?.toInt() ?? 0xFF202020),
      cardBg: Color((json['cardBg'] as num?)?.toInt() ?? 0xFF252525),
      border: Color((json['border'] as num?)?.toInt() ?? 0xFF2F2F2F),
      hover: Color((json['hover'] as num?)?.toInt() ?? 0xFF2C2C2C),
      text: Color((json['text'] as num?)?.toInt() ?? 0xFFEBEBEB),
      mutedText: Color((json['mutedText'] as num?)?.toInt() ?? 0xFF9B9A97),
      accent: Color((json['accent'] as num?)?.toInt() ?? 0xFF2383E2),
    );
  }

  final Color surface;
  final Color sidebarBg;
  final Color cardBg;
  final Color border;
  final Color hover;
  final Color text;
  final Color mutedText;
  final Color accent;

  ThemePaletteTokens copyWith({
    Color? surface,
    Color? sidebarBg,
    Color? cardBg,
    Color? border,
    Color? hover,
    Color? text,
    Color? mutedText,
    Color? accent,
  }) {
    return ThemePaletteTokens(
      surface: surface ?? this.surface,
      sidebarBg: sidebarBg ?? this.sidebarBg,
      cardBg: cardBg ?? this.cardBg,
      border: border ?? this.border,
      hover: hover ?? this.hover,
      text: text ?? this.text,
      mutedText: mutedText ?? this.mutedText,
      accent: accent ?? this.accent,
    );
  }

  static int colorToInt(Color c) =>
      (((c.a * 255.0).round() & 0xff) << 24) |
      (((c.r * 255.0).round() & 0xff) << 16) |
      (((c.g * 255.0).round() & 0xff) << 8) |
      ((c.b * 255.0).round() & 0xff);

  Map<String, dynamic> toJson() => {
        'surface': colorToInt(surface),
        'sidebarBg': colorToInt(sidebarBg),
        'cardBg': colorToInt(cardBg),
        'border': colorToInt(border),
        'hover': colorToInt(hover),
        'text': colorToInt(text),
        'mutedText': colorToInt(mutedText),
        'accent': colorToInt(accent),
      };

  FlowyColorScheme toFlowyColorScheme({required bool isDark}) {
    const fallbackLight = DefaultColorScheme.light();
    const fallbackDark = DefaultColorScheme.dark();
    final fb = isDark ? fallbackDark : fallbackLight;
    final hoverTint = accent.withValues(alpha: isDark ? 0.22 : 0.12);
    return FlowyColorScheme(
      surface: surface,
      hover: hover,
      selector: hover,
      red: fb.red,
      yellow: fb.yellow,
      green: fb.green,
      shader1: isDark ? surface : text,
      shader2: isDark ? sidebarBg : mutedText,
      shader3: isDark ? border : mutedText,
      shader4: border,
      shader5: isDark ? text : border,
      shader6: isDark ? text : cardBg,
      shader7: isDark ? Colors.white : text,
      bg1: sidebarBg,
      bg2: hover,
      bg3: accent,
      bg4: fb.bg4,
      tint1: fb.tint1,
      tint2: fb.tint2,
      tint3: fb.tint3,
      tint4: fb.tint4,
      tint5: fb.tint5,
      tint6: fb.tint6,
      tint7: fb.tint7,
      tint8: fb.tint8,
      tint9: hoverTint,
      main1: accent,
      main2: accent.withValues(alpha: 0.88),
      shadow: fb.shadow,
      sidebarBg: sidebarBg,
      divider: border,
      topbarBg: surface,
      icon: text,
      text: text,
      secondaryText: mutedText,
      strongText: isDark ? Colors.white : text,
      input: cardBg,
      hint: mutedText,
      primary: accent,
      onPrimary: Colors.white,
      hoverBG1: hover,
      hoverBG2: hover,
      hoverBG3: hover,
      hoverFG: text,
      questionBubbleBG: cardBg,
      progressBarBGColor: border,
      toolbarColor: cardBg,
      toggleButtonBGColor: border,
      calendarWeekendBGColor: isDark ? sidebarBg : cardBg,
      gridRowCountColor: mutedText,
      borderColor: border,
      scrollbarColor: text.withValues(alpha: 0.22),
      scrollbarHoverColor: text.withValues(alpha: 0.45),
      lightIconColor: mutedText,
      toolbarHoverColor: hover,
    );
  }
}

class CustomThemeDefinition {
  const CustomThemeDefinition({
    required this.name,
    required this.light,
    required this.dark,
  });

  factory CustomThemeDefinition.fromJson(Map<String, dynamic> json) {
    return CustomThemeDefinition(
      name: json['name'] as String? ?? 'Custom Theme',
      light: ThemePaletteTokens.fromJson(
        json['light'] as Map<String, dynamic>? ?? const {},
      ),
      dark: ThemePaletteTokens.fromJson(
        json['dark'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }

  final String name;
  final ThemePaletteTokens light;
  final ThemePaletteTokens dark;

  AppTheme toAppTheme() => AppTheme(
        builtIn: false,
        themeName: name,
        lightTheme: light.toFlowyColorScheme(isDark: false),
        darkTheme: dark.toFlowyColorScheme(isDark: true),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'light': light.toJson(),
        'dark': dark.toJson(),
      };
}

/// Offline store for user-defined semantic themes plus curated Notion-inspired
/// presets (Charcoal Dark / Warm Paper / OLED Pitch Black / Nord Slate).
class CustomThemeService {
  CustomThemeService._();

  static final CustomThemeService instance = CustomThemeService._();
  static const String _storageKey = 'notely_custom_themes_v1';

  static final List<CustomThemeDefinition> curatedPresets = [
    const CustomThemeDefinition(
      name: 'Notion Warm & OLED',
      light: ThemePaletteTokens(
        surface: Color(0xFFFCFBF8),
        sidebarBg: Color(0xFFF4F2ED),
        cardBg: Color(0xFFECEAE3),
        border: Color(0xFFE3E0D7),
        hover: Color(0xFFE9E6DE),
        text: Color(0xFF33312C),
        mutedText: Color(0xFF75726A),
        accent: Color(0xFF2383E2),
      ),
      dark: ThemePaletteTokens(
        surface: Color(0xFF0E0E0E),
        sidebarBg: Color(0xFF141414),
        cardBg: Color(0xFF1C1C1C),
        border: Color(0xFF282828),
        hover: Color(0xFF232323),
        text: Color(0xFFEAEAEA),
        mutedText: Color(0xFF8E8D8A),
        accent: Color(0xFF2383E2),
      ),
    ),
    const CustomThemeDefinition(
      name: 'Nord Neutral',
      light: ThemePaletteTokens(
        surface: Color(0xFFECEFF4),
        sidebarBg: Color(0xFFE5E9F0),
        cardBg: Color(0xFFD8DEE9),
        border: Color(0xFFCFD6E2),
        hover: Color(0xFFDCE2EC),
        text: Color(0xFF2E3440),
        mutedText: Color(0xFF4C566A),
        accent: Color(0xFF5E81AC),
      ),
      dark: ThemePaletteTokens(
        surface: Color(0xFF2E3440),
        sidebarBg: Color(0xFF272C36),
        cardBg: Color(0xFF3B4252),
        border: Color(0xFF434C5E),
        hover: Color(0xFF434C5E),
        text: Color(0xFFECEFF4),
        mutedText: Color(0xFFD8DEE9),
        accent: Color(0xFF88C0D0),
      ),
    ),
  ];

  static const String _accentStorageKey = 'notely_curated_accent_v1';

  static const List<(String, Color)> curatedAccents = [
    ('Notely Blue', Color(0xFF1A6DC4)),
    ('Graphite', Color(0xFF4B5563)),
    ('Sage', Color(0xFF2F6F5E)),
    ('Amber', Color(0xFFA16207)),
    ('Plum', Color(0xFF6D4C7D)),
  ];

  final Map<String, CustomThemeDefinition> _cache = {};
  bool _loaded = false;
  Color? _curatedAccentOverride;

  Future<Color?> loadCuratedAccent() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getInt(_accentStorageKey);
    _curatedAccentOverride = val != null ? Color(val) : null;
    return _curatedAccentOverride;
  }

  Future<void> setCuratedAccent(Color? color) async {
    _curatedAccentOverride = color;
    final prefs = await SharedPreferences.getInstance();
    if (color == null) {
      await prefs.remove(_accentStorageKey);
    } else {
      await prefs.setInt(_accentStorageKey, ThemePaletteTokens.colorToInt(color));
    }
  }

  Future<List<CustomThemeDefinition>> loadCustomThemes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    _cache.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        for (final item in list.whereType<Map<String, dynamic>>()) {
          final def = CustomThemeDefinition.fromJson(item);
          _cache[def.name] = def;
        }
      } catch (_) {}
    }
    _loaded = true;
    return _cache.values.toList();
  }

  Future<void> saveCustomTheme(CustomThemeDefinition def) async {
    if (!_loaded) {
      await loadCustomThemes();
    }
    _cache[def.name] = def;
    await _persist();
  }

  Future<void> deleteCustomTheme(String name) async {
    if (!_loaded) {
      await loadCustomThemes();
    }
    _cache.remove(name);
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_cache.values.map((t) => t.toJson()).toList()),
    );
  }

  Future<AppTheme?> resolveThemeByName(String name) async {
    if (!_loaded) {
      await loadCustomThemes();
    }
    final custom = _cache[name];
    if (custom != null) return custom.toAppTheme();
    for (final p in curatedPresets) {
      if (p.name == name) return p.toAppTheme();
    }
    return null;
  }

  @visibleForTesting
  void clearMemoryCache() {
    _cache.clear();
    _loaded = false;
  }
}
