import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _tmdbCtrl;
  late TextEditingController _wsUserCtrl;
  late TextEditingController _wsPassCtrl;
  late TextEditingController _ptEmailCtrl;
  late TextEditingController _ptPassCtrl;
  late TextEditingController _traktClientCtrl;

  bool _showTmdbKey = false;
  bool _showWsUser = false;
  bool _showWsPass = false;
  bool _showPtEmail = false;
  bool _showPtPass = false;
  bool _showTraktId = false;

  late bool _ptEnabled;
  late int _prefLang;
  late int _prefQual;
  late bool _autoPlayBest;
  late bool _filterDovi;
  late bool _filterHdr;
  late int _subMode;
  late bool _preferCzSubs;
  late bool _autoBgSubs;
  late bool _traktScrobble;
  late bool _allowLandscape;

  String _wsStatus = '';
  Color _wsColor = NetflixTheme.textSecondary;
  String _ptStatus = '';
  Color _ptColor = NetflixTheme.textSecondary;

  String? _traktUserCode;
  String? _traktVerifyUrl;
  Timer? _traktPollTimer;
  bool _initialized = false;

  static const Map<int, String> _langOptions = {
    0: 'Český dabing (CZ)',
    1: 'Slovenský dabing (SK)',
    2: 'Originál s titulky',
  };

  static const Map<int, String> _qualOptions = {
    0: 'Auto (nejvyšší možná)',
    1: '4K UHD',
    2: '1080p Full HD',
    3: '720p HD',
  };

  static const Map<int, String> _subModeOptions = {
    0: 'Automaticky u cizojazyčných',
    1: 'Vždy hledat CZ/SK titulky',
    2: 'Vypnuto',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final appState = AppStateScope.of(context);
    final s = appState.settings;
    _tmdbCtrl = TextEditingController(text: s.tmdbApiKey);
    _wsUserCtrl = TextEditingController(text: s.webshareUsername);
    _wsPassCtrl = TextEditingController(text: s.websharePassword);
    _ptEmailCtrl = TextEditingController(text: s.prehrajtoEmail);
    _ptPassCtrl = TextEditingController(text: s.prehrajtoPassword);
    _traktClientCtrl = TextEditingController(text: s.traktClientId);

    _ptEnabled = s.prehrajtoEnabled;
    _prefLang = s.preferredLanguage;
    _prefQual = s.preferredQuality;
    _autoPlayBest = s.autoPlayBest;
    _filterDovi = s.filterDovi;
    _filterHdr = s.filterHdr;
    _subMode = s.subtitleMode;
    _preferCzSubs = s.preferCzSubs;
    _autoBgSubs = s.autoBgSubtitles;
    _traktScrobble = s.traktScrobble;
    _allowLandscape = appState.storage.loadAllowLandscape();
  }

  @override
  void dispose() {
    _traktPollTimer?.cancel();
    _tmdbCtrl.dispose();
    _wsUserCtrl.dispose();
    _wsPassCtrl.dispose();
    _ptEmailCtrl.dispose();
    _ptPassCtrl.dispose();
    _traktClientCtrl.dispose();
    super.dispose();
  }

  AppSettings _buildSettingsFromForm(AppSettings current) {
    return current.copyWith(
      tmdbApiKey: _tmdbCtrl.text.trim(),
      webshareUsername: _wsUserCtrl.text.trim(),
      websharePassword: _wsPassCtrl.text,
      prehrajtoEnabled: _ptEnabled,
      prehrajtoEmail: _ptEmailCtrl.text.trim(),
      prehrajtoPassword: _ptPassCtrl.text,
      preferredLanguage: _prefLang,
      preferredQuality: _prefQual,
      autoPlayBest: _autoPlayBest,
      filterDovi: _filterDovi,
      filterHdr: _filterHdr,
      subtitleMode: _subMode,
      preferCzSubs: _preferCzSubs,
      autoBgSubtitles: _autoBgSubs,
      traktClientId: _traktClientCtrl.text.trim(),
      traktScrobble: _traktScrobble,
    );
  }

  Future<void> _saveAndClose() async {
    HapticFeedback.mediumImpact();
    final appState = AppStateScope.of(context);
    await appState.storage.saveAllowLandscape(_allowLandscape);
    final next = _buildSettingsFromForm(appState.settings);
    await appState.updateSettings(next);
    if (!mounted) return;
    NetflixTheme.showIosToast(context, 'Nastavení bylo uloženo do iPhonu');
    Navigator.of(context).pop();
  }

  Future<void> _verifyWebshare() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildSettingsFromForm(appState.settings);
    setState(() {
      _wsStatus = 'Ověřuji...';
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
    final draft = _buildSettingsFromForm(appState.settings);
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

  Future<void> _startTraktAuth() async {
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final draft = _buildSettingsFromForm(appState.settings);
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
              'Trakt.tv propojeno (${sess.username})',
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

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      appBar: AppBar(
        backgroundColor: NetflixTheme.bgDeep,
        surfaceTintColor: Colors.transparent,
        leading: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            Navigator.of(context).pop();
          },
          child: const Icon(CupertinoIcons.chevron_back,
              color: Colors.white, size: 24),
        ),
        title: const Text('Nastavení KinoPlus'),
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
                  fontWeight: FontWeight.w700,
                  fontSize: 16.5,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            (bottomPad > 0 ? bottomPad : 20) + 28,
          ),
          children: [
            _sectionCard(
              'Rozhraní aplikace',
              [
                _iosSwitchRow(
                  title: 'Povolit otáčení aplikace na šířku (Landscape)',
                  subtitle:
                      'Kromě přehrávače se bude otáčet i celý katalog a detaily.',
                  value: _allowLandscape,
                  onChanged: (v) async {
                    setState(() => _allowLandscape = v);
                    await appState.storage.saveAllowLandscape(v);
                  },
                ),
              ],
            ),
            _sectionCard(
              'TMDB API (Katalog filmů a seriálů)',
              [
                _secretField(
                  controller: _tmdbCtrl,
                  placeholder: 'TMDB API klíč (v3 nebo Read Access Token)',
                  visible: _showTmdbKey,
                  onToggleVisible: () =>
                      setState(() => _showTmdbKey = !_showTmdbKey),
                ),
              ],
            ),
            _sectionCard(
              'Webshare.cz',
              [
                _secretField(
                  controller: _wsUserCtrl,
                  placeholder: 'Uživatelské jméno nebo e-mail',
                  visible: _showWsUser,
                  onToggleVisible: () =>
                      setState(() => _showWsUser = !_showWsUser),
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _wsPassCtrl,
                  placeholder: 'Heslo k Webshare.cz',
                  visible: _showWsPass,
                  onToggleVisible: () =>
                      setState(() => _showWsPass = !_showWsPass),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _iosOutlineBtn('Ověřit Webshare VIP', _verifyWebshare),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _wsStatus,
                        style: TextStyle(color: _wsColor, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            _sectionCard(
              'Přehraj.to',
              [
                _iosSwitchRow(
                  title: 'Povolit vyhledávání na Přehraj.to',
                  value: _ptEnabled,
                  onChanged: (v) => setState(() => _ptEnabled = v),
                ),
                const Divider(height: 18),
                _secretField(
                  controller: _ptEmailCtrl,
                  placeholder: 'E-mail k Přehraj.to',
                  visible: _showPtEmail,
                  onToggleVisible: () =>
                      setState(() => _showPtEmail = !_showPtEmail),
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _ptPassCtrl,
                  placeholder: 'Heslo k Přehraj.to',
                  visible: _showPtPass,
                  onToggleVisible: () =>
                      setState(() => _showPtPass = !_showPtPass),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _iosOutlineBtn('Ověřit Premium účet', _verifyPrehrajto),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _ptStatus,
                        style: TextStyle(color: _ptColor, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            _sectionCard(
              'Přehrávání, Jazyk a Filtry',
              [
                _iosPickerRow<int>(
                  label: 'Preferovaný jazyk streamů',
                  value: _prefLang,
                  options: _langOptions,
                  onChanged: (v) => setState(() => _prefLang = v),
                ),
                const Divider(height: 18),
                _iosPickerRow<int>(
                  label: 'Preferovaná kvalita',
                  value: _prefQual,
                  options: _qualOptions,
                  onChanged: (v) => setState(() => _prefQual = v),
                ),
                const Divider(height: 18),
                _iosSwitchRow(
                  title: 'Automaticky spustit nejlepší stream',
                  value: _autoPlayBest,
                  onChanged: (v) => setState(() => _autoPlayBest = v),
                ),
                const Divider(height: 18),
                _iosSwitchRow(
                  title: 'Skrýt Dolby Vision (DoVi)',
                  value: _filterDovi,
                  onChanged: (v) => setState(() => _filterDovi = v),
                ),
                const Divider(height: 18),
                _iosSwitchRow(
                  title: 'Skrýt HDR streamy',
                  value: _filterHdr,
                  onChanged: (v) => setState(() => _filterHdr = v),
                ),
              ],
            ),
            _sectionCard(
              'Titulky',
              [
                _iosPickerRow<int>(
                  label: 'Režim titulků',
                  value: _subMode,
                  options: _subModeOptions,
                  onChanged: (v) => setState(() => _subMode = v),
                ),
                const Divider(height: 18),
                _iosSwitchRow(
                  title: 'Preferovat české titulky před slovenskými',
                  value: _preferCzSubs,
                  onChanged: (v) => setState(() => _preferCzSubs = v),
                ),
                const Divider(height: 18),
                _iosSwitchRow(
                  title: 'Automaticky hledat titulky na pozadí',
                  value: _autoBgSubs,
                  onChanged: (v) => setState(() => _autoBgSubs = v),
                ),
              ],
            ),
            _sectionCard(
              'Trakt.tv',
              [
                _secretField(
                  controller: _traktClientCtrl,
                  placeholder:
                      'Trakt Client ID (nepovinné – výchozí je předvyplněno)',
                  visible: _showTraktId,
                  onToggleVisible: () =>
                      setState(() => _showTraktId = !_showTraktId),
                ),
                const Divider(height: 20),
                _iosSwitchRow(
                  title: 'Odesílat průběh přehrávání (Scrobbling)',
                  value: _traktScrobble,
                  onChanged: (v) => setState(() => _traktScrobble = v),
                ),
                const SizedBox(height: 12),
                if (appState.traktSession != null) ...[
                  Text(
                    'Propojeno: ${appState.traktSession!.username}',
                    style: const TextStyle(
                      color: NetflixTheme.iosGreen,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _iosPrimarySmallBtn(
                        'Synchronizovat',
                        () {
                          HapticFeedback.lightImpact();
                          appState.syncTrakt();
                        },
                      ),
                      const SizedBox(width: 10),
                      _iosOutlineBtn(
                        'Odpojit',
                        () {
                          HapticFeedback.lightImpact();
                          appState.setTraktSession(null);
                        },
                      ),
                    ],
                  ),
                ] else
                  _iosPrimarySmallBtn(
                    'Propojit s Trakt.tv',
                    _startTraktAuth,
                    color: NetflixTheme.netflixRed,
                  ),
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
                            'Otevřít $_traktVerifyUrl a zadat kód:',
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
            const SizedBox(height: 4),
            GestureDetector(
              onTap: () async {
                HapticFeedback.lightImpact();
                await appState.clearAllCaches();
                if (!mounted) return;
                NetflixTheme.showIosToast(
                    context, 'Mezipaměť aplikace byla vymazána');
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: NetflixTheme.borderSubtle, width: 0.7),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Vymazat lokální mezipaměť',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _saveAndClose,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: NetflixTheme.netflixRed,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Uložit nastavení',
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
      ),
    );
  }

  Widget _sectionCard(String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: NetflixTheme.bgElevated,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: NetflixTheme.borderSubtle, width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15.5,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _iosSwitchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: NetflixTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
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
    );
  }

  Widget _secretField({
    required TextEditingController controller,
    required String placeholder,
    required bool visible,
    required VoidCallback onToggleVisible,
  }) {
    return CupertinoTextField(
      controller: controller,
      obscureText: !visible,
      autocorrect: false,
      enableSuggestions: false,
      placeholder: placeholder,
      placeholderStyle: const TextStyle(
        color: NetflixTheme.textMuted,
        fontSize: 13.5,
      ),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
      ),
      cursorColor: NetflixTheme.netflixRed,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: NetflixTheme.bgDeep,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: NetflixTheme.borderSubtle,
          width: 0.7,
        ),
      ),
      suffix: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onToggleVisible();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Icon(
            visible ? CupertinoIcons.eye_slash_fill : CupertinoIcons.eye_fill,
            color: NetflixTheme.textSecondary,
            size: 18,
          ),
        ),
      ),
    );
  }

  Widget _iosPickerRow<T>({
    required String label,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showPickerSheet<T>(
        title: label,
        currentValue: value,
        options: options,
        onSelected: onChanged,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    options[value] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: NetflixTheme.textSecondary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  CupertinoIcons.chevron_up_chevron_down,
                  color: NetflixTheme.textMuted,
                  size: 14,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iosOutlineBtn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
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

  Widget _iosPrimarySmallBtn(
    String label,
    VoidCallback onTap, {
    Color color = Colors.white,
  }) {
    final isWhite = color == Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9.5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isWhite ? Colors.black : Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}