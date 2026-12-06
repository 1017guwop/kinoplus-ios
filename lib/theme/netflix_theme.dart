import 'package:flutter/material.dart';

class NetflixTheme {
  static const Color bgBlack = Color(0xFF000000);
  static const Color bgDeep = Color(0xFF0A0A0C);
  static const Color bgSurface = Color(0xFF131317);
  static const Color bgElevated = Color(0xFF1C1C22);
  static const Color bgCard = Color(0xFF141419);
  static const Color netflixRed = Color(0xFFE50914);
  static const Color matchGreen = Color(0xFF46D369);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB8B8C4);
  static const Color textMuted = Color(0xFF747482);
  static const Color borderSubtle = Color(0x14FFFFFF);

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgBlack,
      colorScheme: const ColorScheme.dark(
        primary: netflixRed,
        secondary: Colors.white,
        surface: bgDeep,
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
          letterSpacing: -0.5,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: bgDeep,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
        return const Color(0xE614532D);
      case 'CZ+Tit':
        return const Color(0xE6365314);
      case 'SK':
        return const Color(0xE6164E63);
      case 'SK+Tit':
      case 'EN+Tit':
      case 'CZ titulky':
        return const Color(0xE6713F12);
      case 'KINORIP':
        return const Color(0x33E50914);
      default:
        return const Color(0xE626262E);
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
        return const Color(0xFFFF6B72);
      default:
        return const Color(0xFFE4E4E7);
    }
  }
}
