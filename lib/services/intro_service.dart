import 'package:dio/dio.dart';

import 'log_service.dart';

class IntroSkipInfo {
  final double introStartSec;
  final double introEndSec;
  final double? outroStartSec;
  final bool isFallback;

  const IntroSkipInfo({
    required this.introStartSec,
    required this.introEndSec,
    this.outroStartSec,
    this.isFallback = false,
  });
}

class IntroService {
  static const String _introDbUrl = 'https://api.introdb.app/intro';
  static const String _theIntroDbUrl = 'https://theintrodb.org/api/media';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 4),
      headers: const {'Accept': 'application/json'},
    ),
  );

  final Map<String, IntroSkipInfo> _memCache = {};

  static double? _parseSeconds(
    Map<dynamic, dynamic> map, {
    bool isEnd = false,
  }) {
    final secKeys = isEnd
        ? const ['end_sec', 'end', 'to']
        : const ['start_sec', 'start', 'from'];
    for (final k in secKeys) {
      final raw = map[k];
      if (raw is num) return raw.toDouble();
      final parsed = double.tryParse(raw?.toString() ?? '');
      if (parsed != null) return parsed;
    }
    final msKeys = isEnd ? const ['end_ms'] : const ['start_ms'];
    for (final k in msKeys) {
      final raw = map[k];
      if (raw is num) return raw.toDouble() / 1000.0;
      final parsed = double.tryParse(raw?.toString() ?? '');
      if (parsed != null) return parsed / 1000.0;
    }
    return null;
  }

  IntroSkipInfo? _parsePayload(dynamic data) {
    if (data is! Map) return null;

    double? introStart;
    double? introEnd;
    double? outroStart;

    if (data['intro'] is Map) {
      final m = data['intro'] as Map;
      introStart = _parseSeconds(m, isEnd: false);
      introEnd = _parseSeconds(m, isEnd: true);
    } else {
      introStart = _parseSeconds(data, isEnd: false);
      introEnd = _parseSeconds(data, isEnd: true);
    }

    if (data['outro'] is Map) {
      outroStart = _parseSeconds(data['outro'] as Map, isEnd: false);
    } else if (data['credits'] is Map) {
      outroStart = _parseSeconds(data['credits'] as Map, isEnd: false);
    } else if (data['outro_start_sec'] != null) {
      outroStart = double.tryParse(data['outro_start_sec'].toString());
    }

    if (introStart == null && introEnd == null && outroStart == null) {
      return null;
    }

    final start = (introStart ?? 0.0).clamp(0.0, 1200.0);
    final end = (introEnd ?? (start + 80.0)).clamp(start + 5.0, 1500.0);
    return IntroSkipInfo(
      introStartSec: start,
      introEndSec: end,
      outroStartSec: outroStart,
      isFallback: false,
    );
  }

  /// Neblokující načtení časů intra/outra z IntroDB / TheIntroDB se zálohou +85 s.
  Future<IntroSkipInfo> fetchForEpisode({
    required String imdbId,
    required int season,
    required int episode,
  }) async {
    final cleanImdb = imdbId.trim();
    const fallback = IntroSkipInfo(
      introStartSec: 5.0,
      introEndSec: 85.0,
      isFallback: true,
    );
    if (cleanImdb.isEmpty) return fallback;

    final cacheKey = '${cleanImdb}_${season}_$episode';
    final cached = _memCache[cacheKey];
    if (cached != null) return cached;

    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.get<dynamic>(
        _introDbUrl,
        queryParameters: {
          'imdb_id': cleanImdb,
          'season': season,
          'episode': episode,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      sw.stop();
      LogService.instance.logApi(
        'IntroDB',
        'intro',
        resp.statusCode,
        sw.elapsedMilliseconds,
      );
      if ((resp.statusCode ?? 500) < 400) {
        final parsed = _parsePayload(resp.data);
        if (parsed != null) {
          _memCache[cacheKey] = parsed;
          return parsed;
        }
      }
    } catch (e) {
      sw.stop();
      LogService.instance.logApi(
        'IntroDB',
        'intro',
        null,
        sw.elapsedMilliseconds,
        error: e.toString(),
      );
    }

    final sw2 = Stopwatch()..start();
    try {
      final resp = await _dio.get<dynamic>(
        _theIntroDbUrl,
        queryParameters: {
          'imdb_id': cleanImdb,
          'season': season,
          'episode': episode,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      sw2.stop();
      LogService.instance.logApi(
        'TheIntroDB',
        'media',
        resp.statusCode,
        sw2.elapsedMilliseconds,
      );
      if ((resp.statusCode ?? 500) < 400) {
        final parsed = _parsePayload(resp.data);
        if (parsed != null) {
          _memCache[cacheKey] = parsed;
          return parsed;
        }
      }
    } catch (e) {
      sw2.stop();
      LogService.instance.logApi(
        'TheIntroDB',
        'media',
        null,
        sw2.elapsedMilliseconds,
        error: e.toString(),
      );
    }

    _memCache[cacheKey] = fallback;
    return fallback;
  }
}