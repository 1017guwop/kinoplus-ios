import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/profile_header_actions.dart';

// ---------------------------------------------------------------------------
// Sdílené Oneplay OLED Dark UI prvky pro všechny úrovně Nastavení
// ---------------------------------------------------------------------------

class _SettingsUI {
  static const Color cardBg = Color(0xFF17171F);
  static const Color cardBgPressed = Color(0xFF20202A);
  static const Color cardBorder = Color(0x1FFFFFFF);

  static Widget groupHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10, top: 6),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF8E8E93),
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  static CupertinoNavigationBar navBar(
    BuildContext context,
    String title, {
    Widget? trailing,
  }) {
    return CupertinoNavigationBar(
      backgroundColor: const Color(0xD9000000),
      border: null,
      middle: Text(
        title,
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      ),
      leading: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1.0,
          child: LiquidGlassIconButton(
            icon: CupertinoIcons.chevron_back,
            size: 34,
            iconSize: 18,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      trailing: trailing,
    );
  }

  static Widget primaryWhiteButton({
    required String label,
    required VoidCallback onTap,
  }) {
    return _OneplayPressable(
      onTap: onTap,
      child: Container(
        height: 50,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFF000000),
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }

  static Widget cardContainer({
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cardBorder, width: 0.8),
      ),
      padding: padding,
      child: child,
    );
  }

  static Widget navCard({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    Color iconColor = const Color(0xFFFFFFFF),
    Color titleColor = const Color(0xFFFFFFFF),
    String? trailingText,
    bool showChevron = true,
  }) {
    return _OneplayCardButton(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 23),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailingText != null && trailingText.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              trailingText,
              style: const TextStyle(
                color: Color(0xFF8E8E93),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
          ],
          if (showChevron) ...[
            const SizedBox(width: 8),
            const Icon(
              CupertinoIcons.chevron_right,
              color: Color(0xFF8E8E93),
              size: 16,
            ),
          ],
        ],
      ),
    );
  }

  static Widget pickerCard({
    required String title,
    required String valueText,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return _OneplayCardButton(
      onTap: onTap,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: const Color(0xFFFFFFFF), size: 23),
            const SizedBox(width: 15),
          ],
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            valueText,
            style: const TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 14,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            CupertinoIcons.chevron_right,
            color: Color(0xFF8E8E93),
            size: 15,
          ),
        ],
      ),
    );
  }

  static Widget switchCard({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
    IconData? icon,
  }) {
    return cardContainer(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: const Color(0xFFFFFFFF), size: 23),
            const SizedBox(width: 15),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          CupertinoSwitch(
            value: value,
            activeTrackColor: const Color(0xFF30D158),
            onChanged: (v) {
              AppHaptics.selection();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  static Widget floatingLabelInput({
    required String label,
    required TextEditingController controller,
    required String placeholder,
    bool obscure = false,
    bool readOnly = false,
    Widget? suffix,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cardBorder, width: 0.8),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 3),
                CupertinoTextField(
                  controller: controller,
                  obscureText: obscure,
                  readOnly: readOnly,
                  autocorrect: false,
                  enableSuggestions: false,
                  placeholder: placeholder,
                  placeholderStyle: const TextStyle(
                    color: Color(0xFF636366),
                    fontSize: 15,
                  ),
                  style: TextStyle(
                    color: readOnly
                        ? const Color(0x99FFFFFF)
                        : const Color(0xFFFFFFFF),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: const Color(0xFFFFFFFF),
                  padding: EdgeInsets.zero,
                  decoration: const BoxDecoration(),
                ),
              ],
            ),
          ),
          if (suffix != null) suffix,
        ],
      ),
    );
  }

  static Widget eyeSuffix(bool visible, VoidCallback onToggle) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.selection();
        onToggle();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Icon(
          visible ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
          color: const Color(0xFF8E8E93),
          size: 20,
        ),
      ),
    );
  }

  static void showPickerSheet<T>(
    BuildContext context, {
    required String title,
    required T currentValue,
    required Map<T, String> options,
    required ValueChanged<T> onSelected,
  }) {
    AppHaptics.selection();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(title),
        actions: options.entries.map((entry) {
          final selected = entry.key == currentValue;
          return CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              AppHaptics.selection();
              onSelected(entry.key);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  entry.value,
                  style: TextStyle(
                    color: selected
                        ? const Color(0xFF0A84FF)
                        : const Color(0xFFFFFFFF),
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 17,
                  ),
                ),
                if (selected) ...[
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
        }).toList(),
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Zrušit'),
        ),
      ),
    );
  }
}

class _OneplayPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _OneplayPressable({
    required this.child,
    required this.onTap,
  });

  @override
  State<_OneplayPressable> createState() => _OneplayPressableState();
}

class _OneplayPressableState extends State<_OneplayPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _OneplayCardButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _OneplayCardButton({
    required this.child,
    required this.onTap,
  });

  @override
  State<_OneplayCardButton> createState() => _OneplayCardButtonState();
}

class _OneplayCardButtonState extends State<_OneplayCardButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        AppHaptics.light();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(minHeight: 62),
          decoration: BoxDecoration(
            color: _pressed ? _SettingsUI.cardBgPressed : _SettingsUI.cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _SettingsUI.cardBorder, width: 0.8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: widget.child,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ÚROVEŇ 1: Hlavní obrazovka Nastavení (Oneplay styl na čisté OLED černé)
// ---------------------------------------------------------------------------

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _showAddProfileDialog(
    BuildContext context,
    AppState appState,
  ) async {
    AppHaptics.light();
    final ctrl = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Nový profil'),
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
              }
            },
            child: const Text('Vytvořit'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _handleSwitchProfile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    if (profile.id == appState.activeProfile.id) return;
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

  Widget _buildProfileTile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
    bool isActive,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _handleSwitchProfile(context, appState, profile),
      child: SizedBox(
        width: 82,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                ProfileHeaderActions.buildAvatarWidget(
                  profile: profile,
                  size: 76,
                  fontSize: 25,
                  borderRadius: 18,
                  showActiveBorder: isActive,
                ),
                if (profile.hasPin)
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: const Color(0xFF17171F),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _SettingsUI.cardBorder,
                          width: 0.8,
                        ),
                      ),
                      child: const Icon(
                        CupertinoIcons.lock,
                        color: Color(0xFFFFFFFF),
                        size: 12,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              profile.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isActive
                    ? const Color(0xFFFFFFFF)
                    : const Color(0xFF8E8E93),
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddProfileTile(BuildContext context, AppState appState) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showAddProfileDialog(context, appState),
      child: SizedBox(
        width: 82,
        child: Column(
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: _SettingsUI.cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _SettingsUI.cardBorder,
                  width: 0.8,
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                CupertinoIcons.plus,
                color: Color(0xFFFFFFFF),
                size: 28,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Přidat profil',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF8E8E93),
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final activeProf = appState.activeProfile;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Nastavení'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            18,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            SizedBox(
              height: 110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: appState.profiles.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (ctx, idx) {
                  if (idx == appState.profiles.length) {
                    return _buildAddProfileTile(context, appState);
                  }
                  final p = appState.profiles[idx];
                  return _buildProfileTile(
                    context,
                    appState,
                    p,
                    p.id == activeProf.id,
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _OneplayPressable(
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const ManageProfilesScreen(),
                ),
              ),
              child: Container(
                height: 48,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFF22222C),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _SettingsUI.cardBorder,
                    width: 0.8,
                  ),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Spravovat profily',
                  style: TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            _SettingsUI.groupHeader('PŘEDVOLBY A ÚČTY'),
            _SettingsUI.navCard(
              icon: CupertinoIcons.person,
              title: 'Nastavení účtu',
              subtitle: 'Trakt.tv, TMDB API, Webshare, Přehraj.to, Titulky.com',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const AccountSettingsScreen(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.gear,
              title: 'Nastavení aplikace',
              subtitle: 'Jazyk, titulky, kvalita videa, přehrávač, haptika',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const AppSettingsScreen(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.trash,
              iconColor: const Color(0xFFFF453A),
              title: 'Vymazat mezipaměť (Cache)',
              subtitle: 'Uvolnit dočasné soubory a obnovit katalog',
              showChevron: false,
              onTap: () async {
                await appState.clearAllCaches();
                if (context.mounted) {
                  NetflixTheme.showIosToast(
                    context,
                    'Mezipaměť (Cache) byla vymazána',
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SPRÁVA PROFILŮ & UPRAVIT PROFIL (Oneplay design)
// ---------------------------------------------------------------------------

class ManageProfilesScreen extends StatelessWidget {
  const ManageProfilesScreen({super.key});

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
              }
            },
            child: const Text('Vytvořit'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final profiles = appState.profiles;
    final activeId = appState.activeProfile.id;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(
        context,
        'Spravovat profily',
        trailing: LiquidGlassIconButton(
          icon: CupertinoIcons.plus,
          size: 34,
          iconSize: 18,
          onTap: () => _showAddProfileDialog(context, appState),
        ),
      ),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 14),
              child: Text(
                'Vyberte profil, který chcete upravit. Každý profil uchovává vlastní Trakt.tv účet, Rozkoukané i seznamy.',
                style: TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 13,
                  height: 1.4,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            for (int i = 0; i < profiles.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _OneplayCardButton(
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => EditProfileScreen(profileId: profiles[i].id),
                  ),
                ),
                child: Row(
                  children: [
                    ProfileHeaderActions.buildAvatarWidget(
                      profile: profiles[i],
                      size: 52,
                      fontSize: 18,
                      borderRadius: 14,
                      showActiveBorder: profiles[i].id == activeId,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profiles[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFFFFFFF),
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (profiles[i].id == activeId) 'Aktivní profil',
                              if (profiles[i].hasPin) 'Chráněno PINem',
                              if (profiles[i].id != activeId &&
                                  !profiles[i].hasPin)
                                'Klepnutím upravíte',
                            ].join(' • '),
                            style: const TextStyle(
                              color: Color(0xFF8E8E93),
                              fontSize: 12.5,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (profiles[i].hasPin) ...[
                      const Icon(
                        CupertinoIcons.lock,
                        color: Color(0xFF8E8E93),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Icon(
                      CupertinoIcons.chevron_right,
                      color: Color(0xFF8E8E93),
                      size: 16,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            _SettingsUI.primaryWhiteButton(
              label: 'Přidat další profil',
              onTap: () => _showAddProfileDialog(context, appState),
            ),
          ],
        ),
      ),
    );
  }
}

class EditProfileScreen extends StatefulWidget {
  final String profileId;

  const EditProfileScreen({super.key, required this.profileId});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _nameCtrl;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final appState = AppStateScope.of(context);
    final prof = appState.profiles.firstWhere(
      (p) => p.id == widget.profileId,
      orElse: () => appState.activeProfile,
    );
    _nameCtrl = TextEditingController(text: prof.name);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAvatarActionSheet(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.light();
    final hasCustomPhoto =
        profile.avatarPath != null && profile.avatarPath!.isNotEmpty;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Fotka profilu'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                final xFile = await _picker.pickImage(
                  source: ImageSource.gallery,
                  maxWidth: 512,
                  maxHeight: 512,
                  imageQuality: 85,
                );
                if (xFile != null) {
                  await appState.setProfileAvatar(profile.id, xFile.path);
                  if (mounted) setState(() {});
                }
              } catch (_) {}
            },
            child: const Text('Vybrat fotku z galerie'),
          ),
          if (hasCustomPhoto)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.of(ctx).pop();
                await appState.removeProfileAvatar(profile.id);
                if (mounted) setState(() {});
              },
              child: const Text('Odstranit fotku'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Zrušit'),
        ),
      ),
    );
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
                'Zadejte alespoň 4místný číselný PIN pro ochranu profilu.',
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
          'Opravdu chcete smazat profil „${profile.name}“ včetně jeho historie a seznamů?',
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
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
            child: const Text('Smazat'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveProfileName(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.medium();
    final nextName = _nameCtrl.text.trim();
    if (nextName.isEmpty) {
      NetflixTheme.showIosToast(
        context,
        'Název profilu nesmí být prázdný',
        isError: true,
      );
      return;
    }
    await appState.renameProfile(profile.id, nextName);
    if (!context.mounted) return;
    NetflixTheme.showIosToast(context, 'Změny profilu uloženy');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final profile = appState.profiles.firstWhere(
      (p) => p.id == widget.profileId,
      orElse: () => appState.activeProfile,
    );
    final canDelete = appState.profiles.length > 1;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Upravit profil'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openAvatarActionSheet(context, appState, profile),
                child: SizedBox(
                  width: 106,
                  height: 106,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      ProfileHeaderActions.buildAvatarWidget(
                        profile: profile,
                        size: 96,
                        fontSize: 32,
                        borderRadius: 22,
                        showActiveBorder: false,
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFFFF),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF000000)
                                    .withValues(alpha: 0.45),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            CupertinoIcons.pencil,
                            color: Color(0xFF000000),
                            size: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            _SettingsUI.floatingLabelInput(
              label: 'Název profilu',
              controller: _nameCtrl,
              placeholder: 'Zadejte název profilu',
            ),
            const SizedBox(height: 14),
            _SettingsUI.navCard(
              icon: CupertinoIcons.lock,
              title: 'Profilový PIN',
              trailingText: profile.hasPin ? 'Zapnuto' : 'Vypnuto',
              onTap: () => _showPinDialog(context, appState, profile),
            ),
            if (canDelete) ...[
              const SizedBox(height: 10),
              _SettingsUI.navCard(
                icon: CupertinoIcons.trash,
                iconColor: const Color(0xFFFF453A),
                title: 'Smazat profil',
                titleColor: const Color(0xFFFF453A),
                showChevron: false,
                onTap: () => _confirmDeleteProfile(context, appState, profile),
              ),
            ],
            const SizedBox(height: 26),
            _SettingsUI.primaryWhiteButton(
              label: 'Uložit změny',
              onTap: () => _saveProfileName(context, appState, profile),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ÚROVEŇ 2A: Nastavení účtu (samostatné oddělené karty s outline ikonami)
// ---------------------------------------------------------------------------

class AccountSettingsScreen extends StatelessWidget {
  const AccountSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final s = appState.settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    final traktSubtitle = prof.traktSession != null
        ? 'Připojeno: ${prof.traktSession!.username}'
        : 'Nepřipojeno • Klikněte pro propojení';

    final tmdbSubtitle = s.tmdbApiKey.trim().isNotEmpty
        ? 'Aktivní (předvyplněný API klíč)'
        : 'API klíč není nastaven';

    final wsSubtitle = !s.webshareEnabled
        ? 'Vypnuto'
        : (s.hasWebshareCreds
            ? 'Aktivní (${s.webshareUsername.trim()})'
            : 'Nepřihlášeno');

    final ptSubtitle = !s.prehrajtoEnabled
        ? 'Vypnuto'
        : (s.hasPrehrajtoCreds
            ? 'Aktivní (${s.prehrajtoEmail.trim()})'
            : 'Nepřihlášeno');

    final titSubtitle = s.hasTitulkyCreds
        ? 'Aktivní (${s.titulkyUsername.trim()})'
        : 'Nepřihlášeno (volitelné)';

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Nastavení účtu'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('SYNCHRONIZACE PROFILU'),
            _SettingsUI.navCard(
              icon: CupertinoIcons.arrow_2_circlepath,
              title: 'Trakt.tv (Profil: ${prof.name})',
              subtitle: traktSubtitle,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TraktAccountSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 22),
            _SettingsUI.groupHeader('SDÍLENÉ SLUŽBY A ZDROJE'),
            _SettingsUI.navCard(
              icon: CupertinoIcons.film,
              title: 'TMDB API',
              subtitle: tmdbSubtitle,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TmdbAccountSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.cloud,
              title: 'Webshare.cz',
              subtitle: wsSubtitle,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const WebshareAccountSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.play_rectangle,
              title: 'Přehraj.to',
              subtitle: ptSubtitle,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const PrehrajtoAccountSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.captions_bubble,
              title: 'Titulky.com',
              subtitle: titSubtitle,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TitulkyAccountSettingsPage(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Účet 1: Trakt.tv ---

class TraktAccountSettingsPage extends StatefulWidget {
  const TraktAccountSettingsPage({super.key});

  @override
  State<TraktAccountSettingsPage> createState() =>
      _TraktAccountSettingsPageState();
}

class _TraktAccountSettingsPageState extends State<TraktAccountSettingsPage> {
  String? _traktUserCode;
  String? _traktVerifyUrl;
  Timer? _traktPollTimer;

  @override
  void dispose() {
    _traktPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _startTraktAuth() async {
    AppHaptics.light();
    final appState = AppStateScope.of(context);
    try {
      final res = await appState.trakt.requestDeviceCode(appState.settings);
      final userCode = res['user_code'].toString();
      final deviceCode = res['device_code'].toString();
      final verifyUrl =
          (res['verification_url'] ?? 'https://trakt.tv/activate').toString();
      final intervalSec =
          (int.tryParse(res['interval'].toString()) ?? 5).clamp(3, 15);

      if (!mounted) return;
      setState(() {
        _traktUserCode = userCode;
        _traktVerifyUrl = verifyUrl;
      });

      _traktPollTimer?.cancel();
      _traktPollTimer =
          Timer.periodic(Duration(seconds: intervalSec), (t) async {
        try {
          final sess = await appState.trakt.pollDeviceToken(
            appState.settings,
            deviceCode,
          );
          if (sess != null) {
            t.cancel();
            await appState.setTraktSession(sess);
            await appState.syncTrakt(silent: true);
            if (!mounted) return;
            setState(() {
              _traktUserCode = null;
              _traktVerifyUrl = null;
            });
            NetflixTheme.showIosToast(
              context,
              'Trakt.tv propojeno pro ${appState.activeProfile.name}',
            );
          }
        } catch (_) {}
      });
    } catch (e) {
      if (!mounted) return;
      NetflixTheme.showIosToast(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final s = appState.settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Trakt.tv'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('ÚČET PRO PROFIL: ${prof.name.toUpperCase()}'),
            _SettingsUI.cardContainer(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (prof.traktSession != null) ...[
                    Row(
                      children: [
                        const Icon(
                          CupertinoIcons.checkmark_alt_circle,
                          color: Color(0xFF30D158),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Připojeno k účtu: ${prof.traktSession!.username}',
                            style: const TextStyle(
                              color: Color(0xFFFFFFFF),
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            color: const Color(0xFFFFFFFF),
                            borderRadius: BorderRadius.circular(12),
                            onPressed: () async {
                              AppHaptics.light();
                              await appState.syncTrakt();
                              if (context.mounted) {
                                NetflixTheme.showIosToast(
                                  context,
                                  'Synchronizace dokončena',
                                );
                              }
                            },
                            child: const Text(
                              'Synchronizovat nyní',
                              style: TextStyle(
                                color: Color(0xFF000000),
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          color: const Color(0xFF22222C),
                          borderRadius: BorderRadius.circular(12),
                          onPressed: () {
                            AppHaptics.light();
                            appState.setTraktSession(null);
                          },
                          child: const Text(
                            'Odpojit',
                            style: TextStyle(
                              color: Color(0xFFFF453A),
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const Text(
                      'Tento profil zatím nemá připojený Trakt.tv účet. Po propojení se automaticky synchronizuje watchlist, rozkoukané tituly i zhlédnuté epizody.',
                      style: TextStyle(
                        color: Color(0xFF8E8E93),
                        fontSize: 13.5,
                        height: 1.4,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _SettingsUI.primaryWhiteButton(
                      label: 'Propojit Trakt.tv',
                      onTap: _startTraktAuth,
                    ),
                  ],
                  if (_traktUserCode != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0D12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _SettingsUI.cardBorder,
                          width: 0.7,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () {
                              if (_traktVerifyUrl != null) {
                                launchUrl(
                                  Uri.parse(_traktVerifyUrl!),
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                            },
                            child: Text(
                              'Otevřít $_traktVerifyUrl a zadat kód:',
                              style: const TextStyle(
                                color: Color(0xFF0A84FF),
                                decoration: TextDecoration.underline,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _traktUserCode!,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 3.5,
                              color: Color(0xFF30D158),
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 22),
            _SettingsUI.groupHeader('CHOVÁNÍ'),
            _SettingsUI.switchCard(
              icon: CupertinoIcons.arrow_2_circlepath,
              title: 'Odesílat průběh přehrávání (Scrobble)',
              value: s.traktScrobble,
              onChanged: (v) => appState.updateSettings(
                s.copyWith(traktScrobble: v),
                reloadHome: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Účet 2: TMDB API ---

class TmdbAccountSettingsPage extends StatefulWidget {
  const TmdbAccountSettingsPage({super.key});

  @override
  State<TmdbAccountSettingsPage> createState() =>
      _TmdbAccountSettingsPageState();
}

class _TmdbAccountSettingsPageState extends State<TmdbAccountSettingsPage> {
  late final TextEditingController _ctrl;
  bool _locked = true;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppStateScope.of(context).settings;
    _ctrl = TextEditingController(
      text: s.tmdbApiKey.trim().isNotEmpty ? s.tmdbApiKey : kDefaultTmdbApiKey,
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    AppHaptics.medium();
    final appState = AppStateScope.of(context);
    final raw = _ctrl.text.trim();
    final key = raw.isNotEmpty ? raw : kDefaultTmdbApiKey;
    await appState.updateSettings(
      appState.settings.copyWith(tmdbApiKey: key),
      reloadHome: true,
    );
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'TMDB API klíč uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'TMDB API'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('TMDB METADATA'),
            _SettingsUI.floatingLabelInput(
              label: 'TMDB API klíč (předvyplněno)',
              controller: _ctrl,
              placeholder: kDefaultTmdbApiKey,
              readOnly: _locked,
              suffix: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AppHaptics.selection();
                  setState(() => _locked = !_locked);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Icon(
                    _locked ? CupertinoIcons.lock : CupertinoIcons.lock_open,
                    color: _locked
                        ? const Color(0xFFFFD60A)
                        : const Color(0xFF30D158),
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Klíč je výchozím nastavením předvyplněn a uzamčen proti nechtěnému smazání. Klepnutím na zámeček jej můžete případně upravit.',
                style: TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 12.5,
                  height: 1.4,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            const SizedBox(height: 24),
            _SettingsUI.primaryWhiteButton(
              label: 'Uložit změny',
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Účet 3: Webshare.cz ---

class WebshareAccountSettingsPage extends StatefulWidget {
  const WebshareAccountSettingsPage({super.key});

  @override
  State<WebshareAccountSettingsPage> createState() =>
      _WebshareAccountSettingsPageState();
}

class _WebshareAccountSettingsPageState
    extends State<WebshareAccountSettingsPage> {
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  bool _enabled = true;
  bool _showPass = false;
  String _status = '';
  Color _statusColor = const Color(0xFF8E8E93);
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppStateScope.of(context).settings;
    _userCtrl = TextEditingController(text: s.webshareUsername);
    _passCtrl = TextEditingController(text: s.websharePassword);
    _enabled = s.webshareEnabled;
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  AppSettings _draft(AppSettings cur) => cur.copyWith(
        webshareEnabled: _enabled,
        webshareUsername: _userCtrl.text.trim(),
        websharePassword: _passCtrl.text,
      );

  Future<void> _verify() async {
    AppHaptics.light();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji VIP...';
      _statusColor = const Color(0xFF8E8E93);
    });
    try {
      final res = await appState.webshare.verifyAccount(_draft(appState.settings));
      if (!mounted) return;
      setState(() {
        _status = '${res['username']}: ${res['info']}';
        _statusColor = res['vip'] == true
            ? const Color(0xFF30D158)
            : const Color(0xFFFFD60A);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.toString().replaceFirst('Exception: ', '');
        _statusColor = const Color(0xFFFF453A);
      });
    }
  }

  Future<void> _save() async {
    AppHaptics.medium();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(
      _draft(appState.settings),
      reloadHome: false,
    );
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Webshare.cz uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Webshare.cz'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('PŘIHLÁŠENÍ WEBSHARE.CZ'),
            _SettingsUI.switchCard(
              icon: CupertinoIcons.cloud,
              title: 'Povolit streamy z Webshare.cz',
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            const SizedBox(height: 10),
            _SettingsUI.floatingLabelInput(
              label: 'Uživatelské jméno nebo e-mail',
              controller: _userCtrl,
              placeholder: 'Webshare jméno',
            ),
            const SizedBox(height: 10),
            _SettingsUI.floatingLabelInput(
              label: 'Heslo k účtu',
              controller: _passCtrl,
              placeholder: 'Heslo Webshare',
              obscure: !_showPass,
              suffix: _SettingsUI.eyeSuffix(
                _showPass,
                () => setState(() => _showPass = !_showPass),
              ),
            ),
            const SizedBox(height: 12),
            _SettingsUI.cardContainer(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    color: const Color(0xFF22222C),
                    borderRadius: BorderRadius.circular(10),
                    onPressed: _verify,
                    child: const Text(
                      'Ověřit VIP účet',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _status.isEmpty ? 'VIP stav neověřen' : _status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _statusColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _SettingsUI.primaryWhiteButton(
              label: 'Uložit změny',
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Účet 4: Přehraj.to ---

class PrehrajtoAccountSettingsPage extends StatefulWidget {
  const PrehrajtoAccountSettingsPage({super.key});

  @override
  State<PrehrajtoAccountSettingsPage> createState() =>
      _PrehrajtoAccountSettingsPageState();
}

class _PrehrajtoAccountSettingsPageState
    extends State<PrehrajtoAccountSettingsPage> {
  late final TextEditingController _emailCtrl;
  late final TextEditingController _passCtrl;
  bool _enabled = true;
  bool _showPass = false;
  String _status = '';
  Color _statusColor = const Color(0xFF8E8E93);
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppStateScope.of(context).settings;
    _emailCtrl = TextEditingController(text: s.prehrajtoEmail);
    _passCtrl = TextEditingController(text: s.prehrajtoPassword);
    _enabled = s.prehrajtoEnabled;
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  AppSettings _draft(AppSettings cur) => cur.copyWith(
        prehrajtoEnabled: _enabled,
        prehrajtoEmail: _emailCtrl.text.trim(),
        prehrajtoPassword: _passCtrl.text,
      );

  Future<void> _verify() async {
    AppHaptics.light();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji...';
      _statusColor = const Color(0xFF8E8E93);
    });
    try {
      final res =
          await appState.prehrajto.verifyAccount(_draft(appState.settings));
      if (!mounted) return;
      setState(() {
        _status = res['info'].toString();
        _statusColor = res['premium'] == true
            ? const Color(0xFF30D158)
            : (res['logged_in'] == true
                ? const Color(0xFFFFD60A)
                : const Color(0xFFFF453A));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.toString().replaceFirst('Exception: ', '');
        _statusColor = const Color(0xFFFF453A);
      });
    }
  }

  Future<void> _save() async {
    AppHaptics.medium();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(
      _draft(appState.settings),
      reloadHome: false,
    );
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Přehraj.to uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Přehraj.to'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('PŘIHLÁŠENÍ PŘEHRAJ.TO'),
            _SettingsUI.switchCard(
              icon: CupertinoIcons.play_rectangle,
              title: 'Povolit streamy z Přehraj.to',
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            const SizedBox(height: 10),
            _SettingsUI.floatingLabelInput(
              label: 'Přehraj.to e-mail',
              controller: _emailCtrl,
              placeholder: 'Přihlašovací e-mail',
            ),
            const SizedBox(height: 10),
            _SettingsUI.floatingLabelInput(
              label: 'Heslo k účtu',
              controller: _passCtrl,
              placeholder: 'Heslo Přehraj.to',
              obscure: !_showPass,
              suffix: _SettingsUI.eyeSuffix(
                _showPass,
                () => setState(() => _showPass = !_showPass),
              ),
            ),
            const SizedBox(height: 12),
            _SettingsUI.cardContainer(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    color: const Color(0xFF22222C),
                    borderRadius: BorderRadius.circular(10),
                    onPressed: _verify,
                    child: const Text(
                      'Ověřit účet',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _status.isEmpty ? 'Stav účtu neověřen' : _status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _statusColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _SettingsUI.primaryWhiteButton(
              label: 'Uložit změny',
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Účet 5: Titulky.com ---

class TitulkyAccountSettingsPage extends StatefulWidget {
  const TitulkyAccountSettingsPage({super.key});

  @override
  State<TitulkyAccountSettingsPage> createState() =>
      _TitulkyAccountSettingsPageState();
}

class _TitulkyAccountSettingsPageState
    extends State<TitulkyAccountSettingsPage> {
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  bool _showPass = false;
  String _status = '';
  Color _statusColor = const Color(0xFF8E8E93);
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppStateScope.of(context).settings;
    _userCtrl = TextEditingController(text: s.titulkyUsername);
    _passCtrl = TextEditingController(text: s.titulkyPassword);
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  AppSettings _draft(AppSettings cur) => cur.copyWith(
        titulkyUsername: _userCtrl.text.trim(),
        titulkyPassword: _passCtrl.text,
      );

  Future<void> _verify() async {
    AppHaptics.light();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji...';
      _statusColor = const Color(0xFF8E8E93);
    });
    try {
      final res =
          await appState.titulky.verifyAccount(_draft(appState.settings));
      if (!mounted) return;
      setState(() {
        _status = res['info'].toString();
        _statusColor = res['ok'] == true
            ? const Color(0xFF30D158)
            : const Color(0xFFFF453A);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.toString().replaceFirst('Exception: ', '');
        _statusColor = const Color(0xFFFF453A);
      });
    }
  }

  Future<void> _save() async {
    AppHaptics.medium();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(
      _draft(appState.settings),
      reloadHome: false,
    );
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Titulky.com uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Titulky.com'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('PŘIHLÁŠENÍ TITULKY.COM'),
            _SettingsUI.floatingLabelInput(
              label: 'Uživatelské jméno na Titulky.com',
              controller: _userCtrl,
              placeholder: 'Uživatelské jméno',
            ),
            const SizedBox(height: 10),
            _SettingsUI.floatingLabelInput(
              label: 'Heslo k účtu',
              controller: _passCtrl,
              placeholder: 'Heslo Titulky.com',
              obscure: !_showPass,
              suffix: _SettingsUI.eyeSuffix(
                _showPass,
                () => setState(() => _showPass = !_showPass),
              ),
            ),
            const SizedBox(height: 12),
            _SettingsUI.cardContainer(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    color: const Color(0xFF22222C),
                    borderRadius: BorderRadius.circular(10),
                    onPressed: _verify,
                    child: const Text(
                      'Ověřit přihlášení',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _status.isEmpty ? 'Přihlášení neověřeno' : _status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _statusColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _SettingsUI.primaryWhiteButton(
              label: 'Uložit změny',
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ÚROVEŇ 2B: Nastavení aplikace (samostatné oddělené karty s outline ikonami)
// ---------------------------------------------------------------------------

class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppStateScope.of(context).settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    const langNames = {0: 'CZ dabing', 1: 'SK dabing', 2: 'Originál EN'};
    const qualNames = {0: 'Automaticky', 1: '4K UHD', 2: '1080p', 3: '720p'};

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Nastavení aplikace'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('OBECNÉ A PŘEHRÁVÁNÍ'),
            _SettingsUI.navCard(
              icon: CupertinoIcons.speaker_2,
              title: 'Jazyk a zvuk',
              subtitle:
                  'Audio: ${langNames[s.preferredLanguage] ?? 'CZ dabing'}',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const AudioLanguageSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.captions_bubble,
              title: 'Titulky',
              subtitle: 'Živý náhled, velikost, barva, styl a pozadí',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const SubtitlesSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.slider_horizontal_3,
              title: 'Kvalita a zdroje',
              subtitle:
                  'Kvalita: ${qualNames[s.preferredQuality] ?? 'Automaticky'} • Filtry DoVi/HDR',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const QualitySourcesSettingsPage(),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.navCard(
              icon: CupertinoIcons.play_circle,
              title: 'Chování přehrávače a ovládání',
              subtitle: 'PiP, další díl, Pinch-to-Zoom, haptická odezva',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const PlayerBehaviorSettingsPage(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Aplikace 1: Jazyk a zvuk ---

class AudioLanguageSettingsPage extends StatelessWidget {
  const AudioLanguageSettingsPage({super.key});

  static const Map<int, String> _audioLangOptions = {
    0: 'CZ dabing',
    1: 'SK dabing',
    2: 'Originál EN',
  };

  static const Map<int, String> _boostOptions = {
    0: 'Vypnuto (100 %)',
    1: 'Střední (150 %)',
    2: 'Vysoké (200 %)',
  };

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Jazyk a zvuk'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('ZVUKOVÉ PREFERENCE'),
            _SettingsUI.pickerCard(
              icon: CupertinoIcons.speaker_2,
              title: 'Primární jazyk audia',
              valueText: _audioLangOptions[s.preferredLanguage] ?? 'CZ dabing',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Primární jazyk audia',
                currentValue: s.preferredLanguage,
                options: _audioLangOptions,
                onSelected: (v) => save(s.copyWith(preferredLanguage: v)),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.pickerCard(
              icon: CupertinoIcons.slider_horizontal_3,
              title: 'Zesílení hlasitosti dialogů',
              valueText: _boostOptions[s.dialogueBoost] ?? 'Vypnuto (100 %)',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Zesílení hlasitosti dialogů',
                currentValue: s.dialogueBoost,
                options: _boostOptions,
                onSelected: (v) => save(s.copyWith(dialogueBoost: v)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Aplikace 2: Titulky (s živým interaktivním náhledem) ---

class SubtitlesSettingsPage extends StatelessWidget {
  const SubtitlesSettingsPage({super.key});

  static const Map<int, String> _subSizeOptions = {
    0: 'Malé',
    1: 'Střední',
    2: 'Velké',
    3: 'Obří',
  };

  static const Map<int, String> _subColorOptions = {
    0: 'Bílá',
    1: 'Žlutá (kino)',
    2: 'Světle modrá',
  };

  static const Map<int, String> _subFontOptions = {
    0: 'Moderní Sans',
    1: 'Tučné (Bold)',
    2: 'Filmové Serif',
  };

  static const Map<int, String> _subBgOptions = {
    0: 'Stín bez pozadí',
    1: 'Poloprůhledný box',
    2: 'Plný černý box',
  };

  static double _fontSizeFromPreset(int preset) {
    switch (preset) {
      case 0:
        return 16.0;
      case 2:
        return 24.0;
      case 3:
        return 29.0;
      default:
        return 20.0;
    }
  }

  static Color _colorFromPreset(int preset) {
    switch (preset) {
      case 1:
        return const Color(0xFFFFE066);
      case 2:
        return const Color(0xFF7DD3FC);
      default:
        return const Color(0xFFFFFFFF);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    final previewSize = _fontSizeFromPreset(s.subFontSizePreset);
    final previewColor = _colorFromPreset(s.subColorPreset);
    final previewWeight =
        s.subFontPreset == 1 ? FontWeight.w800 : FontWeight.w600;
    final previewFamily = s.subFontPreset == 2 ? 'Georgia' : null;
    final Color? previewBg = s.subBgPreset == 0
        ? null
        : (s.subBgPreset == 1
            ? const Color(0xA6000000)
            : const Color(0xFF000000));
    final List<Shadow>? previewShadows = s.subBgPreset == 0
        ? const [
            Shadow(
              color: Color(0xFF000000),
              blurRadius: 8,
              offset: Offset(0, 1.5),
            ),
            Shadow(
              color: Color(0xFF000000),
              blurRadius: 3,
              offset: Offset(1, 1),
            ),
          ]
        : null;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Titulky'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('ŽIVÝ NÁHLED TITULKŮ'),
            Container(
              height: 172,
              width: double.infinity,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _SettingsUI.cardBorder,
                  width: 0.8,
                ),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF1A2234),
                    Color(0xFF12141E),
                    Color(0xFF28161C),
                  ],
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'assets/fanart.jpg',
                    fit: BoxFit.cover,
                    opacity: const AlwaysStoppedAnimation(0.45),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x22000000),
                          Color(0x99000000),
                        ],
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                      child: Container(
                        padding: s.subBgPreset == 0
                            ? EdgeInsets.zero
                            : const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                        decoration: BoxDecoration(
                          color: previewBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Takhle budou vypadat vaše titulky ve filmu.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: previewSize,
                            height: 1.32,
                            color: previewColor,
                            fontWeight: previewWeight,
                            fontFamily: previewFamily,
                            shadows: previewShadows,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            _SettingsUI.groupHeader('AUTOMATICKÉ ZAPÍNÁNÍ'),
            _SettingsUI.switchCard(
              icon: CupertinoIcons.captions_bubble,
              title: 'Automaticky zapnout CZ/SK titulky u cizojazyčného audia',
              value: s.autoSubtitlesForeign,
              onChanged: (v) => save(
                s.copyWith(
                  autoSubtitlesForeign: v,
                  subtitleMode: v ? 0 : 2,
                ),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              icon: CupertinoIcons.star,
              title: 'Preferovat české titulky před slovenskými',
              value: s.preferCzSubs,
              onChanged: (v) => save(s.copyWith(preferCzSubs: v)),
            ),
            const SizedBox(height: 22),
            _SettingsUI.groupHeader('VZHLED TITULKŮ'),
            _SettingsUI.pickerCard(
              title: 'Velikost písma',
              valueText: _subSizeOptions[s.subFontSizePreset] ?? 'Střední',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Velikost písma',
                currentValue: s.subFontSizePreset,
                options: _subSizeOptions,
                onSelected: (v) => save(s.copyWith(subFontSizePreset: v)),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.pickerCard(
              title: 'Barva písma',
              valueText: _subColorOptions[s.subColorPreset] ?? 'Bílá',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Barva písma',
                currentValue: s.subColorPreset,
                options: _subColorOptions,
                onSelected: (v) => save(s.copyWith(subColorPreset: v)),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.pickerCard(
              title: 'Styl písma',
              valueText: _subFontOptions[s.subFontPreset] ?? 'Moderní Sans',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Styl písma',
                currentValue: s.subFontPreset,
                options: _subFontOptions,
                onSelected: (v) => save(s.copyWith(subFontPreset: v)),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.pickerCard(
              title: 'Pozadí titulků',
              valueText: _subBgOptions[s.subBgPreset] ?? 'Stín bez pozadí',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Pozadí titulků',
                currentValue: s.subBgPreset,
                options: _subBgOptions,
                onSelected: (v) => save(s.copyWith(subBgPreset: v)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Aplikace 3: Kvalita a zdroje ---

class QualitySourcesSettingsPage extends StatelessWidget {
  const QualitySourcesSettingsPage({super.key});

  static const Map<int, String> _qualityOptions = {
    0: 'Automaticky',
    1: '4K UHD',
    2: '1080p Full HD',
    3: '720p',
  };

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: _SettingsUI.navBar(context, 'Kvalita a zdroje'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('STREAMY A FILTRY'),
            _SettingsUI.pickerCard(
              icon: CupertinoIcons.film,
              title: 'Preferovaná kvalita videa',
              valueText: _qualityOptions[s.preferredQuality] ?? 'Automaticky',
              onTap: () => _SettingsUI.showPickerSheet<int>(
                context,
                title: 'Preferovaná kvalita videa',
                currentValue: s.preferredQuality,
                options: _qualityOptions,
                onSelected: (v) => save(s.copyWith(preferredQuality: v)),
              ),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Upřednostnit soubory po datu vydání na VOD',
              value: s.prioritizePostVod,
              onChanged: (v) => save(s.copyWith(prioritizePostVod: v)),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Skrýt Dolby Vision (DoVi)',
              value: s.filterDovi,
              onChanged: (v) => save(s.copyWith(filterDovi: v)),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Skrýt HDR streamy',
              value: s.filterHdr,
              onChanged: (v) => save(s.copyWith(filterHdr: v)),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Upozornit na mobilní data',
              value: s.wifiOnlyOrWarnCellular,
              onChanged: (v) => save(s.copyWith(wifiOnlyOrWarnCellular: v)),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Podstránka Aplikace 4: Chování přehrávače a ovládání ---

class PlayerBehaviorSettingsPage extends StatefulWidget {
  const PlayerBehaviorSettingsPage({super.key});

  @override
  State<PlayerBehaviorSettingsPage> createState() =>
      _PlayerBehaviorSettingsPageState();
}

class _PlayerBehaviorSettingsPageState
    extends State<PlayerBehaviorSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final allowLandscape = appState.storage.loadAllowLandscape();
    final bottomPad = MediaQuery.of(context).padding.bottom;

    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar:
          _SettingsUI.navBar(context, 'Chování přehrávače a ovládání'),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 28.0,
          ),
          children: [
            _SettingsUI.groupHeader('PŘEHRÁVAČ'),
            _SettingsUI.switchCard(
              title: 'Automaticky přehrát další díl seriálu',
              value: s.autoPlayNextEpisode,
              onChanged: (v) => save(s.copyWith(autoPlayNextEpisode: v)),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Automatický Obraz v obraze (PiP) při odchodu z aplikace',
              value: s.autoPipOnBackground,
              onChanged: (v) => save(s.copyWith(autoPipOnBackground: v)),
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Povolit gesto Pinch-to-Zoom (roztahování prsty)',
              value: s.enablePinchToZoom,
              onChanged: (v) => save(s.copyWith(enablePinchToZoom: v)),
            ),
            const SizedBox(height: 22),
            _SettingsUI.groupHeader('OVLÁDÁNÍ A ORIENTACE'),
            _SettingsUI.switchCard(
              title: 'Povolit otáčení celé aplikace na šířku (Landscape)',
              value: allowLandscape,
              onChanged: (v) async {
                await appState.storage.saveAllowLandscape(v);
                if (mounted) setState(() {});
              },
            ),
            const SizedBox(height: 10),
            _SettingsUI.switchCard(
              title: 'Haptická odezva (Vibrace při ovládání)',
              subtitle:
                  'Jemné zavibrování při klepnutí na tlačítka, filtry a gesta',
              value: s.hapticsEnabled,
              onChanged: (v) => save(s.copyWith(hapticsEnabled: v)),
            ),
          ],
        ),
      ),
    );
  }
}