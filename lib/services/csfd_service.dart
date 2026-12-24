import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/models.dart';
import 'html_utils.dart';
import 'log_service.dart';
import 'storage_service.dart';
import 'stream_parser.dart';

class CsfdTitleInfo {
  final String csfdUrl;
  final int? ratingPct;
  final int? userStars; // 0 = Odpad!, 1..5 = hvězdičky, null = nehodnoceno
  final int expiresAtSec;

  const CsfdTitleInfo({
    required this.csfdUrl,
    this.ratingPct,
    this.userStars,
    this.expiresAtSec = 0,
  });

  CsfdTitleInfo copyWith({
    String? csfdUrl,
    int? ratingPct,
    int? userStars,
    bool clearUserStars = false,
    int? expiresAtSec,
  }) {
    return CsfdTitleInfo(
      csfdUrl: csfdUrl ?? this.csfdUrl,
      ratingPct: ratingPct ?? this.ratingPct,
      userStars: clearUserStars ? null : (userStars ?? this.userStars),
      expiresAtSec: expiresAtSec ?? this.expiresAtSec,
    );
  }

  Map<String, dynamic> toJson() => {
        'csfd_url': csfdUrl,
        if (ratingPct != null) 'rating_pct': ratingPct,
        if (userStars != null) 'user_stars': userStars,
        'expires_at': expiresAtSec,
      };

  factory CsfdTitleInfo.fromJson(Map<String, dynamic> json) => CsfdTitleInfo(
        csfdUrl: (json['csfd_url'] ?? '').toString(),
        ratingPct: json['rating_pct'] != null
            ? int.tryParse(json['rating_pct'].toString())
            : null,
        userStars: json['user_stars'] != null
            ? int.tryParse(json['user_stars'].toString())
            : null,
        expiresAtSec:
            int.tryParse((json['expires_at'] ?? '0').toString()) ?? 0,
      );
}

class CsfdService {
  CsfdService._();
  static final CsfdService instance = CsfdService._();

  static const String baseUrl = 'https://www.csfd.cz';
  static const String loginUrl = 'https://www.csfd.cz/prihlaseni/';
  static const String anubisPassUrl =
      'https://www.csfd.cz/.within.website/x/cmd/anubis/api/pass-challenge';
  static const int _cacheTtlSec = 7 * 24 * 3600;
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/125.0.0.0 Safari/537.36';

  static final RegExp _anubisScriptRe = RegExp(
    r'''<script[^>]+id=["']anubis_challenge["'][^>]*>(.*?)</script>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _logoutMarkerRe = RegExp(
    r'(?:odhlaseni|odhl[aá]sit|logout|user-link)',
    caseSensitive: false,
  );
  static final RegExp _formRe = RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _inputRe = RegExp(
    r'<input\b([^>]+)>',
    caseSensitive: false,
  );
  static final RegExp _attrActionRe = RegExp(
    r'''action\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  static final RegExp _attrNameRe = RegExp(
    r'''name\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _attrValueRe = RegExp(
    r'''value\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );
  static final RegExp _attrTypeRe = RegExp(
    r'''type\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _searchArticleRe = RegExp(
    r'<article\b[^>]*>(.*?)</article>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _filmHrefRe = RegExp(
    r'''<a\b[^>]*href\s*=\s*["'](/film/\d+[^"']*)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _yearRe = RegExp(r'\b(19\d{2}|20[0-3]\d)\b');
  static final RegExp _ratingAvgRe = RegExp(
    r'''class\s*=\s*["'][^"']*(?:film-rating-average|rating-average)[^"']*["'][^>]*>\s*(\d{1,3})\s*%''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _userStarsRe = RegExp(
    r'''(?:data-rating|class\s*=\s*["'][^"']*my-rating[^"']*["'][^>]*?stars-)(\d)''',
    caseSensitive: false,
  );
  static final RegExp _activeStarCountRe = RegExp(
    r'''<span\b[^>]*class\s*=\s*["'][^"']*star[^"']*active[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _myRatingBlockRe = RegExp(
    r'''(?:<div|<section|<form)\b[^>]*(?:id|class)\s*=\s*["'][^"']*(?:my-rating|frm-rating|rating-form)[^"']*["'][^>]*>.*?</(?:div|section|form)>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _odpadActiveRe = RegExp(
    r'''class\s*=\s*["'][^"']*(?:trash|odpad)[^"']*active[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _ratingHrefRe = RegExp(
    r'''href\s*=\s*["']([^"']*do=rating[^"']*|[^"']*hodnoceni[^"']*)["']''',
    caseSensitive: false,
  );

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: {
        'User-Agent': userAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'cs-CZ,cs;q=0.9',
        'Referer': '$baseUrl/',
      },
    ),
  );

  final Map<String, Future<CsfdTitleInfo?>> _inFlightLookups = {};

  Map<String, String> _loadSharedCookies(StorageService storage) {
    final jar = <String, String>{};
    jar.addAll(storage.loadCsfdCookies());
    jar.addAll(storage.loadCsfdAuthCookies());
    return jar;
  }

  Future<void> _saveSharedCookies(
    StorageService storage,
    Map<String, String> jar, {
    bool saveAuth = false,
  }) async {
    await storage.saveCsfdCookies(jar);
    if (saveAuth || storage.loadCsfdAuthCookies().isNotEmpty) {
      await storage.saveCsfdAuthCookies(jar);
    }
  }

  void _mergeCookies(List<String>? setCookies, Map<String, String> jar) {
    if (setCookies == null) return;
    for (final line in setCookies) {
      final part = line.split(';').first.trim();
      final eq = part.indexOf('=');
      if (eq > 0) {
        final name = part.substring(0, eq).trim();
        final val = part.substring(eq + 1).trim();
        if (name.isNotEmpty) {
          if (val == 'deleted' || val.isEmpty) {
            jar.remove(name);
          } else {
            jar[name] = val;
          }
        }
      }
    }
  }

  Future<(int, String, Map<String, String>, String, String?)> _request(
    String method,
    String url, {
    Map<String, String>? cookies,
    Map<String, dynamic>? formData,
    Map<String, String>? headers,
    bool followRedirects = true,
  }) async {
    final jar = Map<String, String>.from(cookies ?? const {});
    var curUrl = url;
    var curMethod = method.toUpperCase();
    dynamic bodyData;

    if (formData != null) {
      bodyData = formData.entries
          .map((e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value.toString())}')
          .join('&');
    }

    for (int hop = 0; hop <= 5; hop++) {
      final reqHeaders = <String, String>{
        'User-Agent': userAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Referer': '$baseUrl/',
        'Accept-Language': 'cs-CZ,cs;q=0.9',
        ...?headers,
      };
      if (jar.isNotEmpty) {
        reqHeaders['Cookie'] =
            jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
      }
      if (bodyData != null) {
        reqHeaders['Content-Type'] =
            'application/x-www-form-urlencoded; charset=UTF-8';
      }

      final resp = await _dio.request<List<int>>(
        curUrl,
        data: bodyData,
        options: Options(
          method: curMethod,
          headers: reqHeaders,
          followRedirects: false,
          responseType: ResponseType.bytes,
          validateStatus: (s) => s != null && s < 600,
        ),
      );

      _mergeCookies(resp.headers['set-cookie'], jar);
      final status = resp.statusCode ?? 0;
      final loc = resp.headers.value('location');

      if (followRedirects && status >= 300 && status < 400 && hop < 5) {
        if (loc != null && loc.isNotEmpty) {
          curUrl = Uri.parse(curUrl).resolve(loc).toString();
          if (status == 301 || status == 302 || status == 303) {
            curMethod = 'GET';
            bodyData = null;
          }
          continue;
        }
      }

      final html = utf8.decode(resp.data ?? const [], allowMalformed: true);
      return (status, html, jar, curUrl, loc);
    }
    throw Exception('ČSFD: příliš mnoho přesměrování.');
  }

  static Future<(String, int, int)> _solvePowInIsolate(
    String randomData,
    int difficulty,
  ) {
    return Isolate.run(() {
      final prefix = '0' * difficulty;
      final baseBytes = utf8.encode(randomData);
      final sw = Stopwatch()..start();
      final maxIters = ((1 << (difficulty * 4)) * 8).clamp(1, 5000000);
      for (int nonce = 0; nonce < maxIters; nonce++) {
        final nonceBytes = ascii.encode(nonce.toString());
        final digest = sha256.convert([...baseBytes, ...nonceBytes]).toString();
        if (digest.startsWith(prefix)) {
          sw.stop();
          return (digest, nonce, sw.elapsedMilliseconds.clamp(1, 60000));
        }
      }
      throw Exception('Anubis PoW timeout');
    });
  }

  Future<(int, String, Map<String, String>, String)?> _solveAnubisIfPresent(
    String html,
    Map<String, String> cookies,
    String targetUrl,
  ) async {
    if (!html.contains('anubis_challenge')) return null;
    final m = _anubisScriptRe.firstMatch(html);
    if (m == null) return null;

    try {
      final decoded = jsonDecode(HtmlUtils.unescape(m.group(1)!.trim()));
      if (decoded is! Map<String, dynamic>) return null;
      final challengeObj = decoded['challenge'];
      final rules =
          (decoded['rules'] is Map) ? decoded['rules'] as Map : const {};
      String challengeId = '';
      String randomData = '';
      int difficulty = 4;

      if (challengeObj is Map) {
        challengeId = (challengeObj['id'] ?? decoded['id'] ?? '').toString();
        randomData =
            (challengeObj['randomData'] ?? challengeObj['challenge'] ?? '')
                .toString();
        difficulty = int.tryParse(
                (rules['difficulty'] ?? challengeObj['difficulty'] ?? 4)
                    .toString()) ??
            4;
      } else {
        challengeId = (decoded['id'] ?? '').toString();
        randomData = (challengeObj ?? decoded['randomData'] ?? '').toString();
        difficulty = int.tryParse(
                (rules['difficulty'] ?? decoded['difficulty'] ?? 4)
                    .toString()) ??
            4;
      }
      if (randomData.isEmpty) return null;

      final (digest, nonce, elapsedMs) =
          await _solvePowInIsolate(randomData, difficulty.clamp(1, 8));
      final query = Uri(queryParameters: {
        'id': challengeId,
        'response': digest,
        'nonce': nonce.toString(),
        'redir': targetUrl,
        'elapsedTime': elapsedMs.toString(),
      }).query;

      var (st, nextHtml, jar, finalUrl, _) = await _request(
        'GET',
        '$anubisPassUrl?$query',
        cookies: cookies,
      );
      if (nextHtml.isEmpty ||
          nextHtml.contains('anubis_challenge') ||
          st >= 400) {
        (st, nextHtml, jar, finalUrl, _) = await _request(
          'GET',
          targetUrl,
          cookies: jar,
        );
      }
      return (st, nextHtml, jar, finalUrl);
    } catch (_) {
      return null;
    }
  }

  Future<(int, String, Map<String, String>, String)> _getWithAnubis(
    StorageService storage,
    String url,
    Map<String, String> cookies,
  ) async {
    var (status, html, jar, finalUrl, _) =
        await _request('GET', url, cookies: cookies);
    if (html.contains('anubis_challenge')) {
      final solved = await _solveAnubisIfPresent(html, jar, url);
      if (solved != null) {
        status = solved.$1;
        html = solved.$2;
        jar = solved.$3;
        finalUrl = solved.$4;
      }
    }
    if (jar.isNotEmpty) {
      await _saveSharedCookies(storage, jar);
    }
    return (status, html, jar, finalUrl);
  }

  (String, Map<String, dynamic>) _extractLoginFormPayload(
    String formHtml,
    String formPageUrl,
    String username,
    String password,
  ) {
    String postAction = formPageUrl;
    final payload = <String, dynamic>{};

    RegExpMatch? chosenForm;
    for (final fm in _formRe.allMatches(formHtml)) {
      final attrs = fm.group(1) ?? '';
      final inner = fm.group(2) ?? '';
      if (attrs.toLowerCase().contains('frm-loginform') ||
          inner.toLowerCase().contains('loginform-submit')) {
        chosenForm = fm;
        break;
      }
      if (chosenForm == null && inner.toLowerCase().contains('password')) {
        chosenForm = fm;
      }
    }

    if (chosenForm != null) {
      final attrs = chosenForm.group(1) ?? '';
      final inner = chosenForm.group(2) ?? '';
      final actM = _attrActionRe.firstMatch(attrs);
      if (actM != null) {
        final rawAct = HtmlUtils.unescape(actM.group(1) ?? '').trim();
        if (rawAct.isNotEmpty) {
          postAction = Uri.parse(formPageUrl).resolve(rawAct).toString();
        }
      }
      for (final inp in _inputRe.allMatches(inner)) {
        final iAttrs = inp.group(1) ?? '';
        final nM = _attrNameRe.firstMatch(iAttrs);
        if (nM == null) continue;
        final name = HtmlUtils.unescape(nM.group(1)!);
        final type = (_attrTypeRe.firstMatch(iAttrs)?.group(1) ?? '')
            .toLowerCase()
            .trim();
        final val =
            HtmlUtils.unescape(_attrValueRe.firstMatch(iAttrs)?.group(1) ?? '');
        if (type == 'hidden') {
          payload[name] = val;
        }
      }
    }

    payload.putIfAbsent('_do', () => 'loginForm-submit');
    payload['username'] = username;
    payload['password'] = password;
    payload['permanent'] = 'on';
    return (postAction, payload);
  }

  bool isLoggedIn(StorageService storage) {
    final cookies = storage.loadCsfdAuthCookies();
    final user = storage.loadCsfdUsername();
    return user.isNotEmpty && cookies.isNotEmpty;
  }

  Future<bool> login(
    StorageService storage,
    String username,
    String password,
  ) async {
    final cleanUser = username.trim();
    if (cleanUser.isEmpty || password.isEmpty) {
      throw Exception('Zadejte uživatelské jméno / e-mail a heslo pro ČSFD.');
    }

    final sw = Stopwatch()..start();
    try {
      var jar = _loadSharedCookies(storage);
      var (st1, formHtml, jar1, formPageUrl) =
          await _getWithAnubis(storage, loginUrl, jar);
      jar = jar1;

      if (st1 >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'login',
          st1,
          sw.elapsedMilliseconds,
          error: 'Přihlašovací formulář nedostupný',
        );
        throw Exception('ČSFD přihlášení není dostupné (HTTP $st1).');
      }

      var (postAction, payload) =
          _extractLoginFormPayload(formHtml, formPageUrl, cleanUser, password);

      var (postStatus, postHtml, jar2, _, redirectLoc) = await _request(
        'POST',
        postAction,
        cookies: jar,
        formData: payload,
        followRedirects: false,
        headers: const {
          'Origin': baseUrl,
          'Referer': loginUrl,
        },
      );
      jar = jar2;

      // Pokud POST narazí na čerstvou Anubis výzvu, vyřešíme ji a zopakujeme formulář 1×
      if (postHtml.contains('anubis_challenge')) {
        final solved = await _solveAnubisIfPresent(postHtml, jar, loginUrl);
        if (solved != null) {
          jar = solved.$3;
          await storage.saveCsfdCookies(jar);
          final (reSt, reFormHtml, reJar, reFormUrl) =
              await _getWithAnubis(storage, loginUrl, jar);
          if (reSt < 400) {
            jar = reJar;
            final extracted = _extractLoginFormPayload(
                reFormHtml, reFormUrl, cleanUser, password);
            postAction = extracted.$1;
            payload = extracted.$2;
            (postStatus, postHtml, jar2, _, redirectLoc) = await _request(
              'POST',
              postAction,
              cookies: jar,
              formData: payload,
              followRedirects: false,
              headers: const {
                'Origin': baseUrl,
                'Referer': loginUrl,
              },
            );
            jar = jar2;
          }
        }
      }

      if (postStatus >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'login',
          postStatus,
          sw.elapsedMilliseconds,
          error: 'HTTP $postStatus',
        );
        throw Exception('Přihlášení na ČSFD selhalo (HTTP $postStatus).');
      }

      var logged = false;
      if (postStatus == 302 ||
          postStatus == 301 ||
          postStatus == 303) {
        final targetUrl = (redirectLoc != null && redirectLoc.isNotEmpty)
            ? Uri.parse(postAction).resolve(redirectLoc).toString()
            : '$baseUrl/';
        final redirectedBackToLogin =
            targetUrl.toLowerCase().contains('/prihlaseni');
        if (!redirectedBackToLogin) {
          final (_, verifyHtml, jar3, _) =
              await _getWithAnubis(storage, targetUrl, jar);
          jar = jar3;
          logged = _logoutMarkerRe.hasMatch(verifyHtml) ||
              !verifyHtml.toLowerCase().contains('name="username"');
        }
      } else if (postStatus == 200) {
        logged = _logoutMarkerRe.hasMatch(postHtml) &&
            !postHtml.toLowerCase().contains('name="username"');
        if (!logged) {
          final (_, homeHtml, jar3, _) =
              await _getWithAnubis(storage, '$baseUrl/', jar);
          jar = jar3;
          logged = _logoutMarkerRe.hasMatch(homeHtml);
        }
      }

      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'login',
        postStatus,
        sw.elapsedMilliseconds,
        error: logged ? null : 'Neplatné přihlašovací údaje',
      );

      if (!logged) {
        return false;
      }

      await storage.saveCsfdUsername(cleanUser);
      await storage.saveCsfdPassword(password);
      await _saveSharedCookies(storage, jar, saveAuth: true);
      return true;
    } catch (e) {
      sw.stop();
      if (e is! Exception || !e.toString().contains('ČSFD')) {
        LogService.instance.logApi(
          'CSFD',
          'login',
          null,
          sw.elapsedMilliseconds,
          error: e.toString(),
        );
      }
      rethrow;
    }
  }

  Future<void> logout(StorageService storage) async {
    await storage.saveCsfdAuthCookies(const {});
    await storage.saveCsfdPassword('');
  }

  Future<Map<String, String>> _ensureSessionCookies(
    StorageService storage, {
    bool forceRefresh = false,
  }) async {
    final existingAuth = storage.loadCsfdAuthCookies();
    final shared = _loadSharedCookies(storage);
    if (!forceRefresh && existingAuth.isNotEmpty) {
      return shared;
    }
    final user = storage.loadCsfdUsername();
    final pass = storage.loadCsfdPassword();
    if (user.isNotEmpty && pass.isNotEmpty) {
      final ok = await login(storage, user, pass);
      if (ok) return _loadSharedCookies(storage);
    }
    return shared;
  }

  static int? _parseUserStarsFromHtml(String html) {
    final blockM = _myRatingBlockRe.firstMatch(html);
    final scope = blockM?.group(0) ?? '';
    if (scope.isEmpty) return null;

    if (_odpadActiveRe.hasMatch(scope)) return 0;

    final m = _userStarsRe.firstMatch(scope);
    if (m != null) {
      final parsed = int.tryParse(m.group(1) ?? '');
      if (parsed != null && parsed >= 0 && parsed <= 5) return parsed;
    }

    final activeStars = _activeStarCountRe.allMatches(scope).length;
    if (activeStars >= 1 && activeStars <= 5) return activeStars;
    return null;
  }

  static int? _parseAveragePct(String html) {
    final m = _ratingAvgRe.firstMatch(html);
    if (m == null) return null;
    final pct = int.tryParse(m.group(1) ?? '');
    if (pct != null && pct >= 0 && pct <= 100) return pct;
    return null;
  }

  static String? _selectBestFilmUrl(
    String searchHtml, {
    required String titleCs,
    required String titleOrig,
    required String year,
    required String mediaType,
  }) {
    final targetCs = StreamParser.normalizeCompareTitle(titleCs);
    final targetOrig = StreamParser.normalizeCompareTitle(titleOrig);
    final wantSeries = mediaType == 'tv';

    String? bestUrl;
    int bestScore = -999;

    for (final artM in _searchArticleRe.allMatches(searchHtml)) {
      final block = artM.group(1) ?? '';
      final hrefM = _filmHrefRe.firstMatch(block);
      if (hrefM == null) continue;
      final relHref = HtmlUtils.unescape(hrefM.group(1) ?? '').trim();
      final linkText = HtmlUtils.stripHtml(hrefM.group(2) ?? '');
      if (relHref.isEmpty || linkText.isEmpty) continue;

      final blockPlain = HtmlUtils.stripHtml(block).toLowerCase();
      final isSeries =
          blockPlain.contains('(seriál)') || blockPlain.contains('seriál');
      final itemNorm = StreamParser.normalizeCompareTitle(linkText);

      int score = 0;
      if (itemNorm == targetCs && targetCs.isNotEmpty) score += 50;
      if (itemNorm == targetOrig && targetOrig.isNotEmpty) score += 45;
      if (year.isNotEmpty &&
          _yearRe.allMatches(blockPlain).any((y) => y.group(1) == year)) {
        score += 30;
      }
      if (isSeries == wantSeries) {
        score += 20;
      } else {
        score -= 25;
      }

      if (score > bestScore) {
        bestScore = score;
        bestUrl = Uri.parse('$baseUrl/').resolve(relHref).toString();
      }
    }

    if (bestUrl == null) {
      final fallbackM = _filmHrefRe.firstMatch(searchHtml);
      if (fallbackM != null) {
        bestUrl = Uri.parse('$baseUrl/')
            .resolve(HtmlUtils.unescape(fallbackM.group(1)!))
            .toString();
      }
    }
    return bestUrl;
  }

  /// Okamžitý synchronní pohled do lokální 7denní cache pro 0ms zobrazení v detailu.
  CsfdTitleInfo? getCachedTitle(
    StorageService storage, {
    required String mediaType,
    required int tmdbId,
  }) {
    if (tmdbId <= 0) return null;
    final cacheKey = '$mediaType:$tmdbId';
    final cache = storage.loadCsfdMatchCache();
    final raw = cache[cacheKey];
    if (raw is! Map<String, dynamic>) return null;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final cached = CsfdTitleInfo.fromJson(raw);
    if (cached.expiresAtSec > nowSec && cached.csfdUrl.isNotEmpty) {
      return cached;
    }
    return null;
  }

  /// Veřejné vyhledání titulu a načtení hodnocení ČSFD (%) bez nutnosti přihlášení
  /// (pokud je uživatel přihlášen, načte i jeho uživatelské hvězdičky).
  Future<CsfdTitleInfo?> lookupTitle(
    StorageService storage, {
    required String titleCs,
    String titleOrig = '',
    String year = '',
    required String mediaType,
    required int tmdbId,
    bool forceRefresh = false,
  }) {
    final cacheKey = '$mediaType:$tmdbId';
    if (!forceRefresh) {
      final cached = getCachedTitle(
        storage,
        mediaType: mediaType,
        tmdbId: tmdbId,
      );
      if (cached != null) return Future.value(cached);
    }

    final existing = _inFlightLookups[cacheKey];
    if (existing != null) return existing;

    final future = _lookupTitleInternal(
      storage,
      titleCs: titleCs,
      titleOrig: titleOrig,
      year: year,
      mediaType: mediaType,
      tmdbId: tmdbId,
    ).whenComplete(() => _inFlightLookups.remove(cacheKey));

    _inFlightLookups[cacheKey] = future;
    return future;
  }

  Future<CsfdTitleInfo?> _lookupTitleInternal(
    StorageService storage, {
    required String titleCs,
    required String titleOrig,
    required String year,
    required String mediaType,
    required int tmdbId,
  }) async {
    final cacheKey = '$mediaType:$tmdbId';
    final query = titleCs.trim().isNotEmpty ? titleCs.trim() : titleOrig.trim();
    if (query.isEmpty) return null;

    final sw = Stopwatch()..start();
    try {
      final cookies = await _ensureSessionCookies(storage);
      final searchUri = '$baseUrl/hledat/?q=${Uri.encodeQueryComponent(query)}';
      final (st, searchHtml, jar1, finalSearchUrl) =
          await _getWithAnubis(storage, searchUri, cookies);
      if (st >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'search',
          st,
          sw.elapsedMilliseconds,
        );
        return null;
      }

      String? filmUrl;
      if (finalSearchUrl.contains('/film/')) {
        filmUrl = finalSearchUrl;
      } else {
        filmUrl = _selectBestFilmUrl(
          searchHtml,
          titleCs: titleCs,
          titleOrig: titleOrig,
          year: year,
          mediaType: mediaType,
        );
      }
      if (filmUrl == null || filmUrl.isEmpty) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'search',
          st,
          sw.elapsedMilliseconds,
        );
        return null;
      }

      final (detSt, filmHtml, jar2, resolvedFilmUrl) =
          await _getWithAnubis(storage, filmUrl, jar1);
      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'search',
        detSt,
        sw.elapsedMilliseconds,
      );
      if (detSt >= 400) return null;
      if (jar2.isNotEmpty) {
        await _saveSharedCookies(storage, jar2);
      }

      final ratingPct = _parseAveragePct(filmHtml);
      final userStars = _parseUserStarsFromHtml(filmHtml);
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final info = CsfdTitleInfo(
        csfdUrl: resolvedFilmUrl,
        ratingPct: ratingPct,
        userStars: userStars,
        expiresAtSec: nowSec + _cacheTtlSec,
      );
      final cache = storage.loadCsfdMatchCache();
      cache[cacheKey] = info.toJson();
      await storage.saveCsfdMatchCache(cache);
      return info;
    } catch (e) {
      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'search',
        null,
        sw.elapsedMilliseconds,
        error: e.toString(),
      );
      return null;
    }
  }

  /// Tiché přednačtení veřejných ČSFD % na pozadí (max. 2 paralelní dotazy, 7denní cache).
  Future<void> prefetchCsfdRatings(
    StorageService storage,
    List<MediaItem> items, {
    int maxItems = 12,
  }) async {
    if (!storage.loadShowCsfdRating() || items.isEmpty) return;

    final pending = <MediaItem>[];
    final seenKeys = <String>{};
    for (final it in items) {
      if (it.id <= 0) continue;
      if (!seenKeys.add(it.uniqueKey)) continue;
      final cached = getCachedTitle(
        storage,
        mediaType: it.mediaType,
        tmdbId: it.id,
      );
      if (cached != null) continue;
      pending.add(it);
      if (pending.length >= maxItems) break;
    }
    if (pending.isEmpty) return;

    int nextIdx = 0;
    const int maxConcurrency = 2;

    Future<void> worker() async {
      while (nextIdx < pending.length) {
        final idx = nextIdx++;
        final item = pending[idx];
        try {
          await lookupTitle(
            storage,
            titleCs: item.title,
            titleOrig: item.originalTitle,
            year: item.year,
            mediaType: item.mediaType,
            tmdbId: item.id,
          );
        } catch (_) {}
      }
    }

    final workerCount = pending.length < maxConcurrency ? pending.length : maxConcurrency;
    await Future.wait(List.generate(workerCount, (_) => worker()));
  }

  /// Odešle hodnocení na ČSFD (`0` = Odpad!, `1`..`5` = hvězdičky, `-1` = smazat).
  Future<CsfdTitleInfo> rateTitle(
    StorageService storage,
    String csfdUrl,
    int stars, {
    String? cacheKey,
  }) async {
    if (!isLoggedIn(storage)) {
      throw Exception('Pro hodnocení se nejprve přihlaste na ČSFD.cz.');
    }

    final sw = Stopwatch()..start();
    try {
      var cookies = await _ensureSessionCookies(storage);
      var (st, filmHtml, jar1, resolvedUrl) =
          await _getWithAnubis(storage, csfdUrl, cookies);
      if (st >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'rate',
          st,
          sw.elapsedMilliseconds,
          error: 'HTTP $st',
        );
        throw Exception('Nepodařilo se načíst stránku filmu na ČSFD (HTTP $st).');
      }
      cookies = jar1;

      if (!_logoutMarkerRe.hasMatch(filmHtml)) {
        cookies = await _ensureSessionCookies(storage, forceRefresh: true);
        if (!isLoggedIn(storage)) {
          throw Exception('Relace ČSFD vypršela, přihlaste se prosím znovu.');
        }
        (st, filmHtml, jar1, resolvedUrl) =
            await _getWithAnubis(storage, csfdUrl, cookies);
        cookies = jar1;
      }

      String postUrl = resolvedUrl;
      final payload = <String, dynamic>{};

      for (final fm in _formRe.allMatches(filmHtml)) {
        final attrs = fm.group(1) ?? '';
        final inner = fm.group(2) ?? '';
        if (!inner.toLowerCase().contains('rating') &&
            !attrs.toLowerCase().contains('rating')) {
          continue;
        }
        final actM = _attrActionRe.firstMatch(attrs);
        if (actM != null) {
          final rawAct = HtmlUtils.unescape(actM.group(1) ?? '').trim();
          if (rawAct.isNotEmpty) {
            postUrl = Uri.parse(resolvedUrl).resolve(rawAct).toString();
          }
        }
        for (final inp in _inputRe.allMatches(inner)) {
          final iAttrs = inp.group(1) ?? '';
          final nM = _attrNameRe.firstMatch(iAttrs);
          if (nM == null) continue;
          final name = HtmlUtils.unescape(nM.group(1)!);
          final type = (_attrTypeRe.firstMatch(iAttrs)?.group(1) ?? '')
              .toLowerCase()
              .trim();
          final val =
              HtmlUtils.unescape(_attrValueRe.firstMatch(iAttrs)?.group(1) ?? '');
          if (type == 'hidden') payload[name] = val;
        }
        break;
      }

      int postSt;
      String postHtml;
      Map<String, String> jarAfter;

      if (payload.isNotEmpty) {
        if (stars < 0) {
          payload['delete'] = '1';
        } else {
          payload['rating'] = stars.clamp(0, 5).toString();
        }
        (postSt, postHtml, jarAfter, _, _) = await _request(
          'POST',
          postUrl,
          cookies: cookies,
          formData: payload,
          headers: {
            'Origin': baseUrl,
            'Referer': resolvedUrl,
            'X-Requested-With': 'XMLHttpRequest',
          },
        );
      } else {
        final hrefM = _ratingHrefRe.firstMatch(filmHtml);
        final baseRateUrl = hrefM != null
            ? Uri.parse(resolvedUrl)
                .resolve(HtmlUtils.unescape(hrefM.group(1)!))
                .toString()
            : '$resolvedUrl?do=rating';
        final targetUri = Uri.parse(baseRateUrl).replace(
          queryParameters: {
            ...Uri.parse(baseRateUrl).queryParameters,
            if (stars < 0)
              'delete': '1'
            else
              'rating': stars.clamp(0, 5).toString(),
          },
        ).toString();

        (postSt, postHtml, jarAfter, _, _) = await _request(
          'POST',
          targetUri,
          cookies: cookies,
          headers: {
            'Origin': baseUrl,
            'Referer': resolvedUrl,
            'X-Requested-With': 'XMLHttpRequest',
          },
        );
      }

      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'rate',
        postSt,
        sw.elapsedMilliseconds,
        error: postSt >= 400 ? 'HTTP $postSt' : null,
      );

      if (postSt >= 400) {
        throw Exception('Odeslání hodnocení na ČSFD selhalo (HTTP $postSt).');
      }
      if (jarAfter.isNotEmpty) {
        await _saveSharedCookies(storage, jarAfter, saveAuth: true);
      }

      final avgPct = _parseAveragePct(postHtml) ?? _parseAveragePct(filmHtml);
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final updated = CsfdTitleInfo(
        csfdUrl: resolvedUrl,
        ratingPct: avgPct,
        userStars: stars < 0 ? null : stars.clamp(0, 5),
        expiresAtSec: nowSec + _cacheTtlSec,
      );

      if (cacheKey != null && cacheKey.isNotEmpty) {
        final cache = storage.loadCsfdMatchCache();
        cache[cacheKey] = updated.toJson();
        await storage.saveCsfdMatchCache(cache);
      }
      return updated;
    } catch (e) {
      sw.stop();
      if (e is! Exception || !e.toString().contains('ČSFD')) {
        LogService.instance.logApi(
          'CSFD',
          'rate',
          null,
          sw.elapsedMilliseconds,
          error: e.toString(),
        );
      }
      rethrow;
    }
  }
}