import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Vysoce efektivní diagnostická telemetrie a logger pro KinoPlus.
/// Každý řádek se okamžitě zapisuje na disk (`FileMode.append`, `flush: true`)
/// do `ApplicationDocumentsDirectory/kinoplus_log.txt`, aby záznam přežil i pád aplikace.
/// Při spuštění aplikace se starý log NEMAZÁ – maže se pouze ručně tlačítkem „Smazat“.
class LogService {
  LogService._();
  static final LogService instance = LogService._();

  static const String appVersion = '2.2.0';
  static const int maxLines = 3000;
  static const int maxFileBytes = 600 * 1024;
  static const MethodChannel _mediaChannel =
      MethodChannel('cz.kinoplus/ios_media');

  static final RegExp _kvSecretRe = RegExp(
    r'((?:password|passwd|pass|wst|token|access_token|refresh_token|api_key|tmdb_api_key|client_secret)\s*[=:]\s*)([^\s&;,"\x27]+)',
    caseSensitive: false,
  );
  static final RegExp _jsonSecretRe = RegExp(
    r'("(?:password|passwd|wst|token|access_token|refresh_token|api_key|tmdb_api_key)"\s*:\s*")([^"]*)(")',
    caseSensitive: false,
  );
  static final RegExp _bearerSecretRe = RegExp(
    r'(Authorization\s*:\s*(?:Bearer|Basic)\s+)([^\s\r\n]+)',
    caseSensitive: false,
  );
  static final RegExp _emailRe = RegExp(
    r'\b([A-Za-z0-9._%+\-])[A-Za-z0-9._%+\-]*(@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})\b',
  );

  bool _enabled = false;
  bool _paused = false;
  int _batteryHealthPct = 100;
  String currentScreen = 'Domů';

  File? _cachedLogFile;
  final ValueNotifier<String> sizeLabelNotifier = ValueNotifier<String>('0 B');

  Timer? _periodicTimer;
  Timer? _sizeDebounceTimer;
  bool _timingCallbackRegistered = false;

  DateTime _lastJankLogAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _unpluggedStartAt;
  double? _unpluggedStartPct;
  String _lastBatteryState = '';

  bool get enabled => _enabled;
  int get batteryHealthPct => _batteryHealthPct;

  static String sanitize(String input) {
    if (input.isEmpty) return input;
    var out = input;
    out = out.replaceAllMapped(_kvSecretRe, (m) => '${m.group(1)}***');
    out = out.replaceAllMapped(
      _jsonSecretRe,
      (m) => '${m.group(1)}***${m.group(3)}',
    );
    out = out.replaceAllMapped(_bearerSecretRe, (m) => '${m.group(1)}***');
    out = out.replaceAllMapped(_emailRe, (m) => '${m.group(1)}***${m.group(2)}');
    return out;
  }

  Future<File> _ensureLogFile() async {
    if (_cachedLogFile != null) return _cachedLogFile!;
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/kinoplus_log.txt');
    _cachedLogFile = file;
    return file;
  }

  void _appendLineImmediate(String line) {
    final file = _cachedLogFile;
    if (file == null) return;
    try {
      file.writeAsStringSync(
        '$line\n',
        mode: FileMode.append,
        flush: true,
      );
      _scheduleSizeRefresh();
    } catch (_) {}
  }

  void _scheduleSizeRefresh() {
    if (_paused || (_sizeDebounceTimer?.isActive ?? false)) return;
    _sizeDebounceTimer = Timer(const Duration(seconds: 1), () {
      _sizeDebounceTimer = null;
      if (!_paused) {
        unawaited(refreshSizeLabel());
      }
    });
  }

  Future<void> _ensureHeaderForSession() async {
    try {
      final file = await _ensureLogFile();
      final exists = await file.exists();
      if (!exists || (await file.length()) == 0) {
        final header = '${_buildHeaderText()}\n';
        file.writeAsStringSync(header, mode: FileMode.write, flush: true);
      } else {
        final len = await file.length();
        if (len > maxFileBytes) {
          final lines = await file.readAsLines();
          final keep = lines.length > maxLines
              ? lines.sublist(lines.length - (maxLines - 200))
              : lines;
          final trimmed = '${_buildHeaderText()}\n${keep.join('\n')}\n';
          file.writeAsStringSync(trimmed, mode: FileMode.write, flush: true);
        }
        final sessionMarker =
            '\n--- Nová relace: ${DateTime.now().toIso8601String()} | Verze: $appVersion | Kondice baterie: $_batteryHealthPct % ---';
        _appendLineImmediate(sessionMarker);
      }
    } catch (_) {}
  }

  void _startActiveMonitors() {
    if (!_enabled || _paused) return;
    if (!_timingCallbackRegistered) {
      _timingCallbackRegistered = true;
      SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
    }
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) {
        if (_enabled && !_paused) {
          unawaited(captureDeviceSnapshot(reason: 'periodic_60s'));
        }
      },
    );
  }

  void _stopActiveMonitors() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _sizeDebounceTimer?.cancel();
    _sizeDebounceTimer = null;
    if (_timingCallbackRegistered) {
      _timingCallbackRegistered = false;
      SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
    }
  }

  /// Okamžitě zastaví periodické časovače, frame callbacky a monitoring baterie na pozadí.
  void pauseForBackground() {
    if (_paused) return;
    _paused = true;
    _stopActiveMonitors();
    if (Platform.isIOS && _enabled) {
      unawaited(_mediaChannel
          .invokeMethod<bool>('setTelemetryEnabled', {'enabled': false})
          .catchError((_) => false));
    }
  }

  /// Po návratu z pozadí potichu obnoví aktuální relaci bez vytváření nové hlavičky.
  void resumeFromBackground() {
    if (!_paused) return;
    _paused = false;
    if (!_enabled) return;
    if (Platform.isIOS) {
      unawaited(_mediaChannel
          .invokeMethod<bool>('setTelemetryEnabled', {'enabled': true})
          .catchError((_) => false));
    }
    _startActiveMonitors();
  }

  Future<void> configure({
    required bool enabled,
    required int batteryHealthPct,
  }) async {
    final nextHealth = batteryHealthPct.clamp(1, 100);
    final changedHealth = _batteryHealthPct != nextHealth;
    _batteryHealthPct = nextHealth;

    await _ensureLogFile();

    if (enabled == _enabled) {
      if (_enabled && changedHealth) {
        log('SYS', 'Aktualizovaná kondice baterie: $_batteryHealthPct %');
      }
      await refreshSizeLabel();
      return;
    }

    _enabled = enabled;
    if (Platform.isIOS) {
      unawaited(_mediaChannel
          .invokeMethod<bool>(
              'setTelemetryEnabled', {'enabled': enabled && !_paused})
          .catchError((_) => false));
    }

    if (enabled) {
      _unpluggedStartAt = null;
      _unpluggedStartPct = null;
      _lastBatteryState = '';
      await _ensureHeaderForSession();
      _startActiveMonitors();
      log(
        'SYS',
        'Telemetrie spuštěna | Verze: $appVersion | Kondice baterie: $_batteryHealthPct % | OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      );
      if (!_paused) {
        await captureDeviceSnapshot(reason: 'startup');
      }
    } else {
      _stopActiveMonitors();
    }
    await refreshSizeLabel();
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (!_enabled || _paused) return;
    double maxMs = 0.0;
    for (final t in timings) {
      final ms = t.totalSpan.inMicroseconds / 1000.0;
      if (ms > maxMs) maxMs = ms;
    }
    if (maxMs <= 16.6) return;

    final now = DateTime.now();
    if (now.difference(_lastJankLogAt).inMilliseconds < 600) return;
    _lastJankLogAt = now;

    final estFps = (1000.0 / maxMs).clamp(1.0, 120.0).toStringAsFixed(1);
    if (maxMs >= 33.3) {
      log(
        'JANK_CRIT',
        'Trhání UI: ${maxMs.toStringAsFixed(1)} ms (~$estFps fps) @ $currentScreen',
      );
    } else {
      log(
        'JANK',
        'Zpomalený snímek: ${maxMs.toStringAsFixed(1)} ms (~$estFps fps) @ $currentScreen',
      );
    }
  }

  void setScreen(String name) {
    if (currentScreen == name) return;
    currentScreen = name;
    if (_enabled) {
      log('NAV', 'Obrazovka -> $name');
    }
  }

  void log(String category, String message) {
    if (!_enabled) return;
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
    final cleanMsg = sanitize(message.replaceAll('\n', ' | ').trim());
    final entry = '[$ts] [$category] $cleanMsg';
    _appendLineImmediate(entry);
  }

  void logApi(String api, String operation, int? statusCode, int elapsedMs,
      {String? error}) {
    if (!_enabled) return;
    if (error != null && error.isNotEmpty) {
      log('API_ERR', '$api/$operation selhalo (${elapsedMs} ms): $error');
    } else {
      log('API', '$api/$operation HTTP ${statusCode ?? 200} (${elapsedMs} ms)');
    }
  }

  void logError(String source, Object error, [StackTrace? stack]) {
    if (!_enabled) return;
    final stackHead = stack != null
        ? stack.toString().split('\n').take(3).join(' <- ')
        : '';
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
    final cleanMsg = sanitize(
      '$source: $error${stackHead.isNotEmpty ? ' | $stackHead' : ''}'
          .replaceAll('\n', ' | ')
          .trim(),
    );
    _appendLineImmediate('[$ts] [ERROR] $cleanMsg');
  }

  String _buildHeaderText() {
    final now = DateTime.now().toIso8601String();
    return [
      '=== KinoPlus Diagnostický Log ===',
      'Verze aplikace: $appVersion',
      'Generováno: $now',
      'OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'Zadaná maximální kapacita baterie (kondice): $_batteryHealthPct %',
      'Aktivní obrazovka: $currentScreen',
      '=================================',
    ].join('\n');
  }

  Future<void> captureDeviceSnapshot({String reason = 'sample'}) async {
    if (!_enabled || _paused || !Platform.isIOS) return;
    try {
      final data = await _mediaChannel
          .invokeMapMethod<String, dynamic>('getDeviceTelemetry');
      if (data == null || _paused) return;

      final batRaw = (data['batteryLevel'] as num?)?.toDouble() ?? -1.0;
      final batPct = batRaw >= 0 ? (batRaw * 100.0) : -1.0;
      final batState = (data['batteryState'] ?? 'unknown').toString();
      final lowPower = data['lowPowerMode'] == true;
      final thermal = (data['thermalState'] ?? 'nominal').toString();
      final ramMb = (data['ramMb'] as num?)?.toDouble() ?? 0.0;
      final netType = (data['networkType'] ?? 'unknown').toString();
      final brightness = (data['brightness'] as num?)?.toDouble() ?? 0.0;
      final audioRoute = (data['audioRoute'] ?? 'unknown').toString();

      String rateStr = '';
      if (batPct >= 0 && batState == 'unplugged') {
        if (_lastBatteryState != 'unplugged' || _unpluggedStartAt == null) {
          _unpluggedStartAt = DateTime.now();
          _unpluggedStartPct = batPct;
        } else {
          final elapsedSec =
              DateTime.now().difference(_unpluggedStartAt!).inSeconds;
          if (elapsedSec >= 180 && _unpluggedStartPct != null) {
            final drop = (_unpluggedStartPct! - batPct).clamp(0.0, 100.0);
            final perHour = drop / (elapsedSec / 3600.0);
            rateStr = ' | Spotřeba: ${perHour.toStringAsFixed(1)} %/h';
          }
        }
      } else {
        _unpluggedStartAt = null;
        _unpluggedStartPct = null;
      }
      _lastBatteryState = batState;

      final batText = batPct >= 0 ? '${batPct.round()} %' : 'N/A';
      log(
        'TELEMETRY',
        '[$reason] Bat: $batText ($batState, kondice $_batteryHealthPct %$rateStr) | '
            'LPM: ${lowPower ? "ON" : "OFF"} | Teplota: $thermal | RAM: ${ramMb.toStringAsFixed(0)} MB | '
            'Síť: $netType | Jas: ${(brightness * 100).round()} % | Audio: $audioRoute',
      );
    } catch (_) {}
  }

  Future<void> refreshSizeLabel() async {
    try {
      final file = await _ensureLogFile();
      int bytes = 0;
      if (await file.exists()) {
        bytes = await file.length();
      }
      sizeLabelNotifier.value = _formatBytes(bytes);
    } catch (_) {}
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024.0).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024.0 * 1024.0)).toStringAsFixed(2)} MB';
  }

  Future<bool> exportLog() async {
    try {
      final file = await _ensureLogFile();
      if (!await file.exists()) {
        file.writeAsStringSync(
          '${_buildHeaderText()}\n',
          mode: FileMode.write,
          flush: true,
        );
      }
      await refreshSizeLabel();
      if (Platform.isIOS) {
        final ok = await _mediaChannel.invokeMethod<bool>(
          'shareFile',
          {'path': file.path},
        );
        return ok == true;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearLog() async {
    _unpluggedStartAt = null;
    _unpluggedStartPct = null;
    try {
      final file = await _ensureLogFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    sizeLabelNotifier.value = '0 B';
  }
}