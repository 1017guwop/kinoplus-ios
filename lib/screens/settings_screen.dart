import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';

/// Hlavní rozcestník Nastavení (otevíraný z ikony ozubeného kola na Domů / ze StreamPickeru).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      appBar: AppBar(
        backgroundColor: NetflixTheme.bgDeep,
        surfaceTintColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        title: const Text('Nastavení'),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          (bottomPad > 0.0 ? bottomPad : 20.0) + 24.0,
        ),
        children: [
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              _SettingsNavTile(
                icon: CupertinoIcons.person_crop_circle,
                iconColor: NetflixTheme.iosBlue,
                title: 'Nastavení účtu',
                subtitle:
                    'Trakt.tv (${prof.name}), TMDB, Webshare, Přehraj.to, Titulky.com',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const AccountSettingsScreen(),
                  ),
                ),
              ),
              _SettingsNavTile(
                icon: CupertinoIcons.gear_solid,
                iconColor: const Color(0xFF8E8E93),
                title: 'Nastavení aplikace',
                subtitle:
                    'Jazyk audia, kvalita videa, titulky a chování přehrávače',
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const AppSettingsScreen(),
                  ),
                ),
              ),
              _SettingsNavTile(
                icon: CupertinoIcons.trash,
                iconColor: NetflixTheme.netflixRed,
                title: 'Vymazat mezipaměť (Cache)',
                subtitle: 'Obnoví obrázky a metadata z TMDB / ČSFD',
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
        ],
      ),
    );
  }
}

class _SettingsNavTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsNavTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: iconColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: NetflixTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              CupertinoIcons.chevron_right,
              color: NetflixTheme.textMuted,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 1. PODOBRAZOVKA: NASTAVENÍ ÚČTU
// =============================================================================

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  late TextEditingController _tmdbCtrl;
  late TextEditingController _wsUserCtrl;
  late TextEditingController _wsPassCtrl;
  late TextEditingController _ptEmailCtrl;
  late TextEditingController _ptPassCtrl;
  late TextEditingController _titUserCtrl;
  late TextEditingController _titPassCtrl;

  bool _tmdbLocked = true;
  bool _showWsPass = false;
  bool _showPtPass = false;
  bool _showTitPass = false;

  late bool _wsEnabled;
  late bool _ptEnabled;
  late bool _traktScrobble;

  String _wsStatus = '';
  Color _wsColor = NetflixTheme.textSecondary;
  String _ptStatus = '';
  Color _ptColor = NetflixTheme.textSecondary;
  String _titStatus = '';
  Color _titColor = NetflixTheme.textSecondary;

  String? _traktUserCode;
  String? _traktVerifyUrl;
  Timer? _traktPollTimer;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final s = AppStateScope.of(context).settings;
    _tmdbCtrl = TextEditingController(
      text: s.tmdbApiKey.trim().isNotEmpty ? s.tmdbApiKey : kDefaultTmdbApiKey,
    );
    _wsUserCtrl = TextEditingController(text: s.webshareUsername);
    _wsPassCtrl = TextEditingController(text: s.websharePassword);
    _ptEmailCtrl = TextEditingController(text: s.prehrajtoEmail);
    _ptPassCtrl = TextEditingController(text: s.prehrajtoPassword);
    _titUserCtrl = TextEditingController(text: s.titulkyUsername);
    _titPassCtrl = TextEditingController(text: s.titulkyPassword);

    _wsEnabled = s.webshareEnabled;
    _ptEnabled = s.prehrajtoEnabled;
    _traktScrobble = s.traktScrobble;
  }

  @override
  void dispose() {
    _traktPollTimer?.cancel();
    _tmdbCtrl.dispose();
    _wsUserCtrl.dispose();
    _wsPassCtrl.dispose();
    _ptEmailCtrl.dispose();
    _ptPassCtrl.dispose();
    _titUserCtrl.dispose();
    _titPassCtrl.dispose();
    super.dispose();
  }

  AppSettings _buildDraft(AppSettings current) {
    final tmdbKey = _tmdbCtrl.text.trim();
    return current.copyWith(
      tmdbApiKey: tmdbKey.isNotEmpty ? tmdbKey : kDefaultTmdbApiKey,
      webshareEnabled: _wsEnabled,
      webshareUsername: _wsUserCtrl.text.trim(),
      websharePassword: _wsPassCtrl.text,
      prehrajtoEnabled: _ptEnabled,
      prehrajtoEmail: _ptEmailCtrl.text.trim(),
      prehrajtoPassword: _ptPassCtrl.text,
      titulkyUsername: _titUserCtrl.text.trim(),
      titulkyPassword: _titPassCtrl.text,
      traktScrobble: _traktScrobble,
    );
  }

  Future<void> _saveAndClose() async {
    HapticFeedback.mediumImpact();
    final appState = AppStateScope.of(context);
    final next = _buildDraft(appState.settings);
    await appState.updateSettings(next, reloadHome: true);
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Údaje účtu uloženy');
    Navigator.of(context).pop();
  }

  Future<void> _verifyWebshare() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    setState(() {
      _wsStatus = 'Ověřuji VIP...';
      _wsColor = NetflixTheme.textSecondary;
    });
    try {
      final res = await appState.webshare.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _wsStatus = '${res['username']}: ${res['info']}';
        _wsColor = res['vip'] == true
            ? NetflixTheme.iosGreen
            : const Color(0xFFFACC15);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wsStatus = e.toString().replaceFirst('Exception: ', '');
        _wsColor = NetflixTheme.netflixRed;
      });
    }
  }

  Future<void> _verifyPrehrajto() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    setState(() {
      _ptStatus = 'Ověřuji...';
      _ptColor = NetflixTheme.textSecondary;
    });
    try {
      final res = await appState.prehrajto.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _ptStatus = res['info'].toString();
        _ptColor = res['premium'] == true
            ? NetflixTheme.iosGreen
            : (res['logged_in'] == true
                ? const Color(0xFFFACC15)
                : NetflixTheme.netflixRed);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ptStatus = e.toString().replaceFirst('Exception: ', '');
        _ptColor = NetflixTheme.netflixRed;
      });
    }
  }

  Future<void> _verifyTitulky() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    setState(() {
      _titStatus = 'Ověřuji přihlášení...';
      _titColor = NetflixTheme.textSecondary;
    });
    try {
      final res = await appState.titulky.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _titStatus = res['info'].toString();
        _titColor = res['ok'] == true
            ? NetflixTheme.iosGreen
            : NetflixTheme.netflixRed;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _titStatus = e.toString().replaceFirst('Exception: ', '');
        _titColor = NetflixTheme.netflixRed;
      });
    }
  }

  Future<void> _startTraktAuth() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    try {
      final res = await appState.trakt.requestDeviceCode(draft);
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
          final sess = await appState.trakt.pollDeviceToken(draft, deviceCode);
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

  Widget _groupHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: NetflixTheme.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _labeledInput({
    required String label,
    required TextEditingController controller,
    required String placeholder,
    bool obscure = false,
    bool readOnly = false,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        CupertinoTextField(
          controller: controller,
          obscureText: obscure,
          readOnly: readOnly,
          autocorrect: false,
          enableSuggestions: false,
          placeholder: placeholder,
          placeholderStyle: const TextStyle(
            color: NetflixTheme.textMuted,
            fontSize: 13.5,
          ),
          style: TextStyle(
            color: readOnly ? Colors.white60 : Colors.white,
            fontSize: 14,
          ),
          cursorColor: NetflixTheme.netflixRed,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: NetflixTheme.bgDeep,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.10),
              width: 0.7,
            ),
          ),
          suffix: suffix,
        ),
      ],
    );
  }

  Widget _eyeSuffix(bool visible, VoidCallback onToggle) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onToggle();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Icon(
          visible ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_fill,
          color: NetflixTheme.textSecondary,
          size: 18,
        ),
      ),
    );
  }

  Widget _verifyBtn(String label, VoidCallback onTap) {
    return LiquidGlassPressable(
      onTap: onTap,
      haptic: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.7,
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      appBar: AppBar(
        backgroundColor: NetflixTheme.bgDeep,
        surfaceTintColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        title: const Text('Nastavení účtu'),
        actions: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _saveAndClose,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Text(
                'Uložit',
                style: TextStyle(
                  color: NetflixTheme.netflixRed,
                  fontWeight: FontWeight.w800,
                  fontSize: 16.5,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          (bottomPad > 0.0 ? bottomPad : 20.0) + 32.0,
        ),
        children: [
          // 1. TRAKT.TV (Individuální pro profil)
          _groupHeader(
              'TRAKT.TV (INDIVIDUÁLNÍ PRO PROFIL: ${prof.name.toUpperCase()})'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (prof.traktSession != null) ...[
                      Row(
                        children: [
                          const Icon(CupertinoIcons.checkmark_alt_circle_fill,
                              color: NetflixTheme.iosGreen, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Připojeno: ${prof.traktSession!.username}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          LiquidGlassPressable(
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              await appState.syncTrakt();
                              if (context.mounted) {
                                NetflixTheme.showIosToast(
                                    context, 'Synchronizace dokončena');
                              }
                            },
                            haptic: false,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Synchronizovat nyní',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _verifyBtn('Odpojit', () {
                            HapticFeedback.lightImpact();
                            appState.setTraktSession(null);
                          }),
                        ],
                      ),
                    ] else ...[
                      const Text(
                        'Tento profil nemá připojený Trakt.tv účet.',
                        style: TextStyle(
                          color: NetflixTheme.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      LiquidGlassPressable(
                        onTap: _startTraktAuth,
                        haptic: false,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: NetflixTheme.netflixRed,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Propojit Trakt.tv',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (_traktUserCode != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: NetflixTheme.bgDeep,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: NetflixTheme.borderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: () {
                                if (_traktVerifyUrl != null) {
                                  launchUrl(Uri.parse(_traktVerifyUrl!),
                                      mode: LaunchMode.externalApplication);
                                }
                              },
                              child: Text(
                                'Otevřít $_traktVerifyUrl a zadat 8místný kód:',
                                style: const TextStyle(
                                  color: NetflixTheme.iosBlue,
                                  decoration: TextDecoration.underline,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              _traktUserCode!,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 3,
                                color: NetflixTheme.iosGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Odesílat průběh přehrávání (Scrobbling)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    CupertinoSwitch(
                      value: _traktScrobble,
                      activeTrackColor: NetflixTheme.iosGreen,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => _traktScrobble = v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          // 2. TMDB METADATA (Sdílené pro všechny profily, uzamčené)
          _groupHeader('TMDB METADATA (SDÍLENÉ PRO VŠECHNY PROFILY)'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: _labeledInput(
                  label: 'TMDB API klíč',
                  controller: _tmdbCtrl,
                  placeholder: 'TMDB API klíč',
                  readOnly: _tmdbLocked,
                  suffix: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _tmdbLocked = !_tmdbLocked);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 8),
                      child: Icon(
                        _tmdbLocked
                            ? CupertinoIcons.lock_fill
                            : CupertinoIcons.lock_open_fill,
                        color: _tmdbLocked
                            ? NetflixTheme.iosAmber
                            : NetflixTheme.iosGreen,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          // 3. WEBSHARE.CZ (Sdílené)
          _groupHeader('WEBSHARE.CZ (SDÍLENÉ)'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Povolit streamy z Webshare.cz',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    CupertinoSwitch(
                      value: _wsEnabled,
                      activeTrackColor: NetflixTheme.iosGreen,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => _wsEnabled = v);
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: _labeledInput(
                  label: 'Webshare přihlašovací jméno',
                  controller: _wsUserCtrl,
                  placeholder: 'Uživatelské jméno nebo e-mail',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: _labeledInput(
                  label: 'Webshare heslo',
                  controller: _wsPassCtrl,
                  placeholder: 'Heslo k účtu Webshare.cz',
                  obscure: !_showWsPass,
                  suffix: _eyeSuffix(
                      _showWsPass, () => setState(() => _showWsPass = !_showWsPass)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Row(
                  children: [
                    _verifyBtn('Ověřit VIP účet', _verifyWebshare),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _wsStatus,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _wsColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          // 4. PŘEHRAJ.TO (Sdílené)
          _groupHeader('PŘEHRAJ.TO (SDÍLENÉ)'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Povolit streamy z Přehraj.to',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    CupertinoSwitch(
                      value: _ptEnabled,
                      activeTrackColor: NetflixTheme.iosGreen,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => _ptEnabled = v);
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: _labeledInput(
                  label: 'Přehraj.to e-mail nebo jméno',
                  controller: _ptEmailCtrl,
                  placeholder: 'E-mail k Přehraj.to',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: _labeledInput(
                  label: 'Přehraj.to heslo',
                  controller: _ptPassCtrl,
                  placeholder: 'Heslo k Přehraj.to',
                  obscure: !_showPtPass,
                  suffix: _eyeSuffix(
                      _showPtPass, () => setState(() => _showPtPass = !_showPtPass)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Row(
                  children: [
                    _verifyBtn('Ověřit účet', _verifyPrehrajto),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _ptStatus,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _ptColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          // 5. TITULKY.COM (Sdílené)
          _groupHeader('TITULKY.COM (SDÍLENÉ)'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                child: _labeledInput(
                  label: 'Titulky.com uživatelské jméno',
                  controller: _titUserCtrl,
                  placeholder: 'Uživatelské jméno na titulky.com',
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: _labeledInput(
                  label: 'Titulky.com heslo',
                  controller: _titPassCtrl,
                  placeholder: 'Heslo k účtu titulky.com',
                  obscure: !_showTitPass,
                  suffix: _eyeSuffix(
                      _showTitPass, () => setState(() => _showTitPass = !_showTitPass)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: Row(
                  children: [
                    _verifyBtn('Ověřit přihlášení', _verifyTitulky),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _titStatus,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _titColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),
          LiquidGlassPressable(
            onTap: _saveAndClose,
            haptic: false,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: NetflixTheme.netflixRed,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: const Text(
                'Uložit nastavení účtu',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 2. PODOBRAZOVKA: NASTAVENÍ APLIKACE
// =============================================================================

class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  static const Map<int, String> _audioLangOptions = {
    0: 'CZ dabing',
    1: 'SK dabing',
    2: 'Originál EN',
  };

  static const Map<int, String> _boostOptions = {
    0: 'Vypnuto',
    1: 'Střední (140 %)',
    2: 'Vysoké (180 %)',
  };

  static const Map<int, String> _qualityOptions = {
    0: 'Automaticky',
    1: '4K UHD',
    2: '1080p Full HD',
    3: '720p',
  };

  static const Map<int, String> _subSizeOptions = {
    0: 'Malé',
    1: 'Střední',
    2: 'Velké',
    3: 'Extra velké',
  };

  static const Map<int, String> _subStyleOptions = {
    0: 'Bílé se stínem',
    1: 'Žluté se stínem',
    2: 'Bílé na černém pozadí',
  };

  void _showPickerSheet<T>({
    required String title,
    required T currentValue,
    required Map<T, String> options,
    required ValueChanged<T> onSelected,
  }) {
    HapticFeedback.selectionClick();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(title),
        actions: options.entries.map((entry) {
          final selected = entry.key == currentValue;
          return CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              HapticFeedback.selectionClick();
              onSelected(entry.key);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  entry.value,
                  style: TextStyle(
                    color: selected ? NetflixTheme.iosBlue : Colors.white,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontSize: 17,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    CupertinoIcons.checkmark_alt,
                    color: NetflixTheme.iosBlue,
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

  Widget _groupHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: NetflixTheme.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _pickerRow(String title, String valueText, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  valueText,
                  style: const TextStyle(
                    color: NetflixTheme.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  CupertinoIcons.chevron_right,
                  color: NetflixTheme.textMuted,
                  size: 14,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow(
    String title,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          CupertinoSwitch(
            value: value,
            activeTrackColor: NetflixTheme.iosGreen,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    final allowLandscape = appState.storage.loadAllowLandscape();
    final bottomPad = MediaQuery.of(context).padding.bottom;

    Future<void> save(AppSettings next) =>
        appState.updateSettings(next, reloadHome: false);

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      appBar: AppBar(
        backgroundColor: NetflixTheme.bgDeep,
        surfaceTintColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        title: const Text('Nastavení aplikace'),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          (bottomPad > 0.0 ? bottomPad : 20.0) + 32.0,
        ),
        children: [
          _groupHeader('JAZYK A ZVUK'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              _pickerRow(
                'Primární jazyk audia',
                _audioLangOptions[s.preferredLanguage] ?? 'CZ dabing',
                () => _showPickerSheet<int>(
                  title: 'Primární jazyk audia',
                  currentValue: s.preferredLanguage,
                  options: _audioLangOptions,
                  onSelected: (v) => save(s.copyWith(preferredLanguage: v)),
                ),
              ),
              _pickerRow(
                'Zesílení hlasitosti dialogů',
                _boostOptions[s.dialogueBoost] ?? 'Vypnuto',
                () => _showPickerSheet<int>(
                  title: 'Zesílení hlasitosti dialogů',
                  currentValue: s.dialogueBoost,
                  options: _boostOptions,
                  onSelected: (v) => save(s.copyWith(dialogueBoost: v)),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _groupHeader('KVALITA A ZDROJE'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              _pickerRow(
                'Preferovaná kvalita videa',
                _qualityOptions[s.preferredQuality] ?? 'Automaticky',
                () => _showPickerSheet<int>(
                  title: 'Preferovaná kvalita videa',
                  currentValue: s.preferredQuality,
                  options: _qualityOptions,
                  onSelected: (v) => save(s.copyWith(preferredQuality: v)),
                ),
              ),
              _switchRow(
                'Upřednostnit soubory po datu vydání na VOD',
                s.prioritizePostVod,
                (v) => save(s.copyWith(prioritizePostVod: v)),
              ),
              _switchRow(
                'Přehrávat pouze přes Wi-Fi / Upozornit na mobilní data',
                s.wifiOnlyOrWarnCellular,
                (v) => save(s.copyWith(wifiOnlyOrWarnCellular: v)),
              ),
              _switchRow(
                'Skrýt Dolby Vision (DoVi)',
                s.filterDovi,
                (v) => save(s.copyWith(filterDovi: v)),
              ),
              _switchRow(
                'Skrýt HDR streamy',
                s.filterHdr,
                (v) => save(s.copyWith(filterHdr: v)),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _groupHeader('TITULKY'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              _switchRow(
                'Automaticky zapnout CZ/SK titulky u cizojazyčného audia',
                s.autoSubtitlesForeign,
                (v) => save(s.copyWith(
                  autoSubtitlesForeign: v,
                  subtitleMode: v ? 0 : 2,
                )),
              ),
              _pickerRow(
                'Velikost písma titulků',
                _subSizeOptions[s.subFontSizePreset] ?? 'Střední',
                () => _showPickerSheet<int>(
                  title: 'Velikost písma titulků',
                  currentValue: s.subFontSizePreset,
                  options: _subSizeOptions,
                  onSelected: (v) => save(s.copyWith(subFontSizePreset: v)),
                ),
              ),
              _pickerRow(
                'Barva a pozadí titulků',
                _subStyleOptions[s.subStylePreset] ?? 'Bílé se stínem',
                () => _showPickerSheet<int>(
                  title: 'Barva a pozadí titulků',
                  currentValue: s.subStylePreset,
                  options: _subStyleOptions,
                  onSelected: (v) => save(s.copyWith(subStylePreset: v)),
                ),
              ),
              _switchRow(
                'Preferovat české titulky před slovenskými',
                s.preferCzSubs,
                (v) => save(s.copyWith(preferCzSubs: v)),
              ),
            ],
          ),

          const SizedBox(height: 20),
          _groupHeader('CHOVÁNÍ PŘEHRÁVAČE A VZHLED'),
          CupertinoListSection.insetGrouped(
            backgroundColor: Colors.transparent,
            margin: EdgeInsets.zero,
            decoration: BoxDecoration(
              color: NetflixTheme.bgElevated,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
            ),
            children: [
              _switchRow(
                'Automaticky přehrát další díl seriálu',
                s.autoPlayNextEpisode,
                (v) => save(s.copyWith(autoPlayNextEpisode: v)),
              ),
              _switchRow(
                'Automatický Obraz v obraze (PiP) při odchodu z aplikace',
                s.autoPipOnBackground,
                (v) => save(s.copyWith(autoPipOnBackground: v)),
              ),
              _switchRow(
                'Povolit gesto Pinch-to-Zoom (roztahování prsty)',
                s.enablePinchToZoom,
                (v) => save(s.copyWith(enablePinchToZoom: v)),
              ),
              _switchRow(
                'Povolit otáčení celé aplikace na šířku (Landscape)',
                allowLandscape,
                (v) async {
                  await appState.storage.saveAllowLandscape(v);
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}