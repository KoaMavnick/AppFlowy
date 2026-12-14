import 'package:flutter/material.dart';

import 'colorscheme.dart';

class ColorSchemeConstants {
  static const white = Color(0xFFFFFFFF);
  static const lightHover = Color(0xFFEFEFED);
  static const lightSelector = Color(0xFFF1F1EF);
  static const lightBg1 = Color(0xFFF7F7F5);
  static const lightBg2 = Color(0x0D37352F);
  static const lightShader1 = Color(0xFF37352F);
  // #63625F ensures >= 4.5:1 WCAG AA contrast on both #FFFFFF and #F7F7F5.
  static const lightShader3 = Color(0xFF63625F);
  static const lightShader5 = Color(0xFFE3E2E0);
  static const lightShader6 = Color(0xFFF1F1EF);
  // Single calm editorial blue accent with >= 5.1:1 contrast against white.
  static const lightMain1 = Color(0xFF1A6DC4);
  static const lightTint9 = Color(0xFFE8F1FA);
  static const darkShader1 = Color(0xFF191919);
  static const darkShader2 = Color(0xFF191919);
  static const darkShader3 = Color(0xFF2F2F2F);
  static const darkShader5 = Color(0xFFEBEBEB);
  static const darkShader6 = Color(0xFFF5F5F5);
  static const darkMain1 = Color(0xFF1A6DC4);
  static const darkMain2 = Color(0xFF1A6DC4);
  static const darkInput = Color(0xFF252525);
  static const lightBorderColor = Color(0xFFE9E9E7);
  static const darkBorderColor = Color(0xFF2F2F2F);
}

class DefaultColorScheme extends FlowyColorScheme {
  const DefaultColorScheme.light()
      : super(
          surface: ColorSchemeConstants.white,
          hover: ColorSchemeConstants.lightHover,
          selector: ColorSchemeConstants.lightSelector,
          red: const Color(0xFFC43838),
          yellow: const Color(0xFF8C6200),
          green: const Color(0xFF1B7A43),
          shader1: ColorSchemeConstants.lightShader1,
          shader2: const Color(0xFF54524C),
          shader3: ColorSchemeConstants.lightShader3,
          shader4: const Color(0xFFC4C3BF),
          shader5: ColorSchemeConstants.lightShader5,
          shader6: ColorSchemeConstants.lightShader6,
          shader7: ColorSchemeConstants.lightShader1,
          bg1: ColorSchemeConstants.lightBg1,
          bg2: ColorSchemeConstants.lightBg2,
          bg3: const Color(0xFFE5E5E3),
          bg4: const Color(0xFF2C2C2C),
          tint1: const Color(0xFFF1EEF6),
          tint2: const Color(0xFFF6EFF2),
          tint3: const Color(0xFFF8EDED),
          tint4: const Color(0xFFF7F0E8),
          tint5: const Color(0xFFF7F3E3),
          tint6: const Color(0xFFEFF4E8),
          tint7: const Color(0xFFEAF3EE),
          tint8: const Color(0xFFEAEFF2),
          tint9: ColorSchemeConstants.lightTint9,
          main1: ColorSchemeConstants.lightMain1,
          main2: const Color(0xFF155CA8),
          shadow: const Color.fromRGBO(15, 15, 15, 0.08),
          sidebarBg: ColorSchemeConstants.lightBg1,
          divider: ColorSchemeConstants.lightBorderColor,
          topbarBg: ColorSchemeConstants.white,
          icon: ColorSchemeConstants.lightShader1,
          text: ColorSchemeConstants.lightShader1,
          secondaryText: ColorSchemeConstants.lightShader3,
          strongText: const Color(0xFF1F1E1B),
          input: ColorSchemeConstants.white,
          hint: ColorSchemeConstants.lightShader3,
          primary: ColorSchemeConstants.lightMain1,
          onPrimary: ColorSchemeConstants.white,
          hoverBG1: const Color(0xFFEFEFED),
          hoverBG2: ColorSchemeConstants.lightHover,
          hoverBG3: ColorSchemeConstants.lightShader6,
          hoverFG: ColorSchemeConstants.lightShader1,
          questionBubbleBG: ColorSchemeConstants.lightSelector,
          progressBarBGColor: ColorSchemeConstants.lightTint9,
          toolbarColor: ColorSchemeConstants.lightShader1,
          toggleButtonBGColor: ColorSchemeConstants.lightShader5,
          calendarWeekendBGColor: const Color(0xFFFAFAFA),
          gridRowCountColor: ColorSchemeConstants.lightShader3,
          borderColor: ColorSchemeConstants.lightBorderColor,
          scrollbarColor: const Color(0x2837352F),
          scrollbarHoverColor: const Color(0x5537352F),
          lightIconColor: ColorSchemeConstants.lightShader3,
          toolbarHoverColor: const Color(0xFFEFEFED),
        );

  const DefaultColorScheme.dark()
      : super(
          surface: ColorSchemeConstants.darkShader1,
          hover: const Color(0xFF2C2C2C),
          selector: const Color(0xFF2C2C2C),
          red: const Color(0xFFF07171),
          yellow: const Color(0xFFE5B549),
          green: const Color(0xFF46B872),
          shader1: ColorSchemeConstants.darkShader1,
          shader2: const Color(0xFF202020),
          shader3: ColorSchemeConstants.darkShader3,
          shader4: const Color(0xFF5A5A5A),
          shader5: ColorSchemeConstants.darkShader5,
          shader6: ColorSchemeConstants.darkShader6,
          shader7: ColorSchemeConstants.white,
          bg1: const Color(0xFF202020),
          bg2: const Color(0xFF2C2C2C),
          bg3: ColorSchemeConstants.darkMain1,
          bg4: const Color(0xFF2C2C2C),
          tint1: const Color(0x336E6385),
          tint2: const Color(0x338A5C70),
          tint3: const Color(0x338F5656),
          tint4: const Color(0x33916D4A),
          tint5: const Color(0x338A7B45),
          tint6: const Color(0x335F7A52),
          tint7: const Color(0x33477A60),
          tint8: const Color(0x33476C7A),
          tint9: const Color(0x333B6B99),
          main1: ColorSchemeConstants.darkMain2,
          main2: const Color(0xFF257AD4),
          shadow: const Color(0x80000000),
          sidebarBg: const Color(0xFF202020),
          divider: ColorSchemeConstants.darkBorderColor,
          topbarBg: ColorSchemeConstants.darkShader1,
          icon: const Color(0xFFD3D3D1),
          text: ColorSchemeConstants.darkShader5,
          secondaryText: const Color(0xFFA1A09D),
          strongText: Colors.white,
          input: ColorSchemeConstants.darkInput,
          hint: const Color(0xFF989794),
          primary: ColorSchemeConstants.darkMain2,
          onPrimary: Colors.white,
          hoverBG1: const Color(0x14FFFFFF),
          hoverBG2: const Color(0xFF2E2E2E),
          hoverBG3: const Color(0xFF2A2A2A),
          hoverFG: const Color(0xFFEBEBEB),
          questionBubbleBG: const Color(0xFF252525),
          progressBarBGColor: const Color(0xFF2F2F2F),
          toolbarColor: const Color(0xFF252525),
          toggleButtonBGColor: const Color(0xFF555555),
          calendarWeekendBGColor: const Color(0xFF1D1D1D),
          gridRowCountColor: const Color(0xFFA1A09D),
          borderColor: ColorSchemeConstants.darkBorderColor,
          scrollbarColor: const Color(0x2EFFFFFF),
          scrollbarHoverColor: const Color(0x5AFFFFFF),
          lightIconColor: const Color(0xFFA1A09D),
          toolbarHoverColor: const Color(0xFF2C2C2C),
        );
}
