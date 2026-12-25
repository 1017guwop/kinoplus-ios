import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class _MemCacheEntry {
  final Map<String, dynamic> data;
  final int expiresAtMs;
  const _MemCacheEntry(this.data, this.expiresAtMs);
}

class StorageService {
  static const _kSettings = 'kinoplus_settings_v1';
  static const _kProfiles = 'kinoplus_profiles_v1';
  static const _kActiveProfileId = 'kinoplus_active_profile_id_v1';
  static const _kWatchlist = 'kinoplus_watchlist_v1';
  static const _kFavorites = 'kinoplus_favorites_v1';
  static const _kHistory = 'kinoplus_history_v1';
  static const _kSearchHistory = 'kinoplus_search_history_v1';
  static const _kTraktSession = 'kinoplus_trakt_session_v1';
  static const _kWatchedKeys = 'kinoplus_watched_keys_v1';
  static const _kWatchedEpisodes = 'kinoplus_watched_episodes_v1';
  static const _kAllowLandscape = 'kinoplus_allow_landscape_v1';
  static const _kTmdbLastDailySync = 'tmdb_last_daily_sync';
  static const _kHomeLastSyncDate = 'kinoplus_home_last_sync_date_v1';
  static const _kShowPrefs = 'kinoplus_show_prefs_v1';

  static const _kTmdbCache = 'kinoplus_tmdb_cache_v2';
  static const _kTmdbListCache = 'kinoplus_tmdb_list_cache_v1';
  static const _kTmdbPersonCache = 'kinoplus_tmdb_person_cache_v1';
  static const _kWsBadgeCache = 'kinoplus_ws_badge_cache_v1';
  static const _kCsfdCache = 'kinoplus_csfd_tv_cache_v2';
  static const _kCsfdCookies = 'kinoplus_csfd_cookies_v1';
  static const _kPtSession = 'kinoplus_prehrajto_session_v1';

  // Nezávislé přepínače hodnocení v Nastavení aplikace (výchozí true pro %, false pro hvězdičky)
  static const _kShowTmdbRating = 'kinoplus_show_tmdb_rating_v1';
  static const _kShowCsfdRating = 'kinoplus_show_csfd_rating_v1';

  // ČSFD účet: povolení hodnocení hvězdičkami, šifrované cookies, heslo a cache
  static const _kCsfdVaultKey = 'kinoplus_csfd_vault_key_v1';
  static const _kCsfdStarRatingEnabled = 'kinoplus_csfd_star_rating_enabled_v1';
  static const _kCsfdUsername = 'kinoplus_csfd_username_v1';
  static const _kCsfdPasswordEnc = 'kinoplus_csfd_password_enc_v1';
  static const _kCsfdAuthCookiesEnc = 'kinoplus_csfd_auth_cookies_enc_v1';
  static const _kCsfdMatchCache = 'kinoplus_csfd_match_cache_v1';

  static final ValueNotifier<bool> allowLandscapeNotifier =
      ValueNotifier<bool>(false);

  late final SharedPreferences _prefs;

  final Map<String, Map<String, dynamic>> _memCaches = {};
  final Map<String, _MemCacheEntry> _apiShortTtlCache = {};

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    allowLandscapeNotifier.value = _prefs.getBool(_kAllowLandscape) ?? false;
  }

  // --- Denní datum poslední aktualizace katalogu na Domů (`YYYY-MM-DD`) ---
  String loadHomeLastSyncDate() => _prefs.getString(_kHomeLastSyncDate) ?? '';
  Future<void> saveHomeLastSyncDate(String yyyymmdd) =>
      _prefs.setString(_kHomeLastSyncDate, yyyymmdd);

  // --- Nezávislé přepínače zobrazení hodnocení v Nastavení aplikace ---
  bool loadShowTmdbRating() => _prefs.getBool(_kShowTmdbRating) ?? true;
  Future<void> saveShowTmdbRating(bool val) =>
      _prefs.setBool(_kShowTmdbRating, val);

  bool loadShowCsfdRating() => _prefs.getBool(_kShowCsfdRating) ?? true;
  Future<void> saveShowCsfdRating(bool val) =>
      _prefs.setBool(_kShowCsfdRating, val);

  // --- Šifrování citlivých údajů ČSFD bez CocoaPods / s nativním SPM ---
  String _ensureVaultKey() {
    var key = _prefs.getString(_kCsfdVaultKey);
    if (key != null && key.length >= 32) return key;
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    key = base64Encode(bytes);
    _prefs.setString(_kCsfdVaultKey, key);
    return key;
  }

  String _encryptSensitive(String plainText) {
    if (plainText.isEmpty) return '';
    final rng = Random.secure();
    final iv = List<int>.generate(16, (_) => rng.nextInt(256));
    final keyBytes = utf8.encode(_ensureVaultKey());
    final plainBytes = utf8.encode(plainText);
    final out = List<int>.filled(plainBytes.length, 0);

    var block = sha256.convert([...keyBytes, ...iv]).bytes;
    for (int i = 0; i < plainBytes.length; i++) {
      final idx = i % 32;
      if (i > 0 && idx == 0) {
        block = sha256.convert([...block, ...keyBytes]).bytes;
      }
      out[i] = plainBytes[i] ^ block[idx];
    }
    return '${base64Encode(iv)}:${base64Encode(out)}';
  }

  String _decryptSensitive(String? cipherText) {
    if (cipherText == null || cipherText.isEmpty) return '';
    final sep = cipherText.indexOf(':');
    if (sep <= 0) return '';
    try {
      final iv = base64Decode(cipherText.substring(0, sep));
      final data = base64Decode(cipherText.substring(sep + 1));
      final keyBytes = utf8.encode(_ensureVaultKey());
      final out = List<int>.filled(data.length, 0);

      var block = sha256.convert([...keyBytes, ...iv]).bytes;
      for (int i = 0; i < data.length; i++) {
        final idx = i % 32;
        if (i > 0 && idx == 0) {
          block = sha256.convert([...block, ...keyBytes]).bytes;
        }
        out[i] = data[i] ^ block[idx];
      }
      return utf8.decode(out);
    } catch (_) {
      return '';
    }
  }

  // --- Přepínač hodnocení hvězdičkami na ČSFD (výchozí false = vypnuto) ---
  bool loadCsfdStarRatingEnabled() =>
      _prefs.getBool(_kCsfdStarRatingEnabled) ?? false;
  Future<void> saveCsfdStarRatingEnabled(bool enabled) =>
      _prefs.setBool(_kCsfdStarRatingEnabled, enabled);

  bool loadCsfdEnabled() => loadCsfdStarRatingEnabled();
  Future<void> saveCsfdEnabled(bool enabled) =>
      saveCsfdStarRatingEnabled(enabled);

  String loadCsfdUsername() => _prefs.getString(_kCsfdUsername) ?? '';
  Future<void> saveCsfdUsername(String username) =>
      _prefs.setString(_kCsfdUsername, username.trim());

  String loadCsfdPassword() =>
      _decryptSensitive(_prefs.getString(_kCsfdPasswordEnc));

  Future<void> saveCsfdPassword(String password) async {
    if (password.isEmpty) {
      await _prefs.remove(_kCsfdPasswordEnc);
    } else {
      await _prefs.setString(_kCsfdPasswordEnc, _encryptSensitive(password));
    }
  }

  Map<String, String> loadCsfdAuthCookies() {
    final plain = _decryptSensitive(_prefs.getString(_kCsfdAuthCookiesEnc));
    if (plain.isEmpty) return {};
    try {
      final decoded = jsonDecode(plain);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveCsfdAuthCookies(Map<String, String> cookies) async {
    if (cookies.isEmpty) {
      await _prefs.remove(_kCsfdAuthCookiesEnc);
    } else {
      await _prefs.setString(
        _kCsfdAuthCookiesEnc,
        _encryptSensitive(jsonEncode(cookies)),
      );
    }
  }

  Map<String, dynamic> loadCsfdMatchCache() =>
      loadExpiringCache(_kCsfdMatchCache);

  Future<void> saveCsfdMatchCache(Map<String, dynamic> cache) =>
      saveExpiringCache(_kCsfdMatchCache, cache, 600);

  Map<String, dynamic>? getApiMemCache(String key) {
    final entry = _apiShortTtlCache[key];
    if (entry == null) return null;
    if (DateTime.now().millisecondsSinceEpoch > entry.expiresAtMs) {
      _apiShortTtlCache.remove(key);
      return null;
    }
    return entry.data;
  }

  void setApiMemCache(
    String key,
    Map<String, dynamic> data, {
    Duration ttl = const Duration(minutes: 5),
  }) {
    if (_apiShortTtlCache.length > 250) {
      final now = DateTime.now().millisecondsSinceEpoch;
      _apiShortTtlCache.removeWhere((_, v) => now > v.expiresAtMs);
      if (_apiShortTtlCache.length > 250) {
        _apiShortTtlCache.remove(_apiShortTtlCache.keys.first);
      }
    }
    _apiShortTtlCache[key] = _MemCacheEntry(
      data,
      DateTime.now().millisecondsSinceEpoch + ttl.inMilliseconds,
    );
  }

  int loadTmdbLastDailySync() => _prefs.getInt(_kTmdbLastDailySync) ?? 0;

  Future<void> saveTmdbLastDailySync(int timestampMs) =>
      _prefs.setInt(_kTmdbLastDailySync, timestampMs);

  Map<String, dynamic> _loadAllShowPrefs() {
    final raw = _prefs.getString(_kShowPrefs);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {};
  }

  Map<String, dynamic>? loadShowMediaPrefs(int tmdbId) {
    if (tmdbId <= 0) return null;
    final all = _loadAllShowPrefs();
    final entry = all['tv:$tmdbId'];
    if (entry is Map) {
      return entry.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  Future<void> saveShowMediaPrefs(
    int tmdbId, {
    String? audioLang,
    int? audioIndex,
    String? subMode,
  }) async {
    if (tmdbId <= 0) return;
    final all = _loadAllShowPrefs();
    final key = 'tv:$tmdbId';
    final existing = (all[key] is Map)
        ? (all[key] as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    if (audioLang != null) existing['audio_lang'] = audioLang;
    if (audioIndex != null) existing['audio_index'] = audioIndex;
    if (subMode != null) existing['sub_mode'] = subMode;
    existing['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    all[key] = existing;

    if (all.length > 200) {
      final keys = all.keys.toList()
        ..sort((a, b) {
          final ta = ((all[a] as Map?)?['updated_at'] as num?)?.toInt() ?? 0;
          final tb = ((all[b] as Map?)?['updated_at'] as num?)?.toInt() ?? 0;
          return tb.compareTo(ta);
        });
      final trimmed = <String, dynamic>{};
      for (final k in keys.take(200)) {
        trimmed[k] = all[k];
      }
      await _prefs.setString(_kShowPrefs, jsonEncode(trimmed));
      return;
    }
    await _prefs.setString(_kShowPrefs, jsonEncode(all));
  }

  bool loadAllowLandscape() {
    final val = _prefs.getBool(_kAllowLandscape) ?? false;
    allowLandscapeNotifier.value = val;
    return val;
  }

  Future<void> saveAllowLandscape(bool allow) async {
    allowLandscapeNotifier.value = allow;
    await _prefs.setBool(_kAllowLandscape, allow);
    await applyPreferredOrientation();
  }

  static Future<void> applyPreferredOrientation(
      {bool forceLandscape = false}) {
    if (forceLandscape) {
      return SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    if (allowLandscapeNotifier.value) {
      return SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    return SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }

  AppSettings loadSettings() {
    final raw = _prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettings.fromJson(decoded);
      }
    } catch (_) {}
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) async {
    await _prefs.setString(_kSettings, jsonEncode(settings.toJson()));
  }

  List<UserProfile> loadProfiles() {
    final raw = _prefs.getString(_kProfiles);
    if (raw != null && raw.isEmpty == false) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final list = decoded
              .whereType<Map<String, dynamic>>()
              .map(UserProfile.fromJson)
              .toList();
          if (list.isNotEmpty) return list;
        }
      } catch (_) {}
    }

    return [
      UserProfile(
        id: 'default',
        name: 'Hlavní profil',
        colorIndex: 0,
        traktSession: loadTraktSession(),
        watchlist: loadWatchlist(),
        favorites: loadFavorites(),
        history: loadHistory(),
        watchedKeys: loadWatchedKeys(),
        watchedEpisodes: loadWatchedEpisodes(),
      ),
    ];
  }

  Future<void> saveProfiles(List<UserProfile> profiles) async {
    await _prefs.setString(
      _kProfiles,
      jsonEncode(profiles.map((e) => e.toJson()).toList()),
    );
  }

  String loadActiveProfileId() =>
      _prefs.getString(_kActiveProfileId) ?? 'default';

  Future<void> saveActiveProfileId(String id) async {
    await _prefs.setString(_kActiveProfileId, id);
  }

  List<MediaItem> loadMediaList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(MediaItem.fromJson)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveMediaList(String key, List<MediaItem> items) async {
    await _prefs.setString(
      key,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  List<MediaItem> loadWatchlist() => loadMediaList(_kWatchlist);
  Future<void> saveWatchlist(List<MediaItem> items) =>
      saveMediaList(_kWatchlist, items);

  List<MediaItem> loadFavorites() => loadMediaList(_kFavorites);
  Future<void> saveFavorites(List<MediaItem> items) =>
      saveMediaList(_kFavorites, items);

  List<MediaItem> loadHistory() => loadMediaList(_kHistory);
  Future<void> saveHistory(List<MediaItem> items) =>
      saveMediaList(_kHistory, items);

  List<Map<String, String>> loadSearchHistory() {
    final raw = _prefs.getString(_kSearchHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => {
                  'mode': (e['mode'] ?? 'multi').toString(),
                  'query': (e['query'] ?? '').toString(),
                })
            .where((e) => e['query']!.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveSearchHistory(List<Map<String, String>> items) async {
    await _prefs.setString(_kSearchHistory, jsonEncode(items));
  }

  TraktSession? loadTraktSession() =>
      TraktSession.tryParse(_prefs.getString(_kTraktSession));

  Future<void> saveTraktSession(TraktSession? session) async {
    if (session == null) {
      await _prefs.remove(_kTraktSession);
    } else {
      await _prefs.setString(_kTraktSession, jsonEncode(session.toJson()));
    }
  }

  Set<String> loadStringSet(String key) =>
      (_prefs.getStringList(key) ?? const []).toSet();

  Future<void> saveStringSet(String key, Set<String> values) async {
    await _prefs.setStringList(key, values.toList());
  }

  Set<String> loadWatchedKeys() => loadStringSet(_kWatchedKeys);
  Future<void> saveWatchedKeys(Set<String> keys) =>
      saveStringSet(_kWatchedKeys, keys);

  Set<String> loadWatchedEpisodes() => loadStringSet(_kWatchedEpisodes);
  Future<void> saveWatchedEpisodes(Set<String> eps) =>
      saveStringSet(_kWatchedEpisodes, eps);

  Map<String, dynamic> loadExpiringCache(String cacheKey) {
    final existing = _memCaches[cacheKey];
    if (existing != null) return Map<String, dynamic>.from(existing);
    final raw = _prefs.getString(cacheKey);
    if (raw == null || raw.isEmpty) {
      _memCaches[cacheKey] = {};
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _memCaches[cacheKey] = decoded;
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    _memCaches[cacheKey] = {};
    return {};
  }

  Future<void> saveExpiringCache(
    String cacheKey,
    Map<String, dynamic> cache,
    int maxEntries,
  ) async {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final pruned = <String, dynamic>{};
    cache.forEach((k, v) {
      if (v is Map<String, dynamic>) {
        final exp =
            (v['expires_at'] is num) ? (v['expires_at'] as num).toInt() : 0;
        if (exp > nowSec) pruned[k] = v;
      }
    });
    if (pruned.length > maxEntries) {
      final sortedKeys = pruned.keys.toList()
        ..sort((a, b) {
          final ea = ((pruned[a] as Map)['expires_at'] as num?)?.toInt() ?? 0;
          final eb = ((pruned[b] as Map)['expires_at'] as num?)?.toInt() ?? 0;
          return eb.compareTo(ea);
        });
      final trimmed = <String, dynamic>{};
      for (final k in sortedKeys.take(maxEntries)) {
        trimmed[k] = pruned[k];
      }
      _memCaches[cacheKey] = trimmed;
      await _prefs.setString(cacheKey, jsonEncode(trimmed));
      return;
    }
    _memCaches[cacheKey] = pruned;
    await _prefs.setString(cacheKey, jsonEncode(pruned));
  }

  Map<String, dynamic> loadTmdbCache() => loadExpiringCache(_kTmdbCache);
  Future<void> saveTmdbCache(Map<String, dynamic> c) =>
      saveExpiringCache(_kTmdbCache, c, 1800);

  Map<String, dynamic> loadTmdbListCache() => loadExpiringCache(_kTmdbListCache);
  Future<void> saveTmdbListCache(Map<String, dynamic> c) =>
      saveExpiringCache(_kTmdbListCache, c, 400);

  Map<String, dynamic> loadTmdbPersonCache() =>
      loadExpiringCache(_kTmdbPersonCache);
  Future<void> saveTmdbPersonCache(Map<String, dynamic> c) =>
      saveExpiringCache(_kTmdbPersonCache, c, 1000);

  Map<String, dynamic> loadWsBadgeCache() => loadExpiringCache(_kWsBadgeCache);
  Future<void> saveWsBadgeCache(Map<String, dynamic> c) =>
      saveExpiringCache(_kWsBadgeCache, c, 5000);

  Map<String, dynamic>? loadCsfdCache() {
    final raw = _prefs.getString(_kCsfdCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<void> saveCsfdCache(Map<String, dynamic> data) async {
    await _prefs.setString(_kCsfdCache, jsonEncode(data));
  }

  Map<String, String> loadCsfdCookies() {
    final raw = _prefs.getString(_kCsfdCookies);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveCsfdCookies(Map<String, String> cookies) async {
    await _prefs.setString(_kCsfdCookies, jsonEncode(cookies));
  }

  Map<String, dynamic>? loadPrehrajtoSession() {
    final raw = _prefs.getString(_kPtSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<void> savePrehrajtoSession(Map<String, dynamic>? data) async {
    if (data == null) {
      await _prefs.remove(_kPtSession);
    } else {
      await _prefs.setString(_kPtSession, jsonEncode(data));
    }
  }

  Future<void> clearAllCaches() async {
    _memCaches.clear();
    _apiShortTtlCache.clear();
    await Future.wait([
      _prefs.remove(_kTmdbCache),
      _prefs.remove(_kTmdbListCache),
      _prefs.remove(_kTmdbPersonCache),
      _prefs.remove(_kWsBadgeCache),
      _prefs.remove(_kCsfdCache),
      _prefs.remove(_kCsfdCookies),
      _prefs.remove(_kCsfdMatchCache),
      _prefs.remove(_kPtSession),
      _prefs.remove(_kHomeLastSyncDate),
    ]);
  }
}