import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';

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
                      CupertinoIcons.lock_fill,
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

class ManageProfilesScreen extends StatefulWidget {
  const ManageProfilesScreen({super.key});

  @override
  State<ManageProfilesScreen> createState() => _ManageProfilesScreenState();
}

class _ManageProfilesScreenState extends State<ManageProfilesScreen> {
  final ImagePicker _picker = ImagePicker();

  Future<void> _pickPhotoForProfile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.light();
    try {
      final xFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
      if (xFile == null) return;
      await appState.setProfileAvatar(profile.id, xFile.path);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _showAddProfileDialog(
    BuildContext context,
    AppState appState,
  ) async {
    AppHaptics.light();
    final ctrl = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Přidat profil'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Jméno nového profilu',
            placeholderStyle: const TextStyle(color: Color(0xFF8E8E93)),
            style: const TextStyle(color: Color(0xFFFFFFFF)),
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
              final name = ctrl.text.trim();
              Navigator.of(ctx).pop();
              if (name.isNotEmpty) {
                await appState.addProfile(name);
                if (mounted) setState(() {});
              }
            },
            child: const Text('Vytvořit'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.light();
    final ctrl = TextEditingController(text: profile.name);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Přejmenovat profil'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Název profilu',
            placeholderStyle: const TextStyle(color: Color(0xFF8E8E93)),
            style: const TextStyle(color: Color(0xFFFFFFFF)),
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
              final name = ctrl.text.trim();
              Navigator.of(ctx).pop();
              if (name.isNotEmpty) {
                await appState.renameProfile(profile.id, name);
                if (mounted) setState(() {});
              }
            },
            child: const Text('Uložit'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showPinDialog(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.light();
    final ctrl = TextEditingController(text: profile.pin);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(
          profile.hasPin ? 'Upravit PIN (${profile.name})' : 'Nastavit PIN',
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            children: [
              const Text(
                'Zadejte 4místný číselný PIN pro ochranu profilu při přepínání.',
                style: TextStyle(color: Color(0xFF8E8E93), fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: ctrl,
                autofocus: true,
                obscureText: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                placeholder: 'Např. 1234',
                placeholderStyle: const TextStyle(color: Color(0xFF8E8E93)),
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  letterSpacing: 4,
                ),
                textAlign: TextAlign.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C22),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (profile.hasPin)
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.of(ctx).pop();
                await appState.setProfilePin(profile.id, '');
                if (mounted) {
                  setState(() {});
                  NetflixTheme.showIosToast(context, 'PIN profilu odebrán');
                }
              },
              child: const Text('Odebrat PIN'),
            ),
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zrušit'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final pin = ctrl.text.trim();
              Navigator.of(ctx).pop();
              if (pin.length >= 4) {
                await appState.setProfilePin(profile.id, pin);
                if (mounted) {
                  setState(() {});
                  NetflixTheme.showIosToast(context, 'PIN profilu uložen');
                }
              } else if (pin.isNotEmpty && mounted) {
                NetflixTheme.showIosToast(
                  context,
                  'PIN musí mít alespoň 4 číslice',
                  isError: true,
                );
              }
            },
            child: const Text('Uložit'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _confirmDeleteProfile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.medium();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Smazat profil?'),
        content: Text(
          'Opravdu chcete odstranit profil „${profile.name}“ včetně jeho seznamu a historie?',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zrušit'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.of(ctx).pop();
              await appState.deleteProfile(profile.id);
              if (mounted) setState(() {});
            },
            child: const Text('Smazat'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final profiles = appState.profiles;
    final activeId = appState.activeProfile.id;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: CupertinoNavigationBar(
        backgroundColor: const Color(0xCC0A0A0C),
        border: null,
        middle: const Text(
          'Správa profilů',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Hotovo',
            style: TextStyle(
              color: Color(0xFF0A84FF),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => _showAddProfileDialog(context, appState),
          child: const Icon(CupertinoIcons.plus, color: Color(0xFF0A84FF)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 12),
              child: Text(
                'Upravte název, nastavte PIN, nahrajte fotku z galerie iPhonu nebo přidejte nový profil. Každý profil má vlastní data.',
                style: TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 13,
                  height: 1.4,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            ...profiles.map((p) {
              final isActive = p.id == activeId;
              final hasCustomPhoto = p.avatarPath != null &&
                  p.avatarPath!.isNotEmpty &&
                  File(p.avatarPath!).existsSync();

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isActive
                        ? const Color(0x55FFFFFF)
                        : const Color(0x14FFFFFF),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        ProfileHeaderActions.buildAvatarWidget(
                          profile: p,
                          size: 56,
                          fontSize: 20,
                          borderRadius: 16,
                          showActiveBorder: isActive,
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: GestureDetector(
                            onTap: () =>
                                _pickPhotoForProfile(context, appState, p),
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: Color(0xFF0A84FF),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.camera_fill,
                                color: Color(0xFFFFFFFF),
                                size: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFFFFFF),
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                              if (isActive) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0x3330D158),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'AKTIVNÍ',
                                    style: TextStyle(
                                      color: Color(0xFF30D158),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ],
                              if (p.hasPin) ...[
                                const SizedBox(width: 5),
                                const Icon(
                                  CupertinoIcons.lock_fill,
                                  color: Color(0xFFFFD60A),
                                  size: 13,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () =>
                                    _pickPhotoForProfile(context, appState, p),
                                child: Text(
                                  hasCustomPhoto
                                      ? 'Změnit fotku'
                                      : 'Nahrát fotku',
                                  style: const TextStyle(
                                    color: Color(0xFF0A84FF),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                              if (hasCustomPhoto) ...[
                                const Text(
                                  ' • ',
                                  style: TextStyle(
                                    color: Color(0xFF8E8E93),
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () async {
                                    AppHaptics.light();
                                    await appState.removeProfileAvatar(p.id);
                                    if (mounted) setState(() {});
                                  },
                                  child: const Text(
                                    'Odstranit',
                                    style: TextStyle(
                                      color: Color(0xFFFF453A),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      onPressed: () => _showPinDialog(context, appState, p),
                      child: Icon(
                        p.hasPin
                            ? CupertinoIcons.lock_fill
                            : CupertinoIcons.lock_open,
                        color: p.hasPin
                            ? const Color(0xFFFFD60A)
                            : const Color(0xFF8E8E93),
                        size: 19,
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      onPressed: () => _showRenameDialog(context, appState, p),
                      child: const Icon(
                        CupertinoIcons.pencil,
                        color: Color(0xFF8E8E93),
                        size: 20,
                      ),
                    ),
                    if (profiles.length > 1)
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                        onPressed: () =>
                            _confirmDeleteProfile(context, appState, p),
                        child: const Icon(
                          CupertinoIcons.trash,
                          color: Color(0xFFFF453A),
                          size: 20,
                        ),
                      ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
            CupertinoButton(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(14),
              onPressed: () => _showAddProfileDialog(context, appState),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(CupertinoIcons.plus, color: Color(0xFFFFFFFF), size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Přidat další profil',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}