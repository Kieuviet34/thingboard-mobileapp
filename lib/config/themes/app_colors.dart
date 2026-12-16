import 'package:flutter/material.dart';

/// Brand and semantic color tokens aligned with XSmartBin (`#dieu-hanh`) Light & Dark M3 themes.
class AppColors {
  AppColors._();

  // Primary Brand Colors (XSmartBin Light & Dark Accents)
  static const primaryBlue = Color(0xFF0A74C4);
  static const secondaryBlue = Color(0xFF0A8F97);
  static const accentOrange = Color(0xFFDF7618);
  static const darkPrimaryBlue = Color(0xFF4CC3FF);
  static const darkAccentInk = Color(0xFF04212F);
  static const darkAccentSoft = Color(0xFF123049);
  static const darkSecondaryTeal = Color(0xFF36C2C9);
  static const darkAccentOrange = Color(0xFFF59342);
  static const lightAccentSoft = Color(0xFFDCECF9);

  // Surface & Border Hierarchy (XSmartBin `--bg`, `--surface*`, `--line*`, `--fg*`)
  static const white = Color(0xFFFFFFFF);
  static const scaffoldBackground = Color(0xFFEEF2F7);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const lightSurface2 = Color(0xFFF1F5FA);
  static const lightSurface3 = Color(0xFFE4EBF4);
  static const lightLine = Color(0xFFD3DCE9);
  static const lightLine2 = Color(0xFFB9C6D8);
  static const lightFg = Color(0xFF122034);
  static const lightFg2 = Color(0xFF42516A);
  static const lightFg3 = Color(0xFF66758D);

  static const surfaceDark = Color(0xFF0A111E);
  static const darkBg = surfaceDark;
  static const darkSurface = Color(0xFF111B2D);
  static const darkSurface2 = Color(0xFF18243A);
  static const darkSurface3 = Color(0xFF1F2E49);
  static const darkLine = Color(0xFF26364F);
  static const darkLine2 = Color(0xFF33466A);
  static const darkFg = Color(0xFFE9EFF9);
  static const darkFg2 = Color(0xFFB4C1D8);
  static const darkFg3 = Color(0xFF8291AD);
  static const black = Color(0xFF000000);

  // Legacy / Compatibility Text Colors (prefer Theme.of(context).colorScheme in new code)
  static const textPrimary = Color(0xDE000000);
  static const textSecondary = Color(0xC2000000);
  static const textTertiary = Color(0x8A000000);
  static const textDisabled = Color(0x61000000);
  static const textWhite = Color(0xFFFFFFFF);
  static const textDark = Color(0xFF122034);

  // Legacy / Compatibility Icon Colors
  static const iconSecondary = Color(0xC2000000);
  static const iconTertiary = Color(0x8A000000);
  static const iconDisabled = Color(0x61000000);

  // Border Colors
  static const bordersLight = lightLine;
  static const borderError = Color(0xFFD63A3A);

  // State Colors
  static const textError = Color(0xFFD63A3A);
  static const notificationInfo = primaryBlue;
  static const notificationWarning = accentOrange;
  static const notificationSuccess = Color(0xFF1C9A68);
  static const notificationError = Color(0xFFD63A3A);

  // Overlay Colors
  static const bgOverlay = Color(0x61000000);
  static const cameraBackground = Color(0xFF0A111E);

  // Selection and Focus Colors
  static const selectionColor = Color(0x330A74C4);
  static const focusColor = primaryBlue;

  // Dedicated IoT Metric Colors for Telemetry Data Visualization
  static const metricVoltage = Color(0xFFF2C94C); // XSmartBin lv1
  static const metricCurrent = Color(0xFFF59342); // XSmartBin lv2
  static const metricTemperature = Color(0xFFF05D5D); // XSmartBin lv3
  static const metricHumidity = Color(0xFF4CC3FF); // XSmartBin accent
  static const metricPressure = Color(0xFF0A74C4); // XSmartBin light accent
  static const metricPower = Color(0xFFC274F2); // XSmartBin lv4
  static const metricFlow = Color(0xFF3FBF8A); // XSmartBin lv0
  static const metricRssi = Color(0xFF36C2C9); // XSmartBin maint

  // Material Color Swatch for Primary Accent
  static const MaterialColor primarySwatch =
      MaterialColor(0xFF0A74C4, <int, Color>{
        50: Color(0xFFE3F2FD),
        100: Color(0xFFDCECF9),
        200: Color(0xFF9CD0F5),
        300: Color(0xFF63B6EE),
        400: Color(0xFF3495DC),
        500: primaryBlue,
        600: Color(0xFF0863A8),
        700: Color(0xFF07518B),
        800: Color(0xFF053F6E),
        900: Color(0xFF04212F),
      });

  // Dark Theme Material Color Swatch
  static const MaterialColor darkPrimarySwatch =
      MaterialColor(0xFF4CC3FF, <int, Color>{
        50: Color(0xFFE5F6FF),
        100: Color(0xFFC4EBFF),
        200: Color(0xFF8FD9FF),
        300: Color(0xFF6BCEFF),
        400: darkPrimaryBlue,
        500: darkPrimaryBlue,
        600: Color(0xFF2AA7E6),
        700: primaryBlue,
        800: Color(0xFF123049),
        900: darkAccentInk,
      });

  static Color get appPrimaryColor => primaryBlue;
}
