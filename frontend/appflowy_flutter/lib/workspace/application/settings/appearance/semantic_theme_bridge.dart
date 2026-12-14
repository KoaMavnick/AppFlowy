import 'package:appflowy_ui/appflowy_ui.dart';
import 'package:flowy_infra/colorscheme/colorscheme.dart';
import 'package:flowy_infra/theme.dart';
import 'package:flutter/material.dart';

/// Builds a unified [AppFlowyThemeData] token tree directly from any active
/// [AppTheme] ([FlowyColorScheme]) + [Brightness] so `AppFlowyTheme.of(context)`
/// and `AFThemeExtension.of(context)` always share exact semantic tokens.
class NotelySemanticThemeBridge {
  const NotelySemanticThemeBridge._();

  static AppFlowyThemeData build({
    required AppTheme appTheme,
    required Brightness brightness,
    String? fontFamily,
  }) {
    final isLight = brightness == Brightness.light;
    final base = isLight
        ? AppFlowyDefaultTheme().light(fontFamily: fontFamily)
        : AppFlowyDefaultTheme().dark(fontFamily: fontFamily);
    final cs = isLight ? appTheme.lightTheme : appTheme.darkTheme;

    return AppFlowyThemeData(
      textStyle: base.textStyle,
      textColorScheme: _buildTextColors(cs, base.textColorScheme),
      iconColorScheme: _buildIconColors(cs, base.iconColorScheme),
      borderColorScheme: _buildBorderColors(cs, base.borderColorScheme),
      fillColorScheme: _buildFillColors(cs, base.fillColorScheme, isLight),
      surfaceColorScheme: _buildSurfaceColors(cs, base.surfaceColorScheme),
      surfaceContainerColorScheme: AppFlowySurfaceContainerColorScheme(
        layer01: cs.sidebarBg,
        layer02: cs.input,
        layer03: cs.hover,
      ),
      backgroundColorScheme: AppFlowyBackgroundColorScheme(
        primary: cs.surface,
      ),
      badgeColorScheme: base.badgeColorScheme,
      brandColorScheme: base.brandColorScheme,
      otherColorsColorScheme: base.otherColorsColorScheme,
      borderRadius: base.borderRadius,
      spacing: base.spacing,
      shadow: base.shadow,
    );
  }

  static AppFlowyTextColorScheme _buildTextColors(
    FlowyColorScheme cs,
    AppFlowyTextColorScheme base,
  ) {
    return AppFlowyTextColorScheme(
      primary: cs.text,
      secondary: cs.secondaryText,
      tertiary: cs.hint,
      quaternary: cs.borderColor,
      onFill: cs.onPrimary,
      action: cs.primary,
      actionHover: cs.main2,
      info: cs.primary,
      infoHover: cs.main2,
      success: cs.green,
      successHover: cs.green,
      warning: cs.yellow,
      warningHover: cs.yellow,
      error: cs.red,
      errorHover: cs.red,
      featured: base.featured,
      featuredHover: base.featuredHover,
    );
  }

  static AppFlowyIconColorScheme _buildIconColors(
    FlowyColorScheme cs,
    AppFlowyIconColorScheme base,
  ) {
    return AppFlowyIconColorScheme(
      primary: cs.icon,
      secondary: cs.lightIconColor,
      tertiary: cs.hint,
      quaternary: cs.borderColor,
      infoThick: cs.primary,
      infoThickHover: cs.main2,
      successThick: cs.green,
      successThickHover: cs.green,
      warningThick: cs.yellow,
      warningThickHover: cs.yellow,
      errorThick: cs.red,
      errorThickHover: cs.red,
      featuredThick: base.featuredThick,
      featuredThickHover: base.featuredThickHover,
      onFill: cs.onPrimary,
    );
  }

  static AppFlowyBorderColorScheme _buildBorderColors(
    FlowyColorScheme cs,
    AppFlowyBorderColorScheme base,
  ) {
    return AppFlowyBorderColorScheme(
      primary: cs.borderColor,
      primaryHover: cs.shader4,
      secondary: cs.secondaryText,
      secondaryHover: cs.text,
      tertiary: cs.text,
      tertiaryHover: cs.strongText,
      themeThick: cs.primary,
      themeThickHover: cs.main2,
      infoThick: cs.primary,
      infoThickHover: cs.main2,
      successThick: cs.green,
      successThickHover: cs.green,
      warningThick: cs.yellow,
      warningThickHover: cs.yellow,
      errorThick: cs.red,
      errorThickHover: cs.red,
      featuredThick: base.featuredThick,
      featuredThickHover: base.featuredThickHover,
    );
  }

  static AppFlowyFillColorScheme _buildFillColors(
    FlowyColorScheme cs,
    AppFlowyFillColorScheme base,
    bool isLight,
  ) {
    final hoverOverlay = isLight
        ? const Color(0x0A37352F)
        : const Color(0x12FFFFFF);
    final strongHoverOverlay = isLight
        ? const Color(0x1437352F)
        : const Color(0x1FFFFFFF);
    return AppFlowyFillColorScheme(
      primary: cs.input,
      primaryHover: cs.hover,
      secondary: cs.hover,
      secondaryHover: cs.selector,
      tertiary: cs.secondaryText,
      tertiaryHover: cs.text,
      quaternary: cs.text,
      quaternaryHover: cs.strongText,
      content: Colors.transparent,
      contentHover: hoverOverlay,
      contentVisible: hoverOverlay,
      contentVisibleHover: strongHoverOverlay,
      themeThick: cs.primary,
      themeThickHover: cs.main2,
      themeSelect: cs.primary.withValues(alpha: 0.14),
      textSelect: cs.primary.withValues(alpha: 0.22),
      infoLight: cs.tint9,
      infoLightHover: cs.tint9,
      infoThick: cs.primary,
      infoThickHover: cs.main2,
      successLight: cs.tint7,
      successLightHover: cs.tint7,
      warningLight: cs.tint5,
      warningLightHover: cs.tint5,
      errorLight: cs.tint3,
      errorLightHover: cs.tint3,
      errorThick: cs.red,
      errorThickHover: cs.red,
      errorSelect: cs.red.withValues(alpha: 0.12),
      featuredLight: cs.tint1,
      featuredLightHover: cs.tint1,
      featuredThick: base.featuredThick,
      featuredThickHover: base.featuredThickHover,
    );
  }

  static AppFlowySurfaceColorScheme _buildSurfaceColors(
    FlowyColorScheme cs,
    AppFlowySurfaceColorScheme base,
  ) {
    return AppFlowySurfaceColorScheme(
      primary: cs.surface,
      primaryHover: cs.hover,
      layer01: cs.sidebarBg,
      layer01Hover: cs.hover,
      layer02: cs.input,
      layer02Hover: cs.hover,
      layer03: cs.input,
      layer03Hover: cs.hover,
      layer04: cs.questionBubbleBG,
      layer04Hover: cs.hover,
      inverse: cs.strongText,
      secondary: cs.sidebarBg,
      overlay: base.overlay,
    );
  }
}
