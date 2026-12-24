import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class NetflixTheme {
  static const Color bgBlack = Color(0xFF0A0A0C);
  static const Color bgDeep = Color(0xFF0A0A0C);
  static const Color bgSurfaceTop = Color(0xFF18191E);
  static const Color bgSurfaceMid = Color(0xFF111216);
  static const Color bgSurface = Color(0xFF141418);
  static const Color bgElevated = Color(0xFF18181E);
  static const Color bgCard = Color(0xFF16161C);
  static const Color netflixRed = Color(0xFFE50914);
  static const Color iosGreen = Color(0xFF30D158);
  static const Color iosBlue = Color(0xFF0A84FF);
  static const Color iosAmber = Color(0xFFFFD60A);
  static const Color matchGreen = Color(0xFF30D158);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB8B8C4);
  static const Color textMuted = Color(0xFF8E8E93);
  static const Color borderSubtle = Color(0x14FFFFFF);

  static const String displayFont = '.SF Pro Display';
  static const String bodyFont = '.SF Pro Text';

  /// Prolínaný černo-šedý přechod pro 4 hlavní záložky aplikace
  static const LinearGradient mainTabBackgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [bgSurfaceTop, bgSurfaceMid, bgBlack],
    stops: [0.0, 0.45, 1.0],
  );

  static ThemeData get darkTheme {
    const headingBase = TextStyle(
      fontFamily: displayFont,
      color: textPrimary,
      letterSpacing: -0.4,
      fontWeight: FontWeight.w700,
    );
    const bodyBase = TextStyle(
      fontFamily: bodyFont,
      color: textPrimary,
      height: 1.35,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      platform: TargetPlatform.iOS,
      fontFamily: bodyFont,
      scaffoldBackgroundColor: bgBlack,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      textTheme: TextTheme(
        displayLarge: headingBase.copyWith(fontSize: 34),
        displayMedium: headingBase.copyWith(fontSize: 28),
        displaySmall: headingBase.copyWith(fontSize: 24),
        headlineLarge: headingBase.copyWith(fontSize: 28),
        headlineMedium: headingBase.copyWith(fontSize: 22),
        headlineSmall: headingBase.copyWith(fontSize: 19),
        titleLarge: headingBase.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        titleMedium: bodyBase.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
        titleSmall: bodyBase.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        bodyLarge: bodyBase.copyWith(fontSize: 15),
        bodyMedium: bodyBase.copyWith(fontSize: 14),
        bodySmall: bodyBase.copyWith(fontSize: 12.5, color: textSecondary),
        labelLarge: bodyBase.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        labelMedium: bodyBase.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
        labelSmall: bodyBase.copyWith(fontSize: 11, color: textMuted),
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        brightness: Brightness.dark,
        primaryColor: Colors.white,
        scaffoldBackgroundColor: bgBlack,
        textTheme: CupertinoTextThemeData(
          textStyle: TextStyle(
            fontFamily: bodyFont,
            color: Colors.white,
            fontSize: 15,
            height: 1.35,
          ),
          navTitleTextStyle: TextStyle(
            fontFamily: displayFont,
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
          navLargeTitleTextStyle: TextStyle(
            fontFamily: displayFont,
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: const ColorScheme.dark(
        primary: Colors.white,
        secondary: Colors.white,
        surface: bgDeep,
        onPrimary: bgBlack,
        onSurface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: displayFont,
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: bgDeep,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: borderSubtle,
        thickness: 0.5,
        space: 1,
      ),
      dividerColor: borderSubtle,
    );
  }

  static void showIosToast(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _IosToastOverlay(
        message: message,
        isError: isError,
        onDone: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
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
      case 'VOD':
        return const Color(0xE60D3B26);
      case 'KINORIP':
      case 'PRE_VOD':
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
      case 'VOD':
        return const Color(0xFF6EE7B7);
      case 'KINORIP':
      case 'PRE_VOD':
        return const Color(0xFFFF6B72);
      default:
        return const Color(0xFFE4E4E7);
    }
  }
}

class _IosToastOverlay extends StatefulWidget {
  final String message;
  final bool isError;
  final VoidCallback onDone;

  const _IosToastOverlay({
    required this.message,
    required this.isError,
    required this.onDone,
  });

  @override
  State<_IosToastOverlay> createState() => _IosToastOverlayState();
}

class _IosToastOverlayState extends State<_IosToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  @override
  void initState() {
    super.initState();
    _ctrl.forward();
    Future.delayed(const Duration(milliseconds: 2300), () async {
      if (!mounted) return;
      await _ctrl.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return Positioned(
      top: topPad + 12,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.25),
              end: Offset.zero,
            ).animate(
              CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
            ),
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(
                  color: widget.isError
                      ? const Color(0xF02B0B10)
                      : const Color(0xF01C1C22),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.isError
                          ? CupertinoIcons.exclamationmark_circle_fill
                          : CupertinoIcons.checkmark_circle_fill,
                      color: widget.isError
                          ? NetflixTheme.netflixRed
                          : NetflixTheme.iosGreen,
                      size: 18,
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}