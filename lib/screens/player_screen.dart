import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../models/models.dart';
import 'html_utils.dart';
import 'storage_service.dart';
import 'stream_parser.dart';

class PrehrajtoService {
  static const String baseUrl = 'https://prehraj.to';
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const int _cookieTtlSec = 6 * 3600;

  static final RegExp _aTagRe =
      RegExp(r'<a\b([^>]*)>(.*?)</a>', caseSensitive: false, dotAll: true);
  static final RegExp _hrefRe = RegExp(
      r'''href\s*=\s*(?:["']([^"']*)["']|([^\s>]+))''',
      caseSensitive: false);
  static final RegExp _headerLinksRe = RegExp(
    r'''<ul\b[^>]*class\s*=\s*["'][^"']*header__links[^"']*["'][^>]*>(.*?)</ul>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _colorGreenRe = RegExp(
    r'''<span\b[^>]*class\s*=\s*["'][^"']*color-green[^"']*["'][^>]*>(.*?)</span>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _linkCardRe = RegExp(
    r'''<a\b(?=[^>]*class\s*=\s*["'][^"']*video--link[^"']*["'])(?=[^>]*href\s*=\s*["']([^"']+)["'])[^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _titleTagRe = RegExp(
    r'''<h3\b[^>]*class\s*=\s*["'][^"']*video__title[^"']*["'][^>]*>(.*?)</h3>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _sizeTagRe = RegExp(
    r'''<div\b[^>]*class\s*=\s*["'][^"']*video__tag--size[^"']*["'][^>]*>(.*?)</div>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _sizeValueRe = RegExp(
      r'([\d.,]+)\s*(TB|GB|GiB|MB|MiB|KB|KiB|B)\b',
      caseSensitive: false);
  static final RegExp _scriptTagRe = RegExp(
      r'<script\b[^>]*>(.*?)</script>',
      caseSensitive: false,
      dotAll: true);
  static final RegExp _sourcesVarRe = RegExp(
    r'(?:var\s+)?sources\s*[:=]\s*(\[.*?\])(?:\s*;|\s*,|\s*\n)',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _sourceTagRe =
      RegExp(r'<source\b([^>]*)>', caseSensitive: false, dotAll: true);
  static final List<RegExp> _videoPatterns = [
    RegExp(r'''file\s*:\s*["']([^"']+\.(?:mp4|mkv|avi|m3u8|ts)[^"']*)["']''',
        caseSensitive: false),
    RegExp(r'''src\s*:\s*["']([^"']+\.(?:mp4|mkv|avi|m3u8|ts)[^"']*)["']''',
        caseSensitive: false),
    RegExp(r'"file"\s*:\s*"([^"]+\.(?:mp4|mkv|avi|m3u8|ts)[^"]*)"',
        caseSensitive: false),
    RegExp(
        r'''<source[^>]+src=["']([^"']+\.(?:mp4|mkv|avi|m3u8|ts)[^"']*)["']''',
        caseSensitive: false),
    RegExp(
        r'''["']?(https?://[^"'>\s]+\.(?:mp4|mkv|avi|m3u8|ts)(?:\?[^"'>\s]*)?)["']?''',
        caseSensitive: false),
  ];
  static final RegExp _directChunkVideoRe = RegExp(
    r'''https?:(?:\\/|/){2}[^"'>\s]+(?:\.(?:mp4|mkv|m3u8)|cdn)[^"'>\s]*''',
    caseSensitive: false,
  );
  static final RegExp _tracksVarRe = RegExp(
      r'var\s+tracks\s*=\s*(\[.*?\])\s*;',
      caseSensitive: false,
      dotAll: true);
  static final RegExp _videoLinkHrefRe = RegExp(
    r'''<a\b[^>]*class\s*=\s*["'][^"']*video--link[^"']*["'][^>]*href\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _res4kRe = RegExp(r'\b(?:2160p?|4k|uhd)\b');
  static final RegExp _res1440Re = RegExp(r'\b1440p?\b');
  static final RegExp _res1080Re = RegExp(r'\b1080p?\b');
  static final RegExp _res720Re = RegExp(r'\b720p?\b');
  static final RegExp _res480Re = RegExp(r'\b480p?\b');
  static final RegExp _res360Re = RegExp(r'\b360p?\b');
  static final RegExp _resNumRe = RegExp(r'\b(\d{3,4})p\b');
  static final RegExp _jsKeysRe =
      RegExp(r'([{,]\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:');
  static final RegExp _jsSingleQRe = RegExp(r"'([^'\\]*(?:\\.[^'\\]*)*)'");
  static final RegExp _jsTrailingCommaRe = RegExp(r',\s*([\]}])');
  static final RegExp _objBlockRe = RegExp(r'\{([^{}]+)\}', dotAll: true);
  static final RegExp _objFileRe = RegExp(
      r'''["']?(?:file|src|url)["']?\s*:\s*["']([^"']+)["']''',
      caseSensitive: false);
  static final RegExp _objLabelRe = RegExp(
      r'''["']?(?:label|res|quality|size)["']?\s*:\s*["']([^"']*)["']''',
      caseSensitive: false);
  static final RegExp _trackSrcRe =
      RegExp(r'''["']?src["']?\s*:\s*["']([^"']+)["']''');
  static final RegExp _trackLabelRe =
      RegExp(r'''["']?label["']?\s*:\s*["']([^"']*)["']''');
  static final RegExp _trackLangRe =
      RegExp(r'''["']?srclang["']?\s*:\s*["']([^"']*)["']''');
  static final RegExp _hasSourcesRe = RegExp(r'(?:var\s+)?sources\s*[:=]\s*\[');
  static final RegExp _attrSrcRe =
      RegExp(r'''src\s*=\s*["']([^"']+)["']''', caseSensitive: false);
  static final RegExp _attrLabelRe = RegExp(
      r'''(?:label|res|title|size)\s*=\s*["']([^"']*)["']''',
      caseSensitive: false);
  static final RegExp _videoSrcTagRe = RegExp(
      r'''<video\b[^>]*src\s*=\s*["']([^"']+)["']''',
      caseSensitive: false);
  static final RegExp _isoDateAttrRe =
      RegExp(r'(\d{4}-\d{2}-\d{2}(?:[T\s]\d{2}:\d{2}(?::\d{2})?)?)');

  final StorageService _storage;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(milliseconds: 3500),
      receiveTimeout: const Duration(seconds: 6),
      sendTimeout: const Duration(seconds: 6),
      headers: {
        'User-Agent': userAgent,
        'Accept-Language': 'cs,sk;q=0.9,en;q=0.8',
      },
    ),
  );

  Map<String, dynamic>? _memSession;

  PrehrajtoService(this._storage);

  String _credFingerprint(String email, String password) =>
      sha256.convert(utf8.encode('$email\x00$password')).toString();

  Map<String, dynamic>? _loadSession(String email, String password) {
    final fp = _credFingerprint(email, password);
    final raw = _memSession ?? _storage.loadPrehrajtoSession();
    if (raw == null || raw['cred'] != fp) return null;
    final ts = (raw['timestamp'] as num?)?.toInt() ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (now - ts > _cookieTtlSec) return null;
    final cookies = raw['cookies'];
    if (cookies is! Map) return null;
    return {
      'cred': fp,
      'timestamp': ts,
      'cookies': cookies.map((k, v) => MapEntry(k.toString(), v.toString())),
      'logged_in': raw['logged_in'] == true,
      'premium': raw['premium'] == true,
      'status_text': (raw['status_text'] ?? '').toString(),
    };
  }

  Future<void> _saveSession(
    String email,
    String password,
    Map<String, String> cookies,
    bool loggedIn,
    bool premium,
    String statusText,
  ) async {
    final data = {
      'cred': _credFingerprint(email, password),
      'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'cookies': cookies,
      'logged_in': loggedIn,
      'premium': premium,
      'status_text': statusText,
    };
    _memSession = data;
    await _storage.savePrehrajtoSession(data);
  }

  Future<void> clearSession() async {
    _memSession = null;
    await _storage.savePrehrajtoSession(null);
  }

  void _mergeSetCookies(
    List<String>? setCookieHeaders,
    Map<String, String> jar,
  ) {
    if (setCookieHeaders == null) return;
    for (final line in setCookieHeaders) {
      final firstPart = line.split(';').first.trim();
      final eq = firstPart.indexOf('=');
      if (eq > 0) {
        final name = firstPart.substring(0, eq).trim();
        final val = firstPart.substring(eq + 1).trim();
        if (name.isNotEmpty) jar[name] = val;
      }
    }
  }

  Future<
      (
        int,
        Map<String, List<String>>,
        Uint8List,
        Map<String, String>,
        String
      )> requestEx(
    String method,
    String url, {
    dynamic data,
    Map<String, String>? cookies,
    Map<String, String>? headers,
    bool allowRedirects = true,
    Duration? timeout,
    bool streamProbe = false,
  }) async {
    final jar = Map<String, String>.from(cookies ?? const {});
    var currentUrl = url;
    var currentMethod = method.toUpperCase();
    dynamic currentData = data;

    for (int hop = 0; hop <= 5; hop++) {
      final reqHeaders = <String, String>{
        'User-Agent': userAgent,
        'Accept-Language': 'cs,sk;q=0.9,en;q=0.8',
        ...?headers,
      };
      if (jar.isNotEmpty) {
        reqHeaders['Cookie'] =
            jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
      }
      if (currentData is Map<String, dynamic>) {
        reqHeaders.putIfAbsent('Content-Type',
            () => 'application/x-www-form-urlencoded; charset=UTF-8');
        currentData = currentData.entries
            .map((e) =>
                '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value.toString())}')
            .join('&');
      }

      if (streamProbe) {
        final resp = await _dio.request<ResponseBody>(
          currentUrl,
          data: currentData,
          options: Options(
            method: currentMethod,
            headers: reqHeaders,
            followRedirects: false,
            receiveTimeout: timeout,
            sendTimeout: timeout,
            responseType: ResponseType.stream,
            validateStatus: (s) => s != null && s < 600,
          ),
        );
        _mergeSetCookies(resp.headers['set-cookie'], jar);
        final status = resp.statusCode ?? 0;
        try {
          await resp.data?.stream.listen((_) {}).cancel();
        } catch (_) {}

        if (allowRedirects && status >= 300 && status < 400 && hop < 5) {
          final loc = resp.headers.value('location');
          if (loc != null && loc.isNotEmpty) {
            currentUrl = Uri.parse(currentUrl).resolve(loc).toString();
            if (status == 301 || status == 302 || status == 303) {
              currentMethod = 'GET';
              currentData = null;
            }
            continue;
          }
        }
        return (status, resp.headers.map, Uint8List(0), jar, currentUrl);
      } else {
        final resp = await _dio.request<List<int>>(
          currentUrl,
          data: currentData,
          options: Options(
            method: currentMethod,
            headers: reqHeaders,
            followRedirects: false,
            receiveTimeout: timeout,
            sendTimeout: timeout,
            responseType: ResponseType.bytes,
            validateStatus: (s) => s != null && s < 600,
          ),
        );
        _mergeSetCookies(resp.headers['set-cookie'], jar);
        final status = resp.statusCode ?? 0;

        if (allowRedirects && status >= 300 && status < 400 && hop < 5) {
          final loc = resp.headers.value('location');
          if (loc != null && loc.isNotEmpty) {
            currentUrl = Uri.parse(currentUrl).resolve(loc).toString();
            if (status == 301 || status == 302 || status == 303) {
              currentMethod = 'GET';
              currentData = null;
            }
            continue;
          }
        }
        final bytes = Uint8List.fromList(resp.data ?? const []);
        return (status, resp.headers.map, bytes, jar, currentUrl);
      }
    }
    throw Exception('Přehraj.to: příliš mnoho přesměrování.');
  }

  /// Proudové čtení HTML stránky s okamžitým ukončením spojení po nalezení přímé video URL (.mp4 / cdn).
  Future<(int, String, Map<String, String>, String)>
      _fetchPageStreamedUntilVideo(
    String url, {
    Map<String, String>? cookies,
    bool preferCz = true,
  }) async {
    final jar = Map<String, String>.from(cookies ?? const {});
    var currentUrl = url;

    for (int hop = 0; hop <= 5; hop++) {
      final reqHeaders = <String, String>{
        'User-Agent': userAgent,
        'Accept-Language': 'cs,sk;q=0.9,en;q=0.8',
      };
      if (jar.isNotEmpty) {
        reqHeaders['Cookie'] =
            jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
      }

      final resp = await _dio.get<ResponseBody>(
        currentUrl,
        options: Options(
          headers: reqHeaders,
          followRedirects: false,
          responseType: ResponseType.stream,
          validateStatus: (s) => s != null && s < 600,
        ),
      );
      _mergeSetCookies(resp.headers['set-cookie'], jar);
      final status = resp.statusCode ?? 0;

      if (status >= 300 && status < 400 && hop < 5) {
        try {
          await resp.data?.stream.listen((_) {}).cancel();
        } catch (_) {}
        final loc = resp.headers.value('location');
        if (loc != null && loc.isNotEmpty) {
          currentUrl = Uri.parse(currentUrl).resolve(loc).toString();
          continue;
        }
      }

      final bodyStream = resp.data?.stream;
      if (bodyStream == null) {
        return (status, '', jar, currentUrl);
      }

      final builder = BytesBuilder(copy: false);
      final completer = Completer<String>();
      StreamSubscription<Uint8List>? sub;
      var finished = false;

      void finishWith(String html) {
        if (finished) return;
        finished = true;
        unawaited(sub?.cancel().catchError((_) {}));
        if (!completer.isCompleted) {
          completer.complete(html);
        }
      }

      sub = bodyStream.listen(
        (chunk) {
          if (finished) return;
          builder.add(chunk);
          final chunkText = utf8.decode(chunk, allowMalformed: true);
          final shouldScan = _directChunkVideoRe.hasMatch(chunkText) ||
              chunkText.contains('sources') ||
              chunkText.contains('</script>') ||
              chunkText.contains('<source');
          if (shouldScan) {
            final partialHtml =
                utf8.decode(builder.toBytes(), allowMalformed: true);
            // Pokud stránka používá pole `sources = [...]`, počkáme na jeho konec,
            // abychom místo prvního 360p zdroje vždy získali 1080p/4K kvalitu.
            final waitingSourcesArray = _hasSourcesRe.hasMatch(partialHtml) &&
                !_sourcesVarRe.hasMatch(partialHtml);
            if (!waitingSourcesArray) {
              final (videoUrl, _) =
                  extractMediaLinks(partialHtml, preferCz: preferCz);
              if (videoUrl != null && videoUrl.isNotEmpty) {
                finishWith(partialHtml);
                return;
              }
            }
          }
          if (builder.length >= 1536 * 1024) {
            finishWith(utf8.decode(builder.takeBytes(), allowMalformed: true));
          }
        },
        onError: (Object err, StackTrace st) {
          if (finished) return;
          finished = true;
          if (!completer.isCompleted) {
            if (builder.length > 0) {
              completer.complete(
                utf8.decode(builder.takeBytes(), allowMalformed: true),
              );
            } else {
              completer.completeError(err, st);
            }
          }
        },
        onDone: () {
          if (finished) return;
          finishWith(utf8.decode(builder.takeBytes(), allowMalformed: true));
        },
        cancelOnError: false,
      );

      final html = await completer.future;
      return (status, html, jar, currentUrl);
    }

    throw Exception('Přehraj.to: příliš mnoho přesměrování.');
  }

  (bool, bool, String) _parseAccountHtml(String htmlText) {
    var loggedIn = false;
    for (final m in _aTagRe.allMatches(htmlText)) {
      final attrs = m.group(1) ?? '';
      final inner = HtmlUtils.stripHtml(m.group(2) ?? '').toLowerCase();
      final hrefM = _hrefRe.firstMatch(attrs);
      final href = ((hrefM?.group(1) ?? hrefM?.group(2) ?? '')).toLowerCase();
      if (href.contains('logout') ||
          href.contains('odhlas') ||
          inner.contains('odhlás') ||
          inner.contains('odhlas')) {
        loggedIn = true;
        break;
      }
    }

    var premium = false;
    var statusText = '';
    final linksM = _headerLinksRe.firstMatch(htmlText);
    if (linksM != null) {
      final greenM = _colorGreenRe.firstMatch(linksM.group(1) ?? '');
      if (greenM != null) {
        premium = true;
        loggedIn = true;
        statusText = HtmlUtils.stripHtml(greenM.group(1) ?? '');
      }
    }
    return (loggedIn, premium, statusText);
  }

  Future<Map<String, dynamic>> login(
    String email,
    String password, {
    Duration? timeout,
  }) async {
    final (_, _, _, c1, _) =
        await requestEx('GET', '$baseUrl/', timeout: timeout);

    final (_, _, _, c2, _) = await requestEx(
      'POST',
      '$baseUrl/?frm=loginDialog-login-loginForm',
      data: {
        'password': password,
        'email': email,
        'remember_login': 'on',
        'login': 'Prihlásiť sa',
        '_do': 'loginDialog-login-loginForm-submit',
      },
      cookies: c1,
      headers: const {
        'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'application/json',
      },
      timeout: timeout,
    );

    final (_, _, body, c3, _) = await requestEx(
      'POST',
      '$baseUrl/',
      data: '',
      cookies: c2,
      timeout: timeout,
    );

    final htmlText = utf8.decode(body, allowMalformed: true);
    final (loggedIn, premium, statusText) = _parseAccountHtml(htmlText);
    return {
      'logged_in': loggedIn,
      'premium': premium,
      'status_text': statusText,
      'cookies': c3,
    };
  }

  Future<Map<String, dynamic>?> ensureSession(
    AppSettings settings, {
    bool forceRefresh = false,
    Duration? timeout,
  }) async {
    if (!settings.hasPrehrajtoCreds) return null;
    final email = settings.prehrajtoEmail.trim();
    final password = settings.prehrajtoPassword;

    if (!forceRefresh) {
      final cached = _loadSession(email, password);
      if (cached != null &&
          ((cached['logged_in'] == true) || (cached['premium'] == true)) &&
          (cached['cookies'] as Map).isNotEmpty) {
        return cached;
      }
    }

    try {
      final status = await login(email, password, timeout: timeout);
      if (status['logged_in'] == true || status['premium'] == true) {
        await _saveSession(
          email,
          password,
          Map<String, String>.from(status['cookies'] as Map),
          status['logged_in'] == true,
          status['premium'] == true,
          (status['status_text'] ?? '').toString(),
        );
        return status;
      }
      await clearSession();
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> verifyAccount(AppSettings settings) async {
    final email = settings.prehrajtoEmail.trim();
    final password = settings.prehrajtoPassword;
    if (email.isEmpty || password.isEmpty) {
      throw Exception(
          'Nejprve zadejte e-mail a heslo pro Přehraj.to v nastavení.');
    }
    await clearSession();
    final status = await login(email, password);
    final cookies = Map<String, String>.from(status['cookies'] as Map);
    if (status['premium'] == true) {
      final info = (status['status_text'] as String).isNotEmpty
          ? status['status_text'] as String
          : 'Aktivní';
      await _saveSession(email, password, cookies, true, true, info);
      return {
        'ok': true,
        'logged_in': true,
        'premium': true,
        'email': email,
        'info': 'Premium aktivní ($info)',
      };
    }
    if (status['logged_in'] == true) {
      await _saveSession(email, password, cookies, true, false, '');
      return {
        'ok': true,
        'logged_in': true,
        'premium': false,
        'email': email,
        'info': 'Přihlášeno (bez aktivního Premium)',
      };
    }
    return {
      'ok': false,
      'logged_in': false,
      'premium': false,
      'email': email,
      'info': 'Neplatné přihlašovací údaje',
    };
  }

  static int parseSizeBytes(String sizeText) {
    final m = _sizeValueRe.firstMatch(sizeText);
    if (m == null) return 0;
    final numVal = double.tryParse(m.group(1)!.replaceAll(',', '.')) ?? 0.0;
    final unit = m.group(2)!.toUpperCase();
    const mult = {
      'B': 1,
      'KB': 1024,
      'KIB': 1024,
      'MB': 1024 * 1024,
      'MIB': 1024 * 1024,
      'GB': 1024 * 1024 * 1024,
      'GIB': 1024 * 1024 * 1024,
      'TB': 1024 * 1024 * 1024 * 1024,
    };
    return (numVal * (mult[unit] ?? 1)).round();
  }

  static DateTime? _extractDateFromCard(String innerHtml) {
    final m = _isoDateAttrRe.firstMatch(innerHtml);
    if (m == null) return null;
    return DateTime.tryParse(m.group(1)!.replaceFirst(' ', 'T'));
  }

  static List<RawFileEntry> parseSearchResults(String htmlText) {
    final results = <RawFileEntry>[];
    final seenPaths = <String>{};

    for (final m in _linkCardRe.allMatches(htmlText)) {
      final href = HtmlUtils.unescape((m.group(1) ?? '').trim());
      final inner = m.group(2) ?? '';
      final tm = _titleTagRe.firstMatch(inner);
      if (href.isEmpty || tm == null) continue;
      final title = HtmlUtils.stripHtml(tm.group(1));
      if (title.isEmpty) continue;
      final sm = _sizeTagRe.firstMatch(inner);
      final sizeBytes =
          sm != null ? parseSizeBytes(HtmlUtils.stripHtml(sm.group(1))) : 0;
      var ptPath = Uri.tryParse(href)?.path ?? href;
      if (!ptPath.startsWith('/')) ptPath = '/$ptPath';
      if (!seenPaths.add(ptPath)) continue;
      final normName = StreamParser.allowedVideoExtRe.hasMatch(title)
          ? title
          : '$title.mp4';
      results.add(RawFileEntry(
        ident: ptPath,
        ptPath: ptPath,
        name: normName,
        size: sizeBytes,
        source: 'prehrajto',
        uploadedAt: _extractDateFromCard(inner),
      ));
    }

    if (results.isEmpty) {
      final titles = _titleTagRe
          .allMatches(htmlText)
          .map((m) => HtmlUtils.stripHtml(m.group(1)))
          .toList();
      final sizes = _sizeTagRe
          .allMatches(htmlText)
          .map((m) => parseSizeBytes(HtmlUtils.stripHtml(m.group(1))))
          .toList();
      final hrefs = _videoLinkHrefRe
          .allMatches(htmlText)
          .map((m) => HtmlUtils.unescape((m.group(1) ?? '').trim()))
          .toList();
      final count =
          [titles.length, hrefs.length].reduce((a, b) => a < b ? a : b);
      for (int idx = 0; idx < count; idx++) {
        final title = titles[idx];
        final href = hrefs[idx];
        if (title.isEmpty || href.isEmpty) continue;
        var ptPath = Uri.tryParse(href)?.path ?? href;
        if (!ptPath.startsWith('/')) ptPath = '/$ptPath';
        if (!seenPaths.add(ptPath)) continue;
        final sizeBytes = idx < sizes.length ? sizes[idx] : 0;
        final normName = StreamParser.allowedVideoExtRe.hasMatch(title)
            ? title
            : '$title.mp4';
        results.add(RawFileEntry(
          ident: ptPath,
          ptPath: ptPath,
          name: normName,
          size: sizeBytes,
          source: 'prehrajto',
        ));
      }
    }
    return results;
  }

  List<String> _buildQueries({
    String titleCs = '',
    String titleOriginal = '',
    String year = '',
    String mediaType = 'movie',
    int? season,
    int? episode,
  }) {
    final queries = <String>[];
    final seen = <String>{};
    void add(String q) {
      final norm = StreamParser.stripDiacritics(q)
          .replaceAll(StreamParser.multiSpaceRe, ' ')
          .trim();
      if (norm.length < 2) return;
      if (seen.add(norm.toLowerCase())) queries.add(norm);
    }

    final csClean = StreamParser.cleanWebshareQuery(titleCs);
    final origClean = StreamParser.cleanWebshareQuery(titleOriginal);
    if (mediaType == 'tv' && season != null && episode != null) {
      final epTag =
          'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
      if (csClean.isNotEmpty) add('$csClean $epTag');
      if (origClean.isNotEmpty) add('$origClean $epTag');
    } else {
      if (csClean.isNotEmpty) {
        add(year.isNotEmpty ? '$csClean $year' : csClean);
      }
      if (origClean.isNotEmpty) {
        add(year.isNotEmpty ? '$origClean $year' : origClean);
      }
      if (year.isEmpty && queries.isEmpty) {
        add(csClean.isNotEmpty ? csClean : origClean);
      }
    }
    return queries.take(2).toList();
  }

  Future<List<StreamItem>> searchStreams(
    AppSettings settings, {
    String titleCs = '',
    String titleOriginal = '',
    String year = '',
    String mediaType = 'movie',
    int? season,
    int? episode,
    List<String> altTitles = const [],
    int durationSec = 0,
    String vodDate = '',
  }) async {
    if (!settings.hasPrehrajtoCreds) return [];
    final sessionInfo = await ensureSession(
      settings,
      timeout: const Duration(milliseconds: 2500),
    );
    if (sessionInfo == null) return [];

    final queries = _buildQueries(
      titleCs: titleCs,
      titleOriginal: titleOriginal,
      year: year,
      mediaType: mediaType,
      season: season,
      episode: episode,
    );
    if (queries.isEmpty) return [];

    final cookies = Map<String, String>.from(sessionInfo['cookies'] as Map);

    final rawLists = await Future.wait(
      queries.map((q) async {
        try {
          final url = '$baseUrl/hledej/${Uri.encodeComponent(q)}?vp-page=1';
          final (status, _, body, _, _) = await requestEx(
            'GET',
            url,
            cookies: cookies,
            timeout: const Duration(milliseconds: 2800),
          );
          if (status >= 400) return <RawFileEntry>[];
          return parseSearchResults(utf8.decode(body, allowMalformed: true));
        } catch (_) {
          return <RawFileEntry>[];
        }
      }),
    ).timeout(const Duration(milliseconds: 3500), onTimeout: () => []);

    final rawFiles = <RawFileEntry>[];
    for (final lst in rawLists) {
      rawFiles.addAll(lst);
    }
    if (rawFiles.isEmpty) return [];

    const qualMap = {0: 'Auto', 1: '4K', 2: '1080p', 3: '720p'};
    final prefQuality = qualMap[settings.preferredQuality] ?? 'Auto';

    return StreamParser.filterAndSortStreams(
      rawFiles,
      titleCs: titleCs,
      titleOriginal: titleOriginal,
      year: year,
      mediaType: mediaType,
      season: season,
      episode: episode,
      prefQuality: prefQuality,
      prefLangMode: settings.preferredLanguage,
      checkEpisode: true,
      altTitles: altTitles,
      durationSec: durationSec,
      hideDovi: settings.filterDovi,
      hideHdr: settings.filterHdr,
      vodDate: vodDate,
      prioritizePostVod: settings.prioritizePostVod,
    );
  }

  static int _parseResScore(String labelText, String url) {
    final combined = '$labelText $url'.toLowerCase();
    if (_res4kRe.hasMatch(combined)) return 2160;
    if (_res1440Re.hasMatch(combined)) return 1440;
    if (_res1080Re.hasMatch(combined)) return 1080;
    if (_res720Re.hasMatch(combined)) return 720;
    if (_res480Re.hasMatch(combined)) return 480;
    if (_res360Re.hasMatch(combined)) return 360;
    final m = _resNumRe.firstMatch(combined);
    if (m != null) return int.tryParse(m.group(1) ?? '0') ?? 0;
    return 0;
  }

  static String _normalizeVideoUrl(String? rawUrl) {
    var url = HtmlUtils.unescape((rawUrl ?? '').replaceAll(r'\/', '/').trim());
    if (url.isEmpty) return '';
    if (!(url.startsWith('http://') || url.startsWith('https://'))) {
      url = Uri.parse('$baseUrl/').resolve(url).toString();
    }
    return (url.startsWith('http://') || url.startsWith('https://')) ? url : '';
  }

  static List<(int, int, int, String)> _parseSourcesArray(String scriptText) {
    final candidates = <(int, int, int, String)>[];
    for (final m in _sourcesVarRe.allMatches(scriptText)) {
      final rawBlock = m.group(1)!.trim();
      var items = <dynamic>[];
      try {
        final parsed = jsonDecode(rawBlock);
        if (parsed is List) items = parsed;
      } catch (_) {
        try {
          var jsNorm = rawBlock
              .replaceAllMapped(
                  _jsKeysRe, (km) => '${km.group(1)}"${km.group(2)}":')
              .replaceAllMapped(_jsSingleQRe, (qm) => jsonEncode(qm.group(1)))
              .replaceAllMapped(_jsTrailingCommaRe, (cm) => cm.group(1)!);
          final parsed = jsonDecode(jsNorm);
          if (parsed is List) items = parsed;
        } catch (_) {
          items = [];
        }
      }

      if (items.isEmpty) {
        for (final objM in _objBlockRe.allMatches(rawBlock)) {
          final objTxt = objM.group(1)!;
          final fileM = _objFileRe.firstMatch(objTxt);
          if (fileM == null) continue;
          final lblM = _objLabelRe.firstMatch(objTxt);
          items.add({
            'file': fileM.group(1),
            'label': lblM?.group(1) ?? '',
          });
        }
      }

      for (int idx = 0; idx < items.length; idx++) {
        final entry = items[idx];
        if (entry is! Map) continue;
        final rawUrl =
            (entry['file'] ?? entry['src'] ?? entry['url'] ?? '').toString();
        final normUrl = _normalizeVideoUrl(rawUrl);
        if (normUrl.isEmpty) continue;
        final lbl =
            '${entry['label'] ?? ''} ${entry['res'] ?? ''} ${entry['quality'] ?? ''}'
                .trim();
        final resScore = _parseResScore(lbl, normUrl);
        final mp4Bonus = normUrl.toLowerCase().contains('.mp4') ? 1 : 0;
        candidates.add((resScore, mp4Bonus, idx, normUrl));
      }
    }
    return candidates;
  }

  static String? _extractVideoFromScript(String scriptText) {
    final candidates = _parseSourcesArray(scriptText);
    if (candidates.isNotEmpty) {
      candidates.sort((a, b) {
        if (a.$1 != b.$1) return b.$1.compareTo(a.$1);
        if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
        return b.$3.compareTo(a.$3);
      });
      return candidates.first.$4;
    }

    final fallback = <(int, int, int, String)>[];
    int idx = 0;
    for (final pattern in _videoPatterns) {
      for (final m in pattern.allMatches(scriptText)) {
        final normUrl = _normalizeVideoUrl(m.group(1));
        if (normUrl.isEmpty) continue;
        final resScore = _parseResScore('', normUrl);
        final mp4Bonus = normUrl.toLowerCase().contains('.mp4') ? 1 : 0;
        fallback.add((resScore, mp4Bonus, idx, normUrl));
        idx++;
      }
    }
    if (fallback.isNotEmpty) {
      fallback.sort((a, b) {
        if (a.$1 != b.$1) return b.$1.compareTo(a.$1);
        if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
        return b.$3.compareTo(a.$3);
      });
      return fallback.first.$4;
    }
    return null;
  }

  static List<Map<String, String>> _extractTracksFromHtml(String htmlText) {
    final match = _tracksVarRe.firstMatch(htmlText);
    if (match == null) return [];
    final rawBlock = match.group(1)!.trim();
    var tracks = <dynamic>[];
    try {
      final parsed = jsonDecode(rawBlock);
      if (parsed is List) tracks = parsed;
    } catch (_) {
      try {
        final jsNorm = rawBlock
            .replaceAllMapped(
                _jsKeysRe, (km) => '${km.group(1)}"${km.group(2)}":')
            .replaceAllMapped(_jsSingleQRe, (qm) => jsonEncode(qm.group(1)))
            .replaceAllMapped(_jsTrailingCommaRe, (cm) => cm.group(1)!);
        final parsed = jsonDecode(jsNorm);
        if (parsed is List) tracks = parsed;
      } catch (_) {}
    }

    final out = <Map<String, String>>[];
    for (final item in tracks) {
      if (item is Map && (item['src'] ?? '').toString().isNotEmpty) {
        out.add({
          'src': HtmlUtils.unescape(
              item['src'].toString().replaceAll(r'\/', '/').trim()),
          'label': (item['label'] ?? item['srclang'] ?? '').toString().trim(),
          'srclang': (item['srclang'] ?? '').toString().trim().toLowerCase(),
        });
      }
    }

    if (out.isEmpty) {
      for (final objM in _objBlockRe.allMatches(rawBlock)) {
        final objTxt = objM.group(1)!;
        final srcM = _trackSrcRe.firstMatch(objTxt);
        if (srcM == null) continue;
        final lblM = _trackLabelRe.firstMatch(objTxt);
        final langM = _trackLangRe.firstMatch(objTxt);
        out.add({
          'src': HtmlUtils.unescape(
              srcM.group(1)!.replaceAll(r'\/', '/').trim()),
          'label': (lblM?.group(1) ?? '').trim(),
          'srclang': (langM?.group(1) ?? '').trim().toLowerCase(),
        });
      }
    }
    return out;
  }

  static (String?, String) extractMediaLinks(
    String htmlContent, {
    bool preferCz = true,
  }) {
    final scripts = _scriptTagRe
        .allMatches(htmlContent)
        .map((m) => m.group(1) ?? '')
        .toList();

    String? videoUrl;
    for (final sc in scripts) {
      if (_hasSourcesRe.hasMatch(sc)) {
        videoUrl = _extractVideoFromScript(sc);
        if (videoUrl != null) break;
      }
    }
    if (videoUrl == null) {
      for (final sc in scripts) {
        videoUrl = _extractVideoFromScript(sc);
        if (videoUrl != null) break;
      }
    }
    if (videoUrl == null) {
      final sourceCandidates = <(int, int, int, String)>[];
      int idx = 0;
      for (final sm in _sourceTagRe.allMatches(htmlContent)) {
        final attrs = sm.group(1) ?? '';
        final srcM = _attrSrcRe.firstMatch(attrs);
        if (srcM == null) continue;
        final normUrl = _normalizeVideoUrl(srcM.group(1));
        if (normUrl.isEmpty) continue;
        final lblM = _attrLabelRe.firstMatch(attrs);
        final resScore = _parseResScore(lblM?.group(1) ?? '', normUrl);
        final mp4Bonus = normUrl.toLowerCase().contains('.mp4') ? 1 : 0;
        sourceCandidates.add((resScore, mp4Bonus, idx, normUrl));
        idx++;
      }
      if (sourceCandidates.isNotEmpty) {
        sourceCandidates.sort((a, b) {
          if (a.$1 != b.$1) return b.$1.compareTo(a.$1);
          if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
          return b.$3.compareTo(a.$3);
        });
        videoUrl = sourceCandidates.first.$4;
      }
    }
    if (videoUrl == null) {
      final vidM = _videoSrcTagRe.firstMatch(htmlContent);
      if (vidM != null) videoUrl = _normalizeVideoUrl(vidM.group(1));
    }
    if (videoUrl == null) {
      final directM = _directChunkVideoRe.firstMatch(htmlContent);
      if (directM != null) {
        final norm = _normalizeVideoUrl(directM.group(0));
        if (norm.isNotEmpty) videoUrl = norm;
      }
    }

    final tracks = _extractTracksFromHtml(htmlContent);
    var subUrl = '';
    if (tracks.isNotEmpty) {
      int trackScore(Map<String, String> tr) {
        final info = StreamParser.stripDiacritics(
                '${tr['srclang'] ?? ''} ${tr['label'] ?? ''}')
            .toLowerCase();
        final isCz = const ['cs', 'cz', 'ces', 'cze', 'cest'].any(info.contains);
        final isSk = const ['sk', 'slk', 'slo', 'sloven'].any(info.contains);
        if (preferCz) return isCz ? 3 : (isSk ? 2 : 1);
        return isSk ? 3 : (isCz ? 2 : 1);
      }

      tracks.sort((a, b) => trackScore(b).compareTo(trackScore(a)));
      subUrl = tracks.first['src'] ?? '';
      if (subUrl.isNotEmpty &&
          !(subUrl.startsWith('http://') || subUrl.startsWith('https://'))) {
        subUrl = Uri.parse('$baseUrl/').resolve(subUrl).toString();
      }
    }
    return (videoUrl, subUrl);
  }

  bool _isLoggedOutHtml(String htmlText, String? extractedVideoUrl) {
    final (loggedIn, _, _) = _parseAccountHtml(htmlText);
    if (loggedIn) return false;
    final low = StreamParser.stripDiacritics(htmlText).toLowerCase();
    final hasLoginMarkers = low.contains('logindialog') ||
        low.contains('header__links') ||
        low.contains('prihlasit') ||
        low.contains('prihlaseni');
    return hasLoginMarkers ||
        extractedVideoUrl == null ||
        extractedVideoUrl.isEmpty;
  }

  Future<(String, String, Map<String, String>)> getStreamInfo(
    AppSettings settings,
    String ptPath,
  ) async {
    if (!settings.hasPrehrajtoCreds) {
      throw Exception(
          'Zdroj Přehraj.to není povolen nebo nemá nastavené přihlášení.');
    }

    var cleanPath = Uri.tryParse(ptPath)?.path ?? ptPath;
    if (!cleanPath.startsWith('/')) cleanPath = '/$cleanPath';
    final cleanUrl = '$baseUrl$cleanPath';

    Future<(String, String, Map<String, String>)> resolveWithSession(
      Map<String, dynamic> sessionInfo, {
      required bool allowRelogin,
    }) async {
      final cookies =
          Map<String, String>.from(sessionInfo['cookies'] as Map? ?? const {});
      final (_, pageHtml, respCookies, _) = await _fetchPageStreamedUntilVideo(
        cleanUrl,
        cookies: cookies,
        preferCz: settings.preferCzSubs,
      );
      cookies.addAll(respCookies);
      var (videoUrl, subUrl) =
          extractMediaLinks(pageHtml, preferCz: settings.preferCzSubs);

      if (allowRelogin && _isLoggedOutHtml(pageHtml, videoUrl)) {
        await clearSession();
        final fresh = await ensureSession(settings, forceRefresh: true);
        if (fresh != null) {
          return resolveWithSession(fresh, allowRelogin: false);
        }
      }

      try {
        final (dlStatus, dlHeaders, _, dlCookies, dlFinalUrl) = await requestEx(
          'GET',
          '$cleanUrl?do=download',
          cookies: cookies,
          headers: const {'Range': 'bytes=0-1'},
          allowRedirects: true,
          streamProbe: true,
        );
        cookies.addAll(dlCookies);
        final ct = (dlHeaders['content-type']?.first ?? '')
            .split(';')
            .first
            .trim()
            .toLowerCase();
        if ((dlStatus == 200 || dlStatus == 206) &&
            (dlFinalUrl.startsWith('http://') ||
                dlFinalUrl.startsWith('https://')) &&
            !ct.startsWith('text/html')) {
          videoUrl = dlFinalUrl;
        }
      } catch (_) {}

      if (videoUrl == null ||
          videoUrl.isEmpty ||
          !(videoUrl.startsWith('http://') ||
              videoUrl.startsWith('https://'))) {
        throw Exception('Nepodařilo se získat platný stream z Přehraj.to.');
      }
      return (videoUrl, subUrl, cookies);
    }

    final sessionInfo = await ensureSession(settings);
    if (sessionInfo == null) {
      throw Exception('Přihlášení k Přehraj.to se nezdařilo.');
    }

    try {
      return await resolveWithSession(sessionInfo, allowRelogin: true);
    } catch (_) {
      await clearSession();
      final fresh = await ensureSession(settings, forceRefresh: true);
      if (fresh == null) rethrow;
      return resolveWithSession(fresh, allowRelogin: false);
    }
  }
}
```

---

### **12. `lib/screens/player_screen.dart`**

```dart
import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/audio_now_playing_service.dart';
import '../services/intro_service.dart';
import '../services/log_service.dart';
import '../services/storage_service.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/stream_sheet.dart';

enum _DragAxis { none, horizontal, verticalLeft, verticalRight, pinch }

enum _ActivePopover {
  none,
  audioSubs,
  titulkySearch,
  audioSubSettings,
  speed,
  zoom,
}

enum _SubBgMode {
  shadow('Stín'),
  translucent('Box 60 %'),
  solid('Černý box');

  final String label;
  const _SubBgMode(this.label);
}

enum _SubFontMode {
  sans('Sans'),
  bold('Bold'),
  serif('Serif');

  final String label;
  const _SubFontMode(this.label);
}

class KsAudioTrack {
  final String id;
  final String? title;
  final String? language;

  const KsAudioTrack({required this.id, this.title, this.language});
  factory KsAudioTrack.auto() => const KsAudioTrack(id: 'auto');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KsAudioTrack && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class KsSubtitleTrack {
  final String id;
  final String? title;
  final String? language;
  final String? uri;

  const KsSubtitleTrack({required this.id, this.title, this.language, this.uri});
  factory KsSubtitleTrack.auto() => const KsSubtitleTrack(id: 'auto');
  factory KsSubtitleTrack.no() => const KsSubtitleTrack(id: 'no');
  factory KsSubtitleTrack.uri(String uri, {String? title, String? language}) =>
      KsSubtitleTrack(id: 'external', title: title, language: language, uri: uri);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KsSubtitleTrack &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          uri == other.uri;

  @override
  int get hashCode => Object.hash(id, uri);
}

class KsTracks {
  final List<KsAudioTrack> audio;
  final List<KsSubtitleTrack> subtitle;
  const KsTracks({this.audio = const [], this.subtitle = const []});
}

class PipSession {
  final PlayContext ctx;
  final StreamItem stream;
  final ResolvedStream resolved;
  final AppState appState;
  final double videoScale;
  final double playbackSpeed;
  final double volume;
  final double subDelaySec;
  String lastScrobbleState;
  Duration position;
  Duration duration;

  PipSession({
    required this.ctx,
    required this.stream,
    required this.resolved,
    required this.appState,
    required this.videoScale,
    required this.playbackSpeed,
    required this.volume,
    required this.subDelaySec,
    required this.lastScrobbleState,
    this.position = Duration.zero,
    this.duration = Duration.zero,
  });
}

class PipController extends ChangeNotifier {
  static final PipController instance = PipController._();
  PipController._();

  static const MethodChannel _ksChannel = MethodChannel('cz.kinoplus/ksplayer');

  PipSession? _session;
  PipSession? get session => _session;
  bool isSystemPipActive = false;
  bool get hasActivePip => _session != null;
  bool get isAnyPipActive => _session != null || isSystemPipActive;
  bool isPlaying = true;

  void enterPip(PipSession session) {
    _session = session;
    isPlaying = true;
    notifyListeners();
  }

  PipSession? detachForMaximize() {
    final s = _session;
    _session = null;
    notifyListeners();
    return s;
  }

  Future<void> togglePlayPause() async {
    if (_session == null) return;
    AppHaptics.light();
    isPlaying = !isPlaying;
    notifyListeners();
    try {
      await _ksChannel.invokeMethod<bool>(isPlaying ? 'play' : 'pause');
    } catch (_) {}
  }

  Future<void> closePip() async {
    final s = _session;
    if (s == null) return;
    _session = null;
    notifyListeners();
    await _saveAndScrobbleStop(s);
    try {
      await _ksChannel.invokeMethod<bool>('dispose');
    } catch (_) {}
  }

  Future<void> _saveAndScrobbleStop(PipSession s) async {
    final pos = s.position;
    final dur = s.duration;
    await s.appState.recordWatchProgress(
      s.ctx,
      positionSec: pos.inSeconds,
      durationSec: dur.inSeconds,
    );
    if (s.lastScrobbleState != 'stop') {
      s.lastScrobbleState = 'stop';
      final pct =
          dur.inSeconds > 0 ? (pos.inSeconds / dur.inSeconds) * 100.0 : 0.0;
      try {
        await s.appState.trakt.scrobble(
          s.appState.settings,
          s.appState.traktSession,
          action: 'stop',
          ctx: s.ctx,
          progressPct: pct,
        );
      } catch (_) {}
    }
  }
}

class PlayerScreen extends StatefulWidget {
  final PlayContext ctx;
  final StreamItem stream;
  final ResolvedStream resolved;
  final PipSession? existingPip;

  const PlayerScreen({
    super.key,
    required this.ctx,
    required this.stream,
    required this.resolved,
    this.existingPip,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const MethodChannel _ksChannel = MethodChannel('cz.kinoplus/ksplayer');
  static const MethodChannel _pipChannel =
      MethodChannel('cz.kinoplus/native_pip');
  static const MethodChannel _mediaChannel =
      MethodChannel('cz.kinoplus/ios_media');

  static int _nextInstanceId = 0;
  static int _activeInstanceId = 0;
  late final int _instanceId;

  final Completer<void> _platformViewCompleter = Completer<void>();

  late final AnimationController _hudAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1.0,
  );
  late final Animation<double> _hudFade = CurvedAnimation(
    parent: _hudAnimCtrl,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeOutCubic,
  );

  // Odložení inicializace nativní KSPlayer Metal textury o 180 ms po přechodové animaci
  bool _mountPlatformView = false;
  bool _pipSupported = false;
  bool _startingSystemPip = false;
  bool _isSystemPipActive = false;
  bool _restoringFromPip = false;
  bool _disposed = false;
  bool _mediaLoaded = false;
  bool _didInitDeps = false;
  Timer? _pipWatchdogTimer;

  Timer? _hudTimer;
  Timer? _saveTimer;
  Timer? _centerToastTimer;
  Timer? _zoomBadgeTimer;
  Timer? _seekDebounceTimer;
  Timer? _seekIndicatorHideTimer;
  Timer? _sleepTimer;
  Timer? _singleTapTimer;
  Timer? _tapBurstResetTimer;
  Timer? _bufferingDelayTimer;
  Timer? _homeIndicatorTimer;

  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _bufferedNotifier =
      ValueNotifier(Duration.zero);
  final ValueNotifier<Duration?> _scrubTargetNotifier = ValueNotifier(null);
  final ValueNotifier<int?> _seekIndicatorDeltaNotifier = ValueNotifier(null);
  final ValueNotifier<Duration?> _seekIndicatorTargetNotifier =
      ValueNotifier(null);
  final ValueNotifier<String> _subtitleTextNotifier = ValueNotifier('');

  bool _showControls = true;
  bool _isLocked = false;
  bool _isPlaying = true;
  bool _isBuffering = true;
  bool _hasRenderedFirstFrame = false;
  bool _showBufferingIndicator = true;
  bool _suppressSpinnerForSeek = false;
  DateTime _lastPlayToggleAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDiskSaveAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _duration = Duration.zero;
  KsTracks _tracks = const KsTracks();
  KsAudioTrack _activeAudio = KsAudioTrack.auto();
  KsSubtitleTrack _activeSub = KsSubtitleTrack.auto();
  bool _didAutoSelectTracks = false;

  bool _nightMode = false;

  IntroSkipInfo? _introInfo;
  bool _showSkipIntro = false;
  bool _showNextEpisodePill = false;

  _ActivePopover _activePopover = _ActivePopover.none;
  int _settingsTab = 0;

  late final TextEditingController _titulkyCtrl = TextEditingController();
  bool _titulkySearching = false;
  String? _titulkyErr;
  String? _titulkyBusyId;
  List<TitulkyItem> _titulkyResults = [];

  double _videoScale = 1.0;
  double _pinchStartScale = 1.0;
  String? _zoomBadgeText;

  String? _centerToastLabel;
  IconData? _centerToastIcon;

  double _playbackSpeed = 1.0;
  bool _isSpeedBoostActive = false;

  double _systemBrightness = 0.7;
  double _systemVolume = 0.7;
  double _volumeGainPct = 100.0;
  double _volumeGainBeforeMute = 100.0;
  bool _isAudioMuted = false;

  int _sleepMinutes = 0;
  bool _sleepAtEpisodeEnd = false;

  double _subDelaySec = 0.0;
  double _subFontSize = 24.0;
  _SubFontMode _subFontMode = _SubFontMode.sans;
  int _subColorIdx = 0;
  _SubBgMode _subBgMode = _SubBgMode.shadow;
  double _subBottomOffset = 28.0;

  _DragAxis _dragAxis = _DragAxis.none;
  bool _dragRejectedByEdge = false;
  Offset _dragStartFocal = Offset.zero;
  double _dragAccumDx = 0.0;
  double _dragAccumDy = 0.0;
  Duration _dragStartPos = Duration.zero;
  double _dragStartBrightness = 0.7;
  double _dragStartCombinedVolume = 70.0;

  final Map<int, Offset> _downPositions = {};
  final Map<int, DateTime> _downTimes = {};
  int _maxPointersInGesture = 0;
  Offset? _rawFirstPointerDownPos;
  bool _longPressFired = false;
  bool _didDragInGesture = false;
  DateTime? _lastTapUpTime;
  Offset? _lastTapUpPos;
  int _seekBurstSide = 0;

  int _pendingSeekDeltaSec = 0;
  Duration? _seekDebounceBasePos;

  int? _pendingResumeSec;
  String _lastScrobbleState = '';
  bool _navigatedNextEpisode = false;
  DateTime? _loadStartedAt;
  DateTime? _seekStartedAt;
  late AppState _appState;

  static const List<Color> _subColors = [
    Colors.white,
    Color(0xFFFFE066),
    Color(0xFF7DD3FC),
  ];

  static const double _topIgnorePx = 45.0;
  static const double _bottomPalmIgnorePx = 24.0;
  static const double _cornerRejectPx = 36.0;
  static const double _sideZoneFraction = 0.18;
  static const double _horizontalDeadzonePx = 12.0;
  static const double _horizontalFullWidthSec = 100.0;
  static const double _tapSlopPx = 8.0;

  @override
  void initState() {
    super.initState();
    _instanceId = ++_nextInstanceId;
    _activeInstanceId = _instanceId;

    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    StorageService.applyPreferredOrientation(forceLandscape: true);
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _loadStartedAt = DateTime.now();

    LogService.instance.setScreen('Player: ${widget.ctx.displayTitle}');
    LogService.instance.log(
      'PLAYER',
      'Start přehrávače: ${widget.ctx.displayTitle} | ${widget.stream.resolution} ${widget.stream.codecShort} | Způsob: ${widget.stream.source}',
    );

    if (Platform.isIOS) {
      _applyHomeIndicatorHidden();
      _homeIndicatorTimer = Timer(const Duration(milliseconds: 380), () {
        if (!_disposed && mounted) _applyHomeIndicatorHidden();
      });
      unawaited(_mediaChannel
          .invokeMethod<bool>('attachVolumeOverlay')
          .catchError((_) => false));
      unawaited(_syncSystemLevels());
    }

    _ksChannel.setMethodCallHandler(_handleKsPlayerCall);

    final baseName = widget.ctx.titleOrig.isNotEmpty
        ? widget.ctx.titleOrig
        : widget.ctx.titleCs;
    _titulkyCtrl.text = (widget.ctx.mediaType == 'tv' &&
            widget.ctx.season != null &&
            widget.ctx.episode != null)
        ? '$baseName S${widget.ctx.season.toString().padLeft(2, '0')}E${widget.ctx.episode.toString().padLeft(2, '0')}'
        : baseName;

    final pip = widget.existingPip;
    if (pip != null) {
      _videoScale = pip.videoScale;
      _playbackSpeed = pip.playbackSpeed;
      _volumeGainPct = pip.volume.clamp(100.0, 200.0);
      _volumeGainBeforeMute = _volumeGainPct;
      _subDelaySec = pip.subDelaySec;
      _lastScrobbleState = pip.lastScrobbleState;
      _positionNotifier.value = pip.position;
      _duration = pip.duration;
      _pendingResumeSec = pip.position.inSeconds;
    }

    // Odložíme vytvoření nativní Metal textury o 180 ms po dokončení přechodu route (eliminuje úvodní JANK_CRIT)
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (_disposed || !mounted || _activeInstanceId != _instanceId) return;
      setState(() => _mountPlatformView = true);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !mounted) return;
      unawaited(_initPlayback());
      unawaited(_loadIntroDbAsync());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = AppStateScope.of(context);
    if (!_didInitDeps) {
      _didInitDeps = true;
      _applyAppSettingsDefaults(_appState.settings);
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (Platform.isIOS && !_disposed) {
      _homeIndicatorTimer?.cancel();
      _homeIndicatorTimer = Timer(const Duration(milliseconds: 220), () {
        if (!_disposed && mounted) _applyHomeIndicatorHidden();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      return;
    }

    if (state == AppLifecycleState.paused) {
      if (_isSystemPipActive || _startingSystemPip) {
        return;
      }
      if (_appState.settings.autoPipOnBackground &&
          _pipSupported &&
          _isPlaying &&
          mounted) {
        setState(() => _activePopover = _ActivePopover.none);
        _setHudVisible(false, resetTimer: false);
        _syncNativePipState();
        return;
      }
      _saveLocalProgress(force: true);
      unawaited(_ksChannel
          .invokeMethod<bool>('suspendBuffering')
          .catchError((_) => false));
      return;
    }

    if (state == AppLifecycleState.resumed) {
      if (Platform.isIOS) _applyHomeIndicatorHidden();
      unawaited(_syncSystemLevels());
      unawaited(_ksChannel
          .invokeMethod<bool>('resumeFromForeground')
          .catchError((_) => false));
    }
  }

  void _applyHomeIndicatorHidden() {
    if (!Platform.isIOS) return;
    unawaited(_mediaChannel
        .invokeMethod<bool>('setHomeIndicatorHidden', {'hidden': true})
        .catchError((_) => false));
  }

  Future<void> _syncSystemLevels() async {
    if (!Platform.isIOS || _disposed) return;
    try {
      final b = await _mediaChannel.invokeMethod<double>('getSystemBrightness');
      final v = await _mediaChannel.invokeMethod<double>('getSystemVolume');
      if (_disposed) return;
      if (b != null && b.isFinite) _systemBrightness = b.clamp(0.0, 1.0);
      if (v != null && v.isFinite) _systemVolume = v.clamp(0.0, 1.0);
    } catch (_) {}
  }

  double get _currentCombinedVolumePct {
    if (!_appState.settings.allowAudioBoost) {
      return (_systemVolume * 100.0).clamp(0.0, 100.0);
    }
    if (_volumeGainPct > 100.5) {
      return _volumeGainPct.clamp(100.0, 200.0);
    }
    return (_systemVolume * 100.0).clamp(0.0, 100.0);
  }

  bool _isTopOrBottomOrCornerRejected(Offset pos, Size size) {
    if (pos.dy <= _topIgnorePx || pos.dy >= size.height - _bottomPalmIgnorePx) {
      return true;
    }
    final nearLeft = pos.dx < _cornerRejectPx;
    final nearRight = pos.dx > size.width - _cornerRejectPx;
    final nearTop = pos.dy < _topIgnorePx + 12.0;
    final nearBottom = pos.dy > size.height - _cornerRejectPx;
    return (nearLeft || nearRight) && (nearTop || nearBottom);
  }

  bool _isBottomOrCornerRejected(Offset pos, Size size) {
    if (pos.dy >= size.height - _bottomPalmIgnorePx) return true;
    final nearLeft = pos.dx < _cornerRejectPx;
    final nearRight = pos.dx > size.width - _cornerRejectPx;
    final nearBottom = pos.dy > size.height - _cornerRejectPx;
    return (nearLeft || nearRight) && nearBottom;
  }

  void _setHudVisible(bool visible, {bool resetTimer = true}) {
    if (!mounted) return;
    _hudTimer?.cancel();
    if (_showControls != visible) {
      setState(() => _showControls = visible);
    }
    if (visible) {
      _hudAnimCtrl.forward();
      if (resetTimer) _resetHudTimer();
    } else {
      _hudAnimCtrl.reverse();
      if (Platform.isIOS) _applyHomeIndicatorHidden();
    }
  }

  void _onPlatformViewCreated() {
    if (!_platformViewCompleter.isCompleted) _platformViewCompleter.complete();
  }

  void _openPopover(_ActivePopover target) {
    _hudTimer?.cancel();
    setState(() {
      _showControls = true;
      _activePopover = _activePopover == target ? _ActivePopover.none : target;
    });
    _hudAnimCtrl.forward();
    if (_activePopover == _ActivePopover.titulkySearch &&
        _titulkyResults.isEmpty &&
        !_titulkySearching) {
      unawaited(_runTitulkySearch());
    }
    if (_activePopover == _ActivePopover.none) _resetHudTimer();
  }

  void _closePopover() {
    if (_activePopover == _ActivePopover.none) return;
    FocusScope.of(context).unfocus();
    setState(() => _activePopover = _ActivePopover.none);
    _resetHudTimer();
  }

  Future<void> _runTitulkySearch() async {
    final q = _titulkyCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _titulkySearching = true;
      _titulkyErr = null;
    });
    try {
      final res = await _appState.titulky.searchSubtitles(
        _appState.settings,
        q,
        season: widget.ctx.season,
        episode: widget.ctx.episode,
      );
      if (!mounted) return;
      setState(() {
        _titulkyResults = res;
        _titulkySearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _titulkyErr = e.toString().replaceFirst('Exception: ', '');
        _titulkySearching = false;
      });
    }
  }

  Future<void> _activateTitulkyItem(TitulkyItem item) async {
    if (_titulkyBusyId != null) return;
    AppHaptics.medium();
    setState(() {
      _titulkyBusyId = item.id;
      _titulkyErr = null;
    });
    try {
      final path = await _appState.titulky
          .downloadAndSaveSubtitle(_appState.settings, item);
      if (!mounted) return;
      await _setNativeSubtitleTrack(
        KsSubtitleTrack.uri(
          Uri.file(path).toString(),
          title: 'Titulky.com • ${item.title}',
          language: item.language.toLowerCase(),
        ),
      );
      if (widget.ctx.mediaType == 'tv' && widget.ctx.tmdbId > 0) {
        await _appState.storage.saveShowMediaPrefs(
          widget.ctx.tmdbId,
          subMode: 'ext_titulky',
        );
      }
      setState(() {
        _titulkyBusyId = null;
        _activePopover = _ActivePopover.none;
      });
      _resetHudTimer();
      NetflixTheme.showIosToast(context, 'Titulky aktivovány: ${item.title}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _titulkyBusyId = null;
        _titulkyErr = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _updateBufferingVisibility(bool nextBuffering, String? stateStr) {
    if (!nextBuffering || stateStr == 'ready' || stateStr == 'playing') {
      _bufferingDelayTimer?.cancel();
      _bufferingDelayTimer = null;
      _suppressSpinnerForSeek = false;
      if (stateStr == 'ready' || stateStr == 'playing' || !nextBuffering) {
        _hasRenderedFirstFrame = true;
      }
      if (_showBufferingIndicator) {
        _showBufferingIndicator = false;
      }
      return;
    }

    if (!_hasRenderedFirstFrame) {
      _showBufferingIndicator = true;
      return;
    }

    if (!(_bufferingDelayTimer?.isActive ?? false) && !_showBufferingIndicator) {
      _bufferingDelayTimer = Timer(const Duration(milliseconds: 1500), () {
        if (_disposed || !mounted) return;
        if (_isBuffering) {
          LogService.instance.log('BUFFER', 'Dlouhý buffering zásek (> 1,5 s)');
          setState(() {
            _suppressSpinnerForSeek = false;
            _showBufferingIndicator = true;
          });
        }
      });
    }
  }

  Future<dynamic> _handleKsPlayerCall(MethodCall call) async {
    if (_disposed || !mounted || _activeInstanceId != _instanceId) return null;
    final args = call.arguments is Map ? call.arguments as Map : null;
    switch (call.method) {
      case 'onPlaybackState':
        final inToggleEchoWindow = DateTime.now().difference(_lastPlayToggleAt) <
            const Duration(milliseconds: 420);
        final stateStr = args?['state']?.toString();
        final rawNextPlaying = (args?['isPlaying'] as bool?) ?? _isPlaying;
        final nextPlaying = inToggleEchoWindow ? _isPlaying : rawNextPlaying;
        final nextBuffering = (args?['isBuffering'] as bool?) ?? _isBuffering;
        final wasPlaying = _isPlaying;
        final prevShowSpinner = _showBufferingIndicator;

        if (stateStr == 'ready' && _loadStartedAt != null) {
          final ttff = DateTime.now().difference(_loadStartedAt!).inMilliseconds;
          _loadStartedAt = null;
          LogService.instance.log('TTFF', 'První snímek zobrazen za $ttff ms');
        }

        _updateBufferingVisibility(nextBuffering, stateStr);

        if (nextPlaying != _isPlaying ||
            nextBuffering != _isBuffering ||
            prevShowSpinner != _showBufferingIndicator) {
          setState(() {
            _isPlaying = nextPlaying;
            _isBuffering = nextBuffering;
          });
        }
        if (nextPlaying != wasPlaying) {
          _syncNativePipState();
          if (nextPlaying && _lastScrobbleState != 'start') {
            _lastScrobbleState = 'start';
            _sendTraktScrobble('start');
          } else if (!nextPlaying) {
            _saveLocalProgress(force: true);
            if (_lastScrobbleState == 'start') {
              _lastScrobbleState = 'pause';
              _sendTraktScrobble('pause');
            }
          }
          if (nextPlaying &&
              _showControls &&
              _activePopover == _ActivePopover.none) {
            _resetHudTimer();
          }
        }
        AudioNowPlayingService.instance.updatePlaybackState(
          playing: _isPlaying,
          position: _positionNotifier.value,
          speed: _playbackSpeed,
          buffering: _isBuffering,
        );
        break;

      case 'onPosition':
        final rawPos = (args?['positionMs'] as num?)?.toInt() ?? 0;
        final rawDur = (args?['durationMs'] as num?)?.toInt() ?? 0;
        final rawBuf = (args?['bufferedMs'] as num?)?.toInt() ?? 0;
        final pos = Duration(milliseconds: rawPos < 0 ? 0 : rawPos);
        final dur = Duration(milliseconds: rawDur < 0 ? 0 : rawDur);
        final buffered = Duration(milliseconds: rawBuf < 0 ? 0 : rawBuf);

        if (_seekStartedAt != null && _suppressSpinnerForSeek) {
          final seekMs = DateTime.now().difference(_seekStartedAt!).inMilliseconds;
          _seekStartedAt = null;
          _suppressSpinnerForSeek = false;
          LogService.instance.log('SEEK', 'Skok v čase dokončen za $seekMs ms');
        }

        if (!_hasRenderedFirstFrame && pos > Duration.zero && !_isBuffering) {
          _hasRenderedFirstFrame = true;
          if (_showBufferingIndicator) {
            setState(() => _showBufferingIndicator = false);
          }
        }
        if (_scrubTargetNotifier.value == null && _pendingSeekDeltaSec == 0) {
          _positionNotifier.value = pos;
        }
        if (buffered != _bufferedNotifier.value) {
          _bufferedNotifier.value = buffered;
        }
        if (dur != _duration && dur > Duration.zero) {
          setState(() => _duration = dur);
          _attachSystemNowPlaying();
          if (_pendingResumeSec != null &&
              dur.inSeconds > 60 &&
              pos.inSeconds < 10) {
            final target = Duration(seconds: _pendingResumeSec!);
            _pendingResumeSec = null;
            unawaited(_seekTo(target));
          }
        }
        _updateNextEpisodeVisibility(pos);
        _updateIntroSkipVisibility(pos);
        break;

      case 'onTracks':
        final rawAudio = (args?['audio'] as List?) ?? const [];
        final rawSub = (args?['subtitle'] as List?) ?? const [];
        final activeAudioId = (args?['activeAudioId'] as String?) ?? 'auto';
        final activeSubId = (args?['activeSubtitleId'] as String?) ?? 'auto';

        final audioList = rawAudio.whereType<Map>().map((m) {
          return KsAudioTrack(
            id: (m['id'] ?? '').toString(),
            title: m['title']?.toString(),
            language: m['language']?.toString(),
          );
        }).toList();
        final subList = rawSub.whereType<Map>().map((m) {
          return KsSubtitleTrack(
            id: (m['id'] ?? '').toString(),
            title: m['title']?.toString(),
            language: m['language']?.toString(),
          );
        }).toList();

        final nextTracks = KsTracks(audio: audioList, subtitle: subList);
        setState(() {
          _tracks = nextTracks;
          _activeAudio = audioList.firstWhere(
            (a) => a.id == activeAudioId,
            orElse: () => KsAudioTrack.auto(),
          );
          if (activeSubId == 'no') {
            _activeSub = KsSubtitleTrack.no();
          } else if (activeSubId == 'external') {
            if (_activeSub.uri == null) {
              _activeSub = KsSubtitleTrack.uri('', title: 'Externí titulky');
            }
          } else {
            _activeSub = subList.firstWhere(
              (s) => s.id == activeSubId,
              orElse: () => KsSubtitleTrack.auto(),
            );
          }
        });

        if (!_didAutoSelectTracks &&
            (audioList.isNotEmpty || subList.isNotEmpty)) {
          _didAutoSelectTracks = true;
          unawaited(_autoSelectAudioAndSubtitles(nextTracks));
        }
        break;

      case 'onSubtitle':
        final text = (args?['text'] as String?) ?? '';
        if (_subtitleTextNotifier.value != text) {
          _subtitleTextNotifier.value = text;
        }
        break;

      case 'onCompleted':
        _lastScrobbleState = 'stop';
        _sendTraktScrobble('stop');
        _saveLocalProgress(force: true);
        if (_sleepAtEpisodeEnd) {
          Navigator.of(context).pop();
        } else if (_appState.settings.autoPlayNextEpisode &&
            _nextEpisode != null) {
          unawaited(_goToNextEpisode());
        }
        break;

      case 'onError':
        final msg = (args?['message'] as String?) ?? 'Chyba přehrávání';
        LogService.instance.logError('KSPlayer', msg);
        if (mounted) {
          _bufferingDelayTimer?.cancel();
          setState(() {
            _isBuffering = false;
            _showBufferingIndicator = false;
          });
          NetflixTheme.showIosToast(context, msg, isError: true);
        }
        break;
    }
    return null;
  }

  void _applyAppSettingsDefaults(AppSettings s) {
    _nightMode = s.nightModeAudio;
    if (widget.existingPip == null) {
      _volumeGainPct = s.allowAudioBoost
          ? switch (s.dialogueBoost) {
              1 => 150.0,
              2 => 200.0,
              _ => 100.0,
            }
          : 100.0;
      _volumeGainBeforeMute = _volumeGainPct;
    } else if (!s.allowAudioBoost) {
      _volumeGainPct = 100.0;
      _volumeGainBeforeMute = 100.0;
    }
    _subFontSize = switch (s.subFontSizePreset) {
      0 => 18.0,
      2 => 30.0,
      3 => 36.0,
      _ => 24.0,
    };
    _subFontMode = _SubFontMode
        .values[s.subFontPreset.clamp(0, _SubFontMode.values.length - 1)];
    _subColorIdx = s.subColorPreset.clamp(0, _subColors.length - 1);
    _subBgMode =
        _SubBgMode.values[s.subBgPreset.clamp(0, _SubBgMode.values.length - 1)];
    _subBottomOffset = s.subBottomOffset.clamp(10.0, 140.0);
  }

  Future<void> _persistSubtitleSettings() async {
    final sizePreset = _subFontSize <= 18.0
        ? 0
        : (_subFontSize <= 24.0 ? 1 : (_subFontSize <= 30.0 ? 2 : 3));
    await _appState.updateSettings(
      _appState.settings.copyWith(
        subFontSizePreset: sizePreset,
        subFontPreset: _subFontMode.index,
        subColorPreset: _subColorIdx,
        subBgPreset: _subBgMode.index,
        subBottomOffset: _subBottomOffset,
      ),
      reloadHome: false,
    );
  }

  void _updateNextEpisodeVisibility(Duration pos) {
    if (_nextEpisode == null || _duration.inSeconds < 120) {
      if (_showNextEpisodePill && mounted) {
        setState(() => _showNextEpisodePill = false);
      }
      return;
    }
    final rem = _duration.inSeconds - pos.inSeconds;
    final outroSec = _introInfo?.outroStartSec;
    final inOutro = outroSec != null && outroSec > 0 && pos.inSeconds >= outroSec;
    final shouldShow = inOutro || (rem >= 0 && rem <= 90);
    if (shouldShow != _showNextEpisodePill && mounted) {
      setState(() => _showNextEpisodePill = shouldShow);
    }
  }

  void _updateIntroSkipVisibility(Duration pos) {
    final info = _introInfo;
    if (info == null || widget.ctx.mediaType != 'tv') {
      if (_showSkipIntro && mounted) setState(() => _showSkipIntro = false);
      return;
    }
    final pSec = pos.inMilliseconds / 1000.0;
    final shouldShow = pSec >= info.introStartSec && pSec < (info.introEndSec - 1.5);
    if (shouldShow != _showSkipIntro && mounted) {
      setState(() => _showSkipIntro = shouldShow);
    }
  }

  Future<void> _loadIntroDbAsync() async {
    if (_disposed || !mounted) return;
    if (widget.ctx.mediaType != 'tv' ||
        widget.ctx.season == null ||
        widget.ctx.episode == null) {
      return;
    }
    try {
      final info = await _appState.intro.fetchForEpisode(
        imdbId: widget.ctx.imdbId,
        season: widget.ctx.season!,
        episode: widget.ctx.episode!,
      );
      if (_disposed || !mounted) return;
      _introInfo = info;
    } catch (_) {}
  }

  Future<void> _skipIntro() async {
    final info = _introInfo;
    if (info == null) return;
    AppHaptics.medium();
    _showCenterToast('Intro přeskočeno', CupertinoIcons.forward_end_fill);
    await _seekTo(Duration(milliseconds: (info.introEndSec * 1000).round()));
    setState(() => _showSkipIntro = false);
  }

  Future<void> _ensureAudioSessionPlayback() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.allowAirPlay |
                AVAudioSessionCategoryOptions.allowBluetooth,
        avAudioSessionMode: AVAudioSessionMode.moviePlayback,
        avAudioSessionRouteSharingPolicy:
            AVAudioSessionRouteSharingPolicy.longFormVideo,
        avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      ));
      await session.setActive(true);
    } catch (_) {}
  }

  Future<void> _initNativePip() async {
    if (!Platform.isIOS) {
      _pipSupported = false;
      return;
    }
    _pipChannel.setMethodCallHandler(_handleNativePipCall);
    try {
      final supported =
          await _pipChannel.invokeMethod<bool>('isSupported') ?? false;
      if (_disposed || !mounted) return;
      _pipSupported = supported;
      if (_pipSupported) _syncNativePipState();
    } catch (_) {
      _pipSupported = false;
    }
  }

  void _syncNativePipState() {
    if (!_pipSupported || _disposed || _activeInstanceId != _instanceId) return;
    unawaited(_pipChannel.invokeMethod<bool>('updateState', {
      'isPlaying': _isPlaying,
      'positionSec': _positionNotifier.value.inSeconds.toDouble(),
      'durationSec': _duration.inSeconds.toDouble(),
      'autoPip': _appState.settings.autoPipOnBackground,
    }).catchError((_) => false));
  }

  Future<dynamic> _handleNativePipCall(MethodCall call) async {
    if (_disposed || !mounted || _activeInstanceId != _instanceId) return null;
    final args = call.arguments is Map ? call.arguments as Map : null;
    switch (call.method) {
      case 'onPipTogglePlay':
        final wantPlay = args?['playing'] as bool?;
        _lastPlayToggleAt = DateTime.now();
        if (wantPlay == true) {
          setState(() => _isPlaying = true);
          await _play();
        } else if (wantPlay == false) {
          setState(() => _isPlaying = false);
          await _pause();
          _saveLocalProgress(force: true);
        } else {
          await _togglePlayPause();
        }
        _syncNativePipState();
        break;
      case 'onPipSkip':
        final sec = (args?['seconds'] as num?)?.toInt() ?? 10;
        _seekImmediateRelative(sec);
        break;
      case 'onPipStarted':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        PipController.instance.isSystemPipActive = true;
        if (mounted && !_isSystemPipActive) {
          setState(() {
            _isSystemPipActive = true;
            _activePopover = _ActivePopover.none;
          });
          _setHudVisible(false, resetTimer: false);
        }
        break;
      case 'onPipRestoreUI':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        _restoringFromPip = true;
        PipController.instance.isSystemPipActive = false;
        if (mounted) {
          setState(() => _isSystemPipActive = false);
          _setHudVisible(true);
        }
        break;
      case 'onPipStopped':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        PipController.instance.isSystemPipActive = false;
        if (_restoringFromPip) {
          _restoringFromPip = false;
          return null;
        }
        _saveLocalProgress(force: true);
        if (_lastScrobbleState != 'stop') {
          _lastScrobbleState = 'stop';
          _sendTraktScrobble('stop');
        }
        if (mounted) {
          _lastPlayToggleAt = DateTime.now();
          _bufferingDelayTimer?.cancel();
          setState(() {
            _isSystemPipActive = false;
            _isPlaying = false;
            _isBuffering = false;
            _showBufferingIndicator = false;
          });
          _setHudVisible(true, resetTimer: false);
        }
        break;
    }
    return null;
  }

  void _attachSystemNowPlaying() {
    final art =
        widget.ctx.poster.isNotEmpty ? widget.ctx.poster : widget.ctx.landscape;
    final sub =
        widget.ctx.year.isNotEmpty ? 'KinoPlus • ${widget.ctx.year}' : 'KinoPlus';
    AudioNowPlayingService.instance.attachPlayer(
      id: widget.ctx.historyKey,
      title: widget.ctx.displayTitle,
      subtitle: sub,
      artUrl: art,
      duration: _duration > Duration.zero
          ? _duration
          : (widget.ctx.duration > 0
              ? Duration(seconds: widget.ctx.duration)
              : null),
      onPlay: () async {
        _lastPlayToggleAt = DateTime.now();
        if (mounted) setState(() => _isPlaying = true);
        await _play();
      },
      onPause: () async {
        _lastPlayToggleAt = DateTime.now();
        if (mounted) setState(() => _isPlaying = false);
        await _pause();
        _saveLocalProgress(force: true);
      },
      onSeek: (pos) async {
        await _seekTo(pos);
        _syncNativePipState();
      },
      onSkip: (sec) async => _seekImmediateRelative(sec),
    );
  }

  Future<void> _play() async {
    try {
      await _ksChannel.invokeMethod<bool>('play');
    } catch (_) {}
  }

  Future<void> _pause() async {
    try {
      await _ksChannel.invokeMethod<bool>('pause');
    } catch (_) {}
  }

  Future<void> _togglePlayPause({bool showToast = false}) async {
    AppHaptics.light();
    _lastPlayToggleAt = DateTime.now();
    final nextPlaying = !_isPlaying;
    setState(() => _isPlaying = nextPlaying);
    if (showToast) {
      _showCenterToast(
        nextPlaying ? 'Přehrávání' : 'Pozastaveno',
        nextPlaying ? CupertinoIcons.play_fill : CupertinoIcons.pause_fill,
      );
    }
    if (nextPlaying) {
      await _play();
    } else {
      await _pause();
      _saveLocalProgress(force: true);
    }
    _syncNativePipState();
    if (_showControls) _resetHudTimer();
  }

  Future<void> _seekTo(Duration target) async {
    _positionNotifier.value = target;
    _saveLocalProgress(force: true);
    _seekStartedAt = DateTime.now();
    if (_hasRenderedFirstFrame) {
      _bufferingDelayTimer?.cancel();
      if (!_suppressSpinnerForSeek || _showBufferingIndicator) {
        setState(() {
          _suppressSpinnerForSeek = true;
          _showBufferingIndicator = false;
        });
      }
      _bufferingDelayTimer = Timer(const Duration(milliseconds: 1500), () {
        if (_disposed || !mounted) return;
        if (_isBuffering) {
          setState(() {
            _suppressSpinnerForSeek = false;
            _showBufferingIndicator = true;
          });
        } else {
          _suppressSpinnerForSeek = false;
        }
      });
    }
    try {
      await _ksChannel.invokeMethod<bool>(
        'seek',
        {'positionMs': target.inMilliseconds},
      );
    } catch (_) {}
  }

  Future<void> _setNativeVolumeGain(double gainPct) async {
    try {
      await _ksChannel.invokeMethod<bool>('setVolume', {'volume': gainPct});
    } catch (_) {}
  }

  Future<void> _setNightMode(bool enabled) async {
    AppHaptics.selection();
    setState(() => _nightMode = enabled);
    _showCenterToast(
      enabled ? 'Noční režim: ZAP' : 'Noční režim: VYP',
      enabled ? CupertinoIcons.moon_stars_fill : CupertinoIcons.moon_stars,
    );
    try {
      await _ksChannel
          .invokeMethod<bool>('setNightMode', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> _setSystemVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    _systemVolume = clamped;
    if (!Platform.isIOS) return;
    try {
      await _mediaChannel.invokeMethod<bool>(
        'setSystemVolume',
        {'volume': clamped},
      );
    } catch (_) {}
  }

  Future<void> _setSystemBrightness(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    _systemBrightness = clamped;
    if (!Platform.isIOS) return;
    try {
      await _mediaChannel.invokeMethod<bool>(
        'setSystemBrightness',
        {'brightness': clamped},
      );
    } catch (_) {}
  }

  Future<void> _setNativeRate(double rate) async {
    try {
      await _ksChannel.invokeMethod<bool>('setRate', {'rate': rate});
    } catch (_) {}
  }

  Future<void> _setNativeAudioTrack(KsAudioTrack track) async {
    setState(() {
      _isAudioMuted = false;
      _activeAudio = track;
      _volumeGainPct = _appState.settings.allowAudioBoost
          ? _volumeGainBeforeMute.clamp(100.0, 200.0)
          : 100.0;
    });
    await _setNativeVolumeGain(_volumeGainPct);
    try {
      await _ksChannel.invokeMethod<bool>('setAudioTrack', {'id': track.id});
    } catch (_) {}

    if (widget.ctx.mediaType == 'tv' && widget.ctx.tmdbId > 0) {
      unawaited(_appState.storage.saveShowMediaPrefs(
        widget.ctx.tmdbId,
        audioLang: track.language,
      ));
    }
  }

  Future<void> _setNativeAudioOff() async {
    setState(() {
      if (_volumeGainPct > 0) _volumeGainBeforeMute = _volumeGainPct;
      _isAudioMuted = true;
      _volumeGainPct = 0.0;
    });
    await _setNativeVolumeGain(0.0);
  }

  Future<void> _setNativeSubtitleTrack(KsSubtitleTrack track) async {
    setState(() => _activeSub = track);
    if (track.id == 'no') _subtitleTextNotifier.value = '';
    try {
      await _ksChannel.invokeMethod<bool>('setSubtitleTrack', {
        'id': track.id,
        'uri': track.uri,
        'title': track.title,
        'language': track.language,
      });
    } catch (_) {}

    if (widget.ctx.mediaType == 'tv' && widget.ctx.tmdbId > 0) {
      unawaited(_appState.storage.saveShowMediaPrefs(
        widget.ctx.tmdbId,
        subMode: track.id == 'no' ? 'off' : 'on',
      ));
    }
  }

  Future<void> _initPlayback() async {
    if (!mounted || _disposed) return;
    _appState = AppStateScope.of(context);
    unawaited(_ensureAudioSessionPlayback());
    _attachSystemNowPlaying();

    if (!Platform.isIOS) return;

    await _platformViewCompleter.future;
    if (!mounted || _disposed || _activeInstanceId != _instanceId) return;

    if (widget.existingPip == null) {
      final savedSec = _appState.getSavedPositionSec(widget.ctx);
      if (savedSec > 10) _pendingResumeSec = savedSec;
    }

    try {
      final safeUrl = widget.resolved.url.trim();
      if (safeUrl.isEmpty) {
        throw Exception('URL streamu je prázdná.');
      }
      if (_nightMode) {
        await _ksChannel
            .invokeMethod<bool>('setNightMode', {'enabled': true})
            .catchError((_) => false);
      }
      await _ksChannel.invokeMethod<bool>('load', {
        'url': safeUrl,
        'headers': widget.resolved.headers,
        if (_pendingResumeSec != null) 'resumeSec': _pendingResumeSec,
      });
      _mediaLoaded = true;
    } catch (e, st) {
      LogService.instance.logError('PlayerScreen._initPlayback', e, st);
      if (mounted) {
        setState(() {
          _isBuffering = false;
          _showBufferingIndicator = false;
        });
        NetflixTheme.showIosToast(
          context,
          'Chyba spuštění streamu: ${e.toString().replaceFirst('Exception: ', '')}',
          isError: true,
        );
      }
      return;
    }
    if (!mounted || _disposed || _activeInstanceId != _instanceId) return;

    if (_volumeGainPct != 100.0) {
      await _setNativeVolumeGain(_volumeGainPct);
    }
    if (_playbackSpeed != 1.0) {
      await _setNativeRate(_playbackSpeed);
    }
    if (_subDelaySec != 0.0) {
      try {
        await _ksChannel
            .invokeMethod<bool>('setSubtitleDelay', {'delaySec': _subDelaySec});
      } catch (_) {}
    }
    if (_appState.settings.autoSubtitlesForeign) {
      unawaited(_loadExternalSubtitles());
    }
    unawaited(_checkTraktResumeProgress());
    unawaited(_initNativePip());

    _resetHudTimer();
    // Periodické ukládání na disk max. 1× za 30 s proti 8s mikro-zásekům UI
    _saveTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed || _activeInstanceId != _instanceId) return;
      _saveLocalProgress();
      _syncNativePipState();
      AudioNowPlayingService.instance.updatePlaybackState(
        playing: _isPlaying,
        position: _positionNotifier.value,
        speed: _playbackSpeed,
        buffering: _isBuffering,
      );
    });
  }

  Future<void> _autoSelectAudioAndSubtitles(KsTracks tracks) async {
    Map<String, dynamic>? showPrefs;
    if (widget.ctx.mediaType == 'tv' && widget.ctx.tmdbId > 0) {
      showPrefs = _appState.storage.loadShowMediaPrefs(widget.ctx.tmdbId);
    }
    final savedAudioLang = showPrefs?['audio_lang']?.toString().toLowerCase();
    final savedSubMode = showPrefs?['sub_mode']?.toString();

    KsAudioTrack? preferredAudio;
    if (savedAudioLang != null && savedAudioLang.isNotEmpty) {
      for (final a in tracks.audio) {
        if (a.id == 'no' || a.id == 'auto') continue;
        final meta = '${a.language ?? ''} ${a.title ?? ''}'.toLowerCase();
        if (meta.contains(savedAudioLang)) {
          preferredAudio = a;
          break;
        }
      }
    }

    final preferOrig = _appState.settings.preferredLanguage == 2;
    if (preferredAudio == null) {
      for (final a in tracks.audio) {
        if (a.id == 'no' || a.id == 'auto') continue;
        final meta = '${a.language ?? ''} ${a.title ?? ''}'.toLowerCase();
        if (meta.contains('cs') ||
            meta.contains('ces') ||
            meta.contains('cze') ||
            meta.contains('czech') ||
            meta.contains('česk') ||
            meta.contains('sk') ||
            meta.contains('slk') ||
            meta.contains('slo') ||
            meta.contains('slovak')) {
          preferredAudio = a;
          break;
        }
      }
    }

    if (preferredAudio != null && !preferOrig) {
      await _setNativeAudioTrack(preferredAudio);
      if (savedSubMode == 'off' ||
          (_appState.settings.subtitleMode == 0 && _activeSub.uri == null)) {
        await _setNativeSubtitleTrack(KsSubtitleTrack.no());
      }
      return;
    }

    if (_appState.settings.autoSubtitlesForeign &&
        _appState.settings.subtitleMode != 2 &&
        savedSubMode != 'off' &&
        _activeSub.uri == null) {
      for (final s in tracks.subtitle) {
        if (s.id == 'no' || s.id == 'auto') continue;
        final meta = '${s.language ?? ''} ${s.title ?? ''}'.toLowerCase();
        if (meta.contains('cs') ||
            meta.contains('ces') ||
            meta.contains('cze') ||
            meta.contains('czech') ||
            meta.contains('česk') ||
            meta.contains('sk') ||
            meta.contains('slk')) {
          await _setNativeSubtitleTrack(s);
          break;
        }
      }
    }
  }

  Future<void> _loadExternalSubtitles() async {
    try {
      final path = await _appState.subtitles.prepareLocalSubtitleFile(
        _appState.settings,
        stream: widget.stream,
        ctx: widget.ctx,
        ptSubUrl: widget.resolved.prehrajtoSubUrl,
      );
      if (path != null &&
          path.isNotEmpty &&
          mounted &&
          !_disposed &&
          _activeInstanceId == _instanceId) {
        await _setNativeSubtitleTrack(
          KsSubtitleTrack.uri(
            Uri.file(path).toString(),
            title: 'CZ / SK externí titulky',
            language: 'cs',
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _checkTraktResumeProgress() async {
    if (_appState.traktSession == null) return;
    try {
      final (pct, updated) = await _appState.trakt.getPlaybackProgress(
        _appState.settings,
        _appState.traktSession,
        widget.ctx,
      );
      if (updated != null) await _appState.setTraktSession(updated);
      if (pct != null &&
          mounted &&
          !_disposed &&
          _duration.inSeconds > 60 &&
          _positionNotifier.value.inSeconds < 15) {
        final targetSec = ((pct / 100.0) * _duration.inSeconds).round();
        if (targetSec > 15) {
          await _seekTo(Duration(seconds: targetSec));
          _syncNativePipState();
        }
      }
    } catch (_) {}
  }

  void _sendTraktScrobble(String action) {
    final pos = _positionNotifier.value;
    final pct = _duration.inSeconds > 0
        ? (pos.inSeconds / _duration.inSeconds) * 100.0
        : 0.0;
    _appState.trakt
        .scrobble(
          _appState.settings,
          _appState.traktSession,
          action: action,
          ctx: widget.ctx,
          progressPct: pct,
        )
        .then((sess) {
      if (sess != null) _appState.setTraktSession(sess);
    }).catchError((_) {});
  }

  void _saveLocalProgress({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastDiskSaveAt) < const Duration(seconds: 30)) {
      return;
    }
    _lastDiskSaveAt = now;
    _appState.recordWatchProgress(
      widget.ctx,
      positionSec: _positionNotifier.value.inSeconds,
      durationSec: _duration.inSeconds,
    );
  }

  Future<void> _handlePipButton() async {
    if (_startingSystemPip) return;
    if (_isSystemPipActive) {
      await _returnFromSystemPipToFullscreen();
      return;
    }
    AppHaptics.medium();
    _hudTimer?.cancel();
    setState(() => _activePopover = _ActivePopover.none);
    if (!_pipSupported || !Platform.isIOS) {
      if (mounted) {
        NetflixTheme.showIosToast(
          context,
          'Picture-in-Picture není na tomto zařízení podporován.',
        );
      }
      return;
    }
    _startingSystemPip = true;
    _setHudVisible(false, resetTimer: false);
    _syncNativePipState();

    _pipWatchdogTimer?.cancel();
    _pipWatchdogTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted || _disposed || _isSystemPipActive || !_startingSystemPip) {
        return;
      }
      _startingSystemPip = false;
      _setHudVisible(true);
    });

    try {
      final started =
          await _pipChannel.invokeMethod<bool>('startPip') ?? false;
      if (!started && mounted && !_isSystemPipActive) {
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        _setHudVisible(true);
        NetflixTheme.showIosToast(
          context,
          'PiP se zatím nepodařilo spustit, počkejte na načtení snímku.',
        );
      }
    } catch (_) {
      _pipWatchdogTimer?.cancel();
      _pipWatchdogTimer = null;
      _startingSystemPip = false;
      if (mounted && !_isSystemPipActive) {
        _setHudVisible(true);
      }
    }
  }

  Future<void> _returnFromSystemPipToFullscreen() async {
    if (!_isSystemPipActive) return;
    AppHaptics.light();
    _restoringFromPip = true;
    try {
      await _pipChannel.invokeMethod<bool>('stopPip');
    } catch (_) {}
    PipController.instance.isSystemPipActive = false;
    if (mounted) {
      setState(() => _isSystemPipActive = false);
      _setHudVisible(true);
    }
    _restoringFromPip = false;
  }

  Future<void> _handleAirPlayButton() async {
    AppHaptics.light();
    _hudTimer?.cancel();
    setState(() => _activePopover = _ActivePopover.none);
    final nativeShown =
        await AudioNowPlayingService.instance.showNativeAirPlayPicker();
    if (!nativeShown && mounted) {
      showCupertinoModalPopup<void>(
        context: context,
        builder: (ctx) => CupertinoActionSheet(
          title: const Text('AirPlay & Externí výstup'),
          message: const Text(
            'Vyberte AirPlay zařízení v Ovládacím centru iPhonu nebo otevřete stream v Outplayeru.',
          ),
          actions: [
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(ctx).pop();
                _openSourcesSheet();
              },
              child: const Text('Přepnout do Outplayer / VLC'),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zavřít'),
          ),
        ),
      ).whenComplete(() {
        if (mounted && _showControls) _resetHudTimer();
      });
    } else if (mounted && _showControls) {
      _resetHudTimer();
    }
  }

  void _openSourcesSheet() {
    AppHaptics.light();
    _hudTimer?.cancel();
    setState(() => _activePopover = _ActivePopover.none);
    showStreamPickerSheet(context, widget.ctx, replaceCurrentPlayer: true)
        .whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  void _resetHudTimer() {
    _hudTimer?.cancel();
    if (_isLocked) {
      _hudTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted && _isLocked && _showControls) {
          _setHudVisible(false, resetTimer: false);
        }
      });
      return;
    }
    if (!_isPlaying ||
        _dragAxis != _DragAxis.none ||
        _activePopover != _ActivePopover.none) {
      return;
    }
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted &&
          _isPlaying &&
          _dragAxis == _DragAxis.none &&
          _activePopover == _ActivePopover.none) {
        _setHudVisible(false, resetTimer: false);
      }
    });
  }

  void _toggleControlsImmediate() {
    _hudTimer?.cancel();
    if (_activePopover != _ActivePopover.none) {
      _closePopover();
      return;
    }
    _setHudVisible(!_showControls);
  }

  void _showCenterToast(String label, IconData icon) {
    _centerToastTimer?.cancel();
    setState(() {
      _centerToastLabel = label;
      _centerToastIcon = icon;
    });
    _centerToastTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) {
        setState(() {
          _centerToastLabel = null;
          _centerToastIcon = null;
        });
      }
    });
  }

  void _showZoomBadge(double scale, {bool autoHide = true}) {
    _zoomBadgeTimer?.cancel();
    final pct = (scale * 100).round();
    setState(
      () => _zoomBadgeText = (scale - 1.0).abs() <= 0.02
          ? 'Originál (100 %)'
          : (scale < 1.0 ? 'Zmenšeno ($pct %)' : 'Zvětšeno ($pct %)'),
    );
    if (autoHide) {
      _zoomBadgeTimer = Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _zoomBadgeText = null);
      });
    }
  }

  Duration _clampDuration(Duration d) {
    if (d < Duration.zero) return Duration.zero;
    if (_duration > Duration.zero && d > _duration) return _duration;
    return d;
  }

  void _showOutplayerSeekIndicator(
    int deltaSec,
    Duration target, {
    bool autoHide = false,
  }) {
    _seekIndicatorHideTimer?.cancel();
    _seekIndicatorDeltaNotifier.value = deltaSec;
    _seekIndicatorTargetNotifier.value = target;
    if (autoHide) {
      _seekIndicatorHideTimer = Timer(const Duration(milliseconds: 350), () {
        if (_dragAxis != _DragAxis.horizontal && _pendingSeekDeltaSec == 0) {
          _seekIndicatorDeltaNotifier.value = null;
          _seekIndicatorTargetNotifier.value = null;
        }
      });
    }
  }

  void _seekImmediateRelative(int seconds) {
    AppHaptics.light();
    final target =
        _clampDuration(_positionNotifier.value + Duration(seconds: seconds));
    _showOutplayerSeekIndicator(seconds, target, autoHide: true);
    unawaited(_seekTo(target));
    _syncNativePipState();
    if (_showControls) _resetHudTimer();
  }

  void _queueAccumulatingSeek(int stepSec) {
    AppHaptics.light();
    _seekDebounceBasePos ??= _positionNotifier.value;
    _pendingSeekDeltaSec += stepSec;
    final target = _clampDuration(
      _seekDebounceBasePos! + Duration(seconds: _pendingSeekDeltaSec),
    );
    _scrubTargetNotifier.value = target;
    _showOutplayerSeekIndicator(_pendingSeekDeltaSec, target, autoHide: false);

    _seekDebounceTimer?.cancel();
    _seekDebounceTimer = Timer(const Duration(milliseconds: 450), () {
      if (_disposed || !mounted) return;
      final finalTarget = target;
      final appliedDelta = _pendingSeekDeltaSec;
      _pendingSeekDeltaSec = 0;
      _seekDebounceBasePos = null;
      _scrubTargetNotifier.value = null;
      unawaited(_seekTo(finalTarget));
      _syncNativePipState();
      _showOutplayerSeekIndicator(appliedDelta, finalTarget, autoHide: true);
      if (_showControls) _resetHudTimer();
    });
  }

  void _handlePointerDown(PointerDownEvent e) {
    _downPositions[e.pointer] = e.localPosition;
    _downTimes[e.pointer] = DateTime.now();
    if (_downPositions.length > _maxPointersInGesture) {
      _maxPointersInGesture = _downPositions.length;
    }
    if (_downPositions.length == 1) {
      _rawFirstPointerDownPos = e.localPosition;
      _longPressFired = false;
      _didDragInGesture = false;
    }
  }

  void _handlePointerMove(PointerMoveEvent e) {
    final downPos = _downPositions[e.pointer];
    if (downPos != null && (e.localPosition - downPos).distance >= _tapSlopPx) {
      _didDragInGesture = true;
    }
  }

  void _handlePointerUp(PointerUpEvent e) {
    final downPos = _downPositions.remove(e.pointer);
    final downTime = _downTimes.remove(e.pointer);
    final wasSingleFinger = _maxPointersInGesture == 1;
    if (_downPositions.isEmpty) {
      _maxPointersInGesture = 0;
    }

    if (!wasSingleFinger ||
        _longPressFired ||
        _didDragInGesture ||
        _dragAxis != _DragAxis.none ||
        _activePopover != _ActivePopover.none ||
        downPos == null ||
        downTime == null) {
      return;
    }

    final dist = (e.localPosition - downPos).distance;
    final elapsedMs = DateTime.now().difference(downTime).inMilliseconds;
    if (dist >= _tapSlopPx || elapsedMs < 20 || elapsedMs > 260) return;

    final size = MediaQuery.of(context).size;
    if (_isBottomOrCornerRejected(downPos, size)) return;

    if (_isLocked) {
      _setHudVisible(!_showControls, resetTimer: !_showControls);
      return;
    }

    if (downPos.dy <= _topIgnorePx) return;

    final pos = e.localPosition;
    final w = size.width;
    if (w <= 0) return;
    final zone = pos.dx < w / 3.0 ? -1 : (pos.dx > (w * 2.0) / 3.0 ? 1 : 0);

    if (_seekBurstSide != 0 &&
        _seekBurstSide == zone &&
        (_tapBurstResetTimer?.isActive ?? false)) {
      _singleTapTimer?.cancel();
      _tapBurstResetTimer?.cancel();
      _tapBurstResetTimer = Timer(const Duration(milliseconds: 450), () {
        _seekBurstSide = 0;
      });
      _queueAccumulatingSeek(_seekBurstSide * 5);
      return;
    }

    final prevTime = _lastTapUpTime;
    final prevPos = _lastTapUpPos;
    if (prevTime != null &&
        prevPos != null &&
        DateTime.now().difference(prevTime).inMilliseconds <= 240) {
      final prevZone = prevPos.dx < w / 3.0
          ? -1
          : (prevPos.dx > (w * 2.0) / 3.0 ? 1 : 0);
      if (zone == prevZone && (pos - prevPos).distance < 110.0) {
        _singleTapTimer?.cancel();
        _lastTapUpTime = null;
        _lastTapUpPos = null;
        if (zone == -1 || zone == 1) {
          _seekBurstSide = zone;
          _tapBurstResetTimer?.cancel();
          _tapBurstResetTimer = Timer(const Duration(milliseconds: 450), () {
            _seekBurstSide = 0;
          });
          _queueAccumulatingSeek(zone * 5);
        } else {
          _seekBurstSide = 0;
          unawaited(_togglePlayPause(showToast: true));
        }
        return;
      }
    }

    _seekBurstSide = 0;
    _lastTapUpTime = DateTime.now();
    _lastTapUpPos = pos;
    _singleTapTimer?.cancel();
    _singleTapTimer = Timer(const Duration(milliseconds: 240), () {
      _lastTapUpTime = null;
      _lastTapUpPos = null;
      if (mounted &&
          _dragAxis == _DragAxis.none &&
          _activePopover == _ActivePopover.none) {
        _toggleControlsImmediate();
      }
    });
  }

  void _handlePointerCancel(PointerCancelEvent e) {
    _downPositions.remove(e.pointer);
    _downTimes.remove(e.pointer);
    if (_downPositions.isEmpty) {
      _maxPointersInGesture = 0;
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (_isLocked || _activePopover != _ActivePopover.none) return;
    final size = MediaQuery.of(context).size;
    _dragStartFocal = _rawFirstPointerDownPos ?? details.localFocalPoint;
    _dragRejectedByEdge =
        _isTopOrBottomOrCornerRejected(_dragStartFocal, size) &&
            details.pointerCount < 2;
    _dragAxis = _DragAxis.none;
    _dragAccumDx = 0.0;
    _dragAccumDy = 0.0;
    _dragStartPos = _positionNotifier.value;
    _dragStartBrightness = _systemBrightness;
    _dragStartCombinedVolume = _currentCombinedVolumePct;
    _pinchStartScale = _videoScale;
    if (!_dragRejectedByEdge) {
      _hudTimer?.cancel();
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_isLocked || _activePopover != _ActivePopover.none) return;
    final size = MediaQuery.of(context).size;

    if ((details.pointerCount >= 2 || _dragAxis == _DragAxis.pinch) &&
        _appState.settings.enablePinchToZoom) {
      _singleTapTimer?.cancel();
      final nextScale =
          (_pinchStartScale * details.scale).clamp(0.50, 1.40).toDouble();
      setState(() {
        _dragAxis = _DragAxis.pinch;
        _videoScale = nextScale;
      });
      _showZoomBadge(nextScale, autoHide: false);
      return;
    }

    if (_dragRejectedByEdge) return;

    _dragAccumDx += details.focalPointDelta.dx;
    _dragAccumDy += details.focalPointDelta.dy;

    if (_dragAxis == _DragAxis.none) {
      if (_dragAccumDx.abs() > _horizontalDeadzonePx &&
          _dragAccumDx.abs() > _dragAccumDy.abs()) {
        _singleTapTimer?.cancel();
        _scrubTargetNotifier.value = _dragStartPos;
        setState(() => _dragAxis = _DragAxis.horizontal);
      } else if (_dragAccumDy.abs() > 12.0 &&
          _dragAccumDy.abs() > _dragAccumDx.abs()) {
        final leftEdgeLimit = size.width * _sideZoneFraction;
        final rightEdgeStart = size.width * (1.0 - _sideZoneFraction);
        if (_dragStartFocal.dx <= leftEdgeLimit) {
          _singleTapTimer?.cancel();
          setState(() => _dragAxis = _DragAxis.verticalLeft);
        } else if (_dragStartFocal.dx >= rightEdgeStart) {
          _singleTapTimer?.cancel();
          setState(() => _dragAxis = _DragAxis.verticalRight);
        } else {
          return;
        }
      } else {
        return;
      }
    }

    if (_dragAxis == _DragAxis.horizontal) {
      final deltaSec = (_dragAccumDx / size.width.clamp(280.0, 2000.0)) *
          _horizontalFullWidthSec;
      final target = _clampDuration(
        _dragStartPos + Duration(milliseconds: (deltaSec * 1000).round()),
      );
      _scrubTargetNotifier.value = target;
      _showOutplayerSeekIndicator(
        (target - _dragStartPos).inSeconds,
        target,
        autoHide: false,
      );
    } else if (_dragAxis == _DragAxis.verticalLeft) {
      final delta =
          -(_dragAccumDy / (size.height.clamp(240.0, 1400.0) * 0.90));
      final nextB = (_dragStartBrightness + delta).clamp(0.0, 1.0);
      setState(() => _systemBrightness = nextB);
      unawaited(_setSystemBrightness(nextB));
    } else if (_dragAxis == _DragAxis.verticalRight) {
      final allowBoost = _appState.settings.allowAudioBoost;
      final maxPct = allowBoost ? 200.0 : 100.0;
      final deltaPct =
          -(_dragAccumDy / (size.height.clamp(240.0, 1400.0) * 0.90)) * 120.0;
      final nextCombined =
          (_dragStartCombinedVolume + deltaPct).clamp(0.0, maxPct).toDouble();

      if (!allowBoost || nextCombined <= 100.0) {
        final sysVol = (nextCombined / 100.0).clamp(0.0, 1.0);
        setState(() {
          _systemVolume = sysVol;
          _volumeGainPct = 100.0;
          _isAudioMuted = sysVol <= 0.005;
        });
        unawaited(_setSystemVolume(sysVol));
        unawaited(_setNativeVolumeGain(100.0));
      } else {
        setState(() {
          _systemVolume = 1.0;
          _volumeGainPct = nextCombined;
          _volumeGainBeforeMute = nextCombined;
          _isAudioMuted = false;
        });
        unawaited(_setSystemVolume(1.0));
        unawaited(_setNativeVolumeGain(nextCombined));
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_isLocked || _activePopover != _ActivePopover.none) return;
    if (_dragAxis == _DragAxis.horizontal) {
      final target = _scrubTargetNotifier.value ?? _dragStartPos;
      final deltaSec = (target - _dragStartPos).inSeconds;
      AppHaptics.selection();
      _scrubTargetNotifier.value = null;
      unawaited(_seekTo(target));
      _syncNativePipState();
      _showOutplayerSeekIndicator(deltaSec, target, autoHide: true);
    } else if (_dragAxis == _DragAxis.pinch) {
      AppHaptics.selection();
      final snapped = (_videoScale - 1.0).abs() < 0.03 ? 1.0 : _videoScale;
      setState(() => _videoScale = snapped);
      _showZoomBadge(snapped, autoHide: true);
    }
    _dragRejectedByEdge = false;
    if (_dragAxis != _DragAxis.none) {
      setState(() => _dragAxis = _DragAxis.none);
    }
    if (_showControls) _resetHudTimer();
  }

  Future<void> _setSpeed(double rate) async {
    AppHaptics.selection();
    setState(() => _playbackSpeed = rate);
    await _setNativeRate(rate);
  }

  Future<void> _setGainPreset(double gainPct) async {
    if (gainPct > 100.0 && !_appState.settings.allowAudioBoost) {
      NetflixTheme.showIosToast(
        context,
        'Audio Boost nad 100 % povolte v Nastavení → Jazyk a zvuk.',
      );
      return;
    }
    AppHaptics.selection();
    setState(() {
      _volumeGainPct = gainPct;
      _volumeGainBeforeMute = gainPct;
      _isAudioMuted = false;
    });
    await _setNativeVolumeGain(gainPct);
  }

  Future<void> _shiftSubDelay(double delta) async {
    AppHaptics.selection();
    final next = delta == 0.0
        ? 0.0
        : double.parse((_subDelaySec + delta).toStringAsFixed(1));
    setState(() => _subDelaySec = next);
    try {
      await _ksChannel
          .invokeMethod<bool>('setSubtitleDelay', {'delaySec': next});
    } catch (_) {}
  }

  void _setSleepTimer(int minutes, {bool atEpisodeEnd = false}) {
    _sleepTimer?.cancel();
    AppHaptics.selection();
    setState(() {
      _sleepMinutes = minutes;
      _sleepAtEpisodeEnd = atEpisodeEnd;
    });
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          unawaited(_pause());
          Navigator.of(context).pop();
        }
      });
      _showCenterToast('Časovač: $minutes min', CupertinoIcons.moon_fill);
    } else if (atEpisodeEnd) {
      _showCenterToast('Po konci epizody', CupertinoIcons.moon_fill);
    } else {
      _showCenterToast('Časovač vypnut', CupertinoIcons.moon);
    }
  }

  TvEpisode? get _nextEpisode {
    if (widget.ctx.mediaType != 'tv' ||
        widget.ctx.episode == null ||
        widget.ctx.seasonEpisodes.isEmpty) {
      return null;
    }
    final nextNum = widget.ctx.episode! + 1;
    for (final ep in widget.ctx.seasonEpisodes) {
      if (ep.episode == nextNum) return ep;
    }
    return null;
  }

  Future<void> _goToNextEpisode() async {
    final nextEp = _nextEpisode;
    if (nextEp == null || _navigatedNextEpisode) return;
    _navigatedNextEpisode = true;
    AppHaptics.medium();
    _lastScrobbleState = 'stop';
    _sendTraktScrobble('stop');
    _saveLocalProgress(force: true);
    try {
      await _ksChannel.invokeMethod<bool>('stop');
    } catch (_) {}
    if (!mounted) return;
    final nextCtx = PlayContext(
      mediaType: 'tv',
      tmdbId: widget.ctx.tmdbId,
      imdbId: widget.ctx.imdbId,
      titleCs: widget.ctx.titleCs,
      titleOrig: widget.ctx.titleOrig,
      year: widget.ctx.year,
      season: nextEp.season,
      episode: nextEp.episode,
      episodeTitle: nextEp.name,
      poster: widget.ctx.poster,
      fanart: widget.ctx.fanart,
      landscape:
          nextEp.still.isNotEmpty ? nextEp.still : widget.ctx.landscape,
      clearlogo: widget.ctx.clearlogo,
      duration: nextEp.duration > 0 ? nextEp.duration : widget.ctx.duration,
      rating: nextEp.rating,
      overview: nextEp.overview,
      altTitles: widget.ctx.altTitles,
      seasonEpisodes: widget.ctx.seasonEpisodes,
      vodInfo: widget.ctx.vodInfo,
    );
    final nav = Navigator.of(context);
    nav.pop();
    showStreamPickerSheet(nav.context, nextCtx);
  }

  TextStyle _buildSubtitleStyle({double? sizeOverride}) => TextStyle(
        fontSize: sizeOverride ?? _subFontSize,
        height: 1.32,
        color: _subColors[_subColorIdx],
        fontWeight:
            _subFontMode == _SubFontMode.bold ? FontWeight.w800 : FontWeight.w600,
        fontFamily: _subFontMode == _SubFontMode.serif ? 'Georgia' : null,
        backgroundColor: _subBgMode == _SubBgMode.shadow
            ? null
            : (_subBgMode == _SubBgMode.translucent
                ? Colors.black.withValues(alpha: 0.62)
                : Colors.black),
        shadows: _subBgMode == _SubBgMode.shadow
            ? const [
                Shadow(
                    color: Colors.black, blurRadius: 8, offset: Offset(0, 1.5)),
                Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1)),
              ]
            : null,
        decoration: TextDecoration.none,
      );

  String _formatLangName(String? rawLang) =>
      switch ((rawLang ?? '').trim().toLowerCase()) {
        'cs' || 'ces' || 'cze' || 'czech' => 'Čeština',
        'sk' || 'slk' || 'slo' || 'slovak' => 'Slovenština',
        'en' || 'eng' || 'english' => 'Angličtina',
        'de' || 'ger' || 'deu' => 'Němčina',
        'fr' || 'fra' || 'fre' => 'Francouzština',
        'es' || 'spa' => 'Španělština',
        'pl' || 'pol' => 'Polština',
        '' => '',
        _ => rawLang!.toUpperCase(),
      };

  (String, String) _formatTrackParts({
    required String? title,
    required String? language,
    required int idx,
    required bool isDup,
    required String fallbackPrefix,
  }) {
    final t = (title ?? '').trim();
    final lang = _formatLangName(language);
    if (lang.isNotEmpty &&
        t.isNotEmpty &&
        t.toLowerCase() != lang.toLowerCase()) {
      return (lang, t);
    }
    if (lang.isNotEmpty) return (isDup ? '$lang • $idx' : lang, '');
    if (t.isNotEmpty) return (t, '');
    return ('$fallbackPrefix $idx', '');
  }

  String _videoResolutionText() => switch (widget.stream.resolution) {
        '4K' => '3840 × 2160',
        '1080p' => '1920 × 1080',
        '720p' => '1280 × 720',
        _ => widget.stream.resolution,
      };

  Widget _popoverHeader(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 7),
        child: Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                fontFamily: NetflixTheme.displayFont,
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                height: 0.5,
                color: Colors.white.withValues(alpha: 0.14),
              ),
            ),
          ],
        ),
      );

  Widget _checkRow({
    required String title,
    String subtitle = '',
    required bool selected,
    bool muted = false,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: selected
                    ? const Icon(
                        CupertinoIcons.checkmark_circle_fill,
                        color: Colors.white,
                        size: 19,
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: muted ? Colors.white60 : Colors.white,
                        fontSize: 14.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white60,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.none,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _segRow<T>({
    required List<(T, String)> items,
    required T current,
    required ValueChanged<T> onPick,
  }) =>
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: items.map((entry) {
            final sel = entry.$1 == current;
            return Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AppHaptics.selection();
                  onPick(entry.$1);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: sel
                        ? Colors.white.withValues(alpha: 0.90)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    entry.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: NetflixTheme.bodyFont,
                      color: sel ? Colors.black : Colors.white,
                      fontSize: 12.5,
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      );

  Widget _buildActivePopoverLayer(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (_activePopover == _ActivePopover.none) return const SizedBox.shrink();

    final maxH = (mq.size.height - 134).clamp(170.0, 310.0);
    final audioTracks =
        _tracks.audio.where((tr) => tr.id != 'no' && tr.id != 'auto').toList();
    final subTracks = _tracks.subtitle
        .where((tr) => tr.id != 'no' && tr.id != 'auto')
        .toList();
    final videoMeta = [
      widget.stream.codecShort,
      if (widget.stream.hdrLabel.isNotEmpty) widget.stream.hdrLabel,
    ].join(' · ');

    Widget card;
    Alignment align;
    EdgeInsets pad;

    switch (_activePopover) {
      case _ActivePopover.audioSubs:
        align = Alignment.bottomLeft;
        pad = EdgeInsets.only(
          left: 18 + mq.padding.left,
          bottom: 58 + mq.padding.bottom,
        );
        card = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 288, maxHeight: maxH),
          child: PlayerGlassSurface(
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _popoverHeader('Video'),
                  _checkRow(
                    title: _videoResolutionText(),
                    subtitle: videoMeta,
                    selected: true,
                    onTap: () {},
                  ),
                  _popoverHeader('Audio'),
                  _checkRow(
                    title: 'Off',
                    muted: true,
                    selected: _isAudioMuted,
                    onTap: () {
                      AppHaptics.selection();
                      _setNativeAudioOff();
                    },
                  ),
                  if (audioTracks.isEmpty)
                    _checkRow(
                      title: 'Výchozí stopa',
                      selected: !_isAudioMuted,
                      onTap: () {
                        AppHaptics.selection();
                        _setGainPreset(_volumeGainBeforeMute);
                      },
                    )
                  else
                    ...List.generate(audioTracks.length, (i) {
                      final tr = audioTracks[i];
                      final (t, s) = _formatTrackParts(
                        title: tr.title,
                        language: tr.language,
                        idx: i + 1,
                        isDup: audioTracks.length > 1,
                        fallbackPrefix: 'Zvuk',
                      );
                      return _checkRow(
                        title: t,
                        subtitle: s,
                        selected: !_isAudioMuted && tr == _activeAudio,
                        onTap: () {
                          AppHaptics.selection();
                          _setNativeAudioTrack(tr);
                        },
                      );
                    }),
                  _popoverHeader('Noční režim zvuku'),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _setNightMode(!_nightMode),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 7),
                      child: Row(
                        children: [
                          Icon(
                            _nightMode
                                ? CupertinoIcons.moon_stars_fill
                                : CupertinoIcons.moon_stars,
                            color: _nightMode
                                ? const Color(0xFF30D158)
                                : Colors.white,
                            size: 19,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Vyrovnávání hlasitosti',
                              style: TextStyle(
                                fontFamily: NetflixTheme.bodyFont,
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                          CupertinoSwitch(
                            value: _nightMode,
                            activeTrackColor: const Color(0xFF30D158),
                            onChanged: (v) => _setNightMode(v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _popoverHeader('Titulky'),
                  _checkRow(
                    title: 'Off',
                    muted: true,
                    selected: _activeSub == KsSubtitleTrack.no(),
                    onTap: () {
                      AppHaptics.selection();
                      _setNativeSubtitleTrack(KsSubtitleTrack.no());
                    },
                  ),
                  if (_activeSub.uri != null && _activeSub.uri!.isNotEmpty)
                    _checkRow(
                      title: _activeSub.title ?? 'Externí titulky',
                      selected: true,
                      onTap: () {},
                    ),
                  ...List.generate(subTracks.length, (i) {
                    final tr = subTracks[i];
                    final (t, s) = _formatTrackParts(
                      title: tr.title,
                      language: tr.language,
                      idx: i + 1,
                      isDup: subTracks.length > 1,
                      fallbackPrefix: 'Titulky',
                    );
                    return _checkRow(
                      title: t,
                      subtitle: s,
                      selected: tr == _activeSub,
                      onTap: () {
                        AppHaptics.selection();
                        _setNativeSubtitleTrack(tr);
                      },
                    );
                  }),
                  const SizedBox(height: 6),
                  Container(
                    height: 0.5,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  const SizedBox(height: 4),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openPopover(_ActivePopover.titulkySearch),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.cloud_download,
                            color: Colors.white,
                            size: 19,
                          ),
                          SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              'Import titulků (Titulky.com)',
                              style: TextStyle(
                                fontFamily: NetflixTheme.bodyFont,
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openPopover(_ActivePopover.audioSubSettings),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.slider_horizontal_3,
                            color: Colors.white,
                            size: 19,
                          ),
                          SizedBox(width: 11),
                          Expanded(
                            child: Text(
                              'Nastavení zvuku a titulků',
                              style: TextStyle(
                                fontFamily: NetflixTheme.bodyFont,
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_right,
                            color: Colors.white70,
                            size: 15,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        break;

      case _ActivePopover.titulkySearch:
        align = Alignment.center;
        pad = const EdgeInsets.symmetric(horizontal: 24, vertical: 20);
        card = SizedBox(
          width: (mq.size.width * 0.64).clamp(320.0, 500.0),
          height: (mq.size.height * 0.72).clamp(220.0, 320.0),
          child: PlayerGlassSurface(
            borderRadius: 24,
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: CupertinoTextField(
                        controller: _titulkyCtrl,
                        placeholder: 'Hledat na Titulky.com...',
                        placeholderStyle: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white60,
                          fontSize: 13.5,
                        ),
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 14,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.06),
                            width: 0.5,
                          ),
                        ),
                        onSubmitted: (_) => _runTitulkySearch(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PlayerGlassIconButton(
                      icon: CupertinoIcons.search,
                      size: 36,
                      iconSize: 16,
                      onTap: () {
                        if (!_titulkySearching) _runTitulkySearch();
                      },
                    ),
                    const SizedBox(width: 6),
                    PlayerGlassIconButton(
                      icon: CupertinoIcons.xmark,
                      size: 36,
                      iconSize: 15,
                      onTap: _closePopover,
                    ),
                  ],
                ),
                if (_titulkyErr != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _titulkyErr!,
                      style: const TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: KinoLogoStyle.pink,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: _titulkySearching
                      ? const Center(child: CupertinoActivityIndicator())
                      : _titulkyResults.isEmpty
                          ? const Center(
                              child: Text(
                                'Žádné titulky nenalezeny.',
                                style: TextStyle(
                                  fontFamily: NetflixTheme.bodyFont,
                                  color: Colors.white70,
                                  fontSize: 13,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            )
                          : ListView.separated(
                              physics: const BouncingScrollPhysics(),
                              itemCount: _titulkyResults.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 5),
                              itemBuilder: (_, idx) {
                                final item = _titulkyResults[idx];
                                final busy = _titulkyBusyId == item.id;
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _activateTitulkyItem(item),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: item.language == 'SK'
                                                ? const Color(0xE6164E63)
                                                : const Color(0xE614532D),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            item.language,
                                            style: const TextStyle(
                                              fontFamily: NetflixTheme.bodyFont,
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            item.releaseName.isNotEmpty
                                                ? item.releaseName
                                                : item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: NetflixTheme.bodyFont,
                                              color: Colors.white,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        busy
                                            ? const CupertinoActivityIndicator(
                                                radius: 8,
                                              )
                                            : const Icon(
                                                CupertinoIcons
                                                    .arrow_down_circle,
                                                color: Colors.white,
                                                size: 18,
                                              ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        );
        break;

      case _ActivePopover.audioSubSettings:
        final boostEnabled = _appState.settings.allowAudioBoost;
        align = Alignment.bottomLeft;
        pad = EdgeInsets.only(
          left: 18 + mq.padding.left,
          bottom: 58 + mq.padding.bottom,
        );
        card = SizedBox(
          width: (mq.size.width * 0.56).clamp(320.0, 440.0),
          child: PlayerGlassSurface(
            borderRadius: 24,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _segRow<int>(
                        items: const [(0, 'Zvuk & Sync'), (1, 'Vzhled titulků')],
                        current: _settingsTab,
                        onPick: (t) => setState(() => _settingsTab = t),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PlayerGlassIconButton(
                      icon: CupertinoIcons.xmark,
                      size: 32,
                      iconSize: 14,
                      onTap: _closePopover,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_settingsTab == 0) ...[
                  _popoverHeader(
                    boostEnabled
                        ? 'Zesílení dialogů (Audio Boost)'
                        : 'Zesílení dialogů (vypnuto v Nastavení)',
                  ),
                  _segRow<int>(
                    items: const [(100, '100 %'), (150, '150 %'), (200, '200 %')],
                    current: _isAudioMuted
                        ? 100
                        : (_volumeGainPct >= 185
                            ? 200
                            : (_volumeGainPct >= 125 ? 150 : 100)),
                    onPick: (v) => _setGainPreset(v.toDouble()),
                  ),
                  const SizedBox(height: 4),
                  _popoverHeader(
                    'Synchronizace · ${_subDelaySec >= 0 ? '+' : ''}${_subDelaySec.toStringAsFixed(1)} s',
                  ),
                  Row(
                    children: [
                      for (final step in const [-0.5, -0.1, 0.0, 0.1, 0.5])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: PlayerGlassPill(
                              label: step == 0.0
                                  ? '0.0s'
                                  : '${step > 0 ? '+' : ''}${step}s',
                              active: step == 0.0 && _subDelaySec == 0.0,
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              onTap: () => _shiftSubDelay(step),
                            ),
                          ),
                        ),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Text(
                        'Výška · ${_subBottomOffset.round()} px',
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                            trackHeight: 3.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                          ),
                          child: Slider(
                            min: 10.0,
                            max: 140.0,
                            value: _subBottomOffset.clamp(10.0, 140.0),
                            onChanged: (v) =>
                                setState(() => _subBottomOffset = v),
                            onChangeEnd: (_) {
                              AppHaptics.selection();
                              unawaited(_persistSubtitleSettings());
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  _segRow<double>(
                    items: const [
                      (18.0, 'Malé'),
                      (24.0, 'Střední'),
                      (30.0, 'Velké'),
                      (36.0, 'Obří'),
                    ],
                    current: _subFontSize,
                    onPick: (v) {
                      setState(() => _subFontSize = v);
                      unawaited(_persistSubtitleSettings());
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _segRow<_SubFontMode>(
                          items: _SubFontMode.values
                              .map((m) => (m, m.label))
                              .toList(),
                          current: _subFontMode,
                          onPick: (m) {
                            setState(() => _subFontMode = m);
                            unawaited(_persistSubtitleSettings());
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ...List.generate(_subColors.length, (i) {
                        final active = _subColorIdx == i;
                        return GestureDetector(
                          onTap: () {
                            AppHaptics.selection();
                            setState(() => _subColorIdx = i);
                            unawaited(_persistSubtitleSettings());
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: active ? 28 : 24,
                            height: active ? 28 : 24,
                            margin: const EdgeInsets.only(left: 6),
                            decoration: BoxDecoration(
                              color: _subColors[i],
                              shape: BoxShape.circle,
                              border: active
                                  ? Border.all(
                                      color: Colors.white,
                                      width: 2.0,
                                    )
                                  : null,
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _segRow<_SubBgMode>(
                    items:
                        _SubBgMode.values.map((b) => (b, b.label)).toList(),
                    current: _subBgMode,
                    onPick: (b) {
                      setState(() => _subBgMode = b);
                      unawaited(_persistSubtitleSettings());
                    },
                  ),
                ],
              ],
            ),
          ),
        );
        break;

      case _ActivePopover.speed:
        final sleepLabel = _sleepAtEpisodeEnd
            ? 'Konec dílu'
            : (_sleepMinutes > 0 ? '$_sleepMinutes min' : 'Vyp');
        align = Alignment.bottomLeft;
        pad = EdgeInsets.only(
          left: 118 + mq.padding.left,
          bottom: 58 + mq.padding.bottom,
        );
        card = SizedBox(
          width: 300,
          child: PlayerGlassSurface(
            borderRadius: 22,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _popoverHeader('Rychlost přehrávání'),
                Row(
                  children: [0.75, 1.0, 1.25, 1.5, 2.0]
                      .map(
                        (r) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: PlayerGlassPill(
                              label: '${r == 1.0 ? '1' : r}x',
                              active: _playbackSpeed == r,
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              onTap: () => _setSpeed(r),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 4),
                _popoverHeader('Časovač vypnutí · $sleepLabel'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final opt in [
                      (0, false, 'Vypnuto'),
                      (15, false, '15 min'),
                      (30, false, '30 min'),
                      (45, false, '45 min'),
                      (60, false, '60 min'),
                      if (widget.ctx.mediaType == 'tv') (0, true, 'Konec dílu'),
                    ])
                      PlayerGlassPill(
                        label: opt.$3,
                        active: _sleepMinutes == opt.$1 &&
                            _sleepAtEpisodeEnd == opt.$2,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        onTap: () =>
                            _setSleepTimer(opt.$1, atEpisodeEnd: opt.$2),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
        break;

      case _ActivePopover.zoom:
        final pct = (_videoScale * 100).round();
        align = Alignment.bottomRight;
        pad = EdgeInsets.only(
          right: 18 + mq.padding.right,
          bottom: 58 + mq.padding.bottom,
        );
        card = SizedBox(
          width: 282,
          child: PlayerGlassSurface(
            borderRadius: 22,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _popoverHeader('Velikost obrazu · $pct %'),
                SliderTheme(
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
                    min: 0.50,
                    max: 1.40,
                    value: _videoScale.clamp(0.50, 1.40),
                    onChanged: (v) => setState(
                      () => _videoScale = (v - 1.0).abs() < 0.02 ? 1.0 : v,
                    ),
                    onChangeEnd: (_) => AppHaptics.selection(),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final preset in const [
                      (0.75, '75 %'),
                      (0.85, '85 %'),
                      (1.00, '100 %'),
                      (1.28, 'Vyplnit'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: PlayerGlassPill(
                            label: preset.$2,
                            active: (_videoScale - preset.$1).abs() < 0.03,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            onTap: () =>
                                setState(() => _videoScale = preset.$1),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
        break;

      case _ActivePopover.none:
        return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closePopover,
            child: const ColoredBox(color: Color(0x14000000)),
          ),
          Align(
            alignment: align,
            child: Padding(
              padding: pad,
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_activePopover),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - t) * 14.0),
                    child: child,
                  ),
                ),
                child: card,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDuration(Duration d) {
    final total = d.inSeconds.abs();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _fmtSignedSec(int sec) => '${sec >= 0 ? '+' : '-'}${sec.abs()} s';

  String _zoomButtonLabel() {
    final pct = (_videoScale * 100).round();
    if ((_videoScale - 1.0).abs() <= 0.02) return 'Originál';
    if (_videoScale > 1.20) return 'Vyplnit';
    return '$pct %';
  }

  Widget _badgeChip(String label, {Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: (color ?? Colors.white).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.06),
            width: 0.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: NetflixTheme.bodyFont,
            color: color ?? Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            decoration: TextDecoration.none,
          ),
        ),
      );

  @override
  void dispose() {
    final isActiveOwner = _activeInstanceId == _instanceId;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    _seekDebounceTimer?.cancel();
    _seekIndicatorHideTimer?.cancel();
    _sleepTimer?.cancel();
    _pipWatchdogTimer?.cancel();
    _singleTapTimer?.cancel();
    _tapBurstResetTimer?.cancel();
    _bufferingDelayTimer?.cancel();
    _homeIndicatorTimer?.cancel();
    _hudAnimCtrl.dispose();
    _titulkyCtrl.dispose();
    _positionNotifier.dispose();
    _bufferedNotifier.dispose();
    _scrubTargetNotifier.dispose();
    _seekIndicatorDeltaNotifier.dispose();
    _seekIndicatorTargetNotifier.dispose();
    _subtitleTextNotifier.dispose();

    if (_lastScrobbleState != 'stop') _sendTraktScrobble('stop');
    _saveLocalProgress(force: true);

    if (isActiveOwner) {
      PipController.instance.isSystemPipActive = false;
      unawaited(WakelockPlus.disable().catchError((_) {}));
      AudioNowPlayingService.instance.clear();

      if (Platform.isIOS) {
        _pipChannel.setMethodCallHandler(null);
        if (_isSystemPipActive) {
          unawaited(_pipChannel.invokeMethod('stopPip').catchError((_) => false));
        }
        unawaited(_mediaChannel
            .invokeMethod('detachVolumeOverlay')
            .catchError((_) => false));
        unawaited(_mediaChannel
            .invokeMethod('setHomeIndicatorHidden', {'hidden': false})
            .catchError((_) => false));
      }
      _ksChannel.setMethodCallHandler(null);
      if (_mediaLoaded) {
        unawaited(_ksChannel.invokeMethod('dispose').catchError((_) => false));
      }
      StorageService.applyPreferredOrientation();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      LiquidGlassRefresh.scheduleRefresh(
        delay: const Duration(milliseconds: 480),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final controlsInteractive =
        _showControls && !_isLocked && _dragAxis == _DragAxis.none;
    final allowBoost = _appState.settings.allowAudioBoost;
    final combinedVolPct = _currentCombinedVolumePct;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Nativní video UiKitView
          Positioned.fill(
            child: ClipRect(
              child: AnimatedScale(
                scale: _videoScale,
                duration: _dragAxis == _DragAxis.pinch
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: (Platform.isIOS && _mountPlatformView)
                    ? UiKitView(
                        viewType: 'cz.kinoplus/ksplayer_view',
                        creationParamsCodec: const StandardMessageCodec(),
                        onPlatformViewCreated: (_) => _onPlatformViewCreated(),
                      )
                    : const ColoredBox(color: Colors.black),
              ),
            ),
          ),

          // 2. Titulky
          if (!_isSystemPipActive)
            Positioned(
              left: 24,
              right: 24,
              bottom: _subBottomOffset,
              child: IgnorePointer(
                child: ValueListenableBuilder<String>(
                  valueListenable: _subtitleTextNotifier,
                  builder: (_, text, __) => text.isEmpty
                      ? const SizedBox.shrink()
                      : Center(
                          child: Text(
                            text,
                            textAlign: TextAlign.center,
                            style: _buildSubtitleStyle(),
                          ),
                        ),
                ),
              ),
            ),

          // 3. Syrový Listener
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _handlePointerDown,
              onPointerMove: _handlePointerMove,
              onPointerUp: _handlePointerUp,
              onPointerCancel: _handlePointerCancel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (d) async {
                  final size = MediaQuery.of(context).size;
                  final rawDown = _rawFirstPointerDownPos ?? d.localPosition;
                  if (_isLocked ||
                      _activePopover != _ActivePopover.none ||
                      _isTopOrBottomOrCornerRejected(rawDown, size)) {
                    return;
                  }
                  _longPressFired = true;
                  _singleTapTimer?.cancel();
                  AppHaptics.medium();
                  setState(() => _isSpeedBoostActive = true);
                  await _setNativeRate(2.0);
                },
                onLongPressEnd: (_) async {
                  if (!_isSpeedBoostActive) return;
                  setState(() => _isSpeedBoostActive = false);
                  await _setNativeRate(_playbackSpeed);
                },
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                child: const SizedBox.expand(),
              ),
            ),
          ),

          // 4. Načítací indikátor
          if (_showBufferingIndicator &&
              _isBuffering &&
              _dragAxis != _DragAxis.horizontal &&
              !_suppressSpinnerForSeek)
            const Center(
              child: IgnorePointer(
                child: CupertinoActivityIndicator(radius: 16),
              ),
            ),

          // 5. Outplayer seek indikátor
          Positioned(
            top: mq.padding.top + (controlsInteractive ? 56.0 : 14.0),
            left: mq.padding.left + 16.0,
            child: IgnorePointer(
              child: ValueListenableBuilder<int?>(
                valueListenable: _seekIndicatorDeltaNotifier,
                builder: (_, deltaSec, __) {
                  if (deltaSec == null) return const SizedBox.shrink();
                  return ValueListenableBuilder<Duration?>(
                    valueListenable: _seekIndicatorTargetNotifier,
                    builder: (_, target, ___) {
                      final effTarget = target ?? _positionNotifier.value;
                      return PlayerGlassSurface(
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              deltaSec < 0
                                  ? CupertinoIcons.arrow_left
                                  : CupertinoIcons.arrow_right,
                              color: Colors.white,
                              size: 17,
                            ),
                            const SizedBox(width: 9),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _fmtSignedSec(deltaSec),
                                  style: const TextStyle(
                                    fontFamily: NetflixTheme.displayFont,
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                Text(
                                  '${_fmtDuration(effTarget)} / ${_fmtDuration(_duration)}',
                                  style: const TextStyle(
                                    fontFamily: NetflixTheme.bodyFont,
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),

          // 6. Rychlost 2.0x boost
          if (_isSpeedBoostActive)
            const Positioned(
              top: 24,
              left: 0,
              right: 0,
              child: Center(
                child: IgnorePointer(
                  child: PlayerGlassSurface(
                    borderRadius: 999,
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                    child: Text(
                      'Rychlost 2.0x ▶▶',
                      style: TextStyle(
                        fontFamily: NetflixTheme.bodyFont,
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 7. Indikátor jasu a hlasitosti
          if (_dragAxis == _DragAxis.verticalLeft ||
              _dragAxis == _DragAxis.verticalRight)
            Center(
              child: IgnorePointer(
                child: PlayerGlassSurface(
                  borderRadius: 16,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _dragAxis == _DragAxis.verticalLeft
                            ? CupertinoIcons.sun_max_fill
                            : (combinedVolPct <= 1
                                ? CupertinoIcons.speaker_slash_fill
                                : CupertinoIcons.speaker_2_fill),
                        color: Colors.white,
                        size: 19,
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 104,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: _dragAxis == _DragAxis.verticalLeft
                                ? _systemBrightness.clamp(0.0, 1.0)
                                : (combinedVolPct / (allowBoost ? 200.0 : 100.0))
                                    .clamp(0.0, 1.0),
                            minHeight: 4.5,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _dragAxis == _DragAxis.verticalLeft
                            ? '${(_systemBrightness * 100).round()} %'
                            : '${combinedVolPct.round()} %',
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()],
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_zoomBadgeText != null)
            Center(
              child: IgnorePointer(
                child: PlayerGlassSurface(
                  borderRadius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.arrow_up_left_arrow_down_right,
                        color: Colors.white,
                        size: 15,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        _zoomBadgeText!,
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_centerToastLabel != null)
            Center(
              child: IgnorePointer(
                child: PlayerGlassSurface(
                  borderRadius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_centerToastIcon != null) ...[
                        Icon(_centerToastIcon, color: Colors.white, size: 17),
                        const SizedBox(width: 7),
                      ],
                      Text(
                        _centerToastLabel!,
                        style: const TextStyle(
                          fontFamily: NetflixTheme.bodyFont,
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 8. Centrální HUD
          AnimatedBuilder(
            animation: _hudFade,
            builder: (context, _) {
              final hudMounted = _hudFade.value > 0.0 &&
                  !_isLocked &&
                  _dragAxis == _DragAxis.none;
              return Visibility(
                visible: hudMounted,
                maintainState: false,
                child: FadeTransition(
                  opacity: _hudFade,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.45),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.52),
                              ],
                              stops: const [0.0, 0.22, 0.76, 1.0],
                            ),
                          ),
                        ),
                      ),

                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !controlsInteractive,
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  PlayerGlassIconButton(
                                    icon: CupertinoIcons.chevron_back,
                                    size: 36,
                                    iconSize: 18,
                                    onTap: () => Navigator.of(context).pop(),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            widget.ctx.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: NetflixTheme.displayFont,
                                              color: Colors.white,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w700,
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        _badgeChip(widget.stream.resolution),
                                        if (widget
                                            .stream.hdrLabel.isNotEmpty) ...[
                                          const SizedBox(width: 4),
                                          _badgeChip(
                                            widget.stream.hdrLabel,
                                            color: const Color(0xFFFBBF24),
                                          ),
                                        ],
                                        const SizedBox(width: 4),
                                        _badgeChip(widget.stream.codecShort),
                                      ],
                                    ),
                                  ),
                                  PlayerGlassIconButton(
                                    icon: CupertinoIcons.rectangle_on_rectangle,
                                    size: 36,
                                    iconSize: 16,
                                    onTap: _handlePipButton,
                                  ),
                                  const SizedBox(width: 7),
                                  PlayerGlassIconButton(
                                    icon: Icons.airplay_rounded,
                                    size: 36,
                                    iconSize: 17,
                                    onTap: _handleAirPlayButton,
                                  ),
                                  const SizedBox(width: 7),
                                  PlayerGlassIconButton(
                                    icon: CupertinoIcons.lock_open,
                                    size: 36,
                                    iconSize: 16,
                                    onTap: () {
                                      AppHaptics.light();
                                      setState(() {
                                        _activePopover = _ActivePopover.none;
                                        _isLocked = true;
                                      });
                                      _setHudVisible(true, resetTimer: true);
                                    },
                                  ),
                                  const SizedBox(width: 7),
                                  PlayerGlassIconButton(
                                    icon: CupertinoIcons.layers,
                                    size: 36,
                                    iconSize: 16,
                                    onTap: _openSourcesSheet,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      if (_activePopover == _ActivePopover.none)
                        Center(
                          child: IgnorePointer(
                            ignoring: !controlsInteractive,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PlayerGlassIconButton(
                                  icon: CupertinoIcons.gobackward_10,
                                  size: 50,
                                  iconSize: 23,
                                  onTap: () => _seekImmediateRelative(-10),
                                ),
                                const SizedBox(width: 28),
                                PlayerGlassIconButton(
                                  icon: _isPlaying
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill,
                                  size: 68,
                                  iconSize: 32,
                                  onTap: () => unawaited(_togglePlayPause()),
                                ),
                                const SizedBox(width: 28),
                                PlayerGlassIconButton(
                                  icon: CupertinoIcons.goforward_10,
                                  size: 50,
                                  iconSize: 23,
                                  onTap: () => _seekImmediateRelative(10),
                                ),
                              ],
                            ),
                          ),
                        ),

                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !controlsInteractive,
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      ListenableBuilder(
                                        listenable: Listenable.merge([
                                          _scrubTargetNotifier,
                                          _positionNotifier,
                                        ]),
                                        builder: (_, __) {
                                          final shown =
                                              _scrubTargetNotifier.value ??
                                                  _positionNotifier.value;
                                          return Text(
                                            _fmtDuration(shown),
                                            style: const TextStyle(
                                              fontFamily: NetflixTheme.bodyFont,
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                              decoration: TextDecoration.none,
                                            ),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _DragOnlyScrubBar(
                                          positionNotifier: _positionNotifier,
                                          bufferedNotifier: _bufferedNotifier,
                                          scrubTargetNotifier:
                                              _scrubTargetNotifier,
                                          getDuration: () => _duration,
                                          onDragStart: () {
                                            _hudTimer?.cancel();
                                            _scrubTargetNotifier.value =
                                                _positionNotifier.value;
                                          },
                                          onDragUpdate: (ratio) {
                                            final maxMs = _duration
                                                .inMilliseconds
                                                .toDouble()
                                                .clamp(1.0, double.infinity);
                                            _scrubTargetNotifier.value =
                                                Duration(
                                              milliseconds:
                                                  (ratio * maxMs).round(),
                                            );
                                          },
                                          onDragEnd: (ratio) {
                                            final maxMs = _duration
                                                .inMilliseconds
                                                .toDouble()
                                                .clamp(1.0, double.infinity);
                                            final t = Duration(
                                              milliseconds:
                                                  (ratio * maxMs).round(),
                                            );
                                            AppHaptics.selection();
                                            _scrubTargetNotifier.value = null;
                                            unawaited(_seekTo(t));
                                            _syncNativePipState();
                                            _resetHudTimer();
                                          },
                                          onDragCancel: () {
                                            _scrubTargetNotifier.value = null;
                                            _resetHudTimer();
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      ListenableBuilder(
                                        listenable: Listenable.merge([
                                          _scrubTargetNotifier,
                                          _positionNotifier,
                                        ]),
                                        builder: (_, __) {
                                          final shown =
                                              _scrubTargetNotifier.value ??
                                                  _positionNotifier.value;
                                          final rem = _duration > shown
                                              ? _duration - shown
                                              : Duration.zero;
                                          return Text(
                                            '-${_fmtDuration(rem)}',
                                            style: const TextStyle(
                                              fontFamily: NetflixTheme.bodyFont,
                                              color: Colors.white70,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                              decoration: TextDecoration.none,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          PlayerGlassPill(
                                            label: 'Zvuk a titulky',
                                            icon: CupertinoIcons.captions_bubble,
                                            active: _activePopover ==
                                                    _ActivePopover.audioSubs ||
                                                _activePopover ==
                                                    _ActivePopover
                                                        .audioSubSettings ||
                                                _activePopover ==
                                                    _ActivePopover
                                                        .titulkySearch,
                                            onTap: () => _openPopover(
                                                _ActivePopover.audioSubs),
                                          ),
                                          const SizedBox(width: 8),
                                          PlayerGlassPill(
                                            label: _sleepMinutes > 0 ||
                                                    _sleepAtEpisodeEnd
                                                ? '${_playbackSpeed}x • ☾'
                                                : '${_playbackSpeed}x',
                                            icon: CupertinoIcons.speedometer,
                                            active: _activePopover ==
                                                    _ActivePopover.speed ||
                                                _playbackSpeed != 1.0 ||
                                                _sleepMinutes > 0 ||
                                                _sleepAtEpisodeEnd,
                                            onTap: () => _openPopover(
                                                _ActivePopover.speed),
                                          ),
                                        ],
                                      ),
                                      if (_appState
                                          .settings.enablePinchToZoom)
                                        PlayerGlassPill(
                                          label: _zoomButtonLabel(),
                                          icon: CupertinoIcons
                                              .arrow_up_left_arrow_down_right,
                                          active: _activePopover ==
                                                  _ActivePopover.zoom ||
                                              (_videoScale - 1.0).abs() >
                                                  0.02,
                                          onTap: () =>
                                              _openPopover(_ActivePopover.zoom),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // 9. Popovery
          _buildActivePopoverLayer(context),

          // 10. Bílo-skleněná pilulka „Přeskočit intro ▶“
          if (_showSkipIntro &&
              !_isLocked &&
              _dragAxis == _DragAxis.none &&
              _activePopover == _ActivePopover.none)
            Positioned(
              right: 22,
              bottom: 84,
              child: SafeArea(
                child: LiquidGlassPressable(
                  onTap: _skipIntro,
                  pressedScale: 0.96,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x44000000),
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Text(
                      'Přeskočit intro ▶',
                      style: TextStyle(
                        fontFamily: NetflixTheme.displayFont,
                        color: Color(0xFF0A0A0C),
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 11. Bílo-skleněná pilulka „Další epizoda (S{s} E{e+1}) ▶“
          if (_showNextEpisodePill &&
              !_showSkipIntro &&
              !_isLocked &&
              _dragAxis == _DragAxis.none &&
              _activePopover == _ActivePopover.none)
            Positioned(
              right: 22,
              bottom: 84,
              child: SafeArea(
                child: LiquidGlassPressable(
                  onTap: _goToNextEpisode,
                  pressedScale: 0.96,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x44000000),
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Text(
                      'Další epizoda (S${widget.ctx.season ?? 1} E${(widget.ctx.episode ?? 1) + 1}) ▶',
                      style: const TextStyle(
                        fontFamily: NetflixTheme.displayFont,
                        color: Color(0xFF0A0A0C),
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 12. Tlačítko odemknutí
          if (_isLocked)
            Positioned(
              top: mq.padding.top + 14.0,
              left: 0,
              right: 0,
              child: Center(
                child: AnimatedBuilder(
                  animation: _hudFade,
                  builder: (_, __) => Visibility(
                    visible: _hudFade.value > 0.0,
                    maintainState: false,
                    child: IgnorePointer(
                      ignoring: !_showControls,
                      child: FadeTransition(
                        opacity: _hudFade,
                        child: PlayerGlassPill(
                          label: 'Odemknout',
                          icon: CupertinoIcons.lock_fill,
                          active: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          onTap: () {
                            AppHaptics.light();
                            setState(() => _isLocked = false);
                            _setHudVisible(true);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DragOnlyScrubBar extends StatefulWidget {
  final ValueNotifier<Duration> positionNotifier;
  final ValueNotifier<Duration> bufferedNotifier;
  final ValueNotifier<Duration?> scrubTargetNotifier;
  final Duration Function() getDuration;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;
  final VoidCallback onDragCancel;

  const _DragOnlyScrubBar({
    required this.positionNotifier,
    required this.bufferedNotifier,
    required this.scrubTargetNotifier,
    required this.getDuration,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
  });

  @override
  State<_DragOnlyScrubBar> createState() => _DragOnlyScrubBarState();
}

class _DragOnlyScrubBarState extends State<_DragOnlyScrubBar> {
  final ValueNotifier<bool> _draggingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _dragRatioNotifier = ValueNotifier<double?>(null);

  double _dragStartRatio = 0.0;
  double _dragStartDx = 0.0;

  @override
  void dispose() {
    _draggingNotifier.dispose();
    _dragRatioNotifier.dispose();
    super.dispose();
  }

  double _ratioFromDx(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  double _currentProgressRatio() {
    final maxMs = widget
        .getDuration()
        .inMilliseconds
        .toDouble()
        .clamp(1.0, double.infinity);
    final shown =
        widget.scrubTargetNotifier.value ?? widget.positionNotifier.value;
    return (shown.inMilliseconds.toDouble() / maxMs).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            final dx = details.localPosition.dx;
            final curProg = _currentProgressRatio();
            final thumbCenterX =
                curProg * (width - 13.0).clamp(1.0, double.infinity) + 6.5;
            final nearThumb = (dx - thumbCenterX).abs() <= 28.0;
            final startRatio =
                nearThumb ? _ratioFromDx(dx, width) : curProg;
            _dragStartDx = dx;
            _dragStartRatio = startRatio;
            _draggingNotifier.value = true;
            _dragRatioNotifier.value = startRatio;
            widget.onDragStart();
            widget.onDragUpdate(startRatio);
          },
          onHorizontalDragUpdate: (details) {
            if (!_draggingNotifier.value || width <= 0) return;
            final deltaRatio = (details.localPosition.dx - _dragStartDx) / width;
            final nextRatio = (_dragStartRatio + deltaRatio).clamp(0.0, 1.0);
            _dragRatioNotifier.value = nextRatio;
            widget.onDragUpdate(nextRatio);
          },
          onHorizontalDragEnd: (_) {
            if (!_draggingNotifier.value) return;
            final finalRatio = _dragRatioNotifier.value ?? _currentProgressRatio();
            _draggingNotifier.value = false;
            _dragRatioNotifier.value = null;
            widget.onDragEnd(finalRatio);
          },
          onHorizontalDragCancel: () {
            if (!_draggingNotifier.value) return;
            _draggingNotifier.value = false;
            _dragRatioNotifier.value = null;
            widget.onDragCancel();
          },
          child: SizedBox(
            height: 30,
            width: double.infinity,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _draggingNotifier,
                _dragRatioNotifier,
                widget.positionNotifier,
                widget.bufferedNotifier,
                widget.scrubTargetNotifier,
              ]),
              builder: (_, __) {
                final dragging = _draggingNotifier.value;
                final maxMs = widget
                    .getDuration()
                    .inMilliseconds
                    .toDouble()
                    .clamp(1.0, double.infinity);
                final activeRatio = (dragging
                        ? (_dragRatioNotifier.value ?? _currentProgressRatio())
                        : _currentProgressRatio())
                    .clamp(0.0, 1.0);
                final rawBuf = (widget.bufferedNotifier.value.inMilliseconds
                            .toDouble() /
                        maxMs)
                    .clamp(0.0, 1.0);
                final bufferedRatio = rawBuf.clamp(activeRatio, 1.0);
                final thumbRadius = dragging ? 8.5 : 6.5;
                final usableWidth =
                    (width - thumbRadius * 2).clamp(1.0, double.infinity);
                final thumbLeft = activeRatio * usableWidth;

                return Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: dragging ? 5.0 : 3.8,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: bufferedRatio,
                      child: Container(
                        height: dragging ? 5.0 : 3.8,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: activeRatio,
                      child: Container(
                        height: dragging ? 5.0 : 3.8,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Positioned(
                      left: thumbLeft,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 110),
                        width: thumbRadius * 2,
                        height: thumbRadius * 2,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}