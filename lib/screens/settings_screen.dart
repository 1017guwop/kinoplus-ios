import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/csfd_service.dart';
import '../services/log_service.dart';
import '../theme/netflix_theme.dart';
import '../widgets/avatar_crop_screen.dart';
import '../widgets/profile_header_actions.dart';

class _SettingsTheme {
  static const Color bg = Color(0xFF0A0A0C);
  static const Color cardBg = Color(0xFF141418);
  static const Color cardBgPressed = Color(0xFF1E1E24);
  static const Color dividerColor = Color(0x14FFFFFF);
  static const Color textMuted = Color(0xFF8E8E93);
  static const Color switchActive = Color(0xFF30D158);

  static Widget scaffold({
    required BuildContext context,
    required String title,
    required Widget child,
    Widget? bottomBar,
    bool dismissKeyboardOnTap = false,
  }) {
    final topPad = MediaQuery.of(context).padding.top;
    final bodyWidget = dismissKeyboardOnTap
        ? GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusScope.of(context).unfocus(),
            child: child,
          )
        : child;

    return CupertinoPageScaffold(
      backgroundColor: bg,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(child: bodyWidget),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: Container(
                  height: topPad + 64,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFF0A0A0C),
                        Color(0xD90A0A0C),
                        Color(0x000A0A0C),
                      ],
                      stops: [0.0, 0.65, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: RepaintBoundary(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 8),
                child: SizedBox(
                  height: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: _Pressable(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              color: Color(0xCC1E1E24),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              CupertinoIcons.chevron_back,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 52),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: NetflixTheme.displayFont,
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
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
          if (bottomBar != null)
            Positioned(left: 0, right: 0, bottom: 0, child: bottomBar),
        ],
      ),
    );
  }

  static Widget sectionHeading(String title, {double top = 22}) => Padding(
        padding: EdgeInsets.fromLTRB(6, top, 6, 9),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontFamily: NetflixTheme.bodyFont,
            color: textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
            decoration: TextDecoration.none,
          ),
        ),
      );

  /// Statická skupina bez offscreen `Clip.antiAlias` vrstvy (zaoblení při stisku řeší přímo `borderRadius` řádků).
  static Widget groupCard(List<Widget> rows) {
    final children = <Widget>[];
    for (int i = 0; i < rows.length; i++) {
      final isFirst = i == 0;
      final isLast = i == rows.length - 1;
      final rowRadius = BorderRadius.vertical(
        top: isFirst ? const Radius.circular(16) : Radius.zero,
        bottom: isLast ? const Radius.circular(16) : Radius.zero,
      );
      final row = rows[i];
      children.add(row is _GroupRowTap ? row.copyWithRadius(rowRadius) : row);
      if (!isLast) {
        children.add(
          const Padding(
            padding: EdgeInsets.only(left: 58),
            child: SizedBox(
              height: 0.5,
              child: ColoredBox(color: dividerColor),
            ),
          ),
        );
      }
    }
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }

  static Widget groupRow({
    required IconData icon,
    required String title,
    String? subtitle,
    String? trailingText,
    Color iconColor = Colors.white,
    Color titleColor = Colors.white,
    bool showChevron = true,
    required VoidCallback onTap,
  }) =>
      _GroupRowTap(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Center(child: Icon(icon, color: iconColor, size: 21)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: titleColor,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: textMuted,
                        fontSize: 12.5,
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
                  fontFamily: NetflixTheme.bodyFont,
                  color: textMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
            if (showChevron) ...[
              const SizedBox(width: 8),
              const Icon(
                CupertinoIcons.chevron_right,
                color: Color(0xFF63636A),
                size: 15,
              ),
            ],
          ],
        ),
      );

  static Widget primaryButton({
    required String label,
    required VoidCallback? onTap,
    bool loading = false,
  }) =>
      _Pressable(
        onTap: loading ? null : onTap,
        child: Container(
          height: 52,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: loading
              ? const CupertinoActivityIndicator(color: bg)
              : Text(
                  label,
                  style: const TextStyle(
                    fontFamily: NetflixTheme.displayFont,
                    color: bg,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    decoration: TextDecoration.none,
                  ),
                ),
        ),
      );

  static Widget card({
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
  }) =>
      Container(
        constraints: const BoxConstraints(minHeight: 60),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
        ),
        padding: padding,
        child: child,
      );

  static Widget navCard({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
    Color titleColor = Colors.white,
    String? trailingText,
    bool showChevron = true,
  }) =>
      _CardTap(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Center(child: Icon(icon, color: iconColor, size: 21)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: titleColor,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: textMuted,
                        fontSize: 12.5,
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
                  fontFamily: NetflixTheme.bodyFont,
                  color: textMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
            if (showChevron) ...[
              const SizedBox(width: 8),
              const Icon(
                CupertinoIcons.chevron_right,
                color: Color(0xFF63636A),
                size: 15,
              ),
            ],
          ],
        ),
      );

  static Widget pickerCard({
    required String title,
    required String valueText,
    required VoidCallback onTap,
    IconData? icon,
    String? subtitle,
  }) =>
      _CardTap(
        onTap: onTap,
        child: Row(
          children: [
            if (icon != null) ...[
              SizedBox(
                width: 28,
                child: Center(child: Icon(icon, color: Colors.white, size: 21)),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: textMuted,
                        fontSize: 12.5,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueText,
              style: const TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: textMuted,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              CupertinoIcons.chevron_right,
              color: Color(0xFF63636A),
              size: 15,
            ),
          ],
        ),
      );

  static Widget switchCard({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
    IconData? icon,
  }) =>
      card(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[
              SizedBox(
                width: 28,
                child: Center(child: Icon(icon, color: Colors.white, size: 21)),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: textMuted,
                        fontSize: 12.2,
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
              activeTrackColor: switchActive,
              inactiveTrackColor: const Color(0xFF2C2C34),
              onChanged: (v) {
                AppHaptics.selection();
                onChanged(v);
              },
            ),
          ],
        ),
      );

  static Widget floatingLabelInput({
    required String label,
    required TextEditingController controller,
    required String placeholder,
    bool obscure = false,
    bool readOnly = false,
    TextInputType? keyboardType,
    Widget? suffix,
  }) =>
      Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 4),
                  CupertinoTextField(
                    controller: controller,
                    obscureText: obscure,
                    readOnly: readOnly,
                    keyboardType: keyboardType,
                    autocorrect: false,
                    enableSuggestions: false,
                    placeholder: placeholder,
                    placeholderStyle: const TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Color(0xFF5A5A64),
                      fontSize: 15,
                    ),
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: readOnly ? const Color(0x99FFFFFF) : Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    cursorColor: Colors.white,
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

  static Widget eyeSuffix(bool visible, VoidCallback onToggle) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.selection();
          onToggle();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Icon(
            visible ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
            color: textMuted,
            size: 20,
          ),
        ),
      );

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
                    fontFamily: NetflixTheme.bodyFont,
                    color: Colors.white,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 17,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    CupertinoIcons.checkmark_alt,
                    color: Colors.white,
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

class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Pressable({required this.child, required this.onTap});
  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown:
            widget.onTap == null ? null : (_) => setState(() => _pressed = true),
        onTapCancel:
            widget.onTap == null ? null : () => setState(() => _pressed = false),
        onTapUp:
            widget.onTap == null ? null : (_) => setState(() => _pressed = false),
        onTap: widget.onTap == null
            ? null
            : () {
                AppHaptics.light();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _pressed ? 0.975 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      );
}

class _CardTap extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _CardTap({required this.child, required this.onTap});
  @override
  State<_CardTap> createState() => _CardTapState();
}

class _CardTapState extends State<_CardTap> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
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
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            constraints: const BoxConstraints(minHeight: 60),
            decoration: BoxDecoration(
              color: _pressed
                  ? _SettingsTheme.cardBgPressed
                  : _SettingsTheme.cardBg,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: widget.child,
          ),
        ),
      );
}

class _GroupRowTap extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final BorderRadius borderRadius;

  const _GroupRowTap({
    required this.child,
    required this.onTap,
    this.borderRadius = BorderRadius.zero,
  });

  _GroupRowTap copyWithRadius(BorderRadius radius) => _GroupRowTap(
        onTap: onTap,
        borderRadius: radius,
        child: child,
      );

  @override
  State<_GroupRowTap> createState() => _GroupRowTapState();
}

class _GroupRowTapState extends State<_GroupRowTap> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          AppHaptics.light();
          widget.onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          constraints: const BoxConstraints(minHeight: 58),
          decoration: BoxDecoration(
            color: _pressed ? _SettingsTheme.cardBgPressed : Colors.transparent,
            borderRadius: widget.borderRadius,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: widget.child,
        ),
      );
}

class SettingsScreen extends StatefulWidget {
  final bool initialManageMode;
  const SettingsScreen({super.key, this.initialManageMode = false});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _manageMode = widget.initialManageMode;

  @override
  void initState() {
    super.initState();
    LogService.instance.setScreen('Profil a nastavení');
  }

  Widget _buildManageProfileTile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.light();
        Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) => EditProfileScreen(profileId: profile.id),
          ),
        );
      },
      child: SizedBox(
        width: 108,
        child: Column(
          children: [
            RepaintBoundary(
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  ProfileHeaderActions.buildAvatarWidget(
                    profile: profile,
                    size: 76,
                    fontSize: 24,
                    isCircular: true,
                    monochrome: true,
                    showActiveBorder: profile.id == appState.activeProfile.id,
                  ),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.pencil,
                      color: _SettingsTheme.bg,
                      size: 19,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              profile.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddProfileTile(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.light();
          Navigator.of(context).push(
            CupertinoPageRoute<void>(
              builder: (_) => const NewProfileScreen(),
            ),
          );
        },
        child: SizedBox(
          width: 108,
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: const BoxDecoration(
                  color: Color(0xFF1E1E24),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(
                  CupertinoIcons.plus,
                  color: Colors.white70,
                  size: 26,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Přidat profil',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: NetflixTheme.bodyFont,
                  color: _SettingsTheme.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final activeProf = appState.activeProfile;
    final mq = MediaQuery.of(context);

    return _SettingsTheme.scaffold(
      context: context,
      title: _manageMode ? 'Spravovat profily' : 'Profil a nastavení',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          18,
          mq.padding.top + 74,
          18,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          if (!_manageMode) ...[
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => EditProfileScreen(profileId: activeProf.id),
                  ),
                ),
                child: RepaintBoundary(
                  child: ProfileHeaderActions.buildAvatarWidget(
                    profile: activeProf,
                    size: 96,
                    fontSize: 32,
                    isCircular: true,
                    monochrome: true,
                    showActiveBorder: true,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                activeProf.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: NetflixTheme.displayFont,
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    ProfileHeaderActions.showSwitchProfilesSheet(context),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Text(
                    'Přepnout profil',
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: _SettingsTheme.textMuted,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),

            _SettingsTheme.sectionHeading('Účet', top: 6),
            _SettingsTheme.groupCard([
              _SettingsTheme.groupRow(
                icon: CupertinoIcons.person_circle,
                title: 'Nastavení účtu',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const AccountSettingsScreen(),
                  ),
                ),
              ),
              _SettingsTheme.groupRow(
                icon: CupertinoIcons.person_2,
                title: 'Spravovat profily',
                onTap: () => setState(() => _manageMode = true),
              ),
            ]),

            _SettingsTheme.sectionHeading('Aplikace', top: 24),
            _SettingsTheme.groupCard([
              _SettingsTheme.groupRow(
                icon: CupertinoIcons.gear,
                title: 'Nastavení aplikace',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const AppSettingsScreen(),
                  ),
                ),
              ),
              _SettingsTheme.groupRow(
                icon: CupertinoIcons.trash,
                title: 'Vymazat mezipaměť',
                subtitle: 'Obnoví katalog',
                showChevron: false,
                onTap: () async {
                  await appState.clearAllCaches();
                  if (context.mounted) {
                    NetflixTheme.showIosToast(
                      context,
                      'Mezipaměť byla vymazána',
                    );
                  }
                },
              ),
            ]),
          ] else ...[
            const SizedBox(height: 12),
            Center(
              child: Wrap(
                spacing: 14,
                runSpacing: 20,
                alignment: WrapAlignment.center,
                children: [
                  for (final p in appState.profiles)
                    _buildManageProfileTile(context, appState, p),
                  _buildAddProfileTile(context),
                ],
              ),
            ),
            const SizedBox(height: 30),
            _SettingsTheme.primaryButton(
              label: 'Hotovo',
              onTap: () => setState(() => _manageMode = false),
            ),
          ],
        ],
      ),
    );
  }
}

class NewProfileScreen extends StatefulWidget {
  const NewProfileScreen({super.key});
  @override
  State<NewProfileScreen> createState() => _NewProfileScreenState();
}

class _NewProfileScreenState extends State<NewProfileScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _pinCtrl = TextEditingController();
  int _colorIdx = 0;
  String? _pendingAvatarPath;
  bool _usePin = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _colorIdx = AppStateScope.of(context).profiles.length % 6;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndCropAvatar() async {
    AppHaptics.light();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Avatar profilu'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                final xFile = await _picker.pickImage(
                  source: ImageSource.gallery,
                  maxWidth: 1600,
                  maxHeight: 1600,
                  imageQuality: 92,
                );
                if (xFile != null && mounted) {
                  final cropped =
                      await AvatarCropScreen.open(context, xFile.path);
                  if (cropped != null && mounted) {
                    ProfileHeaderActions.invalidateAvatarCache(cropped);
                    setState(() => _pendingAvatarPath = cropped);
                  }
                }
              } catch (_) {}
            },
            child: const Text('Vybrat a oříznout fotku z galerie'),
          ),
          if (_pendingAvatarPath != null)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () {
                Navigator.of(ctx).pop();
                setState(() => _pendingAvatarPath = null);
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

  Future<void> _create() async {
    AppHaptics.medium();
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      NetflixTheme.showIosToast(
        context,
        'Zadejte název profilu',
        isError: true,
      );
      return;
    }
    final pin = _usePin ? _pinCtrl.text.trim() : '';
    if (_usePin && pin.length < 4) {
      NetflixTheme.showIosToast(
        context,
        'PIN musí mít alespoň 4 číslice',
        isError: true,
      );
      return;
    }
    final appState = AppStateScope.of(context);
    final created =
        await appState.addProfile(name, colorIndex: _colorIdx, pin: pin);
    if (_pendingAvatarPath != null && File(_pendingAvatarPath!).existsSync()) {
      await appState.setProfileAvatar(created.id, _pendingAvatarPath!);
      ProfileHeaderActions.invalidateAvatarCache();
    }
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Profil „$name“ vytvořen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final preview = UserProfile(
      id: 'preview',
      name: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'N',
      colorIndex: _colorIdx,
      avatarPath: _pendingAvatarPath,
    );

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Nový profil',
      dismissKeyboardOnTap: true,
      bottomBar: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 14) + 6,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x000A0A0C), Color(0xF50A0A0C)],
          ),
        ),
        child: _SettingsTheme.primaryButton(
          label: 'Vytvořit profil',
          onTap: _create,
        ),
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, mq.padding.top + 82, 16, 120),
        children: [
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pickAndCropAvatar,
              child: RepaintBoundary(
                child: SizedBox(
                  width: 112,
                  height: 112,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      ProfileHeaderActions.buildAvatarWidget(
                        profile: preview,
                        size: 98,
                        fontSize: 34,
                        isCircular: true,
                        monochrome: true,
                        showActiveBorder: true,
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.pencil,
                            color: _SettingsTheme.bg,
                            size: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Container(
            decoration: BoxDecoration(
              color: _SettingsTheme.cardBg,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: CupertinoTextField(
              controller: _nameCtrl,
              placeholder: 'Název profilu',
              placeholderStyle: const TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: Color(0xFF5A5A64),
                fontSize: 16,
              ),
              style: const TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              cursorColor: Colors.white,
              padding: EdgeInsets.zero,
              decoration: const BoxDecoration(),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 14),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.lock,
            title: 'Profilový PIN',
            subtitle: 'Ochrání profil při přepínání',
            value: _usePin,
            onChanged: (v) => setState(() => _usePin = v),
          ),
          if (_usePin) ...[
            const SizedBox(height: 10),
            _SettingsTheme.floatingLabelInput(
              label: 'Číselný PIN (4–6 číslic)',
              controller: _pinCtrl,
              placeholder: 'Např. 1234',
              obscure: true,
              keyboardType: TextInputType.number,
            ),
          ],
          const SizedBox(height: 14),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'Klepnutím na ikonu tužky můžete vybrat a oříznout vlastní fotku.',
              style: TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: _SettingsTheme.textMuted,
                fontSize: 13,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ],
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

  Future<void> _openAvatarSheet(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    AppHaptics.light();
    final hasPhoto =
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
                  maxWidth: 1600,
                  maxHeight: 1600,
                  imageQuality: 92,
                );
                if (xFile != null && context.mounted) {
                  final croppedPath =
                      await AvatarCropScreen.open(context, xFile.path);
                  if (croppedPath != null) {
                    await appState.setProfileAvatar(profile.id, croppedPath);
                    ProfileHeaderActions.invalidateAvatarCache();
                    if (mounted) setState(() {});
                  }
                }
              } catch (_) {}
            },
            child: const Text('Vybrat a oříznout fotku z galerie'),
          ),
          if (hasPhoto)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.of(ctx).pop();
                if (context.mounted) {
                  final recropped = await AvatarCropScreen.open(
                    context,
                    profile.avatarPath!,
                  );
                  if (recropped != null) {
                    await appState.setProfileAvatar(profile.id, recropped);
                    ProfileHeaderActions.invalidateAvatarCache();
                    if (mounted) setState(() {});
                  }
                }
              },
              child: const Text('Upravit výřez současné fotky'),
            ),
          if (hasPhoto)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.of(ctx).pop();
                await appState.removeProfileAvatar(profile.id);
                ProfileHeaderActions.invalidateAvatarCache();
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
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            obscureText: true,
            maxLength: 6,
            keyboardType: TextInputType.number,
            placeholder: '4–6 číslic (např. 1234)',
            placeholderStyle: const TextStyle(color: Color(0xFF8E8E93)),
            style: const TextStyle(color: Colors.white, letterSpacing: 4),
            textAlign: TextAlign.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A22),
              borderRadius: BorderRadius.circular(8),
            ),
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

  Future<void> _confirmDelete(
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
              ProfileHeaderActions.invalidateAvatarCache();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Smazat'),
          ),
        ],
      ),
    );
  }

  Future<void> _save(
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
    final mq = MediaQuery.of(context);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Upravit profil',
      dismissKeyboardOnTap: true,
      bottomBar: Container(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 14) + 6,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x000A0A0C), Color(0xF50A0A0C)],
          ),
        ),
        child: _SettingsTheme.primaryButton(
          label: 'Uložit změny',
          onTap: () => _save(context, appState, profile),
        ),
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, mq.padding.top + 76, 16, 120),
        children: [
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openAvatarSheet(context, appState, profile),
              child: RepaintBoundary(
                child: SizedBox(
                  width: 112,
                  height: 112,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      ProfileHeaderActions.buildAvatarWidget(
                        profile: profile,
                        size: 98,
                        fontSize: 34,
                        isCircular: true,
                        monochrome: true,
                        showActiveBorder: true,
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            CupertinoIcons.pencil,
                            color: _SettingsTheme.bg,
                            size: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              profile.name,
              style: const TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: Colors.white,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(height: 22),
          _SettingsTheme.floatingLabelInput(
            label: 'Název profilu',
            controller: _nameCtrl,
            placeholder: 'Zadejte název profilu',
          ),
          const SizedBox(height: 16),
          _SettingsTheme.navCard(
            icon: CupertinoIcons.lock,
            title: 'Profilový PIN',
            subtitle: profile.hasPin
                ? 'Profil je chráněn PINem'
                : 'Nastavte si PIN pro svůj profil',
            trailingText: profile.hasPin ? 'Zapnuto' : null,
            onTap: () => _showPinDialog(context, appState, profile),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.navCard(
            icon: CupertinoIcons.speaker_2,
            title: 'Jazykové preference',
            subtitle: 'Nastavte si jazyk, zvuk a titulky',
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const AudioLanguageSettingsPage(),
              ),
            ),
          ),
          if (canDelete) ...[
            const SizedBox(height: 10),
            _SettingsTheme.navCard(
              icon: CupertinoIcons.trash,
              iconColor: const Color(0xFFFF453A),
              title: 'Smazat profil',
              titleColor: const Color(0xFFFF453A),
              showChevron: false,
              onTap: () => _confirmDelete(context, appState, profile),
            ),
          ],
        ],
      ),
    );
  }
}

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});
  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final s = appState.settings;
    final mq = MediaQuery.of(context);

    final csfdStarEnabled = appState.storage.loadCsfdStarRatingEnabled();
    final csfdLogged = CsfdService.instance.isLoggedIn(appState.storage);
    final csfdUser = appState.storage.loadCsfdUsername();

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Nastavení účtu',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          18,
          mq.padding.top + 66,
          18,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Účet', top: 8),
          _SettingsTheme.groupCard([
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.arrow_2_circlepath,
              title: 'Trakt.tv (${prof.name})',
              subtitle: prof.traktSession != null
                  ? 'Připojeno: ${prof.traktSession!.username}'
                  : 'Nepřipojeno • Klikněte pro propojení',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TraktAccountSettingsPage(),
                ),
              ),
            ),
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.star_circle,
              title: 'ČSFD.cz',
              subtitle: !csfdLogged
                  ? 'Nepřihlášeno • Klikněte pro propojení'
                  : (csfdStarEnabled
                      ? 'Přihlášeno ($csfdUser) • Hodnocení hvězdičkami ZAP'
                      : 'Přihlášeno ($csfdUser) • Hodnocení hvězdičkami VYP'),
              onTap: () async {
                await Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const CsfdAccountSettingsPage(),
                  ),
                );
                if (mounted) setState(() {});
              },
            ),
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.film,
              title: 'TMDB API',
              subtitle: s.tmdbApiKey.trim().isNotEmpty
                  ? 'Aktivní API klíč'
                  : 'API klíč není nastaven',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TmdbAccountSettingsPage(),
                ),
              ),
            ),
          ]),
          _SettingsTheme.sectionHeading('Zdroje streamů a titulků', top: 24),
          _SettingsTheme.groupCard([
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.cloud,
              title: 'Webshare.cz',
              subtitle: !s.webshareEnabled
                  ? 'Vypnuto'
                  : (s.hasWebshareCreds
                      ? 'Aktivní (${s.webshareUsername.trim()})'
                      : 'Nepřihlášeno'),
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const WebshareAccountSettingsPage(),
                ),
              ),
            ),
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.play_rectangle,
              title: 'Přehraj.to',
              subtitle: !s.prehrajtoEnabled
                  ? 'Vypnuto'
                  : (s.hasPrehrajtoCreds
                      ? 'Aktivní (${s.prehrajtoEmail.trim()})'
                      : 'Nepřihlášeno'),
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const PrehrajtoAccountSettingsPage(),
                ),
              ),
            ),
            _SettingsTheme.groupRow(
              icon: CupertinoIcons.captions_bubble,
              title: 'Titulky.com',
              subtitle: s.hasTitulkyCreds
                  ? 'Aktivní (${s.titulkyUsername.trim()})'
                  : 'Nepřihlášeno (volitelné)',
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const TitulkyAccountSettingsPage(),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class CsfdAccountSettingsPage extends StatefulWidget {
  const CsfdAccountSettingsPage({super.key});
  @override
  State<CsfdAccountSettingsPage> createState() =>
      _CsfdAccountSettingsPageState();
}

class _CsfdAccountSettingsPageState extends State<CsfdAccountSettingsPage> {
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  bool _starRatingEnabled = false;
  bool _showPass = false;
  bool _busy = false;
  bool _loggedIn = false;
  String _savedUsername = '';
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final st = AppStateScope.of(context).storage;
    _starRatingEnabled = st.loadCsfdStarRatingEnabled();
    _savedUsername = st.loadCsfdUsername();
    _userCtrl = TextEditingController(text: _savedUsername);
    _passCtrl = TextEditingController(text: st.loadCsfdPassword());
    _loggedIn = CsfdService.instance.isLoggedIn(st);
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) return;
    AppHaptics.medium();
    FocusScope.of(context).unfocus();
    final st = AppStateScope.of(context).storage;
    setState(() => _busy = true);
    try {
      final ok = await CsfdService.instance.login(
        st,
        _userCtrl.text.trim(),
        _passCtrl.text,
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _busy = false;
          _loggedIn = CsfdService.instance.isLoggedIn(st);
          _savedUsername = st.loadCsfdUsername();
        });
        NetflixTheme.showIosToast(context, 'Přihlášeno na ČSFD.cz');
      } else {
        setState(() {
          _busy = false;
          _loggedIn = false;
        });
        NetflixTheme.showIosToast(
          context,
          'Neplatné jméno nebo heslo na ČSFD.cz',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      NetflixTheme.showIosToast(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  Future<void> _logout() async {
    AppHaptics.light();
    final st = AppStateScope.of(context).storage;
    await CsfdService.instance.logout(st);
    if (!mounted) return;
    _passCtrl.clear();
    setState(() {
      _loggedIn = false;
      _savedUsername = st.loadCsfdUsername();
    });
    NetflixTheme.showIosToast(context, 'Odhlášeno z ČSFD.cz');
  }

  @override
  Widget build(BuildContext context) {
    final st = AppStateScope.of(context).storage;
    final mq = MediaQuery.of(context);
    final userDisplay = _savedUsername.isNotEmpty
        ? _savedUsername
        : _userCtrl.text.trim();

    return _SettingsTheme.scaffold(
      context: context,
      title: 'ČSFD.cz',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Hodnocení hvězdičkami', top: 8),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.star_fill,
            title: 'Povolit hodnocení hvězdičkami na ČSFD',
            subtitle:
                'Zobrazí hvězdičkovou dlaždici pro udělování hodnocení v detailu titulu (výchozí vypnuto)',
            value: _starRatingEnabled,
            onChanged: (v) async {
              await st.saveCsfdStarRatingEnabled(v);
              if (!v && !st.loadShowCsfdRating()) {
                CsfdService.instance.cancelPrefetch();
              }
              if (mounted) setState(() => _starRatingEnabled = v);
            },
          ),
          if (_loggedIn) ...[
            const SizedBox(height: 12),
            _SettingsTheme.card(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(
                    CupertinoIcons.checkmark_alt_circle,
                    color: Color(0xFF30D158),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Přihlášeno${userDisplay.isNotEmpty ? ': $userDisplay' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    color: const Color(0xFF1F1F26),
                    borderRadius: BorderRadius.circular(10),
                    onPressed: _logout,
                    child: const Text(
                      'Odhlásit se',
                      style: TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: Color(0xFFFF453A),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          _SettingsTheme.sectionHeading('Přihlášení ČSFD.cz', top: 20),
          _SettingsTheme.floatingLabelInput(
            label: 'Uživatelské jméno / e-mail',
            controller: _userCtrl,
            placeholder: 'ČSFD jméno nebo e-mail',
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Heslo',
            controller: _passCtrl,
            placeholder: 'Heslo k účtu ČSFD.cz',
            obscure: !_showPass,
            suffix: _SettingsTheme.eyeSuffix(
              _showPass,
              () => setState(() => _showPass = !_showPass),
            ),
          ),
          const SizedBox(height: 20),
          _SettingsTheme.primaryButton(
            label:
                _loggedIn ? 'Obnovit přihlášení na ČSFD' : 'Přihlásit se na ČSFD',
            loading: _busy,
            onTap: _login,
          ),
        ],
      ),
    );
  }
}

class TraktAccountSettingsPage extends StatefulWidget {
  const TraktAccountSettingsPage({super.key});
  @override
  State<TraktAccountSettingsPage> createState() =>
      _TraktAccountSettingsPageState();
}

class _TraktAccountSettingsPageState extends State<TraktAccountSettingsPage> {
  String? _userCode;
  String? _verifyUrl;
  Timer? _pollTimer;
  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _startAuth() async {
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
        _userCode = userCode;
        _verifyUrl = verifyUrl;
      });
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(Duration(seconds: intervalSec), (t) async {
        try {
          final sess = await appState.trakt
              .pollDeviceToken(appState.settings, deviceCode);
          if (sess != null) {
            t.cancel();
            await appState.setTraktSession(sess);
            await appState.syncTrakt(silent: true, force: true);
            if (!mounted) return;
            setState(() {
              _userCode = null;
              _verifyUrl = null;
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
    final mq = MediaQuery.of(context);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Trakt.tv',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Profil: ${prof.name}', top: 8),
          _SettingsTheme.card(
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
                          'Připojeno: ${prof.traktSession!.username}',
                          style: const TextStyle(
                            fontFamily: NetflixTheme.bodyFont,
                            color: Colors.white,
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
                        child: _SettingsTheme.primaryButton(
                          label: 'Synchronizovat',
                          onTap: () async {
                            await appState.syncTrakt(force: true);
                            if (context.mounted) {
                              NetflixTheme.showIosToast(
                                context,
                                'Synchronizace dokončena',
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        color: const Color(0xFF1F1F26),
                        borderRadius: BorderRadius.circular(14),
                        onPressed: () {
                          AppHaptics.light();
                          appState.setTraktSession(null);
                        },
                        child: const Text(
                          'Odpojit',
                          style: TextStyle(
                            fontFamily: NetflixTheme.bodyFont,
                            color: Color(0xFFFF453A),
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  const Text(
                    'Propojte Trakt.tv pro automatickou synchronizaci seznamu, rozkoukaných filmů i zhlédnutých epizod.',
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: _SettingsTheme.textMuted,
                      fontSize: 13.5,
                      height: 1.4,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SettingsTheme.primaryButton(
                    label: 'Propojit Trakt.tv',
                    onTap: _startAuth,
                  ),
                ],
                if (_userCode != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0A0C),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (_verifyUrl != null) {
                              launchUrl(
                                Uri.parse(_verifyUrl!),
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          child: Text(
                            'Otevřít $_verifyUrl a zadat kód:',
                            style: const TextStyle(
                              fontFamily: NetflixTheme.bodyFont,
                              color: Color(0xFF4DA3FF),
                              decoration: TextDecoration.underline,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _userCode!,
                          style: const TextStyle(
                            fontFamily: NetflixTheme.displayFont,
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
          _SettingsTheme.sectionHeading('Chování', top: 22),
          _SettingsTheme.switchCard(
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
    );
  }
}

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
    await appState.updateSettings(
      appState.settings.copyWith(
        tmdbApiKey: raw.isNotEmpty ? raw : kDefaultTmdbApiKey,
      ),
      reloadHome: true,
    );
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'TMDB API klíč uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return _SettingsTheme.scaffold(
      context: context,
      title: 'TMDB API',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('TMDB metadata', top: 8),
          _SettingsTheme.floatingLabelInput(
            label: 'TMDB API klíč',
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Icon(
                  _locked ? CupertinoIcons.lock : CupertinoIcons.lock_open,
                  color: _locked ? Colors.white70 : const Color(0xFF30D158),
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'Klíč je uzamčen proti nechtěnému smazání. Klepnutím na zámeček jej můžete upravit.',
              style: TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: _SettingsTheme.textMuted,
                fontSize: 12.5,
                height: 1.4,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(height: 24),
          _SettingsTheme.primaryButton(label: 'Uložit změny', onTap: _save),
        ],
      ),
    );
  }
}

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
  Color _statusColor = _SettingsTheme.textMuted;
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji VIP...';
      _statusColor = _SettingsTheme.textMuted;
    });
    try {
      final res =
          await appState.webshare.verifyAccount(_draft(appState.settings));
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(_draft(appState.settings), reloadHome: false);
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Webshare.cz uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return _SettingsTheme.scaffold(
      context: context,
      title: 'Webshare.cz',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Přihlášení Webshare.cz', top: 8),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.cloud,
            title: 'Povolit streamy z Webshare.cz',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Uživatelské jméno nebo e-mail',
            controller: _userCtrl,
            placeholder: 'Webshare jméno',
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Heslo k účtu',
            controller: _passCtrl,
            placeholder: 'Heslo Webshare',
            obscure: !_showPass,
            suffix: _SettingsTheme.eyeSuffix(
              _showPass,
              () => setState(() => _showPass = !_showPass),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsTheme.card(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  color: const Color(0xFF22222A),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: _verify,
                  child: const Text(
                    'Ověřit VIP účet',
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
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
                      fontFamily: NetflixTheme.bodyFont,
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
          _SettingsTheme.primaryButton(label: 'Uložit změny', onTap: _save),
        ],
      ),
    );
  }
}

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
  Color _statusColor = _SettingsTheme.textMuted;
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji...';
      _statusColor = _SettingsTheme.textMuted;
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(_draft(appState.settings), reloadHome: false);
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Přehraj.to uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return _SettingsTheme.scaffold(
      context: context,
      title: 'Přehraj.to',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Přihlášení Přehraj.to', top: 8),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.play_rectangle,
            title: 'Povolit streamy z Přehraj.to',
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Přehraj.to e-mail',
            controller: _emailCtrl,
            placeholder: 'Přihlašovací e-mail',
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Heslo k účtu',
            controller: _passCtrl,
            placeholder: 'Heslo Přehraj.to',
            obscure: !_showPass,
            suffix: _SettingsTheme.eyeSuffix(
              _showPass,
              () => setState(() => _showPass = !_showPass),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsTheme.card(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  color: const Color(0xFF22222A),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: _verify,
                  child: const Text(
                    'Ověřit účet',
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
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
                      fontFamily: NetflixTheme.bodyFont,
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
          _SettingsTheme.primaryButton(label: 'Uložit změny', onTap: _save),
        ],
      ),
    );
  }
}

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
  Color _statusColor = _SettingsTheme.textMuted;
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    setState(() {
      _status = 'Ověřuji...';
      _statusColor = _SettingsTheme.textMuted;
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
    FocusScope.of(context).unfocus();
    final appState = AppStateScope.of(context);
    await appState.updateSettings(_draft(appState.settings), reloadHome: false);
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Účet Titulky.com uložen');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return _SettingsTheme.scaffold(
      context: context,
      title: 'Titulky.com',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Přihlášení Titulky.com', top: 8),
          _SettingsTheme.floatingLabelInput(
            label: 'Uživatelské jméno na Titulky.com',
            controller: _userCtrl,
            placeholder: 'Uživatelské jméno',
          ),
          const SizedBox(height: 10),
          _SettingsTheme.floatingLabelInput(
            label: 'Heslo k účtu',
            controller: _passCtrl,
            placeholder: 'Heslo Titulky.com',
            obscure: !_showPass,
            suffix: _SettingsTheme.eyeSuffix(
              _showPass,
              () => setState(() => _showPass = !_showPass),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsTheme.card(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  color: const Color(0xFF22222A),
                  borderRadius: BorderRadius.circular(10),
                  onPressed: _verify,
                  child: const Text(
                    'Ověřit přihlášení',
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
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
                      fontFamily: NetflixTheme.bodyFont,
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
          _SettingsTheme.primaryButton(label: 'Uložit změny', onTap: _save),
        ],
      ),
    );
  }
}

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});
  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  late final TextEditingController _batteryHealthCtrl;
  late AppState _appState;
  Timer? _batteryDebounce;
  bool _init = false;

  @override
  void initState() {
    super.initState();
    LogService.instance.setScreen('Nastavení aplikace');
    unawaited(LogService.instance.refreshSizeLabel());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = AppStateScope.of(context);
    if (_init) return;
    _init = true;
    _batteryHealthCtrl = TextEditingController(
      text: _appState.settings.batteryHealthPct.toString(),
    );
  }

  @override
  void dispose() {
    _batteryDebounce?.cancel();
    _flushBatteryHealthSync(_batteryHealthCtrl.text);
    _batteryHealthCtrl.dispose();
    super.dispose();
  }

  void _flushBatteryHealthSync(String raw, {bool normalizeText = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final parsed = int.tryParse(trimmed);
    if (parsed == null) return;
    final clamped = parsed.clamp(1, 100);
    if (normalizeText && mounted && _batteryHealthCtrl.text != '$clamped') {
      _batteryHealthCtrl.text = '$clamped';
      _batteryHealthCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: _batteryHealthCtrl.text.length),
      );
    }
    if (clamped != _appState.settings.batteryHealthPct) {
      unawaited(_appState.updateSettings(
        _appState.settings.copyWith(batteryHealthPct: clamped),
        reloadHome: false,
      ));
    }
  }

  void _scheduleBatteryHealthSave(String raw) {
    _batteryDebounce?.cancel();
    _batteryDebounce = Timer(const Duration(milliseconds: 500), () {
      _flushBatteryHealthSync(raw);
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final allowLandscape = appState.storage.loadAllowLandscape();
    final showTmdb = appState.storage.loadShowTmdbRating();
    final showCsfd = appState.storage.loadShowCsfdRating();
    final csfdStarEnabled = appState.storage.loadCsfdStarRatingEnabled();
    final mq = MediaQuery.of(context);
    const langNames = {0: 'CZ dabing', 1: 'SK dabing', 2: 'Originál EN'};
    const qualNames = {0: 'Automaticky', 1: '4K UHD', 2: '1080p', 3: '720p'};
    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Nastavení aplikace',
      dismissKeyboardOnTap: true,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Přehrávání videa', top: 8),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.play_rectangle,
            title: 'Automaticky přehrát další díl',
            value: s.autoPlayNextEpisode,
            onChanged: (v) => save(s.copyWith(autoPlayNextEpisode: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.rectangle_on_rectangle,
            title: 'Automatický PiP na pozadí',
            value: s.autoPipOnBackground,
            onChanged: (v) => save(s.copyWith(autoPipOnBackground: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.arrow_up_left_arrow_down_right,
            title: 'Gesto Pinch-to-Zoom (50–140 %)',
            value: s.enablePinchToZoom,
            onChanged: (v) => save(s.copyWith(enablePinchToZoom: v)),
          ),

          _SettingsTheme.sectionHeading('Nastavení zvuku a titulků', top: 24),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.moon_stars_fill,
            title: 'Vyrovnávání hlasitosti (Noční režim)',
            subtitle:
                'Ztlumí náhlé hlasité zvuky a výbuchy, zvýrazní tiché dialogy',
            value: s.nightModeAudio,
            onChanged: (v) => save(s.copyWith(nightModeAudio: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.navCard(
            icon: CupertinoIcons.speaker_2,
            title: 'Jazyk a zvuk',
            subtitle:
                'Audio: ${langNames[s.preferredLanguage] ?? 'CZ dabing'}${s.allowAudioBoost ? ' • Audio Boost zapnut' : ''}',
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const AudioLanguageSettingsPage(),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.volume_up,
            title: 'Povolit zesílení hlasitosti nad 100 % (Audio Boost)',
            subtitle:
                'Při vypnutí ovládá pravé gesto čistě systémovou hlasitost 0–100 %',
            value: s.allowAudioBoost,
            onChanged: (v) => save(
              s.copyWith(
                allowAudioBoost: v,
                dialogueBoost: v ? s.dialogueBoost : 0,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.navCard(
            icon: CupertinoIcons.captions_bubble,
            title: 'Titulky',
            subtitle: 'Živý náhled, velikost, výška, barva a pozadí',
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const SubtitlesSettingsPage(),
              ),
            ),
          ),

          _SettingsTheme.sectionHeading('Hodnocení', top: 24),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.chart_bar_alt_fill,
            title: 'Zobrazit hodnocení TMDB (%)',
            subtitle:
                'Zobrazí procentuální hodnocení a shodu z The Movie Database',
            value: showTmdb,
            onChanged: (v) async {
              await appState.storage.saveShowTmdbRating(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.star_circle_fill,
            title: 'Zobrazit hodnocení ČSFD (%)',
            subtitle:
                'Načítá a zobrazuje veřejné procentuální hodnocení z ČSFD i bez přihlášení',
            value: showCsfd,
            onChanged: (v) async {
              await appState.storage.saveShowCsfdRating(v);
              if (!v && !appState.storage.loadCsfdStarRatingEnabled()) {
                CsfdService.instance.cancelPrefetch();
              }
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.star_fill,
            title: 'Povolit hodnocení hvězdičkami na ČSFD',
            subtitle:
                'Zobrazí hvězdičkovou dlaždici pro udělování hodnocení v detailu titulu (výchozí vypnuto)',
            value: csfdStarEnabled,
            onChanged: (v) async {
              await appState.storage.saveCsfdStarRatingEnabled(v);
              if (!v && !appState.storage.loadShowCsfdRating()) {
                CsfdService.instance.cancelPrefetch();
              }
              if (mounted) setState(() {});
            },
          ),

          _SettingsTheme.sectionHeading('Systém a obraz', top: 24),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.device_phone_portrait,
            title: 'Haptická odezva',
            value: s.hapticsEnabled,
            onChanged: (v) => save(s.copyWith(hapticsEnabled: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.rotate_right,
            title: 'Otáčení aplikace na šířku',
            value: allowLandscape,
            onChanged: (v) async {
              await appState.storage.saveAllowLandscape(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.wifi,
            title: 'Upozornit na mobilní data',
            value: s.wifiOnlyOrWarnCellular,
            onChanged: (v) => save(s.copyWith(wifiOnlyOrWarnCellular: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.navCard(
            icon: CupertinoIcons.slider_horizontal_3,
            title: 'Kvalita videa',
            subtitle:
                '${qualNames[s.preferredQuality] ?? 'Automaticky'} • Filtry DoVi / HDR',
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const QualitySourcesSettingsPage(),
              ),
            ),
          ),

          _SettingsTheme.sectionHeading(
              'Diagnostický záznam (Telemetrie & Logy)', top: 24),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.waveform_path_ecg,
            title: 'Diagnostický záznam (Telemetrie & Logy)',
            subtitle:
                'Ukládá každý řádek ihned na disk, přežije i pád aplikace.',
            value: s.telemetryEnabled,
            onChanged: (v) => save(s.copyWith(telemetryEnabled: v)),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: _SettingsTheme.cardBg,
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const SizedBox(
                  width: 28,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.battery_charging,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Maximální kapacita baterie (%)',
                        style: TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Hodnota z Nastavení iOS → Baterie → Kondice',
                        style: TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: _SettingsTheme.textMuted,
                          fontSize: 12.2,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 62,
                  child: CupertinoTextField(
                    controller: _batteryHealthCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 3,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF22222A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    onChanged: _scheduleBatteryHealthSave,
                    onSubmitted: (val) {
                      _batteryDebounce?.cancel();
                      _flushBatteryHealthSync(val, normalizeText: true);
                    },
                    onEditingComplete: () {
                      _batteryDebounce?.cancel();
                      _flushBatteryHealthSync(
                        _batteryHealthCtrl.text,
                        normalizeText: true,
                      );
                      FocusScope.of(context).unfocus();
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          RepaintBoundary(
            child: Container(
              decoration: BoxDecoration(
                color: _SettingsTheme.cardBg,
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Soubor protokolu (kinoplus_log.txt)',
                          style: TextStyle(
                            fontFamily: NetflixTheme.bodyFont,
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 2),
                        ValueListenableBuilder<String>(
                          valueListenable:
                              LogService.instance.sizeLabelNotifier,
                          builder: (_, sizeStr, __) => Text(
                            'Aktuální velikost: $sizeStr (trvalé uložení na disk)',
                            style: const TextStyle(
                              fontFamily: NetflixTheme.bodyFont,
                              color: _SettingsTheme.textMuted,
                              fontSize: 12,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Pressable(
                  onTap: () async {
                    AppHaptics.medium();
                    _batteryDebounce?.cancel();
                    _flushBatteryHealthSync(
                      _batteryHealthCtrl.text,
                      normalizeText: true,
                    );
                    final ok = await LogService.instance.exportLog();
                    if (!ok && context.mounted) {
                      NetflixTheme.showIosToast(
                        context,
                        'Export se nezdařil',
                        isError: true,
                      );
                    }
                  },
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          CupertinoIcons.share,
                          color: _SettingsTheme.bg,
                          size: 17,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Exportovat log',
                          style: TextStyle(
                            fontFamily: NetflixTheme.displayFont,
                            color: _SettingsTheme.bg,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _Pressable(
                onTap: () async {
                  AppHaptics.light();
                  await LogService.instance.clearLog();
                  if (context.mounted) {
                    NetflixTheme.showIosToast(context, 'Log byl vymazán');
                  }
                },
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF22222A),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Row(
                    children: [
                      Icon(
                        CupertinoIcons.trash,
                        color: Color(0xFFFF453A),
                        size: 16,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Smazat',
                        style: TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Color(0xFFFF453A),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          const Center(
            child: Text(
              'KinoPlus ${LogService.appVersion}',
              style: TextStyle(
                fontFamily: NetflixTheme.bodyFont,
                color: Colors.white30,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.2,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
    final mq = MediaQuery.of(context);
    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Jazyk a zvuk',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Zvukové preference', top: 8),
          _SettingsTheme.pickerCard(
            icon: CupertinoIcons.speaker_2,
            title: 'Primární jazyk audia',
            valueText: _audioLangOptions[s.preferredLanguage] ?? 'CZ dabing',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Primární jazyk audia',
              currentValue: s.preferredLanguage,
              options: _audioLangOptions,
              onSelected: (v) => save(s.copyWith(preferredLanguage: v)),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.moon_stars_fill,
            title: 'Vyrovnávání hlasitosti (Noční režim)',
            subtitle:
                'Dynamická normalizace zvuku v reálném čase přes FFmpeg dynaudnorm',
            value: s.nightModeAudio,
            onChanged: (v) => save(s.copyWith(nightModeAudio: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.volume_up,
            title: 'Povolit zesílení hlasitosti nad 100 % (Audio Boost)',
            subtitle: 'Povolí softwarové zesílení zvuku až na 200 %',
            value: s.allowAudioBoost,
            onChanged: (v) => save(
              s.copyWith(
                allowAudioBoost: v,
                dialogueBoost: v ? s.dialogueBoost : 0,
              ),
            ),
          ),
          if (s.allowAudioBoost) ...[
            const SizedBox(height: 10),
            _SettingsTheme.pickerCard(
              icon: CupertinoIcons.slider_horizontal_3,
              title: 'Výchozí zesílení dialogů',
              valueText: _boostOptions[s.dialogueBoost] ?? 'Vypnuto (100 %)',
              onTap: () => _SettingsTheme.showPickerSheet<int>(
                context,
                title: 'Výchozí zesílení dialogů',
                currentValue: s.dialogueBoost,
                options: _boostOptions,
                onSelected: (v) => save(s.copyWith(dialogueBoost: v)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SubtitlesSettingsPage extends StatefulWidget {
  const SubtitlesSettingsPage({super.key});
  @override
  State<SubtitlesSettingsPage> createState() => _SubtitlesSettingsPageState();
}

class _SubtitlesSettingsPageState extends State<SubtitlesSettingsPage> {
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

  double? _draggingOffset;

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final mq = MediaQuery.of(context);
    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    final effOffset = (_draggingOffset ?? s.subBottomOffset).clamp(10.0, 140.0);
    final previewPadBottom = (effOffset * 0.65).clamp(8.0, 96.0);
    final previewSize = switch (s.subFontSizePreset) {
      0 => 16.0,
      2 => 24.0,
      3 => 29.0,
      _ => 20.0,
    };
    final previewColor = switch (s.subColorPreset) {
      1 => const Color(0xFFFFE066),
      2 => const Color(0xFF7DD3FC),
      _ => Colors.white,
    };
    final Color? previewBg = s.subBgPreset == 0
        ? null
        : (s.subBgPreset == 1 ? const Color(0xA6000000) : Colors.black);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Titulky',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          RepaintBoundary(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SettingsTheme.sectionHeading('Živý náhled', top: 8),
                Container(
                  height: 186,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/fanart.jpg',
                        fit: BoxFit.cover,
                        cacheWidth: 720,
                        filterQuality: FilterQuality.low,
                        opacity: const AlwaysStoppedAnimation(0.5),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x22000000), Color(0xAA000000)],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding:
                              EdgeInsets.fromLTRB(16, 10, 16, previewPadBottom),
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
                                height: 1.3,
                                color: previewColor,
                                fontWeight: s.subFontPreset == 1
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontFamily:
                                    s.subFontPreset == 2 ? 'Georgia' : null,
                                shadows: s.subBgPreset == 0
                                    ? const [
                                        Shadow(
                                          color: Colors.black,
                                          blurRadius: 8,
                                          offset: Offset(0, 1.5),
                                        ),
                                      ]
                                    : null,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _SettingsTheme.sectionHeading('Automatické zapínání', top: 22),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.captions_bubble,
            title: 'Auto CZ/SK u cizojazyčného audia',
            value: s.autoSubtitlesForeign,
            onChanged: (v) => save(
              s.copyWith(
                autoSubtitlesForeign: v,
                subtitleMode: v ? 0 : 2,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            icon: CupertinoIcons.star,
            title: 'Preferovat české titulky před SK',
            value: s.preferCzSubs,
            onChanged: (v) => save(s.copyWith(preferCzSubs: v)),
          ),
          _SettingsTheme.sectionHeading('Vzhled a výška titulků', top: 22),
          _SettingsTheme.card(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Výška od spodního okraje',
                      style: TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    Text(
                      '${effOffset.round()} px',
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Material(
                  type: MaterialType.transparency,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      trackHeight: 4,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 8,
                      ),
                    ),
                    child: Slider(
                      min: 10.0,
                      max: 140.0,
                      value: effOffset,
                      onChanged: (v) => setState(() => _draggingOffset = v),
                      onChangeEnd: (v) {
                        AppHaptics.selection();
                        setState(() => _draggingOffset = null);
                        save(s.copyWith(subBottomOffset: v));
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.pickerCard(
            title: 'Velikost písma',
            valueText: _subSizeOptions[s.subFontSizePreset] ?? 'Střední',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Velikost písma',
              currentValue: s.subFontSizePreset,
              options: _subSizeOptions,
              onSelected: (v) => save(s.copyWith(subFontSizePreset: v)),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.pickerCard(
            title: 'Barva písma',
            valueText: _subColorOptions[s.subColorPreset] ?? 'Bílá',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Barva písma',
              currentValue: s.subColorPreset,
              options: _subColorOptions,
              onSelected: (v) => save(s.copyWith(subColorPreset: v)),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.pickerCard(
            title: 'Styl písma',
            valueText: _subFontOptions[s.subFontPreset] ?? 'Moderní Sans',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Styl písma',
              currentValue: s.subFontPreset,
              options: _subFontOptions,
              onSelected: (v) => save(s.copyWith(subFontPreset: v)),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.pickerCard(
            title: 'Pozadí titulků',
            valueText: _subBgOptions[s.subBgPreset] ?? 'Stín bez pozadí',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Pozadí titulků',
              currentValue: s.subBgPreset,
              options: _subBgOptions,
              onSelected: (v) => save(s.copyWith(subBgPreset: v)),
            ),
          ),
        ],
      ),
    );
  }
}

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
    final mq = MediaQuery.of(context);
    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return _SettingsTheme.scaffold(
      context: context,
      title: 'Kvalita videa',
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          mq.padding.top + 66,
          16,
          (mq.padding.bottom > 0 ? mq.padding.bottom : 20) + 28,
        ),
        children: [
          _SettingsTheme.sectionHeading('Streamy a filtry', top: 8),
          _SettingsTheme.pickerCard(
            icon: CupertinoIcons.film,
            title: 'Preferovaná kvalita videa',
            valueText: _qualityOptions[s.preferredQuality] ?? 'Automaticky',
            onTap: () => _SettingsTheme.showPickerSheet<int>(
              context,
              title: 'Preferovaná kvalita videa',
              currentValue: s.preferredQuality,
              options: _qualityOptions,
              onSelected: (v) => save(s.copyWith(preferredQuality: v)),
            ),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            title: 'Upřednostnit soubory po datu VOD',
            value: s.prioritizePostVod,
            onChanged: (v) => save(s.copyWith(prioritizePostVod: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            title: 'Skrýt Dolby Vision (DoVi)',
            value: s.filterDovi,
            onChanged: (v) => save(s.copyWith(filterDovi: v)),
          ),
          const SizedBox(height: 10),
          _SettingsTheme.switchCard(
            title: 'Skrýt HDR streamy',
            value: s.filterHdr,
            onChanged: (v) => save(s.copyWith(filterHdr: v)),
          ),
        ],
      ),
    );
  }
}