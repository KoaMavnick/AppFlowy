import 'package:flutter/material.dart';

import 'colorscheme.dart';

class ColorSchemeConstants {
  static const white = Color(0xFFFFFFFF);
  static const lightHover = Color(0xFFEFEFED);
  static const lightSelector = Color(0xFFF1F1EF);
  static const lightBg1 = Color(0xFFF7F7F5);
  static const lightBg2 = Color(0x0D37352F);
  static const lightShader1 = Color(0xFF37352F);
  static const lightShader3 = Color(0xFF787774);
  static const lightShader5 = Color(0xFFE3E2E0);
  static const lightShader6 = Color(0xFFF1F1EF);
  static const lightMain1 = Color(0xFF2383E2);
  static const lightTint9 = Color(0xFFE8F2FC);
  static const darkShader1 = Color(0xFF191919);
  static const darkShader2 = Color(0xFF191919);
  static const darkShader3 = Color(0xFF2F2F2F);
  static const darkShader5 = Color(0xFFEBEBEB);
  static const darkShader6 = Color(0xFFF5F5F5);
  static const darkMain1 = Color(0xFF2383E2);
  static const darkMain2 = Color(0xFF2383E2);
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
          red: const Color(0xFFEB5757),
          yellow: const Color(0xFFF2C94C),
          green: const Color(0xFF27AE60),
          shader1: ColorSchemeConstants.lightShader1,
          shader2: const Color(0xFF5A5852),
          shader3: ColorSchemeConstants.lightShader3,
          shader4: const Color(0xFFC4C3BF),
          shader5: ColorSchemeConstants.lightShader5,
          shader6: ColorSchemeConstants.lightShader6,
          shader7: ColorSchemeConstants.lightShader1,
          bg1: ColorSchemeConstants.lightBg1,
          bg2: ColorSchemeConstants.lightBg2,
          bg3: const Color(0xFFE5E5E3),
          bg4: const Color(0xFF2C144B),
          tint1: const Color(0xFFF3ECF8),
          tint2: const Color(0xFFFBEBF5),
          tint3: const Color(0xFFFCECEC),
          tint4: const Color(0xFFFAEEE4),
          tint5: const Color(0xFFFBF3DB),
          tint6: const Color(0xFFF1F7E7),
          tint7: const Color(0xFFEBF5EE),
          tint8: const Color(0xFFE9F4F2),
          tint9: ColorSchemeConstants.lightTint9,
          main1: ColorSchemeConstants.lightMain1,
          main2: const Color(0xFF1A73D1),
          shadow: const Color.fromRGBO(15, 15, 15, 0.10),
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
          lightIconColor: const Color(0xFF787774),
          toolbarHoverColor: const Color(0xFFEFEFED),
        );

  const DefaultColorScheme.dark()
      : super(
          surface: ColorSchemeConstants.darkShader1,
          hover: const Color(0xFF2C2C2C),
          selector: const Color(0xFF2C2C2C),
          red: const Color(0xFFEB5757),
          yellow: const Color(0xFFF2C94C),
          green: const Color(0xFF34A853),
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
          bg4: const Color(0xFF2C144B),
          tint1: const Color(0x406A4C93),
          tint2: const Color(0x409E4784),
          tint3: const Color(0x40A64B5A),
          tint4: const Color(0x40B06D3E),
          tint5: const Color(0x40A38A3A),
          tint6: const Color(0x406D8B4C),
          tint7: const Color(0x40448A5B),
          tint8: const Color(0x403D8C85),
          tint9: const Color(0x402383E2),
          main1: ColorSchemeConstants.darkMain2,
          main2: const Color(0xFF2E8BE6),
          shadow: const Color(0x80000000),
          sidebarBg: const Color(0xFF202020),
          divider: ColorSchemeConstants.darkBorderColor,
          topbarBg: ColorSchemeConstants.darkShader1,
          icon: const Color(0xFFD3D3D1),
          text: ColorSchemeConstants.darkShader5,
          secondaryText: const Color(0xFF9B9A97),
          strongText: Colors.white,
          input: ColorSchemeConstants.darkInput,
          hint: const Color(0xFF7D7C78),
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
          gridRowCountColor: const Color(0xFF9B9A97),
          borderColor: ColorSchemeConstants.darkBorderColor,
          scrollbarColor: const Color(0x2EFFFFFF),
          scrollbarHoverColor: const Color(0x5AFFFFFF),
          lightIconColor: const Color(0xFF9B9A97),
          toolbarHoverColor: const Color(0xFF2C2C2C),
        );
}
