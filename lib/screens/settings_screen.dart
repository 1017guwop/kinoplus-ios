import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/storage_service.dart';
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
    final appState = AppStateScope.of(context);
    await appState.storage.saveAllowLandscape(_allowLandscape);
    final next = _buildSettingsFromForm(appState.settings);
    await appState.updateSettings(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nastavení bylo uloženo do iPhonu')),
    );
    Navigator.of(context).pop();
  }

  Future<void> _verifyWebshare() async {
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
            ? NetflixTheme.matchGreen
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
            ? NetflixTheme.matchGreen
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
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text('Trakt.tv propojeno (${sess.username})')),
            );
          }
        } catch (_) {}
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: NetflixTheme.netflixRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      appBar: AppBar(
        backgroundColor: NetflixTheme.bgBlack,
        title: const Text('Nastavení KinoPlus'),
        actions: [
          TextButton(
            onPressed: _saveAndClose,
            child: const Text(
              'Uložit',
              style: TextStyle(
                color: NetflixTheme.netflixRed,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
        children: [
          _sectionCard(
            'Rozhraní aplikace',
            [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Povolit otáčení celé aplikace na šířku (Landscape)'),
                subtitle: const Text(
                  'Kromě přehrávače se bude otáčet i celý katalog a detaily.',
                  style: TextStyle(
                      color: NetflixTheme.textMuted, fontSize: 12),
                ),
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
              _textField(
                  _tmdbCtrl, 'TMDB API klíč (v3 nebo Read Access Token)'),
            ],
          ),
          _sectionCard(
            'Webshare.cz',
            [
              _textField(_wsUserCtrl, 'Uživatelské jméno nebo e-mail'),
              const SizedBox(height: 10),
              _textField(_wsPassCtrl, 'Heslo', obscure: true),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _verifyWebshare,
                    child: const Text('Ověřit Webshare VIP'),
                  ),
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
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Povolit vyhledávání na Přehraj.to'),
                value: _ptEnabled,
                onChanged: (v) => setState(() => _ptEnabled = v),
              ),
              _textField(_ptEmailCtrl, 'E-mail k Přehraj.to'),
              const SizedBox(height: 10),
              _textField(_ptPassCtrl, 'Heslo k Přehraj.to', obscure: true),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _verifyPrehrajto,
                    child: const Text('Ověřit Premium účet'),
                  ),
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
              _dropdownRow<int>(
                'Preferovaný jazyk streamů',
                _prefLang,
                const {
                  0: 'Český dabing (CZ)',
                  1: 'Slovenský dabing (SK)',
                  2: 'Originál s titulky',
                },
                (v) => setState(() => _prefLang = v),
              ),
              const SizedBox(height: 10),
              _dropdownRow<int>(
                'Preferovaná kvalita',
                _prefQual,
                const {
                  0: 'Auto (nejvyšší možná)',
                  1: '4K UHD',
                  2: '1080p Full HD',
                  3: '720p HD',
                },
                (v) => setState(() => _prefQual = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Automaticky spustit nejlepší stream'),
                value: _autoPlayBest,
                onChanged: (v) => setState(() => _autoPlayBest = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Skrýt Dolby Vision (DoVi)'),
                value: _filterDovi,
                onChanged: (v) => setState(() => _filterDovi = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Skrýt HDR streamy'),
                value: _filterHdr,
                onChanged: (v) => setState(() => _filterHdr = v),
              ),
            ],
          ),
          _sectionCard(
            'Titulky',
            [
              _dropdownRow<int>(
                'Režim titulků',
                _subMode,
                const {
                  0: 'Automaticky u cizojazyčných',
                  1: 'Vždy hledat CZ/SK titulky',
                  2: 'Vypnuto',
                },
                (v) => setState(() => _subMode = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Preferovat české titulky před slovenskými'),
                value: _preferCzSubs,
                onChanged: (v) => setState(() => _preferCzSubs = v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Automaticky hledat titulky na pozadí'),
                value: _autoBgSubs,
                onChanged: (v) => setState(() => _autoBgSubs = v),
              ),
            ],
          ),
          _sectionCard(
            'Trakt.tv',
            [
              _textField(_traktClientCtrl,
                  'Trakt Client ID (nepovinné – výchozí je předvyplněno)'),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Odesílat průběh přehrávání (Scrobbling)'),
                value: _traktScrobble,
                onChanged: (v) => setState(() => _traktScrobble = v),
              ),
              if (appState.traktSession != null) ...[
                Text(
                  'Propojeno: ${appState.traktSession!.username}',
                  style: const TextStyle(
                      color: NetflixTheme.matchGreen,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ElevatedButton(
                      onPressed: () => appState.syncTrakt(),
                      child: const Text('Synchronizovat'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: () => appState.setTraktSession(null),
                      child: const Text('Odpojit'),
                    ),
                  ],
                ),
              ] else
                ElevatedButton(
                  onPressed: _startTraktAuth,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NetflixTheme.netflixRed,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Propojit s Trakt.tv'),
                ),
              if (_traktUserCode != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white24),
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
                              color: Colors.lightBlueAccent,
                              decoration: TextDecoration.underline),
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _traktUserCode!,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          color: NetflixTheme.matchGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              await appState.clearAllCaches();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Mezipaměť aplikace byla vymazána')),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white70,
              side: const BorderSide(color: Colors.white24),
            ),
            child: const Text('Vymazat lokální mezipaměť'),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _saveAndClose,
            style: ElevatedButton.styleFrom(
              backgroundColor: NetflixTheme.netflixRed,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('Uložit nastavení',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(String title, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NetflixTheme.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NetflixTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _textField(TextEditingController ctrl, String label,
      {bool obscure = false}) {
    return TextField(
      controller: ctrl,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      style: const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle:
            const TextStyle(color: NetflixTheme.textSecondary, fontSize: 13),
        filled: true,
        fillColor: Colors.black45,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  Widget _dropdownRow<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style:
              const TextStyle(color: NetflixTheme.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.black45,
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButton<T>(
            isExpanded: true,
            value: value,
            dropdownColor: NetflixTheme.bgElevated,
            underline: const SizedBox.shrink(),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            items: options.entries
                .map((e) => DropdownMenuItem<T>(
                      value: e.key,
                      child: Text(e.value),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ],
    );
  }
}