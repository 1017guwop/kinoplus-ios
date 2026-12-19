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
import '../services/storage_service.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/stream_sheet.dart';

enum _DragAxis { none, horizontal, verticalLeft, verticalRight, pinch }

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

  const KsSubtitleTrack({
    required this.id,
    this.title,
    this.language,
    this.uri,
  });

  factory KsSubtitleTrack.auto() => const KsSubtitleTrack(id: 'auto');
  factory KsSubtitleTrack.no() => const KsSubtitleTrack(id: 'no');
  factory KsSubtitleTrack.uri(String uri, {String? title, String? language}) =>
      KsSubtitleTrack(
        id: 'external',
        title: title,
        language: language,
        uri: uri,
      );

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
  bool get hasActivePip => _session != null;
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
      await _ksChannel.invokeMethod<bool>('playOrPause');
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
    with WidgetsBindingObserver {
  static const MethodChannel _ksChannel = MethodChannel('cz.kinoplus/ksplayer');
  static const MethodChannel _pipChannel =
      MethodChannel('cz.kinoplus/native_pip');

  final Completer<void> _platformViewCompleter = Completer<void>();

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
  Timer? _doubleTapFeedbackTimer;
  Timer? _sleepTimer;

  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier(Duration.zero);
  final ValueNotifier<Duration?> _scrubTargetNotifier = ValueNotifier(null);
  final ValueNotifier<String> _subtitleTextNotifier = ValueNotifier('');

  bool _showControls = true;
  bool _isLocked = false;
  bool _isPlaying = true;
  bool _isBuffering = true;
  Duration _duration = Duration.zero;
  KsTracks _tracks = const KsTracks();
  KsAudioTrack _activeAudio = KsAudioTrack.auto();
  KsSubtitleTrack _activeSub = KsSubtitleTrack.auto();
  bool _didAutoSelectTracks = false;

  double _videoScale = 1.0;
  double _pinchStartScale = 1.0;
  String? _zoomBadgeText;

  String? _centerToastLabel;
  IconData? _centerToastIcon;

  double _playbackSpeed = 1.0;
  bool _isSpeedBoostActive = false;

  double _brightness = 1.0;
  double _volume = 100.0;
  double _volumeBeforeMute = 100.0;
  bool _isAudioMuted = false;

  int _sleepMinutes = 0;
  bool _sleepAtEpisodeEnd = false;

  double _subDelaySec = 0.0;
  double _subFontSize = 24.0;
  _SubFontMode _subFontMode = _SubFontMode.sans;
  int _subColorIdx = 0;
  _SubBgMode _subBgMode = _SubBgMode.shadow;

  _DragAxis _dragAxis = _DragAxis.none;
  Offset _dragStartFocal = Offset.zero;
  double _dragAccumDx = 0.0;
  double _dragAccumDy = 0.0;
  Duration _dragStartPos = Duration.zero;
  double _dragStartBrightness = 1.0;
  double _dragStartVolume = 100.0;

  Offset? _lastDoubleTapPos;
  int? _doubleTapFeedbackSec;
  int _doubleTapPulseSeq = 0;

  int? _pendingResumeSec;
  String _lastScrobbleState = '';
  bool _navigatedNextEpisode = false;
  int _nextEpisodeRemainingSec = -1;
  late AppState _appState;

  static const List<Color> _subColors = [
    Colors.white,
    Color(0xFFFFE066),
    Color(0xFF7DD3FC),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    StorageService.applyPreferredOrientation(forceLandscape: true);
    unawaited(WakelockPlus.enable());

    _ksChannel.setMethodCallHandler(_handleKsPlayerCall);

    final pip = widget.existingPip;
    if (pip != null) {
      _videoScale = pip.videoScale;
      _playbackSpeed = pip.playbackSpeed;
      _volume = pip.volume;
      _volumeBeforeMute = pip.volume > 0 ? pip.volume : 100.0;
      _subDelaySec = pip.subDelaySec;
      _lastScrobbleState = pip.lastScrobbleState;
      _positionNotifier.value = pip.position;
      _duration = pip.duration;
      _pendingResumeSec = pip.position.inSeconds;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => _initPlayback());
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isSystemPipActive ||
          _startingSystemPip ||
          !_appState.settings.autoPipOnBackground) {
        return;
      }
      if (_pipSupported && _isPlaying && mounted) {
        setState(() => _showControls = false);
        _syncNativePipState();
      }
    }
  }

  void _onPlatformViewCreated() {
    if (!_platformViewCompleter.isCompleted) {
      _platformViewCompleter.complete();
    }
  }

  Future<dynamic> _handleKsPlayerCall(MethodCall call) async {
    if (_disposed || !mounted) return null;
    final args = call.arguments as Map?;
    switch (call.method) {
      case 'onPlaybackState':
        final nextPlaying = (args?['isPlaying'] as bool?) ?? _isPlaying;
        final nextBuffering = (args?['isBuffering'] as bool?) ?? _isBuffering;
        final wasPlaying = _isPlaying;
        setState(() {
          _isPlaying = nextPlaying;
          _isBuffering = nextBuffering;
        });
        if (nextPlaying != wasPlaying) {
          _syncNativePipState();
          if (nextPlaying && _lastScrobbleState != 'start') {
            _lastScrobbleState = 'start';
            _sendTraktScrobble('start');
          } else if (!nextPlaying && _lastScrobbleState == 'start') {
            _lastScrobbleState = 'pause';
            _sendTraktScrobble('pause');
          }
          if (nextPlaying && _showControls) _resetHudTimer();
        }
        AudioNowPlayingService.instance.updatePlaybackState(
          playing: _isPlaying,
          position: _positionNotifier.value,
          speed: _playbackSpeed,
          buffering: _isBuffering,
        );
        break;

      case 'onPosition':
        final pos = Duration(
          milliseconds: (args?['positionMs'] as num?)?.toInt() ?? 0,
        );
        final dur = Duration(
          milliseconds: (args?['durationMs'] as num?)?.toInt() ?? 0,
        );
        if (_scrubTargetNotifier.value == null) _positionNotifier.value = pos;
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
        _updateNextEpisodeCountdown(pos);
        break;

      case 'onTracks':
        final rawAudio = (args?['audio'] as List?) ?? const [];
        final rawSub = (args?['subtitle'] as List?) ?? const [];
        final activeAudioId = (args?['activeAudioId'] as String?) ?? 'auto';
        final activeSubId = (args?['activeSubtitleId'] as String?) ?? 'auto';

        final audioList = rawAudio.map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          return KsAudioTrack(
            id: (m['id'] ?? '').toString(),
            title: m['title']?.toString(),
            language: m['language']?.toString(),
          );
        }).toList();

        final subList = rawSub.map((e) {
          final m = Map<String, dynamic>.from(e as Map);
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
        _saveLocalProgress();
        if (_sleepAtEpisodeEnd) {
          Navigator.of(context).pop();
        } else if (_appState.settings.autoPlayNextEpisode &&
            _nextEpisode != null) {
          unawaited(_goToNextEpisode());
        }
        break;

      case 'onError':
        final msg = (args?['message'] as String?) ?? 'Chyba přehrávání';
        if (mounted) {
          setState(() => _isBuffering = false);
          NetflixTheme.showIosToast(context, msg);
        }
        break;
    }
    return null;
  }

  void _applyAppSettingsDefaults(AppSettings s) {
    if (widget.existingPip == null) {
      _volume = switch (s.dialogueBoost) {
        1 => 150.0,
        2 => 200.0,
        _ => 100.0,
      };
      _volumeBeforeMute = _volume;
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
      ),
      reloadHome: false,
    );
  }

  void _updateNextEpisodeCountdown(Duration pos) {
    if (_nextEpisode == null || _duration.inSeconds < 120) {
      if (_nextEpisodeRemainingSec != -1 && mounted) {
        setState(() => _nextEpisodeRemainingSec = -1);
      }
      return;
    }
    final rem = _duration.inSeconds - pos.inSeconds;
    final nextVal = (rem >= 0 && rem <= 25) ? rem : -1;
    if (nextVal != _nextEpisodeRemainingSec && mounted) {
      setState(() => _nextEpisodeRemainingSec = nextVal);
    }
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
    if (!_pipSupported || _disposed) return;
    unawaited(
      _pipChannel.invokeMethod<bool>('updateState', {
        'isPlaying': _isPlaying,
        'positionSec': _positionNotifier.value.inSeconds.toDouble(),
        'durationSec': _duration.inSeconds.toDouble(),
        'autoPip': _appState.settings.autoPipOnBackground,
      }).catchError((_) => false),
    );
  }

  Future<dynamic> _handleNativePipCall(MethodCall call) async {
    if (_disposed || !mounted) return null;
    switch (call.method) {
      case 'onPipTogglePlay':
        final wantPlay = (call.arguments as Map?)?['playing'] as bool?;
        if (wantPlay == true) {
          await _play();
        } else if (wantPlay == false) {
          await _pause();
        } else {
          await _playOrPause();
        }
        _syncNativePipState();
        break;
      case 'onPipSkip':
        final sec =
            ((call.arguments as Map?)?['seconds'] as num?)?.toInt() ?? 10;
        _seekRelative(sec);
        break;
      case 'onPipStarted':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        if (mounted && !_isSystemPipActive) {
          setState(() {
            _isSystemPipActive = true;
            _showControls = false;
          });
        }
        break;
      case 'onPipRestoreUI':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        _restoringFromPip = true;
        if (mounted) {
          setState(() {
            _isSystemPipActive = false;
            _showControls = true;
          });
          _resetHudTimer();
        }
        break;
      case 'onPipStopped':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        if (_restoringFromPip) {
          _restoringFromPip = false;
          return null;
        }
        if (_isSystemPipActive) {
          await _pause();
          _saveLocalProgress();
          if (_lastScrobbleState != 'stop') {
            _lastScrobbleState = 'stop';
            _sendTraktScrobble('stop');
          }
          if (mounted) {
            setState(() {
              _isSystemPipActive = false;
              _isPlaying = false;
              _showControls = true;
            });
          }
        }
        break;
    }
    return null;
  }

  void _attachSystemNowPlaying() {
    final art = widget.ctx.poster.isNotEmpty
        ? widget.ctx.poster
        : widget.ctx.landscape;
    final sub = widget.ctx.year.isNotEmpty
        ? 'KinoPlus • ${widget.ctx.year}'
        : 'KinoPlus';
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
      onPlay: _play,
      onPause: _pause,
      onSeek: (pos) async {
        await _seekTo(pos);
        _syncNativePipState();
      },
      onSkip: (sec) async => _seekRelative(sec),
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

  Future<void> _playOrPause() async {
    try {
      await _ksChannel.invokeMethod<bool>('playOrPause');
    } catch (_) {}
  }

  Future<void> _seekTo(Duration target) async {
    _positionNotifier.value = target;
    try {
      await _ksChannel
          .invokeMethod<bool>('seek', {'positionMs': target.inMilliseconds});
    } catch (_) {}
  }

  Future<void> _setNativeVolume(double vol) async {
    try {
      await _ksChannel.invokeMethod<bool>('setVolume', {'volume': vol});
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
      _volume = _volumeBeforeMute > 0 ? _volumeBeforeMute : 100.0;
    });
    await _setNativeVolume(_volume);
    try {
      await _ksChannel.invokeMethod<bool>('setAudioTrack', {'id': track.id});
    } catch (_) {}
  }

  Future<void> _setNativeAudioOff() async {
    setState(() {
      if (_volume > 0) _volumeBeforeMute = _volume;
      _isAudioMuted = true;
      _volume = 0.0;
    });
    await _setNativeVolume(0.0);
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
  }

  Future<void> _initPlayback() async {
    if (!mounted) return;
    _appState = AppStateScope.of(context);
    unawaited(_ensureAudioSessionPlayback());
    _attachSystemNowPlaying();

    await _platformViewCompleter.future;
    if (!mounted || _disposed) return;

    if (widget.existingPip == null) {
      final savedSec = _appState.getSavedPositionSec(widget.ctx);
      if (savedSec > 10) _pendingResumeSec = savedSec;
    }

    await _ksChannel.invokeMethod<bool>('load', {
      'url': widget.resolved.url,
      'headers': widget.resolved.headers,
      if (_pendingResumeSec != null) 'resumeSec': _pendingResumeSec,
    });
    _mediaLoaded = true;
    if (!mounted || _disposed) return;

    await _setNativeVolume(_volume);
    if (_playbackSpeed != 1.0) await _setNativeRate(_playbackSpeed);
    if (_subDelaySec != 0.0) {
      await _ksChannel
          .invokeMethod<bool>('setSubtitleDelay', {'delaySec': _subDelaySec});
    }

    if (_appState.settings.autoSubtitlesForeign) {
      unawaited(_loadExternalSubtitles());
    }
    unawaited(_checkTraktResumeProgress());
    unawaited(_initNativePip());

    _resetHudTimer();
    _saveTimer = Timer.periodic(const Duration(seconds: 8), (_) {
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
    final preferOrig = _appState.settings.preferredLanguage == 2;
    KsAudioTrack? czAudio;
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
        czAudio = a;
        break;
      }
    }
    if (czAudio != null && !preferOrig) {
      await _setNativeAudioTrack(czAudio);
      if (_appState.settings.subtitleMode == 0 && _activeSub.uri == null) {
        await _setNativeSubtitleTrack(KsSubtitleTrack.no());
      }
      return;
    }
    if (_appState.settings.autoSubtitlesForeign &&
        _appState.settings.subtitleMode != 2 &&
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
      if (path != null && mounted && !_disposed) {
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
    });
  }

  void _saveLocalProgress() {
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
    setState(() => _showControls = false);
    _syncNativePipState();

    _pipWatchdogTimer?.cancel();
    _pipWatchdogTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted || _disposed || _isSystemPipActive || !_startingSystemPip) {
        return;
      }
      _startingSystemPip = false;
      if (mounted) {
        setState(() => _showControls = true);
        _resetHudTimer();
      }
    });

    try {
      final started = await _pipChannel.invokeMethod<bool>('startPip') ?? false;
      if (!started && mounted && !_isSystemPipActive) {
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
        setState(() => _showControls = true);
        _resetHudTimer();
      }
    } catch (_) {
      _pipWatchdogTimer?.cancel();
      _pipWatchdogTimer = null;
      _startingSystemPip = false;
      if (mounted && !_isSystemPipActive) {
        setState(() => _showControls = true);
        _resetHudTimer();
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
    if (mounted) {
      setState(() {
        _isSystemPipActive = false;
        _showControls = true;
      });
      _resetHudTimer();
    }
    _restoringFromPip = false;
  }

  Future<void> _handleAirPlayButton() async {
    AppHaptics.light();
    _hudTimer?.cancel();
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
    showStreamPickerSheet(context, widget.ctx, replaceCurrentPlayer: true)
        .whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  void _resetHudTimer() {
    _hudTimer?.cancel();
    if (!_isPlaying || _dragAxis != _DragAxis.none || _isLocked) return;
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying && _dragAxis == _DragAxis.none) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControlsImmediate() {
    _hudTimer?.cancel();
    setState(() => _showControls = !_showControls);
    if (_showControls) _resetHudTimer();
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
    final label = (scale - 1.0).abs() <= 0.02
        ? 'Originál (100 %)'
        : (scale < 1.0 ? 'Zmenšeno ($pct %)' : 'Zvětšeno ($pct %)');
    setState(() => _zoomBadgeText = label);
    if (autoHide) {
      _zoomBadgeTimer = Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _zoomBadgeText = null);
      });
    }
  }

  void _seekRelative(int seconds, {bool showRipple = false}) {
    AppHaptics.light();
    final target = _positionNotifier.value + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration
            ? _duration
            : target);
    unawaited(_seekTo(clamped));
    _syncNativePipState();
    if (showRipple) {
      _doubleTapFeedbackTimer?.cancel();
      setState(() {
        _doubleTapFeedbackSec = seconds;
        _doubleTapPulseSeq++;
      });
      _doubleTapFeedbackTimer = Timer(const Duration(milliseconds: 680), () {
        if (mounted) setState(() => _doubleTapFeedbackSec = null);
      });
    }
    if (_showControls) _resetHudTimer();
  }

  void _handleDoubleTap() {
    if (_isLocked) return;
    final pos = _lastDoubleTapPos;
    final w = MediaQuery.of(context).size.width;
    if (pos == null || w <= 0) return;
    if (pos.dx < w / 3.0) {
      _seekRelative(-10, showRipple: true);
    } else if (pos.dx > (w * 2.0) / 3.0) {
      _seekRelative(10, showRipple: true);
    } else {
      AppHaptics.light();
      unawaited(_playOrPause());
      _showCenterToast(
        _isPlaying ? 'Pozastaveno' : 'Přehrávání',
        _isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
      );
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (_isLocked) return;
    _hudTimer?.cancel();
    _dragAxis = _DragAxis.none;
    _dragStartFocal = details.focalPoint;
    _dragAccumDx = 0.0;
    _dragAccumDy = 0.0;
    _dragStartPos = _positionNotifier.value;
    _dragStartBrightness = _brightness;
    _dragStartVolume = _volume;
    _pinchStartScale = _videoScale;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_isLocked) return;
    final size = MediaQuery.of(context).size;
    // Zoom nyní dovoluje i ZMENŠIT video pod 100 % (50 % – 140 %) kvůli výřezu iPhonu
    if ((details.pointerCount >= 2 || _dragAxis == _DragAxis.pinch) &&
        _appState.settings.enablePinchToZoom) {
      final nextScale =
          (_pinchStartScale * details.scale).clamp(0.50, 1.40).toDouble();
      setState(() {
        _dragAxis = _DragAxis.pinch;
        _videoScale = nextScale;
      });
      _showZoomBadge(nextScale, autoHide: false);
      return;
    }

    _dragAccumDx += details.focalPointDelta.dx;
    _dragAccumDy += details.focalPointDelta.dy;

    if (_dragAxis == _DragAxis.none) {
      if (_dragAccumDx.abs() > 10.0 && _dragAccumDx.abs() > _dragAccumDy.abs()) {
        _scrubTargetNotifier.value = _dragStartPos;
        setState(() => _dragAxis = _DragAxis.horizontal);
      } else if (_dragAccumDy.abs() > 10.0 &&
          _dragAccumDy.abs() > _dragAccumDx.abs()) {
        setState(() => _dragAxis = _dragStartFocal.dx < size.width * 0.5
            ? _DragAxis.verticalLeft
            : _DragAxis.verticalRight);
      } else {
        return;
      }
    }

    if (_dragAxis == _DragAxis.horizontal) {
      final deltaSec = (_dragAccumDx / size.width.clamp(240.0, 2000.0)) * 90.0;
      final raw =
          _dragStartPos + Duration(milliseconds: (deltaSec * 1000).round());
      _scrubTargetNotifier.value = raw < Duration.zero
          ? Duration.zero
          : (_duration > Duration.zero && raw > _duration ? _duration : raw);
    } else if (_dragAxis == _DragAxis.verticalLeft) {
      final delta = -(_dragAccumDy / (size.height.clamp(200.0, 1400.0) * 0.65));
      setState(
        () => _brightness = (_dragStartBrightness + delta).clamp(0.25, 1.0),
      );
    } else if (_dragAxis == _DragAxis.verticalRight) {
      final delta =
          -(_dragAccumDy / (size.height.clamp(200.0, 1400.0) * 0.65)) * 200.0;
      final nextVol = (_dragStartVolume + delta).clamp(0.0, 200.0).toDouble();
      setState(() {
        _volume = nextVol;
        _isAudioMuted = nextVol <= 0.1;
        if (nextVol > 0.1) _volumeBeforeMute = nextVol;
      });
      unawaited(_setNativeVolume(nextVol));
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_isLocked) return;
    if (_dragAxis == _DragAxis.horizontal) {
      final target = _scrubTargetNotifier.value ?? _dragStartPos;
      AppHaptics.selection();
      _scrubTargetNotifier.value = null;
      unawaited(_seekTo(target));
      _syncNativePipState();
    } else if (_dragAxis == _DragAxis.pinch) {
      AppHaptics.selection();
      final snapped = (_videoScale - 1.0).abs() < 0.03 ? 1.0 : _videoScale;
      setState(() => _videoScale = snapped);
      _showZoomBadge(snapped, autoHide: true);
    }
    setState(() => _dragAxis = _DragAxis.none);
    if (_showControls) _resetHudTimer();
  }

  Future<void> _setSpeed(double rate) async {
    AppHaptics.selection();
    setState(() => _playbackSpeed = rate);
    await _setNativeRate(rate);
  }

  Future<void> _setVolumePreset(double vol) async {
    AppHaptics.selection();
    setState(() {
      _volume = vol;
      _volumeBeforeMute = vol;
      _isAudioMuted = false;
    });
    await _setNativeVolume(vol);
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
    _saveLocalProgress();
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
      landscape: nextEp.still.isNotEmpty ? nextEp.still : widget.ctx.landscape,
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

  TextStyle _buildSubtitleStyle({double? sizeOverride}) {
    return TextStyle(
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
              Shadow(color: Colors.black, blurRadius: 8, offset: Offset(0, 1.5)),
              Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1)),
            ]
          : null,
    );
  }

  String _formatLangName(String? rawLang) {
    final l = (rawLang ?? '').trim().toLowerCase();
    return switch (l) {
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
  }

  (String title, String subtitle) _formatTrackParts({
    required String? title,
    required String? language,
    required int idx,
    required bool isDup,
    required String fallbackPrefix,
  }) {
    final t = (title ?? '').trim();
    final lang = _formatLangName(language);
    if (lang.isNotEmpty && t.isNotEmpty && t.toLowerCase() != lang.toLowerCase()) {
      return (lang, t);
    }
    if (lang.isNotEmpty) {
      return (isDup ? '$lang • $idx' : lang, '');
    }
    if (t.isNotEmpty) {
      return (t, '');
    }
    return ('$fallbackPrefix $idx', '');
  }

  String _videoResolutionText() {
    switch (widget.stream.resolution) {
      case '4K':
        return '3840 × 2160';
      case '1080p':
        return '1920 × 1080';
      case '720p':
        return '1280 × 720';
      default:
        return widget.stream.resolution;
    }
  }

  // Pomocná animace rozbalení jako nativní Apple Liquid Glass menu
  Widget _applePopoverTransition(
    Animation<double> anim,
    Alignment anchor,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: anim,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
      child: ScaleTransition(
        alignment: anchor,
        scale: Tween<double>(begin: 0.72, end: 1.0).animate(curved),
        child: child,
      ),
    );
  }

  Widget _popoverSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 0.6,
              color: Colors.white.withValues(alpha: 0.18),
            ),
          ),
        ],
      ),
    );
  }

  Widget _popoverCheckItem({
    required String title,
    String subtitle = '',
    required bool selected,
    bool muted = false,
    required VoidCallback onTap,
  }) {
    return LiquidGlassPressable(
      pressedScale: 0.96,
      onTap: onTap,
      haptic: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: selected
                    ? const Icon(
                        CupertinoIcons.checkmark_circle_fill,
                        key: ValueKey('on'),
                        color: Colors.white,
                        size: 19,
                      )
                    : const SizedBox.shrink(key: ValueKey('off')),
              ),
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
                      color: muted
                          ? Colors.white54
                          : (selected ? Colors.white : Colors.white.withValues(alpha: 0.88)),
                      fontSize: 14.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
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
  }

  // -------------------------------------------------------------------------
  // 1) KOMPAKTNÍ APPLE LIQUID GLASS POPOVER: VIDEO / AUDIO / TITULKY
  //    (přesně podle prvních 2 fotek, vyjíždí přímo z tlačítka)
  // -------------------------------------------------------------------------

  void _openAudioAndSubtitlePopover() {
    _hudTimer?.cancel();
    final audioTracks = _tracks.audio
        .where((tr) => tr.id != 'no' && tr.id != 'auto')
        .toList();
    final subTracks = _tracks.subtitle
        .where((tr) => tr.id != 'no' && tr.id != 'auto')
        .toList();

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Zavřít',
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mq = MediaQuery.of(ctx);
          final maxH = (mq.size.height - 96).clamp(210.0, 390.0);

          final videoMeta = [
            widget.stream.codecShort,
            if (widget.stream.hdrLabel.isNotEmpty) widget.stream.hdrLabel,
          ].join(' · ');

          return SafeArea(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 18, bottom: 56),
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 292,
                      maxHeight: maxH,
                    ),
                    child: PlayerGlassSurface(
                      borderRadius: 24,
                      fillColor: Colors.black.withValues(alpha: 0.24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // VIDEO
                            _popoverSectionHeader('Video'),
                            _popoverCheckItem(
                              title: _videoResolutionText(),
                              subtitle: videoMeta,
                              selected: true,
                              onTap: () {},
                            ),

                            // AUDIO
                            _popoverSectionHeader('Audio'),
                            _popoverCheckItem(
                              title: 'Off',
                              muted: true,
                              selected: _isAudioMuted,
                              onTap: () {
                                AppHaptics.selection();
                                _setNativeAudioOff();
                                setModalState(() {});
                              },
                            ),
                            if (audioTracks.isEmpty)
                              _popoverCheckItem(
                                title: 'Výchozí stopa',
                                selected: !_isAudioMuted,
                                onTap: () {
                                  AppHaptics.selection();
                                  _setVolumePreset(_volumeBeforeMute);
                                  setModalState(() {});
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
                                return _popoverCheckItem(
                                  title: t,
                                  subtitle: s,
                                  selected:
                                      !_isAudioMuted && tr == _activeAudio,
                                  onTap: () {
                                    AppHaptics.selection();
                                    _setNativeAudioTrack(tr);
                                    setModalState(() {});
                                  },
                                );
                              }),

                            // TITULKY
                            _popoverSectionHeader('Titulky'),
                            _popoverCheckItem(
                              title: 'Off',
                              muted: true,
                              selected: _activeSub == KsSubtitleTrack.no(),
                              onTap: () {
                                AppHaptics.selection();
                                _setNativeSubtitleTrack(KsSubtitleTrack.no());
                                setModalState(() {});
                              },
                            ),
                            if (_activeSub.uri != null &&
                                _activeSub.uri!.isNotEmpty)
                              _popoverCheckItem(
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
                              return _popoverCheckItem(
                                title: t,
                                subtitle: s,
                                selected: tr == _activeSub,
                                onTap: () {
                                  AppHaptics.selection();
                                  _setNativeSubtitleTrack(tr);
                                  setModalState(() {});
                                },
                              );
                            }),

                            const SizedBox(height: 6),
                            Container(
                              height: 0.6,
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                            const SizedBox(height: 4),

                            // Import / Titulky.com
                            LiquidGlassPressable(
                              pressedScale: 0.96,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _openTitulkySearchModal();
                              },
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 9,
                                ),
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
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Nastavení zvuku a titulků (pod Import titulků)
                            LiquidGlassPressable(
                              pressedScale: 0.96,
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _openAudioSubtitleSettingsModal();
                              },
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 9,
                                ),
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
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      CupertinoIcons.chevron_right,
                                      color: Colors.white54,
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
                  ),
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) =>
          _applePopoverTransition(anim, Alignment.bottomLeft, child),
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  // -------------------------------------------------------------------------
  // 2) MODERNÍ LIQUID GLASS OKNO: IMPORT TITULKŮ (Titulky.com)
  // -------------------------------------------------------------------------

  void _openTitulkySearchModal() {
    _hudTimer?.cancel();
    final baseName = widget.ctx.titleOrig.isNotEmpty
        ? widget.ctx.titleOrig
        : widget.ctx.titleCs;
    final defaultQuery = (widget.ctx.mediaType == 'tv' &&
            widget.ctx.season != null &&
            widget.ctx.episode != null)
        ? '$baseName S${widget.ctx.season.toString().padLeft(2, '0')}E${widget.ctx.episode.toString().padLeft(2, '0')}'
        : baseName;

    final ctrl = TextEditingController(text: defaultQuery);
    bool searching = false;
    bool didAutoSearch = false;
    String? err;
    String? busyId;
    List<TitulkyItem> results = [];

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Zavřít',
      barrierColor: Colors.black.withValues(alpha: 0.34),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> runSearch() async {
            final q = ctrl.text.trim();
            if (q.isEmpty) return;
            setModalState(() {
              searching = true;
              err = null;
            });
            try {
              final res = await _appState.titulky.searchSubtitles(
                _appState.settings,
                q,
                season: widget.ctx.season,
                episode: widget.ctx.episode,
              );
              if (!ctx.mounted) return;
              setModalState(() {
                results = res;
                searching = false;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                err = e.toString().replaceFirst('Exception: ', '');
                searching = false;
              });
            }
          }

          if (!didAutoSearch) {
            didAutoSearch = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => runSearch());
          }

          Future<void> activate(TitulkyItem item) async {
            if (busyId != null) return;
            AppHaptics.medium();
            setModalState(() {
              busyId = item.id;
              err = null;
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
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              if (mounted) {
                NetflixTheme.showIosToast(
                  context,
                  'Titulky aktivovány: ${item.title}',
                );
              }
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                busyId = null;
                err = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          final mq = MediaQuery.of(ctx);
          return SafeArea(
            child: Center(
              child: Material(
                type: MaterialType.transparency,
                child: SizedBox(
                  width: (mq.size.width * 0.66).clamp(320.0, 520.0),
                  height: (mq.size.height * 0.80).clamp(240.0, 360.0),
                  child: PlayerGlassSurface(
                    borderRadius: 24,
                    fillColor: Colors.black.withValues(alpha: 0.30),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: CupertinoTextField(
                                controller: ctrl,
                                placeholder: 'Hledat na Titulky.com...',
                                placeholderStyle: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 13.5,
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.32),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    width: 0.6,
                                  ),
                                ),
                                onSubmitted: (_) => runSearch(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            PlayerGlassIconButton(
                              icon: CupertinoIcons.search,
                              size: 36,
                              iconSize: 16,
                              onTap: () {
                                if (!searching) runSearch();
                              },
                            ),
                            const SizedBox(width: 6),
                            PlayerGlassIconButton(
                              icon: CupertinoIcons.xmark,
                              size: 36,
                              iconSize: 15,
                              onTap: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        if (err != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              err!,
                              style: const TextStyle(
                                color: KinoLogoStyle.pink,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: searching
                              ? const Center(child: CupertinoActivityIndicator())
                              : results.isEmpty
                                  ? const Center(
                                      child: Text(
                                        'Žádné titulky nenalezeny.',
                                        style: TextStyle(
                                          color: Colors.white60,
                                          fontSize: 13,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      physics: const BouncingScrollPhysics(),
                                      itemCount: results.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 6),
                                      itemBuilder: (_, idx) {
                                        final item = results[idx];
                                        final isBusy = busyId == item.id;
                                        return LiquidGlassPressable(
                                          pressedScale: 0.97,
                                          onTap: () => activate(item),
                                          haptic: false,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 11,
                                              vertical: 9,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.white
                                                  .withValues(alpha: 0.08),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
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
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      decoration:
                                                          TextDecoration.none,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 9),
                                                Expanded(
                                                  child: Text(
                                                    item.releaseName.isNotEmpty
                                                        ? item.releaseName
                                                        : item.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      decoration:
                                                          TextDecoration.none,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                isBusy
                                                    ? const CupertinoActivityIndicator(
                                                        radius: 8)
                                                    : const Icon(
                                                        CupertinoIcons
                                                            .arrow_down_circle,
                                                        color: Colors.white70,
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
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) =>
          _applePopoverTransition(anim, Alignment.center, child),
    ).whenComplete(() {
      ctrl.dispose();
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  // -------------------------------------------------------------------------
  // 3) MODERNÍ LIQUID GLASS OKNO: NASTAVENÍ ZVUKU A TITULKŮ
  //    (3 čisté záložky: Zvuk | Synchronizace | Vzhled)
  // -------------------------------------------------------------------------

  void _openAudioSubtitleSettingsModal() {
    _hudTimer?.cancel();
    int activeTab = 0;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Zavřít',
      barrierColor: Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mq = MediaQuery.of(ctx);
          final maxW = (mq.size.width * 0.62).clamp(320.0, 480.0);

          Widget seg<T>({
            required List<(T, String)> items,
            required T current,
            required ValueChanged<T> onPick,
          }) {
            return Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.26),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.10),
                  width: 0.6,
                ),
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
                        setModalState(() {});
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: sel
                              ? Colors.white.withValues(alpha: 0.92)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          entry.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: sel ? Colors.black : Colors.white70,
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
          }

          Widget content() {
            if (activeTab == 0) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ZESÍLENÍ DIALOGŮ',
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 8),
                  seg<int>(
                    items: const [
                      (100, '100 %'),
                      (150, '150 %'),
                      (200, '200 %'),
                    ],
                    current: _isAudioMuted
                        ? 100
                        : (_volume >= 185 ? 200 : (_volume >= 125 ? 150 : 100)),
                    onPick: (v) => _setVolumePreset(v.toDouble()),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text(
                        'SYNCHRONIZACE TITULKŮ',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_subDelaySec >= 0 ? '+' : ''}${_subDelaySec.toStringAsFixed(1)} s',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final step in const [-0.5, -0.1, 0.0, 0.1, 0.5])
                        Expanded(
                          child: Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 2.5),
                            child: PlayerGlassPill(
                              label: step == 0.0
                                  ? '0.0s'
                                  : '${step > 0 ? '+' : ''}${step}s',
                              active: step == 0.0 && _subDelaySec == 0.0,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              onTap: () {
                                _shiftSubDelay(step);
                                setModalState(() {});
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'Ukázka vzhledu vašich titulků',
                    textAlign: TextAlign.center,
                    style: _buildSubtitleStyle(
                      sizeOverride: (_subFontSize * 0.76).clamp(13.0, 24.0),
                    ),
                  ),
                ),
                const SizedBox(height: 11),
                seg<double>(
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: seg<_SubFontMode>(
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
                          setModalState(() {});
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: active ? 30 : 26,
                          height: active ? 30 : 26,
                          margin: const EdgeInsets.only(left: 6),
                          decoration: BoxDecoration(
                            color: _subColors[i],
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active ? Colors.white : Colors.white30,
                              width: active ? 2.5 : 1.0,
                            ),
                            boxShadow: active
                                ? [
                                    BoxShadow(
                                      color:
                                          _subColors[i].withValues(alpha: 0.6),
                                      blurRadius: 8,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 10),
                seg<_SubBgMode>(
                  items: _SubBgMode.values.map((b) => (b, b.label)).toList(),
                  current: _subBgMode,
                  onPick: (b) {
                    setState(() => _subBgMode = b);
                    unawaited(_persistSubtitleSettings());
                  },
                ),
              ],
            );
          }

          return SafeArea(
            child: Center(
              child: Material(
                type: MaterialType.transparency,
                child: SizedBox(
                  width: maxW,
                  child: PlayerGlassSurface(
                    borderRadius: 24,
                    fillColor: Colors.black.withValues(alpha: 0.28),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: seg<int>(
                                items: const [
                                  (0, 'Zvuk & Sync'),
                                  (1, 'Vzhled titulků'),
                                ],
                                current: activeTab,
                                onPick: (t) => activeTab = t,
                              ),
                            ),
                            const SizedBox(width: 10),
                            PlayerGlassIconButton(
                              icon: CupertinoIcons.xmark,
                              size: 34,
                              iconSize: 15,
                              onTap: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey(activeTab),
                            child: content(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) =>
          _applePopoverTransition(anim, Alignment.center, child),
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  // -------------------------------------------------------------------------
  // 4) KOMPAKTNÍ LIQUID GLASS POPOVER: RYCHLOST & ČASOVAČ
  //    (vyjíždí přímo nad tlačítkem 1.0x, ne přes celou obrazovku)
  // -------------------------------------------------------------------------

  void _openSpeedAndSleepPopover() {
    _hudTimer?.cancel();
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Zavřít',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final sleepLabel = _sleepAtEpisodeEnd
              ? 'Konec dílu'
              : (_sleepMinutes > 0 ? '$_sleepMinutes min' : 'Vyp');
          return SafeArea(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 118, bottom: 56),
                child: Material(
                  type: MaterialType.transparency,
                  child: SizedBox(
                    width: 306,
                    child: PlayerGlassSurface(
                      borderRadius: 22,
                      fillColor: Colors.black.withValues(alpha: 0.24),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _popoverSectionHeader('Rychlost přehrávání'),
                          Row(
                            children: [0.75, 1.0, 1.25, 1.5, 2.0].map((r) {
                              final active = _playbackSpeed == r;
                              return Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 2),
                                  child: PlayerGlassPill(
                                    label: '${r == 1.0 ? '1' : r}x',
                                    active: active,
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 7),
                                    onTap: () {
                                      _setSpeed(r);
                                      setModalState(() {});
                                    },
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 6),
                          _popoverSectionHeader('Časovač vypnutí · $sleepLabel'),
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
                                if (widget.ctx.mediaType == 'tv')
                                  (0, true, 'Konec dílu'),
                              ])
                                PlayerGlassPill(
                                  label: opt.$3,
                                  active: _sleepMinutes == opt.$1 &&
                                      _sleepAtEpisodeEnd == opt.$2,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                  onTap: () {
                                    _setSleepTimer(
                                      opt.$1,
                                      atEpisodeEnd: opt.$2,
                                    );
                                    setModalState(() {});
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) =>
          _applePopoverTransition(anim, Alignment.bottomLeft, child),
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  // -------------------------------------------------------------------------
  // 5) KOMPAKTNÍ LIQUID GLASS POPOVER: ZOOM / POMĚR STRAN (50 % – 140 %)
  //    (umožňuje zmenšit video pod 100 % kvůli výřezu iPhonu)
  // -------------------------------------------------------------------------

  void _openZoomPopover() {
    if (!_appState.settings.enablePinchToZoom) return;
    _hudTimer?.cancel();
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Zavřít',
      barrierColor: Colors.black.withValues(alpha: 0.14),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (ctx, _, __) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final pct = (_videoScale * 100).round();
          return SafeArea(
            child: Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 18, bottom: 56),
                child: Material(
                  type: MaterialType.transparency,
                  child: SizedBox(
                    width: 282,
                    child: PlayerGlassSurface(
                      borderRadius: 22,
                      fillColor: Colors.black.withValues(alpha: 0.24),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _popoverSectionHeader('Velikost obrazu · $pct %'),
                          SliderTheme(
                            data: SliderTheme.of(ctx).copyWith(
                              activeTrackColor: KinoLogoStyle.coral,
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
                              onChanged: (v) {
                                final snapped =
                                    (v - 1.0).abs() < 0.02 ? 1.0 : v;
                                setState(() => _videoScale = snapped);
                                setModalState(() {});
                              },
                              onChangeEnd: (_) => AppHaptics.selection(),
                            ),
                          ),
                          const SizedBox(height: 6),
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
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: PlayerGlassPill(
                                      label: preset.$2,
                                      active: (_videoScale - preset.$1).abs() <
                                          0.03,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 7,
                                      ),
                                      onTap: () {
                                        setState(() => _videoScale = preset.$1);
                                        setModalState(() {});
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, __, child) =>
          _applePopoverTransition(anim, Alignment.bottomRight, child),
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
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

  String _fmtSignedDelta(Duration delta) =>
      '${delta.isNegative ? '-' : '+'}${_fmtDuration(delta)}';

  String _zoomButtonLabel() {
    final pct = (_videoScale * 100).round();
    if ((_videoScale - 1.0).abs() <= 0.02) return 'Originál';
    if (_videoScale > 1.20) return 'Vyplnit';
    return '$pct %';
  }

  Widget _badgeChip(String label, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: (color ?? Colors.white).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: (color ?? Colors.white).withValues(alpha: 0.22),
          width: 0.6,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color ?? Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _pipWatchdogTimer?.cancel();
    _positionNotifier.dispose();
    _scrubTargetNotifier.dispose();
    _subtitleTextNotifier.dispose();

    unawaited(WakelockPlus.disable());
    AudioNowPlayingService.instance.clear();

    if (Platform.isIOS) {
      _pipChannel.setMethodCallHandler(null);
      if (_isSystemPipActive) {
        unawaited(_pipChannel.invokeMethod('stopPip').catchError((_) => false));
      }
    }
    _ksChannel.setMethodCallHandler(null);

    if (_lastScrobbleState != 'stop') _sendTraktScrobble('stop');
    _saveLocalProgress();

    if (_mediaLoaded) {
      unawaited(_ksChannel.invokeMethod('dispose').catchError((_) => false));
    }

    StorageService.applyPreferredOrientation();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _duration.inMilliseconds
        .toDouble()
        .clamp(1.0, double.infinity)
        .toDouble();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ClipRect(
              child: AnimatedScale(
                scale: _videoScale,
                duration: _dragAxis == _DragAxis.pinch
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: Platform.isIOS
                    ? UiKitView(
                        viewType: 'cz.kinoplus/ksplayer_view',
                        creationParamsCodec: const StandardMessageCodec(),
                        onPlatformViewCreated: (_) => _onPlatformViewCreated(),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),

          if (!_isSystemPipActive)
            Positioned(
              left: 24,
              right: 24,
              bottom: 28,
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

          if (_brightness < 0.99)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Colors.black.withValues(
                    alpha: (1.0 - _brightness).clamp(0.0, 0.75).toDouble(),
                  ),
                ),
              ),
            ),

          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _isLocked
                  ? setState(() => _showControls = !_showControls)
                  : _toggleControlsImmediate(),
              onDoubleTapDown: (d) => _lastDoubleTapPos = d.localPosition,
              onDoubleTap: _handleDoubleTap,
              onLongPressStart: (_) async {
                if (_isLocked) return;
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

          if (_isBuffering && _dragAxis != _DragAxis.horizontal)
            const Center(
              child: IgnorePointer(
                child: CupertinoActivityIndicator(radius: 16),
              ),
            ),

          if (_isSpeedBoostActive)
            Positioned(
              top: 24,
              left: 0,
              right: 0,
              child: Center(
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.85, end: 1.0),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    builder: (_, s, c) => Transform.scale(scale: s, child: c),
                    child: const PlayerGlassSurface(
                      borderRadius: 999,
                      padding:
                          EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                      child: Text(
                        'Rychlost 2.0x ▶▶',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Dvojklik -10s / +10s s Liquid Glass efektem a pružnou animací
          if (_doubleTapFeedbackSec != null)
            Positioned(
              left: _doubleTapFeedbackSec! < 0 ? 56 : null,
              right: _doubleTapFeedbackSec! > 0 ? 56 : null,
              top: 0,
              bottom: 0,
              child: Center(
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('dt_$_doubleTapPulseSeq'),
                    tween: Tween(begin: 0.68, end: 1.0),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutBack,
                    builder: (_, s, child) => Transform.scale(
                      scale: s,
                      child: Opacity(
                        opacity: s.clamp(0.0, 1.0),
                        child: child,
                      ),
                    ),
                    child: PlayerGlassSurface(
                      borderRadius: 999,
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _doubleTapFeedbackSec! < 0
                                ? CupertinoIcons.gobackward_10
                                : CupertinoIcons.goforward_10,
                            color: Colors.white,
                            size: 30,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _doubleTapFeedbackSec! < 0 ? '-10 s' : '+10 s',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          if (_dragAxis == _DragAxis.horizontal)
            Center(
              child: IgnorePointer(
                child: ValueListenableBuilder<Duration?>(
                  valueListenable: _scrubTargetNotifier,
                  builder: (_, scrubVal, __) {
                    final target = scrubVal ?? _dragStartPos;
                    final posMs =
                        target.inMilliseconds.toDouble().clamp(0.0, maxMs);
                    return PlayerGlassSurface(
                      borderRadius: 18,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_fmtDuration(target)}  (${_fmtSignedDelta(target - _dragStartPos)})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 9),
                          SizedBox(
                            width: 200,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (posMs / maxMs).clamp(0.0, 1.0),
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  KinoLogoStyle.coral,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),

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
                            : (_volume <= 1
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
                                ? _brightness.clamp(0.0, 1.0)
                                : (_volume / 200.0).clamp(0.0, 1.0),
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
                            ? '${(_brightness * 100).round()} %'
                            : '${_volume.round()} %',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          fontFeatures: [FontFeature.tabularFigures()],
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
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_zoomBadgeText),
                  tween: Tween(begin: 0.88, end: 1.0),
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  builder: (_, s, c) => Transform.scale(scale: s, child: c),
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
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          if (_centerToastLabel != null)
            Center(
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_centerToastLabel),
                  tween: Tween(begin: 0.86, end: 1.0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  builder: (_, s, c) => Transform.scale(scale: s, child: c),
                  child: PlayerGlassSurface(
                    borderRadius: 999,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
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
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Jemný gradient pod lištami
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: (_showControls &&
                        !_isLocked &&
                        _dragAxis == _DragAxis.none)
                    ? 1.0
                    : 0.0,
                duration: const Duration(milliseconds: 220),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.62),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                      stops: const [0.0, 0.24, 0.74, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Horní lišta (skutečný liquid_glass_shader + plynulý slide)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
              child: AnimatedSlide(
                offset: (_showControls &&
                        !_isLocked &&
                        _dragAxis == _DragAxis.none)
                    ? Offset.zero
                    : const Offset(0, -0.25),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: (_showControls &&
                          !_isLocked &&
                          _dragAxis == _DragAxis.none)
                      ? 1.0
                      : 0.0,
                  duration: const Duration(milliseconds: 200),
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
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _badgeChip(widget.stream.resolution),
                                if (widget.stream.hdrLabel.isNotEmpty) ...[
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
                                _isLocked = true;
                                _showControls = true;
                              });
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
            ),
          ),

          // Středová ovládací tlačítka (skutečný Liquid Glass shader + spring animace)
          Center(
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
              child: AnimatedScale(
                scale: (_showControls &&
                        !_isLocked &&
                        _dragAxis == _DragAxis.none)
                    ? 1.0
                    : 0.88,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: (_showControls &&
                          !_isLocked &&
                          _dragAxis == _DragAxis.none)
                      ? 1.0
                      : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlayerGlassIconButton(
                        icon: CupertinoIcons.gobackward_10,
                        size: 50,
                        iconSize: 23,
                        onTap: () => _seekRelative(-10, showRipple: true),
                      ),
                      const SizedBox(width: 28),
                      PlayerGlassIconButton(
                        icon: _isPlaying
                            ? CupertinoIcons.pause_fill
                            : CupertinoIcons.play_fill,
                        size: 68,
                        iconSize: 32,
                        onTap: () {
                          AppHaptics.light();
                          unawaited(_playOrPause());
                          _resetHudTimer();
                        },
                      ),
                      const SizedBox(width: 28),
                      PlayerGlassIconButton(
                        icon: CupertinoIcons.goforward_10,
                        size: 50,
                        iconSize: 23,
                        onTap: () => _seekRelative(10, showRipple: true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Spodní lišta (skutečný liquid_glass_shader + plynulý slide)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
              child: AnimatedSlide(
                offset: (_showControls &&
                        !_isLocked &&
                        _dragAxis == _DragAxis.none)
                    ? Offset.zero
                    : const Offset(0, 0.25),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: (_showControls &&
                          !_isLocked &&
                          _dragAxis == _DragAxis.none)
                      ? 1.0
                      : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ValueListenableBuilder<Duration?>(
                            valueListenable: _scrubTargetNotifier,
                            builder: (_, scrubTarget, __) {
                              return ValueListenableBuilder<Duration>(
                                valueListenable: _positionNotifier,
                                builder: (_, pos, __) {
                                  final shown = scrubTarget ?? pos;
                                  final posMs = shown.inMilliseconds
                                      .toDouble()
                                      .clamp(0.0, maxMs);
                                  final rem = _duration > shown
                                      ? _duration - shown
                                      : Duration.zero;
                                  return Row(
                                    children: [
                                      Text(
                                        _fmtDuration(shown),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data:
                                              SliderTheme.of(context).copyWith(
                                            activeTrackColor:
                                                KinoLogoStyle.coral,
                                            inactiveTrackColor: Colors.white24,
                                            thumbColor: Colors.white,
                                            trackHeight: 3.5,
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                              enabledThumbRadius: 7,
                                            ),
                                          ),
                                          child: Slider(
                                            min: 0.0,
                                            max: maxMs,
                                            value: posMs,
                                            onChangeStart: (val) {
                                              _hudTimer?.cancel();
                                              _scrubTargetNotifier.value =
                                                  Duration(
                                                milliseconds: val.round(),
                                              );
                                            },
                                            onChanged: (val) {
                                              _scrubTargetNotifier.value =
                                                  Duration(
                                                milliseconds: val.round(),
                                              );
                                            },
                                            onChangeEnd: (val) {
                                              _scrubTargetNotifier.value = null;
                                              unawaited(
                                                _seekTo(
                                                  Duration(
                                                    milliseconds: val.round(),
                                                  ),
                                                ),
                                              );
                                              _syncNativePipState();
                                              _resetHudTimer();
                                            },
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '-${_fmtDuration(rem)}',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PlayerGlassPill(
                                    label: 'Zvuk a titulky',
                                    icon: CupertinoIcons.captions_bubble,
                                    active: false,
                                    onTap: _openAudioAndSubtitlePopover,
                                  ),
                                  const SizedBox(width: 8),
                                  PlayerGlassPill(
                                    label: _sleepMinutes > 0 ||
                                            _sleepAtEpisodeEnd
                                        ? '${_playbackSpeed}x • ☾'
                                        : '${_playbackSpeed}x',
                                    icon: CupertinoIcons.speedometer,
                                    active: _playbackSpeed != 1.0 ||
                                        _sleepMinutes > 0 ||
                                        _sleepAtEpisodeEnd,
                                    onTap: _openSpeedAndSleepPopover,
                                  ),
                                ],
                              ),
                              if (_appState.settings.enablePinchToZoom)
                                PlayerGlassPill(
                                  label: _zoomButtonLabel(),
                                  icon: CupertinoIcons
                                      .arrow_up_left_arrow_down_right,
                                  active: (_videoScale - 1.0).abs() > 0.02,
                                  onTap: _openZoomPopover,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          if (_nextEpisodeRemainingSec >= 0 &&
              !_isLocked &&
              _dragAxis == _DragAxis.none)
            Positioned(
              right: 22,
              bottom: 84,
              child: SafeArea(
                child: LiquidGlassPressable(
                  onTap: _goToNextEpisode,
                  pressedScale: 1.05,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      gradient: KinoLogoStyle.gradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          CupertinoIcons.play_fill,
                          color: Colors.white,
                          size: 15,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'Další díl • ${_nextEpisodeRemainingSec}s',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          if (_isLocked && _showControls)
            Positioned(
              top: 22,
              left: 22,
              child: SafeArea(
                child: PlayerGlassIconButton(
                  icon: CupertinoIcons.lock_fill,
                  label: 'Odemknout',
                  iconSize: 15,
                  onTap: () {
                    AppHaptics.light();
                    setState(() {
                      _isLocked = false;
                      _showControls = true;
                    });
                    _resetHudTimer();
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
