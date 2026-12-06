import 'package:flutter/material.dart';

class NetflixTheme {
  static const Color bgBlack = Color(0xFF000000);
  static const Color bgSurface = Color(0xFF121212);
  static const Color bgElevated = Color(0xFF1C1C1E);
  static const Color bgCard = Color(0xFF161618);
  static const Color netflixRed = Color(0xFFE50914);
  static const Color matchGreen = Color(0xFF46D369);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB3B3B3);
  static const Color textMuted = Color(0xFF757575);
  static const Color borderSubtle = Color(0x1AFFFFFF);

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgBlack,
      colorScheme: const ColorScheme.dark(
        primary: netflixRed,
        secondary: Colors.white,
        surface: bgSurface,
        onPrimary: Colors.white,
        onSurface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dividerColor: borderSubtle,
      splashFactory: InkSparkle.splashFactory,
    );
  }

  static Color badgeBackground(String tag) {
    switch (tag) {
      case 'CZ':
      case 'CZ dabing':
        return const Color(0xD9166534);
      case 'CZ+Tit':
        return const Color(0xD93F6212);
      case 'SK':
        return const Color(0xD9155E75);
      case 'SK+Tit':
      case 'EN+Tit':
      case 'CZ titulky':
        return const Color(0xD9713F12);
      case 'KINORIP':
        return const Color(0xE6991B1B);
      default:
        return const Color(0xD9374151);
    }
  }

  static Color badgeTextColor(String tag) {
    switch (tag) {
      case 'CZ':
      case 'CZ dabing':
        return const Color(0xFF86EFAC);
      case 'CZ+Tit':
        return const Color(0xFFD9F99D);
      case 'SK':
        return const Color(0xFFA5F3FC);
      case 'SK+Tit':
      case 'EN+Tit':
      case 'CZ titulky':
        return const Color(0xFFFEF08A);
      case 'KINORIP':
        return const Color(0xFFFCA5A5);
      default:
        return const Color(0xFFE5E7EB);
    }
  }
}