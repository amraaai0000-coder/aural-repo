import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const Color cyan = Color(0xFF4CC9F0);
  static const Color cyanDeep = Color(0xFF38BDF8);
  static const Color orange = Color(0xFFF4A261);
  static const Color orangeWarm = Color(0xFFF79D52);
  static const Color error = Color(0xFFEF6A6A);

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [cyanDeep, orangeWarm],
  );

  static const LinearGradient logoGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [cyanDeep, Color(0xFFB5DFE8), orangeWarm],
    stops: [0.0, 0.48, 1.0],
  );

  // Dark palette
  static const Color darkBackground = Color(0xFF0E0F12);
  static const Color darkSurface = Color(0xFF16181D);
  static const Color darkSurfaceElevated = Color(0xFF1D2027);
  static const Color darkInputFill = Color(0xFF14161B);
  static const Color darkBorder = Color(0x1AFFFFFF);
  static const Color darkBorderStrong = Color(0x26FFFFFF);
  static const Color darkTextPrimary = Color(0xFFF5F6F8);
  static const Color darkTextSecondary = Color(0xFFA0A6B1);
  static const Color darkTextMuted = Color(0xFF707784);
  static const Color darkAvatarBg = Color(0xFF4B5058);
  static const Color darkAvatarIcon = Color(0xFFB5BCC6);

  // Light palette
  static const Color lightBackground = Color(0xFFFFFFFF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFF3F4F6);
  static const Color lightInputFill = Color(0xFFF9FAFB);
  static const Color lightBorder = Color(0xFFE5E7EB);
  static const Color lightBorderStrong = Color(0xFFD1D5DB);
  static const Color lightTextPrimary = Color(0xFF111318);
  static const Color lightTextSecondary = Color(0xFF4B5563);
  static const Color lightTextMuted = Color(0xFF6B7280);
  static const Color lightAvatarBg = Color(0xFFE5E7EB);
  static const Color lightAvatarIcon = Color(0xFF111318);

  // Orb and voice session palette
  static const Color navBarDark = Color(0xFF14161B);
  static const Color pillDark = Color(0xFF14161C);
  static const Color sheetDark = Color(0xFF15181F);
  static const Color glassBorder = Color(0xFF2F343F);
  static const Color subtleHairline = Color(0xFF22262E);
  static const Color primaryTextDark = Color(0xFFF2F4F7);
  static const Color mutedTextDark = Color(0xFF8D939E);
  static const Color navInactive = Color(0xFF7D838E);
  static const Color iconMuted = Color(0xFFA0A6B2);
  static const Color profileIconDark = Color(0xFFA6ACB6);
  static const Color profileIconLight = Color(0xFF111318);
  static const Color auralBlue = Color(0xFF7CB8E8);
  static const Color orbCyan = Color(0xFF56D8EC);
  static const Color orbDeepBlue = Color(0xFF2E8FB8);
  static const Color orbIndigo = Color(0xFF4F6DA8);
  static const Color orbAmber = Color(0xFFF0A865);
  static const Color orbOrange = Color(0xFFD97E41);
  static const Color streakOrange = Color(0xFFEC9B58);
  static const Color dangerFill = Color(0xFF281619);
  static const Color dangerBorder = Color(0xFF82393B);
  static const Color dangerIcon = Color(0xFFD86464);
}
