import 'dart:async';
import 'dart:collection';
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
  final bool isRatingLocked;

  const CsfdTitleInfo({
    required this.csfdUrl,
    this.ratingPct,
    this.userStars,
    this.expiresAtSec = 0,
    this.fetchedWithAuth = false,
    this.isRatingLocked = false,
  });

  CsfdTitleInfo copyWith({
    String? csfdUrl,
    int? ratingPct,
    int? userStars,
    bool clearUserStars = false,
    int? expiresAtSec,
    bool? fetchedWithAuth,
    bool? isRatingLocked,
  }) {
    return CsfdTitleInfo(
      csfdUrl: csfdUrl ?? this.csfdUrl,
      ratingPct: ratingPct ?? this.ratingPct,
      userStars: clearUserStars ? null : (userStars ?? this.userStars),
      expiresAtSec: expiresAtSec ?? this.expiresAtSec,
      fetchedWithAuth: fetchedWithAuth ?? this.fetchedWithAuth,
      isRatingLocked: isRatingLocked ?? this.isRatingLocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'csfd_url': csfdUrl,
        if (ratingPct != null) 'rating_pct': ratingPct,
        if (userStars != null) 'user_stars': userStars,
        'expires_at': expiresAtSec,
        'fetched_with_auth': fetchedWithAuth,
        if (isRatingLocked) 'is_rating_locked': true,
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
        isRatingLocked: json['is_rating_locked'] == true,
      );
}

class _ParsedForm {
  final bool found;
  final String actionUrl;
  final Map<String, String> hiddenFields;
  final List<String> hiddenNames;
  final String submitName;
  final String submitValue;
  final bool hasCsrfToken;
  final int csrfTokenLen;
  final String? permanentFieldName;
  final String permanentValue;
  final String ratingFieldName;

  const _ParsedForm({
    required this.found,
    required this.actionUrl,
    required this.hiddenFields,
    required this.hiddenNames,
    required this.submitName,
    required this.submitValue,
    required this.hasCsrfToken,
    required this.csrfTokenLen,
    this.permanentFieldName,
    this.permanentValue = '1',
    this.ratingFieldName = 'rating',
  });
}

class CsfdService {
  CsfdService._();
  static final CsfdService instance = CsfdService._();

  static const String baseUrl = 'https://www.csfd.cz';
  static const String loginUrl = 'https://www.csfd.cz/prihlaseni/';
  static const int _cacheTtlSec = 7 * 24 * 3600;
  static const int _maxRamCacheEntries = 120;
  static const Duration _prefetchDelay = Duration(milliseconds: 250);
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/125.0.0.0 Safari/537.36';

  static final RegExp _formRe = RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _inputTagRe = RegExp(
    r'<input\b([^>]*?)/?>',
    caseSensitive: false,
  );
  static final RegExp _selectTagRe = RegExp(
    r'<select\b([^>]*)>',
    caseSensitive: false,
  );
  static final RegExp _buttonTagRe = RegExp(
    r'<button\b([^>]*)>([^<]*)</button>',
    caseSensitive: false,
  );
  static final RegExp _anchorTagRe = RegExp(
    r'<a\b([^>]*)>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _openContainerTagRe = RegExp(
    r'<(?:div|span)\b([^>]*)>',
    caseSensitive: false,
  );
  static final RegExp _percentNumRe = RegExp(r'\b(\d{1,3})\s*%');
  static final RegExp _starItemClassRe = RegExp(
    r'(?:^|\s)star-(10|20|30|40|50|60|70|80|90|100)(?:\s|$)',
    caseSensitive: false,
  );
  static final RegExp _starsWrapperClassRe = RegExp(
    r'(?:^|\s)stars-([0-5]|10|20|30|40|50|60|70|80|90|100)(?:\s|$)',
    caseSensitive: false,
  );
  static final RegExp _dataMyRatingRe = RegExp(
    r'''data-(?:my|user)-rating\s*=\s*["']?(\d{1,3})(?:["'\s>]|$)''',
    caseSensitive: false,
  );
  static final RegExp _yearRe = RegExp(r'\b(19\d{2}|20[0-3]\d)\b');
  static final RegExp _filmLinkRe = RegExp(
    r'''<a\b[^>]*href\s*=\s*["'](/film/\d+[^"']*)["'][^>]*>([^<]+)</a>''',
    caseSensitive: false,
  );
  static final RegExp _profileUserRe = RegExp(
    r'''href\s*=\s*["'][^"']*/uzivatel/\d+-([^/"'?#]+)''',
    caseSensitive: false,
  );
  static final RegExp _anubisScriptRe = RegExp(
    r'''<script[^>]+id=["']?anubis_challenge["']?[^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _secureHandleAddRe = RegExp(
    r'''secureHandle-form-stars-(?:add|rate)=([^"'&#\s]+)''',
    caseSensitive: false,
  );
  static final RegExp _secureHandleDeleteRe = RegExp(
    r'''secureHandle-form-stars-(?:delete|remove)=([^"'&#\s]+)''',
    caseSensitive: false,
  );
  static final RegExp _secureHandleAnyRe = RegExp(
    r'''secureHandle-form-stars-[a-z0-9_-]+=([^"'&#\s]+)''',
    caseSensitive: false,
  );
  static final RegExp _wsRe = RegExp(r'\s+');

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

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 6),
      sendTimeout: const Duration(seconds: 5),
      headers: {
        'User-Agent': userAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'cs-CZ,cs;q=0.9',
        'Referer': '$baseUrl/',
      },
    ),
  );

  /// Trvalá RAM mapa `mediaType:tmdbId -> csfdUrl` po celou relaci (šetří `/hledat/`).
  final Map<String, String> _ramUrlMap = {};

  /// LRU RAM cache detailů (max 120 položek, 0 MB zápisu na disk při přednačítání).
  final LinkedHashMap<String, CsfdTitleInfo> _ramTitleCache = LinkedHashMap();

  /// Právě probíhající HTTP dotazy deduplikované podle `mediaType:tmdbId`.
  final Map<String, Future<CsfdTitleInfo?>> _inFlightLookups = {};

  /// Jednovláknová sekvenční fronta tichého přednačítání v RAM.
  final ListQueue<MediaItem> _prefetchQueue = ListQueue();
  final Set<String> _prefetchQueuedKeys = {};
  bool _prefetchWorkerRunning = false;
  bool _prefetchHitAnubis = false;

  Future<
      ({
        bool solved,
        int status,
        String html,
        Map<String, String> jar,
        String finalUrl,
      })?>? _anubisInFlight;

  static String _normalizePrehledUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.path.isEmpty) return rawUrl;
    final segs = uri.path.split('/').where((s) => s.isNotEmpty).toList();
    if (segs.length >= 2 && segs[0].toLowerCase() == 'film') {
      final host = uri.host.isNotEmpty ? uri.host : 'www.csfd.cz';
      final scheme = uri.scheme.isNotEmpty ? uri.scheme : 'https';
      return '$scheme://$host/film/${segs[1]}/prehled/';
    }
    return rawUrl;
  }

  static String? _getAttr(String attrs, String attrName) {
    final re = RegExp(
      '(?:^|\\s)$attrName\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
      caseSensitive: false,
    );
    final m = re.firstMatch(attrs);
    if (m == null) return null;
    final raw = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
    return HtmlUtils.unescape(raw).trim();
  }

  static bool _hasCssClass(String attrs, String className) {
    final cls = _getAttr(attrs, 'class');
    if (cls == null || cls.isEmpty) return false;
    final target = className.toLowerCase();
    return cls.toLowerCase().split(_wsRe).any((tok) => tok == target);
  }

  static bool _isCsrfFieldName(String name) {
    final low = name.toLowerCase();
    return low == '_token_' || low.contains('csrf') || low.contains('token');
  }

  static bool _cookiesEqual(Map<String, String> a, Map<String, String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static String _decodeTokenIfEncoded(String token) {
    final trimmed = token.trim();
    if (!trimmed.contains('%')) return trimmed;
    try {
      return Uri.decodeComponent(trimmed);
    } catch (_) {
      return trimmed;
    }
  }

  /// Převod interní ČSFD stupnice `0..100` na `0` (Odpad!) nebo `1..5` hvězdiček.
  /// `0` -> `0`, `10–20` -> `1`, `30–40` -> `2`, `50–60` -> `3`, `70–80` -> `4`, `90–100` -> `5`.
  static int? _mapCsfdScaleToStars(int? raw) {
    if (raw == null || raw < 0 || raw > 100) return null;
    if (raw == 0) return 0;
    if (raw >= 10) return ((raw + 19) ~/ 20).clamp(1, 5);
    return null;
  }

  static String _stripTagsFast(String input, {int maxLen = 400}) {
    final buf = StringBuffer();
    var inTag = false;
    var lastWasSpace = false;
    for (int i = 0; i < input.length && buf.length < maxLen; i++) {
      final code = input.codeUnitAt(i);
      if (code == 60) {
        inTag = true;
        continue;
      }
      if (code == 62) {
        inTag = false;
        if (!lastWasSpace && buf.isNotEmpty) {
          buf.write(' ');
          lastWasSpace = true;
        }
        continue;
      }
      if (inTag) continue;
      final isWs = code == 32 || code == 10 || code == 13 || code == 9;
      if (isWs) {
        if (!lastWasSpace && buf.isNotEmpty) {
          buf.write(' ');
          lastWasSpace = true;
        }
      } else {
        buf.writeCharCode(code);
        lastWasSpace = false;
      }
    }
    return HtmlUtils.unescape(buf.toString()).trim();
  }

  /// Rychlé odstranění `<script>` a `<style>` bez opakovaného kopírování celého HTML stringu.
  static String _removeScriptAndStyle(String html) {
    final low = html.toLowerCase();
    final out = StringBuffer();
    int cursor = 0;
    while (cursor < html.length) {
      final nextScript = low.indexOf('<script', cursor);
      final nextStyle = low.indexOf('<style', cursor);

      int start = -1;
      String closeTag = '';
      if (nextScript >= 0 && (nextStyle < 0 || nextScript < nextStyle)) {
        start = nextScript;
        closeTag = '</script>';
      } else if (nextStyle >= 0) {
        start = nextStyle;
        closeTag = '</style>';
      }

      if (start < 0) {
        out.write(html.substring(cursor));
        break;
      }

      // Ověříme hranici názvu tagu (`<script>`, `<script ...`, `<style>`, `<style ...`)
      final afterNameIdx = start + (closeTag == '</script>' ? 7 : 6);
      if (afterNameIdx < low.length) {
        final nextChar = low.codeUnitAt(afterNameIdx);
        final isBoundary = nextChar == 62 || // '>'
            nextChar == 32 || // ' '
            nextChar == 10 || // '\n'
            nextChar == 13 || // '\r'
            nextChar == 9 || // '\t'
            nextChar == 47; // '/'
        if (!isBoundary) {
          out.write(html.substring(cursor, afterNameIdx));
          cursor = afterNameIdx;
          continue;
        }
      }

      out.write(html.substring(cursor, start));
      final closeIdx = low.indexOf(closeTag, afterNameIdx);
      if (closeIdx < 0) break;
      cursor = closeIdx + closeTag.length;
    }
    return out.toString();
  }

  static String _extractHeaderSlice(String html) {
    final low = html.toLowerCase();
    final hStart = low.indexOf('<header');
    if (hStart < 0) {
      return html.substring(0, html.length.clamp(0, 20000));
    }
    final hEnd = low.indexOf('</header>', hStart);
    if (hEnd < 0) {
      return html.substring(hStart, (hStart + 20000).clamp(0, html.length));
    }
    return html.substring(hStart, (hEnd + 9).clamp(0, html.length));
  }

  static bool _isHtmlLoggedIn(String html) {
    if (html.isEmpty || html.contains('anubis_challenge')) return false;
    final header = _extractHeaderSlice(html);
    final headerLow = header.toLowerCase();

    final hasLogout = headerLow.contains('odhlaseni') ||
        headerLow.contains('odhlásit') ||
        headerLow.contains('odhlasit') ||
        headerLow.contains('do=logout') ||
        headerLow.contains('/logout');
    if (hasLogout) return true;

    final hasUserHref = _profileUserRe.hasMatch(header);
    final headerHasLogin = headerLow.contains('/prihlaseni') ||
        headerLow.contains('přihlásit') ||
        headerLow.contains('cas.csfd.cz/login');
    if (hasUserHref && !headerHasLogin) return true;

    final lowFull = html.toLowerCase();
    return lowFull.contains('odhlaseni') || lowFull.contains('do=logout');
  }

  static String _extractProfileNick(String html) {
    final header = _extractHeaderSlice(html);
    final m = _profileUserRe.firstMatch(header);
    if (m != null) {
      final slug = (m.group(1) ?? '').trim();
      if (slug.isNotEmpty) return slug;
    }
    return '';
  }

  static String _extractErrorSnippet(String html) {
    final low = html.toLowerCase();
    final msgs = <String>[];
    for (final marker in const [
      'flash-error',
      'flash',
      'alert-danger',
      'error-message',
      'class="error"',
      "class='error'",
    ]) {
      int pos = 0;
      while (msgs.length < 3) {
        final idx = low.indexOf(marker, pos);
        if (idx < 0) break;
        final end = (idx + 500).clamp(0, html.length);
        final slice = html.substring(idx, end);
        final gt = slice.indexOf('>');
        if (gt >= 0) {
          final closeLt = slice.indexOf('<', gt + 1);
          final rawText = closeLt > gt
              ? slice.substring(gt + 1, closeLt)
              : slice.substring(gt + 1);
          final clean = _stripTagsFast(rawText, maxLen: 220);
          if (clean.length >= 3 && !msgs.contains(clean)) {
            msgs.add(clean);
          }
        }
        pos = idx + marker.length + 10;
      }
      if (msgs.isNotEmpty) break;
    }
    if (msgs.isNotEmpty) {
      final joined = msgs.join(' | ');
      return joined.length > 350 ? joined.substring(0, 350) : joined;
    }
    return _stripTagsFast(_removeScriptAndStyle(html), maxLen: 350);
  }

  static String _cleanLocationForLog(String? loc) {
    if (loc == null || loc.isEmpty) return 'none';
    final uri = Uri.tryParse(loc);
    if (uri == null) return loc;
    if (uri.queryParameters.isEmpty) return loc;
    final safeKeys = uri.queryParameters.keys.join(',');
    return '${uri.scheme.isNotEmpty ? '${uri.scheme}://${uri.host}' : ''}${uri.path}?keys=[$safeKeys]';
  }

  static String _formatCookieNames(Map<String, String> jar) {
    if (jar.isEmpty) return '[]';
    final names = jar.keys.toList()..sort();
    return '[${names.join(', ')}]';
  }

  static int? _parseAveragePct(String html) {
    final cleaned = _removeScriptAndStyle(html);
    final cleanedLow = cleaned.toLowerCase();
    for (final marker in const ['film-rating-average', 'rating-average']) {
      int pos = 0;
      while (pos < cleanedLow.length) {
        final idx = cleanedLow.indexOf(marker, pos);
        if (idx < 0) break;
        final gt = cleaned.indexOf('>', idx);
        if (gt >= 0) {
          final sliceEnd = (gt + 180).clamp(0, cleaned.length);
          final plain =
              _stripTagsFast(cleaned.substring(gt + 1, sliceEnd), maxLen: 60);
          final m = _percentNumRe.firstMatch(plain);
          if (m != null) {
            final pct = int.tryParse(m.group(1) ?? '');
            if (pct != null && pct >= 0 && pct <= 100) return pct;
          }
        }
        pos = idx + marker.length;
      }
    }
    return null;
  }

  /// Vytáhne ohraničený HTML blok vlastního hodnocení (`.my-rating` / `form-stars-add` / `my-rating-disabled`),
  /// aby se do parsování nepřimíchalo hodnocení ostatních uživatelů nebo přátel.
  static String _extractMyRatingSlice(String html) {
    final low = html.toLowerCase();
    int hitIdx = -1;
    for (final marker in const [
      'form-stars-add',
      'my-rating-disabled',
      'id="my-rating"',
      "id='my-rating'",
      'class="my-rating',
      "class='my-rating",
      'my-rating',
      'frm-rating',
      'user-rating',
      'film-user-rating',
    ]) {
      final idx = low.indexOf(marker);
      if (idx >= 0) {
        hitIdx = idx;
        break;
      }
    }
    if (hitIdx < 0) return '';

    int start = (hitIdx - 280).clamp(0, html.length);
    final ltDiv = low.lastIndexOf('<div', hitIdx);
    final ltForm = low.lastIndexOf('<form', hitIdx);
    final bestOpen = ltForm > ltDiv ? ltForm : ltDiv;
    if (bestOpen >= 0 && hitIdx - bestOpen <= 450) {
      start = bestOpen;
    }

    int end = (hitIdx + 4200).clamp(0, html.length);
    final stopScanFrom = (hitIdx + 120).clamp(0, html.length);
    for (final stopMarker in const [
      'others-rating',
      'box-rating-list',
      'user-ratings',
      'film-rating-list',
      'snippet--ratings',
      'id="ratings"',
      "id='ratings'",
      'class="tabs ',
      "class='tabs ",
    ]) {
      final sIdx = low.indexOf(stopMarker, stopScanFrom);
      if (sIdx > start && sIdx < end) {
        end = sIdx;
      }
    }
    return html.substring(start, end);
  }

  /// Vytáhne krátký diagnostický výřez kolem `form-stars-add` / `.my-rating` pro log.
  static String _extractFormStarsSnippet(String html, {int maxLen = 600}) {
    final low = html.toLowerCase();
    for (final marker in const [
      'form-stars-add',
      'my-rating-disabled',
      'securehandle-form-stars-add',
      'my-rating',
    ]) {
      final idx = low.indexOf(marker);
      if (idx < 0) continue;
      final start = (idx - 140).clamp(0, html.length);
      final end = (start + maxLen).clamp(0, html.length);
      return html.substring(start, end).replaceAll(_wsRe, ' ').trim();
    }
    return 'none';
  }

  /// Rozpozná zamčené hodnocení (např. nevysílané seriály / `<div class="my-rating-disabled">`).
  static bool _isRatingLocked(String html) {
    final low = html.toLowerCase();
    if (low.contains('my-rating-disabled')) return true;

    final scope = _extractMyRatingSlice(html).toLowerCase();
    if (scope.isEmpty) return false;

    if (scope.contains('hodnocení zamčeno') ||
        scope.contains('hodnoceni zamceno') ||
        scope.contains('hodnocení je zamčeno') ||
        scope.contains('hodnoceni je zamceno') ||
        scope.contains('hodnocení je uzamčeno') ||
        scope.contains('hodnoceni je uzamceno') ||
        scope.contains('nelze hodnotit')) {
      return true;
    }

    final hasActiveWidget = scope.contains('form-stars-add') ||
        scope.contains('data-rating=') ||
        scope.contains('star-20') ||
        scope.contains('star-100');
    if (!hasActiveWidget &&
        (scope.contains('zamčeno') ||
            scope.contains('zamceno') ||
            scope.contains('disabled'))) {
      return true;
    }
    return false;
  }

  /// Čtení uživatelových hvězdiček v ČSFD stupnici `0..100`:
  /// `0` -> `0` (Odpad!), `10–20` -> `1`, `30–40` -> `2`, `50–60` -> `3`, `70–80` -> `4`, `90–100` -> `5`,
  /// žádná aktivní hvězdička -> `null`.
  static int? _parseUserStars(String html) {
    final scope = _extractMyRatingSlice(html);
    if (scope.isEmpty) return null;

    // 1. Odkazy `<a class="star ... active" data-rating="XX">` a `<a class="trash/odpad active">`
    int? highestActiveRaw;
    int activeStarFallbackCount = 0;
    bool odpadIsActive = false;

    for (final am in _anchorTagRe.allMatches(scope)) {
      final attrs = am.group(1) ?? '';
      final innerLow = (am.group(2) ?? '').toLowerCase();
      final isActive = _hasCssClass(attrs, 'active') ||
          _hasCssClass(attrs, 'selected') ||
          _hasCssClass(attrs, 'current');
      if (!isActive) continue;

      final clsLow = (_getAttr(attrs, 'class') ?? '').toLowerCase();
      final titleLow = (_getAttr(attrs, 'title') ?? '').toLowerCase();
      final hrefLow = (_getAttr(attrs, 'href') ?? '').toLowerCase();
      final dataRatingStr =
          _getAttr(attrs, 'data-rating') ?? _getAttr(attrs, 'data-value');
      int? rawRating =
          dataRatingStr != null ? int.tryParse(dataRatingStr) : null;

      if (rawRating == null) {
        final clsMatch = _starItemClassRe.firstMatch(clsLow);
        if (clsMatch != null) {
          rawRating = int.tryParse(clsMatch.group(1) ?? '');
        }
      }

      final isStarOrOdpad = rawRating != null ||
          hrefLow.contains('securehandle-form-stars') ||
          clsLow.contains('star') ||
          clsLow.contains('trash') ||
          clsLow.contains('odpad') ||
          titleLow.contains('odpad') ||
          innerLow.contains('odpad');
      if (!isStarOrOdpad) continue;

      if (rawRating == 0 ||
          clsLow.contains('trash') ||
          clsLow.contains('odpad') ||
          titleLow.contains('odpad') ||
          innerLow.contains('odpad')) {
        odpadIsActive = true;
      } else if (rawRating != null && rawRating >= 10 && rawRating <= 100) {
        if (highestActiveRaw == null || rawRating > highestActiveRaw) {
          highestActiveRaw = rawRating;
        }
      } else if (clsLow.contains('star')) {
        activeStarFallbackCount++;
      }
    }

    if (highestActiveRaw != null) {
      return _mapCsfdScaleToStars(highestActiveRaw);
    }
    if (odpadIsActive) return 0;

    // 2. Checked `<input name="rating" checked value="...">`
    for (final inp in _inputTagRe.allMatches(scope)) {
      final attrs = inp.group(1) ?? '';
      final name = (_getAttr(attrs, 'name') ?? '').toLowerCase();
      if ((name == 'rating' || name == 'stars') &&
          attrs.toLowerCase().contains('checked')) {
        final val = int.tryParse(_getAttr(attrs, 'value') ?? '');
        if (val == null) continue;
        if (val == 0) return 0;
        if (val >= 10 && val <= 100) return _mapCsfdScaleToStars(val);
        if (val >= 1 && val <= 5) return val;
      }
    }

    // 3. `data-my-rating` / `data-user-rating` (stupnice 0..100)
    final wm = _dataMyRatingRe.firstMatch(scope);
    if (wm != null) {
      final val = int.tryParse(wm.group(1) ?? '');
      final mapped = _mapCsfdScaleToStars(val);
      if (mapped != null) return mapped;
    }

    // 4. Obalující `<div/span class="stars stars-XX">` (ignoruje jednotlivé `<a>` `star-left`/`star-right`)
    for (final cm in _openContainerTagRe.allMatches(scope)) {
      final attrs = cm.group(1) ?? '';
      final cls = _getAttr(attrs, 'class') ?? '';
      if (cls.isEmpty) continue;
      final clsLow = cls.toLowerCase();
      if (!clsLow.contains('stars') && !clsLow.contains('my-rating')) continue;
      if (clsLow.contains('star-left') || clsLow.contains('star-right')) {
        continue;
      }
      final sm = _starsWrapperClassRe.firstMatch(clsLow);
      if (sm != null) {
        final val = int.tryParse(sm.group(1) ?? '');
        if (val == null) continue;
        if (val == 0) return 0;
        if (val >= 10 && val <= 100) return _mapCsfdScaleToStars(val);
        if (val >= 1 && val <= 5) return val;
      }
    }

    // 5. Fallback pouze pokud chybí `data-rating` i třídy `star-10..100`
    if (activeStarFallbackCount >= 1 && activeStarFallbackCount <= 5) {
      return activeStarFallbackCount;
    }

    return null;
  }

  /// Vytáhne přesný `secureHandle` token z odkazu s `data-rating="${csfdRating}"`
  /// (např. `<a class="star star-20 star-right active" data-rating="20" href="#secureHandle-form-stars-add=ZwN"></a>`).
  static String _extractSecureHandleForRating(String html, int csfdRating) {
    final slice = _extractMyRatingSlice(html);
    final spaces = [if (slice.isNotEmpty) slice, html];

    for (final scope in spaces) {
      for (final am in _anchorTagRe.allMatches(scope)) {
        final attrs = am.group(1) ?? '';
        final innerLow = (am.group(2) ?? '').toLowerCase();
        final clsLow = (_getAttr(attrs, 'class') ?? '').toLowerCase();
        final titleLow = (_getAttr(attrs, 'title') ?? '').toLowerCase();
        final dataRatingStr =
            _getAttr(attrs, 'data-rating') ?? _getAttr(attrs, 'data-value');
        int? dataRating =
            dataRatingStr != null ? int.tryParse(dataRatingStr) : null;

        if (dataRating == null) {
          final cm = _starItemClassRe.firstMatch(clsLow);
          if (cm != null) {
            dataRating = int.tryParse(cm.group(1) ?? '');
          }
        }

        final isMatch = csfdRating == 0
            ? (dataRating == 0 ||
                clsLow.contains('trash') ||
                clsLow.contains('odpad') ||
                titleLow.contains('odpad') ||
                innerLow.contains('odpad'))
            : (dataRating == csfdRating);
        if (!isMatch) continue;

        final directHandle = _getAttr(attrs, 'data-secure-handle') ??
            _getAttr(attrs, 'data-handle');
        if (directHandle != null && directHandle.isNotEmpty) {
          return _decodeTokenIfEncoded(directHandle);
        }

        for (final attrName in const ['href', 'data-href', 'data-url']) {
          final rawVal = _getAttr(attrs, attrName);
          if (rawVal == null || rawVal.isEmpty) continue;
          final hm = _secureHandleAddRe.firstMatch(rawVal) ??
              _secureHandleAnyRe.firstMatch(rawVal);
          if (hm != null) {
            final tok = _decodeTokenIfEncoded(hm.group(1) ?? '');
            if (tok.isNotEmpty) return tok;
          }
        }
      }
    }
    return '';
  }

  /// Vytáhne `secureHandle` token pro smazání hodnocení z bloku `.my-rating`.
  static String _extractDeleteSecureHandle(String html) {
    final slice = _extractMyRatingSlice(html);
    if (slice.isEmpty) return '';

    final directDel = _secureHandleDeleteRe.firstMatch(slice);
    if (directDel != null) {
      final tok = _decodeTokenIfEncoded(directDel.group(1) ?? '');
      if (tok.isNotEmpty) return tok;
    }

    for (final am in _anchorTagRe.allMatches(slice)) {
      final attrs = am.group(1) ?? '';
      final innerLow = (am.group(2) ?? '').toLowerCase();
      final clsLow = (_getAttr(attrs, 'class') ?? '').toLowerCase();
      final titleLow = (_getAttr(attrs, 'title') ?? '').toLowerCase();
      final hrefRaw = _getAttr(attrs, 'href') ??
          _getAttr(attrs, 'data-href') ??
          _getAttr(attrs, 'data-url') ??
          '';
      final hrefLow = hrefRaw.toLowerCase();

      final isDeleteLink = hrefLow.contains('delete') ||
          hrefLow.contains('remove') ||
          hrefLow.contains('reset') ||
          hrefLow.contains('rating=-1') ||
          clsLow.contains('delete') ||
          clsLow.contains('remove') ||
          clsLow.contains('reset') ||
          titleLow.contains('smazat') ||
          titleLow.contains('zrušit') ||
          titleLow.contains('zrusit') ||
          innerLow.contains('smazat') ||
          innerLow.contains('zrušit');
      if (!isDeleteLink) continue;

      final hm = _secureHandleDeleteRe.firstMatch(hrefRaw) ??
          _secureHandleAnyRe.firstMatch(hrefRaw);
      if (hm != null) {
        final tok = _decodeTokenIfEncoded(hm.group(1) ?? '');
        if (tok.isNotEmpty) return tok;
      }
    }
    return '';
  }

  /// Vytáhne skutečnou HTTP URL hvězdičky z `.my-rating` (IGNORUJE hash fragmenty `#secureHandle-...`!).
  /// Pracuje se stupnicí ČSFD `0, 20, 40, 60, 80, 100`.
  static String? _extractRealStarHref(
    String html,
    String pageUrl,
    int stars,
  ) {
    final scope = _extractMyRatingSlice(html);
    if (scope.isEmpty) return null;

    final pageUri = Uri.parse(pageUrl);
    final int csfdRating = stars >= 0 ? stars.clamp(0, 5) * 20 : -1;
    final exactRatingParamRe = csfdRating >= 0
        ? RegExp('rating=$csfdRating(?:&|\$)', caseSensitive: false)
        : null;

    for (final am in _anchorTagRe.allMatches(scope)) {
      final attrs = am.group(1) ?? '';
      final rawHref = _getAttr(attrs, 'data-url') ??
          _getAttr(attrs, 'data-href') ??
          _getAttr(attrs, 'href');
      if (rawHref == null || rawHref.isEmpty) continue;
      if (rawHref.startsWith('#') ||
          rawHref.toLowerCase().startsWith('javascript:')) {
        continue;
      }

      final hrefLow = rawHref.toLowerCase();
      final clsLow = (_getAttr(attrs, 'class') ?? '').toLowerCase();
      final titleLow = (_getAttr(attrs, 'title') ?? '').toLowerCase();
      final innerLow = (am.group(2) ?? '').toLowerCase();
      final dataRatingStr =
          _getAttr(attrs, 'data-rating') ?? _getAttr(attrs, 'data-value');
      final dataRating =
          dataRatingStr != null ? int.tryParse(dataRatingStr) : null;

      final resolved = pageUri.resolve(rawHref);
      if (!resolved.host.toLowerCase().contains('csfd.cz')) continue;
      if ((resolved.path.isEmpty || resolved.path == '/') &&
          resolved.queryParameters.isEmpty) {
        continue;
      }

      if (stars < 0) {
        if (hrefLow.contains('delete') ||
            hrefLow.contains('remove') ||
            hrefLow.contains('reset') ||
            hrefLow.contains('rating=-1') ||
            clsLow.contains('delete') ||
            clsLow.contains('remove') ||
            titleLow.contains('smazat') ||
            titleLow.contains('zrušit') ||
            titleLow.contains('zrusit')) {
          return resolved.toString();
        }
      } else if (csfdRating == 0) {
        if (dataRating == 0 ||
            resolved.queryParameters['rating'] == '0' ||
            (exactRatingParamRe?.hasMatch(hrefLow) ?? false) ||
            clsLow.contains('trash') ||
            clsLow.contains('odpad') ||
            titleLow.contains('odpad') ||
            innerLow.contains('odpad')) {
          return resolved.toString();
        }
      } else {
        final qpRating = resolved.queryParameters['rating'];
        if (dataRating == csfdRating ||
            qpRating == '$csfdRating' ||
            (exactRatingParamRe?.hasMatch(hrefLow) ?? false) ||
            clsLow.contains('star-$csfdRating')) {
          return resolved.toString();
        }
      }
    }
    return null;
  }

  static _ParsedForm _parseForm(
    String html,
    String pageUrl, {
    required bool isLoginForm,
  }) {
    String actionUrl = pageUrl;
    final hiddenFields = <String, String>{};
    final hiddenNames = <String>[];
    String submitName = '';
    String submitValue = '';
    bool hasCsrfToken = false;
    int csrfTokenLen = 0;
    String? permanentField;
    String permanentValue = '1';
    String ratingFieldName = 'rating';

    final searchSpace = isLoginForm ? html : _extractMyRatingSlice(html);
    RegExpMatch? chosen;

    if (isLoginForm) {
      int count = 0;
      for (final fm in _formRe.allMatches(searchSpace)) {
        if (++count > 8) break;
        final attrsLow = (fm.group(1) ?? '').toLowerCase();
        final innerLow = (fm.group(2) ?? '').toLowerCase();
        if (attrsLow.contains('frm-loginform') ||
            attrsLow.contains('cas.csfd.cz') ||
            innerLow.contains('loginform-submit') ||
            (innerLow.contains('password') &&
                (innerLow.contains('nick') ||
                    innerLow.contains('username') ||
                    innerLow.contains('email')))) {
          chosen = fm;
          break;
        }
        if (chosen == null && innerLow.contains('password')) {
          chosen = fm;
        }
      }
    } else {
      // Dvouprůchodový výběr: nejdříve přesná shoda na `form-stars-add` / `frm-rating`
      for (final space in [if (searchSpace.isNotEmpty) searchSpace, html]) {
        RegExpMatch? secondary;
        for (final fm in _formRe.allMatches(space)) {
          final attrsLow = (fm.group(1) ?? '').toLowerCase();
          final innerLow = (fm.group(2) ?? '').toLowerCase();
          if (attrsLow.contains('search') ||
              attrsLow.contains('login') ||
              attrsLow.contains('comment') ||
              attrsLow.contains('review')) {
            continue;
          }
          if (attrsLow.contains('form-stars-add') ||
              innerLow.contains('form-stars-add') ||
              attrsLow.contains('frm-rating') ||
              innerLow.contains('ratingform')) {
            chosen = fm;
            break;
          }
          if (secondary == null &&
              (attrsLow.contains('my-rating') ||
                  attrsLow.contains('hodnoceni') ||
                  innerLow.contains('name="rating"') ||
                  innerLow.contains("name='rating'") ||
                  innerLow.contains('name=rating') ||
                  innerLow.contains('name="stars"') ||
                  innerLow.contains('securehandle-form-stars'))) {
            secondary = fm;
          }
        }
        chosen ??= secondary;
        if (chosen != null) break;
      }
    }

    if (chosen != null) {
      final attrs = chosen.group(1) ?? '';
      final inner = chosen.group(2) ?? '';
      final rawAct = _getAttr(attrs, 'action') ??
          _getAttr(attrs, 'data-action') ??
          _getAttr(attrs, 'data-url');
      if (rawAct != null && rawAct.isNotEmpty && !rawAct.startsWith('#')) {
        actionUrl = Uri.parse(pageUrl).resolve(rawAct).toString();
      }

      for (final sel in _selectTagRe.allMatches(inner)) {
        final sName = _getAttr(sel.group(1) ?? '', 'name');
        if (sName != null &&
            (sName.toLowerCase().contains('rating') ||
                sName.toLowerCase().contains('star'))) {
          ratingFieldName = sName;
          break;
        }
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
        } else if (isLoginForm &&
            type == 'checkbox' &&
            (nameLow.contains('permanent') || nameLow.contains('remember'))) {
          permanentField = name;
          permanentValue = val.isNotEmpty ? val : '1';
        } else if (!isLoginForm &&
            (nameLow == 'rating' ||
                nameLow == 'stars' ||
                nameLow.contains('rating'))) {
          ratingFieldName = name;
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
            submitValue = _getAttr(bAttrs, 'value') ??
                _stripTagsFast(bm.group(2) ?? '', maxLen: 60);
            break;
          }
        }
      }
    }

    return _ParsedForm(
      found: chosen != null,
      actionUrl: actionUrl,
      hiddenFields: hiddenFields,
      hiddenNames: hiddenNames,
      submitName: submitName,
      submitValue: submitValue,
      hasCsrfToken: hasCsrfToken,
      csrfTokenLen: csrfTokenLen,
      permanentFieldName: permanentField,
      permanentValue: permanentValue,
      ratingFieldName: ratingFieldName,
    );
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

    final parts = searchHtml.split('<article');
    for (final raw in parts.skip(1).take(30)) {
      final endIdx = raw.toLowerCase().indexOf('</article>');
      final block = endIdx >= 0 ? raw.substring(0, endIdx) : raw;
      final hrefM = _filmLinkRe.firstMatch(block);
      if (hrefM == null) continue;
      final relHref = HtmlUtils.unescape(hrefM.group(1) ?? '').trim();
      final linkText = _stripTagsFast(hrefM.group(2) ?? '', maxLen: 140);
      if (relHref.isEmpty || linkText.isEmpty) continue;

      final blockPlain = _stripTagsFast(block, maxLen: 400).toLowerCase();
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
      score += (isSeries == wantSeries) ? 20 : -25;

      if (score > bestScore) {
        bestScore = score;
        bestUrl = _normalizePrehledUrl(
          Uri.parse('$baseUrl/').resolve(relHref).toString(),
        );
      }
    }

    if (bestUrl == null) {
      final fallbackM = _filmLinkRe.firstMatch(searchHtml);
      if (fallbackM != null) {
        bestUrl = _normalizePrehledUrl(
          Uri.parse('$baseUrl/')
              .resolve(HtmlUtils.unescape(fallbackM.group(1)!))
              .toString(),
        );
      }
    }
    return bestUrl;
  }

  static ({String id, String randomData, int difficulty})?
      _extractAnubisPayload(String html) {
    final m = _anubisScriptRe.firstMatch(html);
    if (m == null) return null;
    final jsonStart = m.end;
    final jsonEnd = html.toLowerCase().indexOf('</script>', jsonStart);
    if (jsonEnd <= jsonStart) return null;

    try {
      final raw = HtmlUtils.unescape(html.substring(jsonStart, jsonEnd).trim());
      final decoded = jsonDecode(raw);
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
      return (
        id: challengeId,
        randomData: randomData,
        difficulty: difficulty.clamp(1, 8),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<(String, int, int)> _solveAnubisPowInIsolate(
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

  Map<String, String> _loadSharedCookies(StorageService storage) {
    final jar = <String, String>{};
    jar.addAll(storage.loadCsfdCookies());
    jar.addAll(storage.loadCsfdAuthCookies());
    return jar;
  }

  /// Vrátí true pouze tehdy, když už existuje vyřešená Anubis nebo přihlašovací cookie.
  bool _hasResolvedSessionOrAnubisCookie(StorageService storage) {
    if (storage.loadCsfdAuthCookies().isNotEmpty) return true;
    final jar = storage.loadCsfdCookies();
    if (jar.isEmpty) return false;
    return jar.keys.any((k) => k.toLowerCase().contains('anubis'));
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

  void _putRamTitleCache(
    String cacheKey,
    CsfdTitleInfo info, {
    bool updateUrlMap = true,
  }) {
    final normalizedUrl =
        info.csfdUrl.isNotEmpty ? _normalizePrehledUrl(info.csfdUrl) : '';
    final normalized =
        normalizedUrl.isNotEmpty ? info.copyWith(csfdUrl: normalizedUrl) : info;
    if (updateUrlMap && cacheKey.isNotEmpty && normalizedUrl.isNotEmpty) {
      _ramUrlMap[cacheKey] = normalizedUrl;
    }
    if (cacheKey.isEmpty) return;
    _ramTitleCache.remove(cacheKey);
    _ramTitleCache[cacheKey] = normalized;
    while (_ramTitleCache.length > _maxRamCacheEntries) {
      _ramTitleCache.remove(_ramTitleCache.keys.first);
    }
  }

  CsfdTitleInfo? _getRamTitleCache(
    String cacheKey, {
    required bool requireAuth,
  }) {
    final cached = _ramTitleCache[cacheKey];
    if (cached == null) return null;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (cached.expiresAtSec <= nowSec || cached.csfdUrl.isEmpty) {
      _ramTitleCache.remove(cacheKey);
      return null;
    }
    // LRU obnova pořadí
    _ramTitleCache.remove(cacheKey);
    _ramTitleCache[cacheKey] = cached;
    if (requireAuth && !cached.fetchedWithAuth) return null;
    return cached;
  }

  void _removeRamEntriesForUrl(String normalizedUrl) {
    _ramTitleCache.removeWhere(
      (_, v) => _normalizePrehledUrl(v.csfdUrl) == normalizedUrl,
    );
  }

  String? getCachedUrl(String mediaType, int tmdbId) {
    if (tmdbId <= 0) return null;
    return _ramUrlMap['$mediaType:$tmdbId'];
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

  Future<
      ({
        bool solved,
        int status,
        String html,
        Map<String, String> jar,
        String finalUrl,
      })?> _solveAnubisSerialized(
    String html,
    Map<String, String> cookies,
    String targetUrl,
  ) async {
    final existing = _anubisInFlight;
    if (existing != null) {
      await existing;
      final retry = await _request(
        'GET',
        targetUrl,
        cookies: cookies,
        headers: {'Referer': targetUrl},
      );
      final ok = retry.status < 400 && !retry.html.contains('anubis_challenge');
      return (
        solved: ok,
        status: retry.status,
        html: retry.html,
        jar: retry.jar,
        finalUrl: retry.finalUrl,
      );
    }

    final future = _solveAnubisCore(html, cookies, targetUrl)
        .whenComplete(() => _anubisInFlight = null);
    _anubisInFlight = future;
    return future;
  }

  Future<
      ({
        bool solved,
        int status,
        String html,
        Map<String, String> jar,
        String finalUrl,
      })?> _solveAnubisCore(
    String html,
    Map<String, String> cookies,
    String targetUrl,
  ) async {
    if (!html.contains('anubis_challenge')) return null;

    final payload = _extractAnubisPayload(html);
    if (payload == null) {
      LogService.instance.log(
        'CSFD',
        'Anubis detekován, ale payload nebyl nalezen @ $targetUrl',
      );
      return null;
    }

    try {
      final (digest, nonce, elapsedMs) = await _solveAnubisPowInIsolate(
        payload.randomData,
        payload.difficulty,
      );

      final targetUri = Uri.parse(targetUrl);
      final passEndpoint =
          '${targetUri.scheme}://${targetUri.host}/.within.website/x/cmd/anubis/api/pass-challenge';
      final query = Uri(queryParameters: {
        'id': payload.id,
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
        'Anubis challenge: diff=${payload.difficulty}, elapsed=${elapsedMs}ms, passed=$passed, '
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
    bool noCache = false,
    bool allowAnubisSolve = true,
  }) async {
    final headers = <String, String>{
      if (referer != null && referer.isNotEmpty) 'Referer': referer,
      if (noCache) ...const {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      },
    };
    var res = await _request(
      'GET',
      url,
      cookies: cookies,
      headers: headers.isEmpty ? null : headers,
    );
    var status = res.status;
    var html = res.html;
    var jar = res.jar;
    var finalUrl = res.finalUrl;
    var anubisTriggered = false;

    if (html.contains('anubis_challenge')) {
      anubisTriggered = true;
      if (allowAnubisSolve) {
        final solved = await _solveAnubisSerialized(html, jar, finalUrl);
        if (solved != null) {
          status = solved.status;
          html = solved.html;
          jar = solved.jar;
          finalUrl = solved.finalUrl;
        }
      }
    }

    // Na disk ukládáme cookies pouze pokud se skutečně změnily (0 zbytečných zápisů v prefetch frontě)
    if (jar.isNotEmpty && !_cookiesEqual(cookies, jar)) {
      await _saveSharedCookies(storage, jar);
    }
    return (status, html, jar, finalUrl, anubisTriggered);
  }

  Map<String, dynamic> _buildCasLoginPayload(
    _ParsedForm form,
    String cleanNick,
    String password,
  ) {
    final p = <String, dynamic>{...form.hiddenFields};
    p.remove('username');
    p['nick'] = cleanNick;
    p['password'] = password;
    p[form.permanentFieldName ?? 'permanent'] = form.permanentValue;
    if (form.submitName.isNotEmpty) {
      p[form.submitName] = form.submitValue;
    }
    return p;
  }

  Future<(int, String, Map<String, String>, String)> _followRedirectChain(
    StorageService storage, {
    required String startUrl,
    required String? initialLocation,
    required Map<String, String> cookies,
    required String referer,
  }) async {
    var jar = Map<String, String>.from(cookies);
    var curUrl = startUrl;
    String? nextLoc = initialLocation;
    var lastStatus = 0;
    var lastHtml = '';

    for (int hop = 0; hop < 5; hop++) {
      if (nextLoc == null || nextLoc.isEmpty) break;
      final resolved = Uri.parse(curUrl).resolve(nextLoc).toString();
      LogService.instance.log(
        'CSFD',
        'Redirect hop ${hop + 1}: GET $resolved | cookies=${_formatCookieNames(jar)}',
      );
      final res = await _request(
        'GET',
        resolved,
        cookies: jar,
        followRedirects: false,
        headers: {'Referer': referer},
      );
      jar = res.jar;
      lastStatus = res.status;
      lastHtml = res.html;
      curUrl = res.finalUrl;

      if (lastHtml.contains('anubis_challenge')) {
        final solved = await _solveAnubisSerialized(lastHtml, jar, curUrl);
        if (solved != null) {
          jar = solved.jar;
          lastStatus = solved.status;
          lastHtml = solved.html;
          curUrl = solved.finalUrl;
          nextLoc = null;
          continue;
        }
      }

      if (lastStatus >= 300 && lastStatus < 400) {
        nextLoc = res.location;
        continue;
      }
      nextLoc = null;
    }

    if (jar.isNotEmpty && !_cookiesEqual(cookies, jar)) {
      await _saveSharedCookies(storage, jar);
    }
    return (lastStatus, lastHtml, jar, curUrl);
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
      var payload = _buildCasLoginPayload(form, cleanUser, password);
      final actionOrigin = Uri.parse(form.actionUrl).origin;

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
          'Origin': actionOrigin,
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
            await _solveAnubisSerialized(postRes.html, jar, formPageUrl);
        if (solved != null) {
          jar = solved.jar;
          await storage.saveCsfdCookies(jar);
          final reGet = await _getWithAnubis(storage, loginUrl, jar);
          if (reGet.$1 < 400) {
            formPageUrl = reGet.$4;
            jar = reGet.$3;
            form = _parseForm(reGet.$2, formPageUrl, isLoginForm: true);
            payload = _buildCasLoginPayload(form, cleanUser, password);
            postRes = await _request(
              'POST',
              form.actionUrl,
              cookies: jar,
              formData: payload,
              followRedirects: false,
              headers: {
                'Origin': Uri.parse(form.actionUrl).origin,
                'Referer': formPageUrl,
              },
            );
            jar = postRes.jar;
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

      String verifyHtml = postRes.html;
      if (postRes.status >= 300 &&
          postRes.status < 400 &&
          postRes.location != null &&
          postRes.location!.isNotEmpty) {
        final (_, redirHtml, redirJar, _) = await _followRedirectChain(
          storage,
          startUrl: form.actionUrl,
          initialLocation: postRes.location,
          cookies: jar,
          referer: formPageUrl,
        );
        jar = redirJar;
        verifyHtml = redirHtml;
      }

      var logged = _isHtmlLoggedIn(verifyHtml);
      var detectedNick = logged ? _extractProfileNick(verifyHtml) : '';

      if (!logged) {
        final (hSt, hHtml, hJar, hFinalUrl, hAnubis) = await _getWithAnubis(
          storage,
          '$baseUrl/',
          jar,
          referer: formPageUrl,
        );
        jar = hJar;
        logged = _isHtmlLoggedIn(hHtml);
        detectedNick = logged ? _extractProfileNick(hHtml) : '';
        if (logged) verifyHtml = hHtml;
        LogService.instance.log(
          'CSFD',
          'LOGIN home ověření: HTTP $hSt | finalUrl=$hFinalUrl | anubis=$hAnubis | '
              'loggedIn=$logged | cookies=${_formatCookieNames(jar)}',
        );
      }

      if (logged) {
        final displayUser = detectedNick.isNotEmpty ? detectedNick : cleanUser;
        LogService.instance.log(
          'CSFD',
          'CSFD LOGIN ověřeno: loggedIn=true, user=$displayUser | cookies=${_formatCookieNames(jar)}',
        );
      } else {
        final snippet = _extractErrorSnippet(verifyHtml);
        LogService.instance.log(
          'CSFD',
          'CSFD LOGIN neúspěšné: loggedIn=false | snippet="$snippet"',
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

      if (!logged) return false;

      // Po přihlášení vyhodíme z RAM cache jen neautorizované záznamy (URL mapa zůstává)
      _ramTitleCache.removeWhere((_, v) => !v.fetchedWithAuth);
      _prefetchHitAnubis = false;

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

  void cancelPrefetch() {
    _prefetchQueue.clear();
    _prefetchQueuedKeys.clear();
  }

  Future<void> logout(StorageService storage) async {
    cancelPrefetch();
    _ramTitleCache.clear();
    await storage.saveCsfdAuthCookies(const {});
    await storage.saveCsfdPassword('');
    LogService.instance.log('CSFD', 'LOGOUT: lokální session ČSFD smazána');
  }

  Future<Map<String, String>> _ensureSessionCookies(
    StorageService storage, {
    bool forceRefresh = false,
    bool allowAutoRelogin = true,
  }) async {
    final existingAuth = storage.loadCsfdAuthCookies();
    final shared = _loadSharedCookies(storage);
    if (!forceRefresh && existingAuth.isNotEmpty) {
      return shared;
    }
    if (!allowAutoRelogin) {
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

  CsfdTitleInfo? getCachedTitle(
    StorageService storage, {
    required String mediaType,
    required int tmdbId,
    bool requireAuth = false,
  }) {
    if (tmdbId <= 0) return null;
    final cacheKey = '$mediaType:$tmdbId';

    // 1. Nejdříve O(1) RAM LRU cache
    final ramHit = _getRamTitleCache(cacheKey, requireAuth: requireAuth);
    if (ramHit != null) return ramHit;

    // Pokud je v RAM neautorizovaný záznam a vyžadujeme auth, nedáváme ho
    if (requireAuth && _ramTitleCache.containsKey(cacheKey)) {
      return null;
    }

    // 2. Fallback na diskovou cache (při zásahu ji povýšíme do RAM + URL mapy)
    final cache = storage.loadCsfdMatchCache();
    final raw = cache[cacheKey];
    if (raw is! Map<String, dynamic>) return null;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final cached = CsfdTitleInfo.fromJson(raw);
    if (cached.expiresAtSec <= nowSec || cached.csfdUrl.isEmpty) return null;
    final normalized =
        cached.copyWith(csfdUrl: _normalizePrehledUrl(cached.csfdUrl));
    _putRamTitleCache(cacheKey, normalized);
    if (requireAuth && !normalized.fetchedWithAuth) return null;
    return normalized;
  }

  Future<CsfdTitleInfo?> lookupTitle(
    StorageService storage, {
    required String titleCs,
    String titleOrig = '',
    String year = '',
    required String mediaType,
    required int tmdbId,
    bool forceRefresh = false,
    bool persistToDisk = true,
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

      final existing = _inFlightLookups[cacheKey];
      if (existing != null) {
        return existing.then((res) {
          if (res != null || !_prefetchHitAnubis) return res;
          // Pokud probíhající background prefetch narazil na Anubis a nic nedotáhl,
          // v přímém uživatelském otevření výzvu normálně vyřešíme.
          return _startLookup(
            storage,
            cacheKey: cacheKey,
            titleCs: titleCs,
            titleOrig: titleOrig,
            year: year,
            mediaType: mediaType,
            tmdbId: tmdbId,
            persistToDisk: persistToDisk,
            isBackgroundPrefetch: false,
            knownFilmUrl: _ramUrlMap[cacheKey],
          );
        });
      }
    }

    final knownUrl = _ramUrlMap[cacheKey] ??
        getCachedTitle(
          storage,
          mediaType: mediaType,
          tmdbId: tmdbId,
          requireAuth: false,
        )?.csfdUrl;

    return _startLookup(
      storage,
      cacheKey: cacheKey,
      titleCs: titleCs,
      titleOrig: titleOrig,
      year: year,
      mediaType: mediaType,
      tmdbId: tmdbId,
      knownFilmUrl: knownUrl,
      persistToDisk: persistToDisk,
      isBackgroundPrefetch: false,
    );
  }

  Future<CsfdTitleInfo?> _startLookup(
    StorageService storage, {
    required String cacheKey,
    required String titleCs,
    required String titleOrig,
    required String year,
    required String mediaType,
    required int tmdbId,
    String? knownFilmUrl,
    required bool persistToDisk,
    required bool isBackgroundPrefetch,
  }) {
    late final Future<CsfdTitleInfo?> future;
    future = _lookupTitleInternal(
      storage,
      titleCs: titleCs,
      titleOrig: titleOrig,
      year: year,
      mediaType: mediaType,
      tmdbId: tmdbId,
      knownFilmUrl: knownFilmUrl,
      persistToDisk: persistToDisk,
      isBackgroundPrefetch: isBackgroundPrefetch,
      allowAutoRelogin: !isBackgroundPrefetch,
    ).whenComplete(() {
      if (identical(_inFlightLookups[cacheKey], future)) {
        _inFlightLookups.remove(cacheKey);
      }
    });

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
    bool persistToDisk = true,
    bool isBackgroundPrefetch = false,
    bool allowAutoRelogin = true,
  }) async {
    final cacheKey = '$mediaType:$tmdbId';
    final query = titleCs.trim().isNotEmpty ? titleCs.trim() : titleOrig.trim();
    final mappedUrl = tmdbId > 0 ? _ramUrlMap[cacheKey] : null;
    final initialFilmUrl = (knownFilmUrl != null && knownFilmUrl.isNotEmpty)
        ? _normalizePrehledUrl(knownFilmUrl)
        : mappedUrl;

    if (query.isEmpty && (initialFilmUrl == null || initialFilmUrl.isEmpty)) {
      return null;
    }

    final sw = Stopwatch()..start();
    try {
      var cookies = await _ensureSessionCookies(
        storage,
        allowAutoRelogin: allowAutoRelogin,
      );
      String? filmUrl = initialFilmUrl;
      bool usedKnownUrl = filmUrl != null && filmUrl.isNotEmpty;

      if (filmUrl == null) {
        final searchUri =
            '$baseUrl/hledat/?q=${Uri.encodeQueryComponent(query)}';
        final (st, searchHtml, jar1, finalSearchUrl, searchAnubis) =
            await _getWithAnubis(
          storage,
          searchUri,
          cookies,
          allowAnubisSolve: !isBackgroundPrefetch,
        );
        cookies = jar1;
        if (isBackgroundPrefetch &&
            searchAnubis &&
            searchHtml.contains('anubis_challenge')) {
          _prefetchHitAnubis = true;
          return null;
        }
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
          filmUrl = _normalizePrehledUrl(finalSearchUrl);
        } else {
          filmUrl = _selectBestFilmUrl(
            searchHtml,
            titleCs: titleCs,
            titleOrig: titleOrig,
            year: year,
            mediaType: mediaType,
          );
        }
        if (filmUrl != null && filmUrl.isNotEmpty && tmdbId > 0) {
          _ramUrlMap[cacheKey] = filmUrl;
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

      var prehledUrl = _normalizePrehledUrl(filmUrl);
      var (detSt, filmHtml, jar2, resolvedFilmUrl, detAnubis) =
          await _getWithAnubis(
        storage,
        prehledUrl,
        cookies,
        allowAnubisSolve: !isBackgroundPrefetch,
      );

      if (isBackgroundPrefetch &&
          detAnubis &&
          filmHtml.contains('anubis_challenge')) {
        _prefetchHitAnubis = true;
        return null;
      }

      // Pokud uložená RAM URL vrátila 404/410, smažeme ji a zkusíme vyhledání znovu
      if ((detSt == 404 || detSt == 410) &&
          usedKnownUrl &&
          query.isNotEmpty &&
          !isBackgroundPrefetch) {
        _ramUrlMap.remove(cacheKey);
        final searchUri =
            '$baseUrl/hledat/?q=${Uri.encodeQueryComponent(query)}';
        final (sSt, sHtml, sJar, sFinalUrl, _) =
            await _getWithAnubis(storage, searchUri, jar2);
        cookies = sJar;
        if (sSt < 400) {
          final redirUrl = sFinalUrl.contains('/film/')
              ? _normalizePrehledUrl(sFinalUrl)
              : _selectBestFilmUrl(
                  sHtml,
                  titleCs: titleCs,
                  titleOrig: titleOrig,
                  year: year,
                  mediaType: mediaType,
                );
          if (redirUrl != null && redirUrl.isNotEmpty) {
            prehledUrl = _normalizePrehledUrl(redirUrl);
            (detSt, filmHtml, jar2, resolvedFilmUrl, detAnubis) =
                await _getWithAnubis(storage, prehledUrl, cookies);
          }
        }
      }

      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        isBackgroundPrefetch ? 'prefetch' : (usedKnownUrl ? 'detail' : 'search'),
        detSt,
        sw.elapsedMilliseconds,
      );
      if (detSt >= 400) return null;

      final normalizedFinal = _normalizePrehledUrl(resolvedFilmUrl);
      final loggedIn = _isHtmlLoggedIn(filmHtml);
      final ratingLocked = _isRatingLocked(filmHtml);
      final ratingPct = _parseAveragePct(filmHtml);
      final userStars =
          (loggedIn && !ratingLocked) ? _parseUserStars(filmHtml) : null;
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final info = CsfdTitleInfo(
        csfdUrl: normalizedFinal,
        ratingPct: ratingPct,
        userStars: userStars,
        expiresAtSec: nowSec + _cacheTtlSec,
        fetchedWithAuth: loggedIn,
        isRatingLocked: ratingLocked,
      );

      if (!isBackgroundPrefetch) {
        _prefetchHitAnubis = false;
      }

      LogService.instance.log(
        'CSFD',
        '${isBackgroundPrefetch ? "PREFETCH" : "DETAIL"} parsed: url=$normalizedFinal | '
            'urlFromRam=$usedKnownUrl | anubis=$detAnubis | loggedIn=$loggedIn | '
            'locked=$ratingLocked | avg=${ratingPct ?? "null"}% | userStars=${userStars ?? "null"}',
      );

      _putRamTitleCache(cacheKey, info);

      if (persistToDisk) {
        final cache = storage.loadCsfdMatchCache();
        cache[cacheKey] = info.toJson();
        await storage.saveCsfdMatchCache(cache);
      }
      return info;
    } catch (e) {
      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        isBackgroundPrefetch ? 'prefetch' : 'search',
        null,
        sw.elapsedMilliseconds,
        error: e.toString(),
      );
      return null;
    }
  }

  /// Jednovláknové tiché přednačítání do RAM cache (max 120 položek, 0 MB na disku).
  /// Běží pouze pokud má uživatel zapnuté ČSFD a už existuje vyřešená Anubis/session cookie.
  Future<void> prefetchCsfdRatings(
    StorageService storage,
    List<MediaItem> items, {
    int maxItems = 10,
  }) async {
    final enabled =
        storage.loadShowCsfdRating() || storage.loadCsfdStarRatingEnabled();
    if (!enabled) return;
    if (!_hasResolvedSessionOrAnubisCookie(storage)) return;
    if (items.isEmpty || maxItems <= 0) return;

    final wantAuth = isLoggedIn(storage);
    int added = 0;

    for (final item in items) {
      if (added >= maxItems) break;
      if (item.id <= 0) continue;
      final cacheKey = '${item.mediaType}:${item.id}';
      if (_prefetchQueuedKeys.contains(cacheKey) ||
          _inFlightLookups.containsKey(cacheKey)) {
        continue;
      }
      // Kontrola RAM i diskové cache (při zásahu na disku jen povýší do RAM, nestahuje z webu)
      final cached = getCachedTitle(
        storage,
        mediaType: item.mediaType,
        tmdbId: item.id,
        requireAuth: wantAuth,
      );
      if (cached != null) continue;

      _prefetchQueue.add(item);
      _prefetchQueuedKeys.add(cacheKey);
      added++;
    }

    if (added > 0 && !_prefetchWorkerRunning) {
      unawaited(_runPrefetchQueue(storage));
    }
  }

  Future<void> _runPrefetchQueue(StorageService storage) async {
    if (_prefetchWorkerRunning) return;
    _prefetchWorkerRunning = true;
    _prefetchHitAnubis = false;
    try {
      // Krátká pauza na začátku, aby první vykreslení HomeScreen běželo čistě na 120 Hz
      await Future<void>.delayed(_prefetchDelay);

      while (_prefetchQueue.isNotEmpty) {
        final enabled =
            storage.loadShowCsfdRating() || storage.loadCsfdStarRatingEnabled();
        if (!enabled || !_hasResolvedSessionOrAnubisCookie(storage)) {
          cancelPrefetch();
          break;
        }
        if (_prefetchHitAnubis) {
          cancelPrefetch();
          break;
        }

        final item = _prefetchQueue.removeFirst();
        final cacheKey = '${item.mediaType}:${item.id}';
        _prefetchQueuedKeys.remove(cacheKey);

        final wantAuth = isLoggedIn(storage);
        if (getCachedTitle(
              storage,
              mediaType: item.mediaType,
              tmdbId: item.id,
              requireAuth: wantAuth,
            ) !=
            null) {
          continue;
        }
        if (_inFlightLookups.containsKey(cacheKey)) continue;

        await _startLookup(
          storage,
          cacheKey: cacheKey,
          titleCs: item.title,
          titleOrig: item.originalTitle,
          year: item.year,
          mediaType: item.mediaType,
          tmdbId: item.id,
          knownFilmUrl: _ramUrlMap[cacheKey],
          persistToDisk: false,
          isBackgroundPrefetch: true,
        );

        if (_prefetchHitAnubis) {
          cancelPrefetch();
          break;
        }

        if (_prefetchQueue.isNotEmpty) {
          await Future<void>.delayed(_prefetchDelay);
        }
      }
    } finally {
      _prefetchWorkerRunning = false;
    }
  }

  /// Zpracuje odpověď (případně Nette JSON `{snippets: ...}`) a zjistí aktuální hvězdičky.
  static (String htmlForParse, int? parsedPct, int? parsedStars)
      _inspectRateResponse(String rawBody) {
    var htmlScope = rawBody;
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map) {
        final buf = StringBuffer();
        if (decoded['snippets'] is Map) {
          for (final v in (decoded['snippets'] as Map).values) {
            if (v != null) buf.write(v.toString());
          }
        }
        if (decoded['html'] != null) buf.write(decoded['html'].toString());
        if (buf.isNotEmpty) htmlScope = buf.toString();
      }
    } catch (_) {}

    final pct = _parseAveragePct(htmlScope);
    final stars = _extractMyRatingSlice(htmlScope).isNotEmpty
        ? _parseUserStars(htmlScope)
        : null;
    return (htmlScope, pct, stars);
  }

  /// Odešle hodnocení na ČSFD stupnicí `0–100` (`stars * 20`: `0` = Odpad!, `20` = 1 ★, ..., `100` = 5 ★,
  /// `-1` = smazat) včetně přesného `secureHandle` tokenu z odkazu `data-rating="${stars * 20}"`.
  /// Po odeslání vždy vynuceně obchází RAM cache (`forceRefresh: true`), aby ze serveru ověřil skutečný stav.
  Future<CsfdTitleInfo> rateTitle(
    StorageService storage,
    String csfdUrl,
    int stars, {
    String? cacheKey,
    bool forceRefresh = true,
  }) async {
    if (!isLoggedIn(storage)) {
      throw Exception('Pro hodnocení se nejprve přihlaste na ČSFD.cz.');
    }

    final sw = Stopwatch()..start();
    try {
      final prehledUrl = _normalizePrehledUrl(csfdUrl);
      var cookies = await _ensureSessionCookies(storage);
      var (st, filmHtml, jar1, resolvedUrl, anubisHit) =
          await _getWithAnubis(
        storage,
        prehledUrl,
        cookies,
        noCache: true,
      );
      cookies = jar1;
      final effectivePageUrl = _normalizePrehledUrl(resolvedUrl);

      if (cacheKey != null && cacheKey.isNotEmpty) {
        _ramUrlMap[cacheKey] = effectivePageUrl;
      }

      var filmLogged = _isHtmlLoggedIn(filmHtml);
      LogService.instance.log(
        'CSFD',
        'RATE GET: HTTP $st | url=$effectivePageUrl | anubis=$anubisHit | '
            'loggedIn=$filmLogged | cookies=${_formatCookieNames(cookies)}',
      );

      if (st >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'rate',
          st,
          sw.elapsedMilliseconds,
          error: 'GET /prehled/ selhal (HTTP $st)',
        );
        throw Exception(
          'Nepodařilo se načíst stránku filmu na ČSFD (HTTP $st).',
        );
      }

      if (!filmLogged) {
        LogService.instance.log(
          'CSFD',
          'RATE relace vypršela – spouštím automatické obnovení přihlášení',
        );
        cookies = await _ensureSessionCookies(storage, forceRefresh: true);
        if (!isLoggedIn(storage)) {
          throw Exception('Relace ČSFD vypršela, přihlaste se prosím znovu.');
        }
        (st, filmHtml, jar1, resolvedUrl, _) = await _getWithAnubis(
          storage,
          prehledUrl,
          cookies,
          noCache: true,
        );
        cookies = jar1;
        if (!_isHtmlLoggedIn(filmHtml)) {
          throw Exception('Relace ČSFD vypršela, přihlaste se prosím znovu.');
        }
      }

      final formSnippet = _extractFormStarsSnippet(filmHtml, maxLen: 600);
      LogService.instance.log(
        'CSFD',
        'RATE HTML snippet (form-stars-add): $formSnippet',
      );

      if (_isRatingLocked(filmHtml)) {
        final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final lockedInfo = CsfdTitleInfo(
          csfdUrl: effectivePageUrl,
          ratingPct: _parseAveragePct(filmHtml),
          userStars: null,
          expiresAtSec: nowSec + _cacheTtlSec,
          fetchedWithAuth: true,
          isRatingLocked: true,
        );
        if (cacheKey != null && cacheKey.isNotEmpty) {
          _putRamTitleCache(cacheKey, lockedInfo);
          final cache = storage.loadCsfdMatchCache();
          cache[cacheKey] = lockedInfo.toJson();
          await storage.saveCsfdMatchCache(cache);
        }
        sw.stop();
        LogService.instance.log(
          'CSFD',
          'RATE zamčeno: titul má my-rating-disabled / hodnocení zamčeno',
        );
        throw Exception('Hodnocení tohoto titulu je na ČSFD zamčeno.');
      }

      final myRatingSlice = _extractMyRatingSlice(filmHtml);
      if (myRatingSlice.isEmpty && !filmHtml.contains('form-stars-add')) {
        sw.stop();
        LogService.instance.log(
          'CSFD',
          'RATE nedostupné: titul nemá na ČSFD aktivní formulář hodnocení',
        );
        throw Exception('Titul zatím nelze na ČSFD hodnotit.');
      }

      final int csfdRating = stars < 0 ? -1 : stars.clamp(0, 5) * 20;
      final originUrl = Uri.parse(effectivePageUrl).origin;
      final ratingForm =
          _parseForm(filmHtml, effectivePageUrl, isLoginForm: false);
      final realStarHref =
          _extractRealStarHref(filmHtml, effectivePageUrl, stars);
      final String secureHandleVal = stars < 0
          ? _extractDeleteSecureHandle(filmHtml)
          : _extractSecureHandleForRating(filmHtml, csfdRating);

      int postSt;
      String postHtml;
      Map<String, String> jarAfter;
      String? redirectLoc;
      List<String> sentCookies;
      String targetUrlUsed;

      final hasRealFormAction = ratingForm.found ||
          ratingForm.actionUrl != effectivePageUrl ||
          ratingForm.hiddenFields.isNotEmpty;

      if (stars < 0 && realStarHref != null && realStarHref.isNotEmpty) {
        targetUrlUsed = realStarHref;
        LogService.instance.log(
          'CSFD',
          'RATE delete href (non-hash): target=$targetUrlUsed',
        );
        var res = await _request(
          'GET',
          targetUrlUsed,
          cookies: cookies,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': effectivePageUrl,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json, text/javascript, */*; q=0.01',
          },
        );
        if (res.status == 405) {
          res = await _request(
            'POST',
            targetUrlUsed,
            cookies: res.jar,
            followRedirects: false,
            headers: {
              'Origin': originUrl,
              'Referer': effectivePageUrl,
              'X-Requested-With': 'XMLHttpRequest',
              'Accept': 'application/json, text/javascript, */*; q=0.01',
            },
          );
        }
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      } else if (hasRealFormAction) {
        final payload = <String, dynamic>{...ratingForm.hiddenFields};
        if (stars < 0) {
          payload['delete'] = '1';
          payload.remove(ratingForm.ratingFieldName);
        } else {
          payload[ratingForm.ratingFieldName] = csfdRating.toString();
        }
        if (secureHandleVal.isNotEmpty) {
          payload['secureHandle'] = secureHandleVal;
          if (payload.containsKey('secure_handle')) {
            payload['secure_handle'] = secureHandleVal;
          }
        }
        if (ratingForm.submitName.isNotEmpty) {
          payload[ratingForm.submitName] = ratingForm.submitValue;
        }

        final actionUri = Uri.parse(ratingForm.actionUrl);
        if (secureHandleVal.isNotEmpty &&
            actionUri.queryParameters.containsKey('secureHandle')) {
          final updatedQp =
              Map<String, String>.from(actionUri.queryParameters);
          updatedQp['secureHandle'] = secureHandleVal;
          targetUrlUsed = actionUri.replace(queryParameters: updatedQp).toString();
        } else {
          targetUrlUsed = ratingForm.actionUrl;
        }

        LogService.instance.log(
          'CSFD',
          'RATE POST form: action=$targetUrlUsed | hidden=${ratingForm.hiddenNames} | '
              'ratingField=${ratingForm.ratingFieldName} | rating=$csfdRating (stars=$stars) | '
              'secureHandleFound=${secureHandleVal.isNotEmpty} (len=${secureHandleVal.length}) | '
              'csrfFound=${ratingForm.hasCsrfToken} (len=${ratingForm.csrfTokenLen}) | '
              'payloadKeys=${payload.keys.toList()}',
        );

        final res = await _request(
          'POST',
          targetUrlUsed,
          cookies: cookies,
          formData: payload,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': effectivePageUrl,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json, text/javascript, */*; q=0.01',
          },
        );
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      } else if (realStarHref != null && realStarHref.isNotEmpty) {
        targetUrlUsed = realStarHref;
        LogService.instance.log(
          'CSFD',
          'RATE star href (non-hash): target=$targetUrlUsed | rating=$csfdRating (stars=$stars)',
        );
        var res = await _request(
          'GET',
          targetUrlUsed,
          cookies: cookies,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': effectivePageUrl,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json, text/javascript, */*; q=0.01',
          },
        );
        if (res.status == 405) {
          res = await _request(
            'POST',
            targetUrlUsed,
            cookies: res.jar,
            followRedirects: false,
            headers: {
              'Origin': originUrl,
              'Referer': effectivePageUrl,
              'X-Requested-With': 'XMLHttpRequest',
              'Accept': 'application/json, text/javascript, */*; q=0.01',
            },
          );
        }
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      } else if (secureHandleVal.isNotEmpty) {
        final hasRatingFormSignal = filmHtml.contains('ratingForm');
        final targetUri = hasRatingFormSignal
            ? Uri.parse(effectivePageUrl).replace(
                queryParameters: {
                  'do': 'ratingForm-submit',
                  'secureHandle': secureHandleVal,
                },
              )
            : Uri.parse(effectivePageUrl);
        targetUrlUsed = targetUri.toString();
        final payload = <String, dynamic>{
          if (stars < 0)
            'delete': '1'
          else
            'rating': csfdRating.toString(),
          'secureHandle': secureHandleVal,
        };
        LogService.instance.log(
          'CSFD',
          'RATE POST /prehled/ (secureHandle fallback): action=$targetUrlUsed | '
              'rating=$csfdRating (stars=$stars) | secureHandleLen=${secureHandleVal.length} | '
              'payloadKeys=${payload.keys.toList()}',
        );
        final res = await _request(
          'POST',
          targetUrlUsed,
          cookies: cookies,
          formData: payload,
          followRedirects: false,
          headers: {
            'Origin': originUrl,
            'Referer': effectivePageUrl,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json, text/javascript, */*; q=0.01',
          },
        );
        postSt = res.status;
        postHtml = res.html;
        jarAfter = res.jar;
        redirectLoc = res.location;
        sentCookies = res.sentCookieNames;
      } else {
        sw.stop();
        LogService.instance.log(
          'CSFD',
          'RATE chyba: nenalezen platný formulář ani non-hash endpoint / secureHandle (rating=$csfdRating)',
        );
        throw Exception('Titul zatím nelze na ČSFD hodnotit.');
      }

      LogService.instance.log(
        'CSFD',
        'RATE odpověď: HTTP $postSt | target=$targetUrlUsed | Location=${_cleanLocationForLog(redirectLoc)} | '
            'sentCookies=$sentCookies | jarAfter=${_formatCookieNames(jarAfter)} | '
            'snippet="${_extractErrorSnippet(postHtml)}"',
      );

      if (postSt >= 300 &&
          postSt < 400 &&
          redirectLoc != null &&
          redirectLoc.isNotEmpty) {
        final (_, followHtml, followJar, _) = await _followRedirectChain(
          storage,
          startUrl: targetUrlUsed,
          initialLocation: redirectLoc,
          cookies: jarAfter,
          referer: effectivePageUrl,
        );
        postHtml = followHtml;
        jarAfter = followJar;
      }

      if (postSt >= 400) {
        sw.stop();
        LogService.instance.logApi(
          'CSFD',
          'rate',
          postSt,
          sw.elapsedMilliseconds,
          error: 'HTTP $postSt',
        );
        throw Exception('Odeslání hodnocení na ČSFD selhalo (HTTP $postSt).');
      }

      if (jarAfter.isNotEmpty && !_cookiesEqual(cookies, jarAfter)) {
        await _saveSharedCookies(storage, jarAfter, saveAuth: true);
      }

      // Vynucené obejití RAM cache ihned po POSTu pro ověření reálného stavu na serveru
      if (cacheKey != null && cacheKey.isNotEmpty) {
        _ramTitleCache.remove(cacheKey);
      }
      _removeRamEntriesForUrl(effectivePageUrl);

      final int? expectedStars = stars < 0 ? null : stars.clamp(0, 5);
      var (_, parsedPct, snippetStars) = _inspectRateResponse(postHtml);
      int? verifiedStars = snippetStars;
      bool verifiedLocked = false;
      bool confirmedByServer = false;

      if (forceRefresh ||
          !((stars < 0 &&
                  postHtml.contains('my-rating') &&
                  snippetStars == null) ||
              (expectedStars != null && snippetStars == expectedStars))) {
        final (vSt, vHtml, vJar, _, _) = await _getWithAnubis(
          storage,
          effectivePageUrl,
          jarAfter,
          referer: effectivePageUrl,
          noCache: true,
        );
        if (vJar.isNotEmpty && !_cookiesEqual(jarAfter, vJar)) {
          jarAfter = vJar;
          await _saveSharedCookies(storage, jarAfter, saveAuth: true);
        }
        if (vSt < 400) {
          parsedPct = _parseAveragePct(vHtml) ?? parsedPct;
          verifiedLocked = _isRatingLocked(vHtml);
          verifiedStars = verifiedLocked ? null : _parseUserStars(vHtml);
          confirmedByServer = !verifiedLocked && verifiedStars == expectedStars;
          LogService.instance.log(
            'CSFD',
            'RATE ověření na /prehled/ (forceRefresh=$forceRefresh): HTTP $vSt | '
                'expected=$expectedStars | actual=$verifiedStars | snippetStars=$snippetStars | '
                'locked=$verifiedLocked | confirmed=$confirmedByServer',
          );
          if (!confirmedByServer) {
            LogService.instance.log(
              'CSFD',
              'RATE verify HTML snippet: ${_extractFormStarsSnippet(vHtml, maxLen: 600)}',
            );
          }
        }
      } else {
        confirmedByServer = true;
        LogService.instance.log(
          'CSFD',
          'RATE potvrzeno přímo z odpovědi: expected=$expectedStars | actual=$verifiedStars',
        );
      }

      sw.stop();
      LogService.instance.logApi(
        'CSFD',
        'rate',
        postSt,
        sw.elapsedMilliseconds,
        error: confirmedByServer ? null : 'Hodnocení se nepropsalo na ČSFD',
      );

      if (!confirmedByServer) {
        throw Exception(
          'Hodnocení se na ČSFD nepotvrdilo (zkontrolujte přihlášení nebo diagnostický log).',
        );
      }

      final finalAvgPct = parsedPct ?? _parseAveragePct(filmHtml);
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final updated = CsfdTitleInfo(
        csfdUrl: effectivePageUrl,
        ratingPct: finalAvgPct,
        userStars: verifiedStars,
        expiresAtSec: nowSec + _cacheTtlSec,
        fetchedWithAuth: true,
        isRatingLocked: verifiedLocked,
      );

      if (cacheKey != null && cacheKey.isNotEmpty) {
        _putRamTitleCache(cacheKey, updated);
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