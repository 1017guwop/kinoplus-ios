import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/profile_header_actions.dart';

/// Hlavní obrazovka Nastavení v moderním stylu Oneplay / Netflix / HBO:
/// Nahoře profily + tlačítko Spravovat profily, pod ním sjednocené dlaždice Nastavení.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _showAddProfileDialog(
      BuildContext context, AppState appState) async {
    HapticFeedback.lightImpact();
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
  }

  Widget _buildProfileTile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
    bool isActive,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        appState.switchProfile(profile.id);
      },
      child: SizedBox(
        width: 76,
        child: Column(
          children: [
            ProfileHeaderActions.buildAvatarWidget(
              profile: profile,
              size: 64,
              fontSize: 22,
              borderRadius: 16,
              showActiveBorder: isActive,
            ),
            const SizedBox(height: 7),
            Text(
              profile.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isActive
                    ? const Color(0xFFFFFFFF)
                    : const Color(0xFF8E8E93),
                fontSize: 12.5,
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
        width: 76,
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C22),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0x14FFFFFF),
                  width: 0.8,
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                CupertinoIcons.plus,
                color: Color(0xFFFFFFFF),
                size: 26,
              ),
            ),
            const SizedBox(height: 7),
            const Text(
              'Přidat',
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

  Widget _settingsTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool showBorderBottom = true,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          border: showBorderBottom
              ? const Border(
                  bottom: BorderSide(color: Color(0x14FFFFFF), width: 0.5),
                )
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              CupertinoIcons.chevron_right,
              color: Color(0xFF8E8E93),
              size: 16,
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
      navigationBar: CupertinoNavigationBar(
        backgroundColor: const Color(0xCC0A0A0C),
        border: null,
        middle: const Text(
          'Nastavení',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 24.0,
          ),
          children: [
            // 1. Horní horizontální řada všech profilů
            SizedBox(
              height: 98,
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

            const SizedBox(height: 12),

            // Tlačítko Spravovat profily
            CupertinoButton(
              color: const Color(0xFF1C1C22),
              borderRadius: BorderRadius.circular(12),
              padding: const EdgeInsets.symmetric(vertical: 12),
              onPressed: () =>
                  ProfileHeaderActions.showManageProfilesModal(context),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(CupertinoIcons.pencil,
                      color: Color(0xFFFFFFFF), size: 16),
                  SizedBox(width: 8),
                  Text(
                    'Spravovat profily',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            // 2. Nadpis a dlaždice Nastavení
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                'Nastavení',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  decoration: TextDecoration.none,
                ),
              ),
            ),

            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0x14FFFFFF),
                  width: 0.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _settingsTile(
                    icon: CupertinoIcons.person_crop_circle,
                    iconColor: const Color(0xFF0A84FF),
                    title: 'Nastavení účtu',
                    subtitle:
                        'Trakt.tv (${activeProf.name}), TMDB, Webshare, Přehraj.to, Titulky.com',
                    onTap: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const AccountSettingsScreen(),
                      ),
                    ),
                  ),
                  _settingsTile(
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
                  _settingsTile(
                    icon: CupertinoIcons.trash,
                    iconColor: const Color(0xFFFF453A),
                    title: 'Vymazat mezipaměť (Cache)',
                    subtitle: 'Uvolnit dočasné soubory a obnovit data',
                    showBorderBottom: false,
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
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// PODOBRAZOVKA: NASTAVENÍ ÚČTU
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
  Color _wsColor = const Color(0xFF8E8E93);
  String _ptStatus = '';
  Color _ptColor = const Color(0xFF8E8E93);
  String _titStatus = '';
  Color _titColor = const Color(0xFF8E8E93);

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
      _wsColor = const Color(0xFF8E8E93);
    });
    try {
      final res = await appState.webshare.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _wsStatus = '${res['username']}: ${res['info']}';
        _wsColor = res['vip'] == true
            ? const Color(0xFF30D158)
            : const Color(0xFFFFD60A);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wsStatus = e.toString().replaceFirst('Exception: ', '');
        _wsColor = const Color(0xFFFF453A);
      });
    }
  }

  Future<void> _verifyPrehrajto() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    setState(() {
      _ptStatus = 'Ověřuji...';
      _ptColor = const Color(0xFF8E8E93);
    });
    try {
      final res = await appState.prehrajto.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _ptStatus = res['info'].toString();
        _ptColor = res['premium'] == true
            ? const Color(0xFF30D158)
            : (res['logged_in'] == true
                ? const Color(0xFFFFD60A)
                : const Color(0xFFFF453A));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ptStatus = e.toString().replaceFirst('Exception: ', '');
        _ptColor = const Color(0xFFFF453A);
      });
    }
  }

  Future<void> _verifyTitulky() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildDraft(appState.settings);
    setState(() {
      _titStatus = 'Ověřuji...';
      _titColor = const Color(0xFF8E8E93);
    });
    try {
      final res = await appState.titulky.verifyAccount(draft);
      if (!mounted) return;
      setState(() {
        _titStatus = res['info'].toString();
        _titColor = res['ok'] == true
            ? const Color(0xFF30D158)
            : const Color(0xFFFF453A);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _titStatus = e.toString().replaceFirst('Exception: ', '');
        _titColor = const Color(0xFFFF453A);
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
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 6),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF8E8E93),
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _sectionCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0x14FFFFFF),
          width: 0.5,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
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
              color: Color(0xCCFFFFFF),
              fontSize: 13,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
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
            color: Color(0xFF8E8E93),
            fontSize: 13.5,
          ),
          style: TextStyle(
            color: readOnly ? const Color(0x99FFFFFF) : const Color(0xFFFFFFFF),
            fontSize: 14,
          ),
          cursorColor: const Color(0xFFE50914),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF000000),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0x1AFFFFFF),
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
          color: const Color(0xFF8E8E93),
          size: 18,
        ),
      ),
    );
  }

  Widget _verifyBtn(String label, VoidCallback onTap) {
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: const Color(0xFF1C1C22),
      borderRadius: BorderRadius.circular(10),
      onPressed: onTap,
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final prof = appState.activeProfile;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: CupertinoNavigationBar(
        backgroundColor: const Color(0xCC0A0A0C),
        border: null,
        middle: const Text(
          'Nastavení účtu',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _saveAndClose,
          child: const Text(
            'Uložit',
            style: TextStyle(
              color: Color(0xFFE50914),
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
      ),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 32.0,
          ),
          children: [
            // 1. TRAKT.TV (Individuální pro aktivní profil)
            _groupHeader(
                'TRAKT.TV (INDIVIDUÁLNÍ PRO: ${prof.name.toUpperCase()})'),
            _sectionCard([
              if (prof.traktSession != null) ...[
                Row(
                  children: [
                    const Icon(
                      CupertinoIcons.checkmark_alt_circle_fill,
                      color: Color(0xFF30D158),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Připojeno k účtu: ${prof.traktSession!.username}',
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(10),
                      onPressed: () async {
                        HapticFeedback.lightImpact();
                        await appState.syncTrakt();
                        if (context.mounted) {
                          NetflixTheme.showIosToast(
                              context, 'Synchronizace dokončena');
                        }
                      },
                      child: const Text(
                        'Synchronizovat nyní',
                        style: TextStyle(
                          color: Color(0xFF000000),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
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
                  'Tento profil zatím nemá připojený Trakt.tv účet.',
                  style: TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 13.5,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 12),
                CupertinoButton(
                  color: const Color(0xFFE50914),
                  borderRadius: BorderRadius.circular(10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  onPressed: _startTraktAuth,
                  child: const Text(
                    'Propojit Trakt.tv',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
              if (_traktUserCode != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF000000),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0x14FFFFFF),
                      width: 0.5,
                    ),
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
                          'Otevřít $_traktVerifyUrl a zadat kód:',
                          style: const TextStyle(
                            color: Color(0xFF0A84FF),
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
                          color: Color(0xFF30D158),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                height: 0.5,
                color: const Color(0x14FFFFFF),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Odesílat průběh přehrávání (Scrobble)',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                  CupertinoSwitch(
                    value: _traktScrobble,
                    activeTrackColor: const Color(0xFF30D158),
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _traktScrobble = v);
                    },
                  ),
                ],
              ),
            ]),

            const SizedBox(height: 20),
            // 2. TMDB METADATA (Sdílené pro všechny profily, výchozí uzamčené)
            _groupHeader('TMDB METADATA (SDÍLENÉ)'),
            _sectionCard([
              _labeledInput(
                label: 'TMDB API klíč (předvyplněno)',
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
                          ? const Color(0xFFFFD60A)
                          : const Color(0xFF30D158),
                      size: 18,
                    ),
                  ),
                ),
              ),
            ]),

            const SizedBox(height: 20),
            // 3. WEBSHARE.CZ (Sdílené)
            _groupHeader('WEBSHARE.CZ (SDÍLENÉ)'),
            _sectionCard([
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Povolit streamy z Webshare.cz',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  CupertinoSwitch(
                    value: _wsEnabled,
                    activeTrackColor: const Color(0xFF30D158),
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _wsEnabled = v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _labeledInput(
                label: 'Uživatelské jméno nebo e-mail',
                controller: _wsUserCtrl,
                placeholder: 'Webshare jméno',
              ),
              const SizedBox(height: 10),
              _labeledInput(
                label: 'Heslo k účtu',
                controller: _wsPassCtrl,
                placeholder: 'Heslo Webshare',
                obscure: !_showWsPass,
                suffix: _eyeSuffix(_showWsPass,
                    () => setState(() => _showWsPass = !_showWsPass)),
              ),
              const SizedBox(height: 14),
              Row(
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
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ]),

            const SizedBox(height: 20),
            // 4. PŘEHRAJ.TO (Sdílené)
            _groupHeader('PŘEHRAJ.TO (SDÍLENÉ)'),
            _sectionCard([
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Povolit streamy z Přehraj.to',
                    style: TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  CupertinoSwitch(
                    value: _ptEnabled,
                    activeTrackColor: const Color(0xFF30D158),
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _ptEnabled = v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _labeledInput(
                label: 'Přehraj.to e-mail',
                controller: _ptEmailCtrl,
                placeholder: 'Přihlašovací e-mail',
              ),
              const SizedBox(height: 10),
              _labeledInput(
                label: 'Heslo k účtu',
                controller: _ptPassCtrl,
                placeholder: 'Heslo Přehraj.to',
                obscure: !_showPtPass,
                suffix: _eyeSuffix(_showPtPass,
                    () => setState(() => _showPtPass = !_showPtPass)),
              ),
              const SizedBox(height: 14),
              Row(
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
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ]),

            const SizedBox(height: 20),
            // 5. TITULKY.COM (Sdílené)
            _groupHeader('TITULKY.COM (SDÍLENÉ)'),
            _sectionCard([
              _labeledInput(
                label: 'Uživatelské jméno na Titulky.com',
                controller: _titUserCtrl,
                placeholder: 'Uživatelské jméno',
              ),
              const SizedBox(height: 10),
              _labeledInput(
                label: 'Heslo k účtu',
                controller: _titPassCtrl,
                placeholder: 'Heslo Titulky.com',
                obscure: !_showTitPass,
                suffix: _eyeSuffix(_showTitPass,
                    () => setState(() => _showTitPass = !_showTitPass)),
              ),
              const SizedBox(height: 14),
              Row(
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
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
              ),
            ]),

            const SizedBox(height: 24),
            CupertinoButton(
              color: const Color(0xFFE50914),
              borderRadius: BorderRadius.circular(14),
              padding: const EdgeInsets.symmetric(vertical: 14),
              onPressed: _saveAndClose,
              child: const Text(
                'Uložit nastavení účtu',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// PODOBRAZOVKA: NASTAVENÍ APLIKACE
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

  Widget _groupHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 6),
      child: Text(
        title,
        style: const TextStyle(
          color: Color(0xFF8E8E93),
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _sectionCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0x14FFFFFF),
          width: 0.5,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Column(
        children: children,
      ),
    );
  }

  Widget _pickerRow(String title, String valueText, VoidCallback onTap,
      {bool showBorder = true}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: showBorder
              ? const Border(
                  bottom: BorderSide(color: Color(0x14FFFFFF), width: 0.5),
                )
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.none,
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
                    color: Color(0xFF8E8E93),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  CupertinoIcons.chevron_right,
                  color: Color(0xFF8E8E93),
                  size: 14,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow(String title, bool value, ValueChanged<bool> onChanged,
      {bool showBorder = true}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: showBorder
            ? const Border(
                bottom: BorderSide(color: Color(0x14FFFFFF), width: 0.5),
              )
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 15,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.none,
              ),
            ),
          ),
          const SizedBox(width: 12),
          CupertinoSwitch(
            value: value,
            activeTrackColor: const Color(0xFF30D158),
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

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      navigationBar: CupertinoNavigationBar(
        backgroundColor: const Color(0xCC0A0A0C),
        border: null,
        middle: const Text(
          'Nastavení aplikace',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Center(
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 34,
              iconSize: 18,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
      child: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            (bottomPad > 0.0 ? bottomPad : 20.0) + 32.0,
          ),
          children: [
            // 1. JAZYK A ZVUK
            _groupHeader('JAZYK A ZVUK'),
            _sectionCard([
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
                showBorder: false,
              ),
            ]),

            const SizedBox(height: 20),
            // 2. KVALITA A ZDROJE
            _groupHeader('KVALITA A ZDROJE'),
            _sectionCard([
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
                showBorder: false,
              ),
            ]),

            const SizedBox(height: 20),
            // 3. TITULKY
            _groupHeader('TITULKY'),
            _sectionCard([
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
                showBorder: false,
              ),
            ]),

            const SizedBox(height: 20),
            // 4. CHOVÁNÍ PŘEHRÁVAČE A VZHLED
            _groupHeader('CHOVÁNÍ PŘEHRÁVAČE A VZHLED'),
            _sectionCard([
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
                showBorder: false,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}