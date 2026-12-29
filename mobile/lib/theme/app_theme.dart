import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_typography.dart';

class AuralPalette extends ThemeExtension<AuralPalette> {
  const AuralPalette({
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.inputFill,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.avatarBackground,
    required this.avatarIcon,
    required this.actionBackground,
    required this.actionForeground,
  });

  final bool isDark;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color inputFill;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color avatarBackground;
  final Color avatarIcon;
  final Color actionBackground;
  final Color actionForeground;

  @override
  AuralPalette copyWith({
    bool? isDark,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? inputFill,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? avatarBackground,
    Color? avatarIcon,
    Color? actionBackground,
    Color? actionForeground,
  }) {
    return AuralPalette(
      isDark: isDark ?? this.isDark,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      inputFill: inputFill ?? this.inputFill,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      avatarBackground: avatarBackground ?? this.avatarBackground,
      avatarIcon: avatarIcon ?? this.avatarIcon,
      actionBackground: actionBackground ?? this.actionBackground,
      actionForeground: actionForeground ?? this.actionForeground,
    );
  }

  @override
  AuralPalette lerp(ThemeExtension<AuralPalette>? other, double t) {
    if (other is! AuralPalette) {
      return this;
    }
    return AuralPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      inputFill: Color.lerp(inputFill, other.inputFill, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      avatarBackground: Color.lerp(avatarBackground, other.avatarBackground, t)!,
      avatarIcon: Color.lerp(avatarIcon, other.avatarIcon, t)!,
      actionBackground: Color.lerp(actionBackground, other.actionBackground, t)!,
      actionForeground: Color.lerp(actionForeground, other.actionForeground, t)!,
    );
  }
}

extension AuralPaletteContext on BuildContext {
  AuralPalette get palette => Theme.of(this).extension<AuralPalette>()!;
}

class AppTheme {
  AppTheme._();

  static const AuralPalette _darkPalette = AuralPalette(
    isDark: true,
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    surfaceElevated: AppColors.darkSurfaceElevated,
    inputFill: AppColors.darkInputFill,
    border: AppColors.darkBorder,
    borderStrong: AppColors.darkBorderStrong,
    textPrimary: AppColors.darkTextPrimary,
    textSecondary: AppColors.darkTextSecondary,
    textMuted: AppColors.darkTextMuted,
    avatarBackground: AppColors.darkAvatarBg,
    avatarIcon: AppColors.darkAvatarIcon,
    actionBackground: Colors.white,
    actionForeground: Colors.black,
  );

  static const AuralPalette _lightPalette = AuralPalette(
    isDark: false,
    background: AppColors.lightBackground,
    surface: AppColors.lightSurface,
    surfaceElevated: AppColors.lightSurfaceElevated,
    inputFill: AppColors.lightInputFill,
    border: AppColors.lightBorder,
    borderStrong: AppColors.lightBorderStrong,
    textPrimary: AppColors.lightTextPrimary,
    textSecondary: AppColors.lightTextSecondary,
    textMuted: AppColors.lightTextMuted,
    avatarBackground: AppColors.lightAvatarBg,
    avatarIcon: AppColors.lightAvatarIcon,
    actionBackground: Colors.black,
    actionForeground: Colors.white,
  );

  static ThemeData get darkTheme {
    final textTheme = AppTypography.buildTextTheme(
      AppColors.darkTextPrimary,
      AppColors.darkTextSecondary,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.darkBackground,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.cyan,
        secondary: AppColors.orange,
        surface: AppColors.darkSurface,
        error: AppColors.error,
      ),
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: AppColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.darkBorder),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkBackground,
        foregroundColor: AppColors.darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.darkSurfaceElevated,
        contentTextStyle: const TextStyle(color: AppColors.darkTextPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.darkBorder),
        ),
      ),
      extensions: const [_darkPalette],
    );
  }

  static ThemeData get lightTheme {
    final textTheme = AppTypography.buildTextTheme(
      AppColors.lightTextPrimary,
      AppColors.lightTextSecondary,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.lightBackground,
      colorScheme: const ColorScheme.light(
        primary: AppColors.cyanDeep,
        secondary: AppColors.orange,
        surface: AppColors.lightSurface,
        error: AppColors.error,
      ),
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: AppColors.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.lightBorder),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightBackground,
        foregroundColor: AppColors.lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.lightTextPrimary,
        contentTextStyle: const TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      extensions: const [_lightPalette],
    );
  }
}
