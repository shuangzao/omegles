import 'package:flutter/material.dart';

/// Palet gelap gaya OmeTV: panel hampir hitam, satu aksen oranye.
abstract final class AppColors {
  static const background = Color(0xFF0B0B0F);
  static const panel = Color(0xFF141419);
  static const panelAlt = Color(0xFF1C1C22);
  static const accent = Color(0xFFFF5A3C);
  static const accentSoft = Color(0xFFFFB4A2);
  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFD1D5DB);
  static const textMuted = Color(0xFF6B7280);
  static const danger = Color(0xFFF87171);
  static const hairline = Color(0xFF26262E);
}

ThemeData buildAppTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.accent,
      surface: AppColors.panel,
      onSurface: AppColors.textPrimary,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.panelAlt,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      showDragHandle: true,
      dragHandleColor: AppColors.textMuted,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.panelAlt,
      contentTextStyle: TextStyle(color: AppColors.textPrimary),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
