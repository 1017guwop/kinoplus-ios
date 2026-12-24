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
  final bool fetchedWithAuth;

  const CsfdTitleInfo({
    required this.csfdUrl,
    this.ratingPct,
    this.userStars,
    this.expiresAtSec = 0,
    this.fetchedWithAuth = false,
  });

  CsfdTitleInfo copyWith({
    String? csfdUrl,
    int? ratingPct,
    int? userStars,
    bool clearUserStars = false,
    int? expiresAtSec,
    bool? fetchedWithAuth,
  }) {
    return CsfdTitleInfo(
      csfdUrl: csfdUrl ?? this.csfdUrl,
      ratingPct: ratingPct ?? this.ratingPct,
      userStars: clearUserStars ? null : (userStars ?? this.userStars),
      expiresAtSec: expiresAtSec ?? this.expiresAtSec,
      fetchedWithAuth: fetchedWithAuth ?? this.fetchedWithAuth,
    );
  }

  Map<String, dynamic> toJson() => {
        'csfd_url': csfdUrl,
        if (ratingPct != null) 'rating_pct': ratingPct,
        if (userStars != null) 'user_stars': userStars,
        'expires_at': expiresAtSec,
        'fetched_with_auth': fetchedWithAuth,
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
        fetchedWithAuth: json['fetched_with_auth'] == true,
      );
}

class _ParsedForm {
  final String actionUrl;
  final Map<String, String> hiddenFields;
  final List<String> hiddenNames;
  final String submitName;
  final String submitValue;
  final bool hasCsrfToken;
  final int csrfTokenLen;
  final String usernameFieldName;
  final String passwordFieldName;
  final String? permanentFieldName;
  final String permanentValue;

  const _ParsedForm({
    required this.actionUrl,
    required this.hiddenFields,
    required this.hiddenNames,
    required this.submitName,
    required this.submitValue,
    required this.hasCsrfToken,
    required this.csrfTokenLen,
    this.usernameFieldName = 'username',
    this.passwordFieldName = 'password',
    this.permanentFieldName,
    this.permanentValue = 'on',
  });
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
    r'''<script[^>]+id=["']?anubis_challenge["']?[^>]*>(.*?)</script>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _logoutHrefRe = RegExp(
    r'''href\s*=\s*["']?[^"'>\s]*(?:odhlaseni|odhl[aá]sit|logout|do=logout)[^"'>\s]*''',
    caseSensitive: false,
  );
  static final RegExp _logoutTextRe = RegExp(
    r'''<a\b[^>]*>(?:\s*<[^>]+>\s*)*odhl[aá]sit(?:\s+se)?(?:\s*<[^>]+>\s*)*</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _headerBlockRe = RegExp(
    r'<header\b[^>]*>(.*?)</header>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _userProfileAnchorRe = RegExp(
    r'''<a\b[^>]*href\s*=\s*["'][^"']*/uzivatel/\d+[^"']*["'][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _userMenuClassRe = RegExp(
    r'''class\s*=\s*["'][^"']*(?:user-link|menu-user|profile-link|logged-in)[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _formRe = RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _inputTagRe = RegExp(
    r'<input\b([^>]*?)/?>',
    caseSensitive: false,
  );
  static final RegExp _buttonTagRe = RegExp(
    r'<button\b([^>]*)>(.*?)</button>',
    caseSensitive: false,
    dotAll: true,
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
  static final RegExp _myRatingStartRe = RegExp(
    r'''<(?:div|section|form|aside)\b[^>]*(?:id|class)\s*=\s*["'][^"']*(?:my-rating|frm-rating|rating-form|user-rating|film-user-rating)[^"']*["'][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _dataRatingRe = RegExp(
    r'''data-(?:my-|user-)?rating\s*=\s*["']?(\d)(?:["'\s>]|$)''',
    caseSensitive: false,
  );
  static final RegExp _starsClassRe = RegExp(
    r'''class\s*=\s*["'][^"']*\bstars?-(\d)\b[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _activeStarCountRe = RegExp(
    r'''<(?:span|a|i|svg|li)\b[^>]*class\s*=\s*["'][^"']*\bstar\b[^"']*\bactive\b[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _checkedRatingRadioRe = RegExp(
    r'''<input\b(?=[^>]*name\s*=\s*["']?rating["']?)(?=[^>]*\bchecked\b)[^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _odpadActiveRe = RegExp(
    r'''class\s*=\s*["'][^"']*(?:trash|odpad)[^"']*\bactive\b[^"']*["']|class\s*=\s*["'][^"']*\bactive\b[^"']*(?:trash|odpad)[^"']*["']''',
    caseSensitive: false,
  );
  static final RegExp _ratingHrefRe = RegExp(
    r'''href\s*=\s*["']([^"']*do=rating[^"']*|[^"']*hodnoceni[^"']*)["']''',
    caseSensitive: false,
  );
  static final RegExp _errorBlockRe = RegExp(
    r'''<(?:div|p|li|ul)\b[^>]*class\s*=\s*["'][^"']*(?:flash|error|alert|message|notice)[^"']*["'][^>]*>(.*?)</(?:div|p|li|ul)>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _scriptStyleRe = RegExp(
    r'<(script|style)[^>]*>.*?</\1>',
    caseSensitive: false,
    dotAll: true,
  );

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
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

  static const Set<String> _cookieAttrNames = {
    'path',
    'domain',
    'expires',
    'max-age',
    'secure',
    'httponly',
    'samesite',
    'priority',
    'partitioned',
  };

  /// Extrahuje hodnotu HTML atributu v dvojitých, jednoduchých i bez uvozovek.
  static String? _getAttr(String attrs, String attrName) {
    final re = RegExp(
      '''(?:^|\\s)$attrName\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))''',
      caseSensitive: false,
    );
    final m = re.firstMatch(attrs);
    if (m == null) return null;
    final raw = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
    return HtmlUtils.unescape(raw).trim();
  }

  static bool _isCsrfFieldName(String name) {
    final low = name.toLowerCase();
    return low == '_token_' || low.contains('csrf') || low.contains('token');
  }

  static String _cleanLocationForLog(String? loc) {
    if (loc == null || loc.isEmpty) return 'none';
    final uri = Uri.tryParse(loc);
    if (uri == null) return loc;
    if (uri.queryParameters.isEmpty) return loc;
    final safeKeys = uri.queryParameters.keys.join(',');
    return '${uri.scheme.isNotEmpty ? '${uri.scheme}://${uri.host}' : ''}${uri.path}?keys=[$safeKeys]';
  }

  static String _extractErrorSnippet(String html) {
    final msgs = <String>[];
    for (final m in _errorBlockRe.allMatches(html)) {
      final clean = HtmlUtils.stripHtml(m.group(1) ?? '');
      if (clean.length >= 3 && clean.length <= 220) {
        msgs.add(clean);
      }
      if (msgs.length >= 3) break;
    }
    if (msgs.isNotEmpty) {
      final joined = msgs.join(' | ');
      return joined.length > 350 ? joined.substring(0, 350) : joined;
    }
    final stripped = HtmlUtils.stripHtml(html.replaceAll(_scriptStyleRe, ' '));
    return stripped.length > 350 ? stripped.substring(0, 350) : stripped;
  }

  static String _formatCookieNames(Map<String, String> jar) {
    if (jar.isEmpty) return '[]';
    final names = jar.keys.toList()..sort();
    return '[${names.join(', ')}]';
  }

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

  /// Bezpečné sloučení jedné i více `Set-Cookie` hlaviček (oddělení od path/expires/HttpOnly/SameSite).
  void _mergeCookies(List<String>? setCookies, Map<String, String> jar) {
    if (setCookies == null) return;
    for (final headerLine in setCookies) {
      final segments = headerLine.split(';');
      if (segments.isEmpty) continue;
      final pair = segments.first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      final val = pair.substring(eq + 1).trim();
      if (name.isEmpty || _cookieAttrNames.contains(name.toLowerCase())) {
        continue;
      }
      if (val.isEmpty || val.toLowerCase() == 'deleted') {
        jar.remove(name);
      } else {
        jar[name] = val;
      }
    }
  }

  Future<
      ({
        int status,
        String html,
        Map<String, String> jar,
        String finalUrl,
        String? location,
        List<String> sentCookieNames,
      })> _request(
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
    var lastSentCookieNames = <String>[];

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
        'Accept-Language': 'cs-CZ,cs;q=0.9',
        'Referer': '$baseUrl/',
        ...?headers,
      };
      if (jar.isNotEmpty) {
        lastSentCookieNames = jar.keys.toList()..sort();
        reqHeaders['Cookie'] =
            jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
      } else {
        lastSentCookieNames = const [];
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
      return (
        status: status,
        html: html,
        jar: jar,
        finalUrl: curUrl,
        location: loc,
        sentCookieNames: lastSentCookieNames,
      );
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

  Future<
      ({
        bool solved,
        int status,
        String html,
        Map<String, String> jar,
        String finalUrl,
      })?> _solveAnubisIfPresent(
    String html,
    Map<String, String> cookies,
    String targetUrl,
  ) async {
    if (!html.contains('anubis_challenge')) return null;
    final m = _anubisScriptRe.firstMatch(html);
    if (m == null) {
      LogService.instance.log(
        'CSFD',
        'Anubis detekován, ale skript anubis_challenge nebyl nalezen @ $targetUrl',
      );
      return null;
    }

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

      final clampedDiff = difficulty.clamp(1, 8);
      final targetUri = Uri.parse(targetUrl);
      final passEndpoint =
          '${targetUri.scheme}://${targetUri.host}/.within.website/x/cmd/anubis/api/pass-challenge';

      final (digest, nonce, elapsedMs) =
          await _solvePowInIsolate(randomData, clampedDiff);

      final query = Uri(queryParameters: {
        'id': challengeId,
        'response': digest,
        'nonce': nonce.toString(),
        'redir': targetUrl,
        'elapsedTime': elapsedMs.toString(),
      }).query;

      var res = await _request(
        'GET',
        '$passEndpoint?$query',
        cookies: cookies,
        headers: {'Referer': targetUrl},
      );
      var jar = res.jar;

      if (res.html.isEmpty ||
          res.html.contains('anubis_challenge') ||
          res.status >= 400) {
        res = await _request(
          'GET',
          targetUrl,
          cookies: jar,
          headers: {'Referer': targetUrl},
        );
        jar = res.jar;
      }

      final passed = res.status < 400 && !res.html.contains('anubis_challenge');
      LogService.instance.log(
        'CSFD',
        'Anubis challenge: diff=$clampedDiff, elapsed=${elapsedMs}ms, passed=$passed, '
            'status=${res.status}, cookies=${_formatCookieNames(jar)}',
      );
      return (
        solved: passed,
        status: res.status,
        html: res.html,
        jar: jar,
        finalUrl: res.finalUrl,
      );
    } catch (e) {
      LogService.instance.log('CSFD', 'Anubis chyba při řešení: $e');
      return null;
    }
  }

  Future<(int, String, Map<String, String>, String, bool)> _getWithAnubis(
    StorageService storage,
    String url,
    Map<String, String> cookies, {
    String? referer,
  }) async {
    var res = await _request(
      'GET',
      url,
      cookies: cookies,
      headers: {
        if (referer != null && referer.isNotEmpty) 'Referer': referer,
      },
    );
    var status = res.status;
    var html = res.html;
    var jar = res.jar;
    var finalUrl = res.finalUrl;
    var anubisTriggered = false;

    if (html.contains('anubis_challenge')) {
      anubisTriggered = true;
      final solved = await _solveAnubisIfPresent(html, jar, finalUrl);
      if (solved != null) {
        status = solved.status;
        html = solved.html;
        jar = solved.jar;
        finalUrl = solved.finalUrl;
      }
    }

    if (jar.isNotEmpty) {
      await _saveSharedCookies(storage, jar);
    }
    return (status, html, jar, finalUrl, anubisTriggered);
  }

  /// Dynamicky vyparsuje Nette formulář včetně action URL, všech hidden polí (`_token_`, `_do`),
  /// názvů vstupů a přesného `name` submit tlačítka.
  _ParsedForm _parseForm(
    String html,
    String pageUrl, {
    required bool isLoginForm,
  }) {
    RegExpMatch? chosenForm;
    for (final fm in _formRe.allMatches(html)) {
      final attrs = fm.group(1) ?? '';
      final inner = fm.group(2) ?? '';
      final attrsLow = attrs.toLowerCase();
      final innerLow = inner.toLowerCase();

      if (isLoginForm) {
        if (attrsLow.contains('frm-loginform') ||
            innerLow.contains('loginform-submit') ||
            (innerLow.contains('password') &&
                (innerLow.contains('username') || innerLow.contains('email')))) {
          chosenForm = fm;
          break;
        }
        if (chosenForm == null && innerLow.contains('password')) {
          chosenForm = fm;
        }
      } else {
        if (attrsLow.contains('rating') ||
            innerLow.contains('ratingform') ||
            innerLow.contains('name="rating"') ||
            innerLow.contains("name='rating'") ||
            innerLow.contains('name=rating')) {
          chosenForm = fm;
          break;
        }
      }
    }

    String actionUrl = pageUrl;
    final hiddenFields = <String, String>{};
    final hiddenNames = <String>[];
    String submitName = '';
    String submitValue = '';
    bool hasCsrfToken = false;
    int csrfTokenLen = 0;
    String usernameField = 'username';
    String passwordField = 'password';
    String? permanentField;
    String permanentValue = 'on';

    if (chosenForm != null) {
      final attrs = chosenForm.group(1) ?? '';
      final inner = chosenForm.group(2) ?? '';

      final rawAct = _getAttr(attrs, 'action');
      if (rawAct != null && rawAct.isNotEmpty) {
        actionUrl = Uri.parse(pageUrl).resolve(rawAct).toString();
      }

      for (final inp in _inputTagRe.allMatches(inner)) {
        final iAttrs = inp.group(1) ?? '';
        final name = _getAttr(iAttrs, 'name');
        if (name == null || name.isEmpty) continue;
        final type = (_getAttr(iAttrs, 'type') ?? 'text').toLowerCase().trim();
        final val = _getAttr(iAttrs, 'value') ?? '';
        final nameLow = name.toLowerCase();

        if (type == 'hidden') {
          hiddenFields[name] = val;
          if (!hiddenNames.contains(name)) hiddenNames.add(name);
          if (_isCsrfFieldName(name)) {
            hasCsrfToken = val.isNotEmpty;
            csrfTokenLen = val.length;
          }
        } else if (type == 'submit') {
          if (submitName.isEmpty) {
            submitName = name;
            submitValue = val.isNotEmpty ? val : 'Přihlásit';
          }
        } else if (isLoginForm) {
          if (type == 'password') {
            passwordField = name;
          } else if (type == 'checkbox' &&
              (nameLow.contains('permanent') || nameLow.contains('remember'))) {
            permanentField = name;
            permanentValue = val.isNotEmpty ? val : 'on';
          } else if ((type == 'text' || type == 'email') &&
              (nameLow.contains('user') ||
                  nameLow.contains('email') ||
                  nameLow.contains('login'))) {
            usernameField = name;
          }
        }
      }

      if (submitName.isEmpty) {
        for (final bm in _buttonTagRe.allMatches(inner)) {
          final bAttrs = bm.group(1) ?? '';
          final bType = (_getAttr(bAttrs, 'type') ?? 'submit').toLowerCase();
          if (bType != 'submit') continue;
          final bName = _getAttr(bAttrs, 'name');
          if (bName != null && bName.isNotEmpty) {
            submitName = bName;
            submitValue =
                _getAttr(bAttrs, 'value') ?? HtmlUtils.stripHtml(bm.group(2));
            break;
          }
        }
      }
    }

    return _ParsedForm(
      actionUrl: actionUrl,
      hiddenFields: hiddenFields,
      hiddenNames: hiddenNames,
      submitName: submitName,
      submitValue: submitValue,
      hasCsrfToken: hasCsrfToken,
      csrfTokenLen: csrfTokenLen,
      usernameFieldName: usernameField,
      passwordFieldName: passwordField,
      permanentFieldName: permanentField,
      permanentValue: permanentValue,
    );
  }

  /// Striktní kontrola skutečného přihlášení podle hlavičky / odkazu na odhlášení / profilu.
  bool _isHtmlLoggedIn(String html) {
    if (html.isEmpty || html.contains('anubis_challenge')) return false;
    final headerMatch = _headerBlockRe.firstMatch(html);
    final headerHtml = headerMatch?.group(1) ?? html;

    if (_logoutHrefRe.hasMatch(html) || _logoutTextRe.hasMatch(html)) {
      return true;
    }
    if (_userProfileAnchorRe.hasMatch(headerHtml) &&
        !headerHtml.toLowerCase().contains('prihlaseni')) {
      return true;
    }
    if (_userMenuClassRe.hasMatch(headerHtml) &&
        !html.toLowerCase().contains('type="password"') &&
        !html.toLowerCase().contains("type='password'")) {
      return true;
    }
    return false;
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
      LogService.instance.log(
        'CSFD',
        'LOGIN start: GET $loginUrl | výchozí cookies=${_formatCookieNames(jar)}',
      );

      var (st1, formHtml, jar1, formPageUrl, anubisHit) =
          await _getWithAnubis(storage, loginUrl, jar);
      jar = jar1;

      LogService.instance.log(
        'CSFD',
        'LOGIN GET hotov: HTTP $st1 | finalUrl=$formPageUrl | anubisTriggered=$anubisHit | '
            'cookies=${_formatCookieNames(jar)}',
      );

      if (st1 >= 400) {
        final snippet = _extractErrorSnippet(formHtml);
        LogService.instance.log(
          'CSFD',
          'LOGIN GET chyba HTTP $st1 | snippet="$snippet"',
        );
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'login',
          st1,
          sw.elapsedMilliseconds,
          error: 'GET formuláře selhal (HTTP $st1)',
        );
        throw Exception('ČSFD přihlášení není dostupné (HTTP $st1).');
      }

      var form = _parseForm(formHtml, formPageUrl, isLoginForm: true);
      Map<String, dynamic> buildPayload(_ParsedForm f) {
        final p = <String, dynamic>{...f.hiddenFields};
        p[f.usernameFieldName] = cleanUser;
        p[f.passwordFieldName] = password;
        if (f.permanentFieldName != null) {
          p[f.permanentFieldName!] = f.permanentValue;
        } else {
          p['permanent'] = 'on';
        }
        if (f.submitName.isNotEmpty) {
          p[f.submitName] = f.submitValue;
        }
        return p;
      }

      var payload = buildPayload(form);
      final originUrl = Uri.parse(formPageUrl).origin;

      LogService.instance.log(
        'CSFD',
        'LOGIN formulář: postAction=${form.actionUrl} | hidden=${form.hiddenNames} | '
            'submit="${form.submitName}" | csrfFound=${form.hasCsrfToken} (len=${form.csrfTokenLen}) | '
            'payloadKeys=${payload.keys.toList()}',
      );

      var postRes = await _request(
        'POST',
        form.actionUrl,
        cookies: jar,
        formData: payload,
        followRedirects: false,
        headers: {
          'Origin': originUrl,
          'Referer': formPageUrl,
        },
      );
      jar = postRes.jar;

      LogService.instance.log(
        'CSFD',
        'LOGIN POST odpověď: HTTP ${postRes.status} | Location=${_cleanLocationForLog(postRes.location)} | '
            'sentCookies=${postRes.sentCookieNames} | jarAfter=${_formatCookieNames(jar)}',
      );

      if (postRes.html.contains('anubis_challenge')) {
        LogService.instance.log(
          'CSFD',
          'LOGIN POST narazil na Anubis výzvu – opakuji PoW a formulář',
        );
        final solved =
            await _solveAnubisIfPresent(postRes.html, jar, formPageUrl);
        if (solved != null) {
          jar = solved.jar;
          await storage.saveCsfdCookies(jar);
          final reGet = await _getWithAnubis(storage, loginUrl, jar);
          if (reGet.$1 < 400) {
            formPageUrl = reGet.$4;
            jar = reGet.$3;
            form = _parseForm(reGet.$2, formPageUrl, isLoginForm: true);
            payload = buildPayload(form);
            LogService.instance.log(
              'CSFD',
              'LOGIN retry formulář: postAction=${form.actionUrl} | hidden=${form.hiddenNames} | '
                  'submit="${form.submitName}" | csrfFound=${form.hasCsrfToken} (len=${form.csrfTokenLen}) | '
                  'payloadKeys=${payload.keys.toList()}',
            );
            postRes = await _request(
              'POST',
              form.actionUrl,
              cookies: jar,
              formData: payload,
              followRedirects: false,
              headers: {
                'Origin': Uri.parse(formPageUrl).origin,
                'Referer': formPageUrl,
              },
            );
            jar = postRes.jar;
            LogService.instance.log(
              'CSFD',
              'LOGIN retry POST odpověď: HTTP ${postRes.status} | Location=${_cleanLocationForLog(postRes.location)} | '
                  'sentCookies=${postRes.sentCookieNames} | jarAfter=${_formatCookieNames(jar)}',
            );
          }
        }
      }

      if (postRes.status >= 400) {
        final snippet = _extractErrorSnippet(postRes.html);
        LogService.instance.log(
          'CSFD',
          'LOGIN POST selhalo: HTTP ${postRes.status} | snippet="$snippet"',
        );
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'login',
          postRes.status,
          sw.elapsedMilliseconds,
          error: 'HTTP ${postRes.status}',
        );
        throw Exception('Přihlášení na ČSFD selhalo (HTTP ${postRes.status}).');
      }

      var logged = false;
      String verifyHtml = postRes.html;

      if (postRes.status == 302 ||
          postRes.status == 301 ||
          postRes.status == 303) {
        final targetUrl =
            (postRes.location != null && postRes.location!.isNotEmpty)
                ? Uri.parse(form.actionUrl).resolve(postRes.location!).toString()
                : '$baseUrl/';
        LogService.instance.log(
          'CSFD',
          'LOGIN ověřovací GET po ${postRes.status}: targetUrl=$targetUrl',
        );
        final (vSt, vHtml, vJar, vFinalUrl, vAnubis) = await _getWithAnubis(
          storage,
          targetUrl,
          jar,
          referer: formPageUrl,
        );
        jar = vJar;
        verifyHtml = vHtml;
        logged = _isHtmlLoggedIn(verifyHtml);
        LogService.instance.log(
          'CSFD',
          'LOGIN verify výsledek: HTTP $vSt | finalUrl=$vFinalUrl | anubis=$vAnubis | '
              'logged=$logged | cookies=${_formatCookieNames(jar)}',
        );
      } else if (postRes.status == 200) {
        logged = _isHtmlLoggedIn(postRes.html);
        if (!logged) {
          final (hSt, hHtml, hJar, hFinalUrl, hAnubis) = await _getWithAnubis(
            storage,
            '$baseUrl/',
            jar,
            referer: formPageUrl,
          );
          jar = hJar;
          logged = _isHtmlLoggedIn(hHtml);
          if (!logged) verifyHtml = postRes.html;
          LogService.instance.log(
            'CSFD',
            'LOGIN home verify po 200: HTTP $hSt | finalUrl=$hFinalUrl | anubis=$hAnubis | logged=$logged',
          );
        }
      }

      if (!logged) {
        final snippet = _extractErrorSnippet(verifyHtml);
        LogService.instance.log(
          'CSFD',
          'LOGIN neúspěšné (uživatel není přihlášen) | snippet="$snippet"',
        );
      }

      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'login',
        postRes.status,
        sw.elapsedMilliseconds,
        error: logged ? null : 'Nepodařilo se potvrdit přihlášení',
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
    LogService.instance.log('CSFD', 'LOGOUT: lokální session ČSFD smazána');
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

  /// Vyřízne oblast uživatelského hodnocení bez předčasného ukončení u vnořených `<div>`.
  static String _extractRatingScope(String html) {
    final m = _myRatingStartRe.firstMatch(html);
    if (m == null) return '';
    final start = m.start;
    final end = (start + 4500).clamp(0, html.length);
    return html.substring(start, end);
  }

  static int? _parseUserStarsFromHtml(String html) {
    final scope = _extractRatingScope(html);
    if (scope.isEmpty) return null;

    if (_odpadActiveRe.hasMatch(scope)) return 0;

    final radioM = _checkedRatingRadioRe.firstMatch(scope);
    if (radioM != null) {
      final val = int.tryParse(_getAttr(radioM.group(0)!, 'value') ?? '');
      if (val != null && val >= 0 && val <= 5) return val;
    }

    final dataM = _dataRatingRe.firstMatch(scope);
    if (dataM != null) {
      final parsed = int.tryParse(dataM.group(1) ?? '');
      if (parsed != null && parsed >= 0 && parsed <= 5) return parsed;
    }

    final clsM = _starsClassRe.firstMatch(scope);
    if (clsM != null) {
      final parsed = int.tryParse(clsM.group(1) ?? '');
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
    bool requireAuth = false,
  }) {
    if (tmdbId <= 0) return null;
    final cacheKey = '$mediaType:$tmdbId';
    final cache = storage.loadCsfdMatchCache();
    final raw = cache[cacheKey];
    if (raw is! Map<String, dynamic>) return null;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final cached = CsfdTitleInfo.fromJson(raw);
    if (cached.expiresAtSec <= nowSec || cached.csfdUrl.isEmpty) return null;
    if (requireAuth && !cached.fetchedWithAuth) return null;
    return cached;
  }

  /// Veřejné vyhledání titulu a načtení hodnocení ČSFD (%) bez nutnosti přihlášení.
  /// Pokud je uživatel přihlášen, načte i jeho uživatelské hvězdičky a uloží `fetchedWithAuth: true`.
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
    final wantAuth = isLoggedIn(storage);

    if (!forceRefresh) {
      final cached = getCachedTitle(
        storage,
        mediaType: mediaType,
        tmdbId: tmdbId,
        requireAuth: wantAuth,
      );
      if (cached != null) return Future.value(cached);
    }

    final existing = _inFlightLookups[cacheKey];
    if (existing != null) return existing;

    final cachedFallbackUrl = (!forceRefresh && wantAuth)
        ? getCachedTitle(
            storage,
            mediaType: mediaType,
            tmdbId: tmdbId,
            requireAuth: false,
          )?.csfdUrl
        : null;

    final future = _lookupTitleInternal(
      storage,
      titleCs: titleCs,
      titleOrig: titleOrig,
      year: year,
      mediaType: mediaType,
      tmdbId: tmdbId,
      knownFilmUrl: cachedFallbackUrl,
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
    String? knownFilmUrl,
  }) async {
    final cacheKey = '$mediaType:$tmdbId';
    final query = titleCs.trim().isNotEmpty ? titleCs.trim() : titleOrig.trim();
    if (query.isEmpty && (knownFilmUrl == null || knownFilmUrl.isEmpty)) {
      return null;
    }

    final sw = Stopwatch()..start();
    try {
      var cookies = await _ensureSessionCookies(storage);
      String? filmUrl =
          (knownFilmUrl != null && knownFilmUrl.isNotEmpty) ? knownFilmUrl : null;

      if (filmUrl == null) {
        final searchUri =
            '$baseUrl/hledat/?q=${Uri.encodeQueryComponent(query)}';
        final (st, searchHtml, jar1, finalSearchUrl, _) =
            await _getWithAnubis(storage, searchUri, cookies);
        cookies = jar1;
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
      }

      if (filmUrl == null || filmUrl.isEmpty) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'search',
          200,
          sw.elapsedMilliseconds,
          error: 'Titul nenalezen',
        );
        return null;
      }

      var (detSt, filmHtml, jar2, resolvedFilmUrl, detAnubis) =
          await _getWithAnubis(storage, filmUrl, cookies);
      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'search',
        detSt,
        sw.elapsedMilliseconds,
      );
      if (detSt >= 400) return null;

      final htmlLoggedIn = _isHtmlLoggedIn(filmHtml);
      if (jar2.isNotEmpty) {
        await _saveSharedCookies(storage, jar2);
      }

      final ratingPct = _parseAveragePct(filmHtml);
      final userStars = htmlLoggedIn ? _parseUserStarsFromHtml(filmHtml) : null;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final info = CsfdTitleInfo(
        csfdUrl: resolvedFilmUrl,
        ratingPct: ratingPct,
        userStars: userStars,
        expiresAtSec: nowSec + _cacheTtlSec,
        fetchedWithAuth: htmlLoggedIn,
      );

      LogService.instance.log(
        'CSFD',
        'DETAIL parsed: url=$resolvedFilmUrl | anubis=$detAnubis | loggedIn=$htmlLoggedIn | '
            'avg=${ratingPct ?? "null"}% | userStars=${userStars ?? "null"}',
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
        requireAuth: false,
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

    final workerCount =
        pending.length < maxConcurrency ? pending.length : maxConcurrency;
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
      var (st, filmHtml, jar1, resolvedUrl, anubisHit) =
          await _getWithAnubis(storage, csfdUrl, cookies);
      cookies = jar1;

      LogService.instance.log(
        'CSFD',
        'RATE GET: HTTP $st | url=$resolvedUrl | anubis=$anubisHit | '
            'loggedIn=${_isHtmlLoggedIn(filmHtml)} | cookies=${_formatCookieNames(cookies)}',
      );

      if (st >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'rate',
          st,
          sw.elapsedMilliseconds,
          error: 'GET stránky filmu selhal (HTTP $st)',
        );
        throw Exception('Nepodařilo se načíst stránku filmu na ČSFD (HTTP $st).');
      }

      if (!_isHtmlLoggedIn(filmHtml)) {
        LogService.instance.log(
          'CSFD',
          'RATE relace vypršela – spouštím automatické obnovení přihlášení',
        );
        cookies = await _ensureSessionCookies(storage, forceRefresh: true);
        if (!isLoggedIn(storage)) {
          throw Exception('Relace ČSFD vypršela, přihlaste se prosím znovu.');
        }
        (st, filmHtml, jar1, resolvedUrl, _) =
            await _getWithAnubis(storage, csfdUrl, cookies);
        cookies = jar1;
        if (!_isHtmlLoggedIn(filmHtml)) {
          throw Exception('Relace ČSFD vypršela, přihlaste se prosím znovu.');
        }
      }

      final ratingForm = _parseForm(filmHtml, resolvedUrl, isLoginForm: false);
      final originUrl = Uri.parse(resolvedUrl).origin;

      int postSt;
      String postHtml;
      Map<String, String> jarAfter;
      String? redirectLoc;
      List<String> sentCookies;
      String postTargetUrl;

      if (ratingForm.hiddenFields.isNotEmpty ||
          ratingForm.actionUrl != resolvedUrl) {
        final payload = <String, dynamic>{...ratingForm.hiddenFields};
        if (stars < 0) {
          payload['delete'] = '1';
        } else {
          payload['rating'] = stars.clamp(0, 5).toString();
        }
        if (ratingForm.submitName.isNotEmpty) {
          payload[ratingForm.submitName] = ratingForm.submitValue;
        }
        postTargetUrl = ratingForm.actionUrl;

        LogService.instance.log(
          'CSFD',
          'RATE POST form: action=$postTargetUrl | hidden=${ratingForm.hiddenNames} | '
              'submit="${ratingForm.submitName}" | csrfFound=${ratingForm.hasCsrfToken} (len=${ratingForm.csrfTokenLen}) | '
              'payloadKeys=${payload.keys.toList()} | stars=$stars',
        );

        final res = await _request(
          'POST',
          postTargetUrl,
          cookies: cookies,
          formData: payload,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': resolvedUrl,
            'X-Requested-With': 'XMLHttpRequest',
          },
        );
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      } else {
        final hrefM = _ratingHrefRe.firstMatch(filmHtml);
        final baseRateUrl = hrefM != null
            ? Uri.parse(resolvedUrl)
                .resolve(HtmlUtils.unescape(hrefM.group(1)!))
                .toString()
            : '$resolvedUrl?do=rating';
        postTargetUrl = Uri.parse(baseRateUrl).replace(
          queryParameters: {
            ...Uri.parse(baseRateUrl).queryParameters,
            if (stars < 0)
              'delete': '1'
            else
              'rating': stars.clamp(0, 5).toString(),
          },
        ).toString();

        LogService.instance.log(
          'CSFD',
          'RATE POST signal: target=$postTargetUrl | stars=$stars',
        );

        final res = await _request(
          'POST',
          postTargetUrl,
          cookies: cookies,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': resolvedUrl,
            'X-Requested-With': 'XMLHttpRequest',
          },
        );
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      }

      LogService.instance.log(
        'CSFD',
        'RATE POST odpověď: HTTP $postSt | Location=${_cleanLocationForLog(redirectLoc)} | '
            'sentCookies=$sentCookies | jarAfter=${_formatCookieNames(jarAfter)}',
      );

      if (postSt >= 300 &&
          postSt < 400 &&
          redirectLoc != null &&
          redirectLoc.isNotEmpty) {
        final nextUrl = Uri.parse(postTargetUrl).resolve(redirectLoc).toString();
        final (_, followHtml, followJar, _, _) = await _getWithAnubis(
          storage,
          nextUrl,
          jarAfter,
          referer: resolvedUrl,
        );
        postHtml = followHtml;
        jarAfter = followJar;
      }

      if (postSt >= 400) {
        final snippet = _extractErrorSnippet(postHtml);
        LogService.instance.log(
          'CSFD',
          'RATE selhalo HTTP $postSt | snippet="$snippet"',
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
      final parsedStarsAfter = _parseUserStarsFromHtml(postHtml);
      final finalUserStars =
          stars < 0 ? null : (parsedStarsAfter ?? stars.clamp(0, 5));
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final updated = CsfdTitleInfo(
        csfdUrl: resolvedUrl,
        ratingPct: avgPct,
        userStars: finalUserStars,
        expiresAtSec: nowSec + _cacheTtlSec,
        fetchedWithAuth: true,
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