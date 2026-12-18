import 'dart:io';
import 'package:flutter/cupertino.dart';

import '../models/models.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';

/// Znovupoužitelný widget pro pravý horní roh na všech 4 hlavních záložkách.
/// Zobrazuje kulaté Liquid Glass tlačítko s nativní iOS ikonou panáčka (38 × 38 px)
/// a kulaté Liquid Glass ozubené kolečko (38 × 38 px).
class ProfileHeaderActions extends StatelessWidget {
  const ProfileHeaderActions({super.key});

  static const List<List<Color>> _avatarGradients = [
    [Color(0xFFE50914), Color(0xFF8B0000)],
    [Color(0xFF0A84FF), Color(0xFF0040A8)],
    [Color(0xFF30D158), Color(0xFF106B26)],
    [Color(0xFFFF9F0A), Color(0xFF9C4B00)],
    [Color(0xFFBF5AF2), Color(0xFF5A1880)],
    [Color(0xFFFF375F), Color(0xFF8F0D2D)],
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
    double borderRadius = 999,
    bool showActiveBorder = false,
  }) {
    final hasPhoto = profile.avatarPath != null &&
        profile.avatarPath!.isNotEmpty &&
        File(profile.avatarPath!).existsSync();

    final colors = gradientForIndex(profile.colorIndex);
    final initials = extractInitials(profile.name);

    Widget inner;
    if (hasPhoto) {
      inner = Image.file(
        File(profile.avatarPath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
      );
    } else {
      inner = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          initials,
          style: TextStyle(
            color: const Color(0xFFFFFFFF),
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: showActiveBorder
              ? const Color(0xFFFFFFFF)
              : const Color(0x24FFFFFF),
          width: showActiveBorder ? 2.0 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: inner,
    );
  }

  static Future<void> _promptPinAndSwitch(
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
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              letterSpacing: 4,
            ),
            textAlign: TextAlign.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C22),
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

  static void showSwitchProfilesSheet(BuildContext context) {
    AppHaptics.light();
    final appState = AppStateScope.of(context);

    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Přepnout profil'),
        message: const Text(
          'Každý profil má vlastní Trakt.tv účet, Rozkoukané i seznamy.',
        ),
        actions: [
          ...appState.profiles.map((p) {
            final isActive = p.id == appState.activeProfile.id;
            return CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(ctx).pop();
                if (!isActive) {
                  _promptPinAndSwitch(context, appState, p);
                }
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  buildAvatarWidget(
                    profile: p,
                    size: 28,
                    fontSize: 11,
                    borderRadius: 999,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    p.name,
                    style: TextStyle(
                      color: isActive
                          ? const Color(0xFF0A84FF)
                          : const Color(0xFFFFFFFF),
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  if (p.hasPin) ...[
                    const SizedBox(width: 6),
                    const Icon(
                      CupertinoIcons.lock,
                      color: Color(0xFF8E8E93),
                      size: 13,
                    ),
                  ],
                  if (isActive) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      CupertinoIcons.checkmark_alt,
                      color: Color(0xFF0A84FF),
                      size: 18,
                    ),
                  ],
                ],
              ),
            );
          }),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              showManageProfilesModal(context);
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(CupertinoIcons.slider_horizontal_3, size: 18),
                SizedBox(width: 8),
                Text('Spravovat profily & fotky'),
              ],
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Zavřít'),
        ),
      ),
    );
  }

  static Future<void> showManageProfilesModal(BuildContext context) async {
    AppHaptics.light();
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const ManageProfilesScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Kulaté Liquid Glass tlačítko s nativní iOS ikonou panáčka (38 × 38 px)
        LiquidGlassIconButton(
          icon: CupertinoIcons.person_fill,
          size: 38,
          iconSize: 18,
          shareBackdrop: true,
          onTap: () => showSwitchProfilesSheet(context),
        ),
        const SizedBox(width: 10),
        // 2. Kulaté Liquid Glass ozubené kolečko (38 × 38 px)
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