import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';

/// Znovupoužitelný widget pro pravý horní roh na všech 4 hlavních záložkách
/// + moderní monochromatický černobílý přepínač profilů.
class ProfileHeaderActions extends StatelessWidget {
  const ProfileHeaderActions({super.key});

  // Paměťová cache existence avatar souboru proti synchronnímu File.existsSync() JANKu v build()
  static final Map<String, bool> _avatarExistsCache = {};

  static void invalidateAvatarCache([String? path]) {
    if (path == null) {
      _avatarExistsCache.clear();
    } else {
      _avatarExistsCache.remove(path);
    }
  }

  static bool _avatarFileExistsCached(String? path) {
    if (path == null || path.isEmpty) return false;
    final cached = _avatarExistsCache[path];
    if (cached != null) return cached;
    final exists = File(path).existsSync();
    _avatarExistsCache[path] = exists;
    return exists;
  }

  static const List<List<Color>> _avatarGradients = [
    [Color(0xFF23232A), Color(0xFF1A1A20)],
    [Color(0xFF252830), Color(0xFF1A1C22)],
    [Color(0xFF222826), Color(0xFF181D1B)],
    [Color(0xFF2B2523), Color(0xFF1D1918)],
    [Color(0xFF26232B), Color(0xFF1B191F)],
    [Color(0xFF20242A), Color(0xFF171A1F)],
  ];

  static List<Color> gradientForIndex(int idx) =>
      _avatarGradients[idx.abs() % _avatarGradients.length];

  static String extractInitials(String rawName) {
    final parts = rawName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  static Widget buildAvatarWidget({
    required UserProfile profile,
    double size = 38,
    double fontSize = 14,
    double borderRadius = 16,
    bool showActiveBorder = false,
    bool isCircular = false,
    bool monochrome = true,
  }) {
    final hasPhoto = _avatarFileExistsCached(profile.avatarPath);
    final initials = extractInitials(profile.name);
    final effRadius = isCircular ? size : borderRadius;
    final cachePx = (size * 2.5).round().clamp(120, 320);

    final Widget initialsFallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: isCircular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircular ? null : BorderRadius.circular(effRadius),
        color: const Color(0xFF1E1E24),
        gradient: monochrome
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradientForIndex(profile.colorIndex),
              ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          decoration: TextDecoration.none,
        ),
      ),
    );

    final Widget inner = hasPhoto
        ? Image.file(
            File(profile.avatarPath!),
            width: size,
            height: size,
            cacheWidth: cachePx,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) {
              _avatarExistsCache[profile.avatarPath!] = false;
              return initialsFallback;
            },
          )
        : initialsFallback;

    if (isCircular) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF1E1E24),
          border: Border.all(
            color: showActiveBorder
                ? Colors.white.withValues(alpha: 0.90)
                : Colors.white.withValues(alpha: 0.22),
            width: showActiveBorder ? 1.8 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: inner,
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(effRadius),
        color: const Color(0xFF1E1E24),
        border: Border.all(
          color: showActiveBorder
              ? Colors.white.withValues(alpha: 0.90)
              : Colors.white.withValues(alpha: 0.14),
          width: showActiveBorder ? 1.8 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: inner,
    );
  }

  static Future<void> promptPinAndSwitch(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    if (!profile.hasPin) {
      AppHaptics.selection();
      await appState.switchProfile(profile.id);
      return;
    }
    final pinCtrl = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('PIN pro ${profile.name}'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: pinCtrl,
            autofocus: true,
            obscureText: true,
            maxLength: 6,
            keyboardType: TextInputType.number,
            placeholder: 'Zadejte PIN',
            placeholderStyle: const TextStyle(color: Color(0xFF8E8E93)),
            style: const TextStyle(color: Colors.white, letterSpacing: 4),
            textAlign: TextAlign.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A20),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zrušit'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final entered = pinCtrl.text.trim();
              Navigator.of(ctx).pop();
              if (entered == profile.pin) {
                AppHaptics.selection();
                await appState.switchProfile(profile.id);
              } else if (context.mounted) {
                AppHaptics.medium();
                NetflixTheme.showIosToast(
                  context,
                  'Nesprávný PIN profilu',
                  isError: true,
                );
              }
            },
            child: const Text('Potvrdit'),
          ),
        ],
      ),
    );
    pinCtrl.dispose();
  }

  /// Okno „Kdo se dívá?“: zobrazuje pouze existující profily s dostatečnou šířkou
  /// pro celý název (bez „+ Přidat profil“) a dole tlačítko „Spravovat profily“.
  static void showSwitchProfilesSheet(BuildContext context) {
    AppHaptics.light();
    final appState = AppStateScope.of(context);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0A0A0C),
      barrierColor: Colors.black.withValues(alpha: 0.72),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const Text(
                'Kdo se dívá?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Každý profil má vlastní Rozkoukané, seznam i Trakt.tv.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 12.5,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 14,
                runSpacing: 18,
                alignment: WrapAlignment.center,
                children: [
                  for (final p in appState.profiles)
                    LiquidGlassPressable(
                      pressedScale: 0.94,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (p.id != appState.activeProfile.id) {
                          promptPinAndSwitch(context, appState, p);
                        }
                      },
                      haptic: false,
                      child: SizedBox(
                        width: 112,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                buildAvatarWidget(
                                  profile: p,
                                  size: 74,
                                  fontSize: 24,
                                  isCircular: true,
                                  monochrome: true,
                                  showActiveBorder:
                                      p.id == appState.activeProfile.id,
                                ),
                                if (p.hasPin)
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A1A20),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0x33FFFFFF),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: const Icon(
                                        CupertinoIcons.lock,
                                        color: Colors.white,
                                        size: 11,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              p.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: p.id == appState.activeProfile.id
                                    ? Colors.white
                                    : const Color(0xFF8E8E93),
                                fontSize: 13.5,
                                fontWeight: p.id == appState.activeProfile.id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              LiquidGlassPressable(
                pressedScale: 0.97,
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) =>
                          const SettingsScreen(initialManageMode: true),
                    ),
                  );
                },
                haptic: false,
                child: Container(
                  height: 50,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Spravovat profily',
                    style: TextStyle(
                      color: Color(0xFF0A0A0C),
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> showManageProfilesModal(BuildContext context) async {
    AppHaptics.light();
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const SettingsScreen(initialManageMode: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiquidGlassIconButton(
          icon: CupertinoIcons.person_fill,
          size: 38,
          iconSize: 18,
          shareBackdrop: true,
          onTap: () => showSwitchProfilesSheet(context),
        ),
        const SizedBox(width: 10),
        LiquidGlassIconButton(
          icon: CupertinoIcons.gear_alt_fill,
          size: 38,
          iconSize: 18,
          shareBackdrop: true,
          onTap: () {
            Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const SettingsScreen(),
              ),
            );
          },
        ),
      ],
    );
  }
}