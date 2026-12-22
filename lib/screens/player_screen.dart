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

  final Completer<void> _platformViewCompleter = Completer<void>();

  // Centrální AnimationController (200 ms, easeOutCubic) pro plynulý FadeTransition HUD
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
  Timer? _tapBurstResetTimer;
  Timer? _hudRevertGuardTimer;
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
  final ValueNotifier<bool> _hudRevertGuardNotifier = ValueNotifier(false);

  bool _showControls = true;
  bool _isLocked = false;
  bool _isPlaying = true;
  bool _isBuffering = true;
  bool _hasRenderedFirstFrame = false;
  bool _showBufferingIndicator = true;
  bool _suppressSpinnerForSeek = false;
  DateTime _lastPlayToggleAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _duration = Duration.zero;
  KsTracks _tracks = const KsTracks();
  KsAudioTrack _activeAudio = KsAudioTrack.auto();
  KsSubtitleTrack _activeSub = KsSubtitleTrack.auto();
  bool _didAutoSelectTracks = false;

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

  // Systémový jas (0.0..1.0) a kombinovaná hlasitost (0..100 systém, 100..200 Audio Boost)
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

  // Sledování syrových dotyků přes Listener (okamžitá 0ms odezva + 220ms okno pro dvojklik)
  final Map<int, Offset> _downPositions = {};
  final Map<int, DateTime> _downTimes = {};
  int _maxPointersInGesture = 0;
  Offset? _rawFirstPointerDownPos;
  bool _longPressFired = false;
  bool _didDragInGesture = false;
  DateTime? _lastTapUpTime;
  Offset? _lastTapUpPos;
  bool? _hudVisibleBeforeFirstTap;
  int _seekBurstSide = 0; // -1 levá třetina, 1 pravá třetina, 0 mimo sérii

  // Akumulace sekund při sčítacím klepání s 450ms debounce
  int _pendingSeekDeltaSec = 0;
  Duration? _seekDebounceBasePos;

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

  // Parametry gest & Palm Rejection
  static const double _topIgnorePx = 45.0;
  static const double _bottomPalmIgnorePx = 24.0;
  static const double _cornerRejectPx = 36.0;
  static const double _sideZoneFraction = 0.18;
  static const double _horizontalDeadzonePx = 12.0;
  static const double _horizontalFullWidthSec = 100.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    StorageService.applyPreferredOrientation(forceLandscape: true);
    unawaited(WakelockPlus.enable());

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
      _saveLocalProgress();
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
      if (b != null) _systemBrightness = b.clamp(0.0, 1.0);
      if (v != null) _systemVolume = v.clamp(0.0, 1.0);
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
          setState(() {
            _suppressSpinnerForSeek = false;
            _showBufferingIndicator = true;
          });
        }
      });
    }
  }

  Future<dynamic> _handleKsPlayerCall(MethodCall call) async {
    if (_disposed || !mounted) return null;
    final args = call.arguments as Map?;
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
          } else if (!nextPlaying && _lastScrobbleState == 'start') {
            _lastScrobbleState = 'pause';
            _sendTraktScrobble('pause');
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
        final pos = Duration(
          milliseconds: (args?['positionMs'] as num?)?.toInt() ?? 0,
        );
        final dur = Duration(
          milliseconds: (args?['durationMs'] as num?)?.toInt() ?? 0,
        );
        final buffered = Duration(
          milliseconds: (args?['bufferedMs'] as num?)?.toInt() ?? 0,
        );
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
    unawaited(_pipChannel.invokeMethod<bool>('updateState', {
      'isPlaying': _isPlaying,
      'positionSec': _positionNotifier.value.inSeconds.toDouble(),
      'durationSec': _duration.inSeconds.toDouble(),
      'autoPip': _appState.settings.autoPipOnBackground,
    }).catchError((_) => false));
  }

  Future<dynamic> _handleNativePipCall(MethodCall call) async {
    if (_disposed || !mounted) return null;
    switch (call.method) {
      case 'onPipTogglePlay':
        final wantPlay = (call.arguments as Map?)?['playing'] as bool?;
        _lastPlayToggleAt = DateTime.now();
        if (wantPlay == true) {
          setState(() => _isPlaying = true);
          await _play();
        } else if (wantPlay == false) {
          setState(() => _isPlaying = false);
          await _pause();
        } else {
          await _togglePlayPause();
        }
        _syncNativePipState();
        break;
      case 'onPipSkip':
        final sec =
            ((call.arguments as Map?)?['seconds'] as num?)?.toInt() ?? 10;
        _seekImmediateRelative(sec);
        break;
      case 'onPipStarted':
        _pipWatchdogTimer?.cancel();
        _pipWatchdogTimer = null;
        _startingSystemPip = false;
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
        if (mounted) {
          setState(() => _isSystemPipActive = false);
          _setHudVisible(true);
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
        _saveLocalProgress();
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
    }
    _syncNativePipState();
    if (_showControls) _resetHudTimer();
  }

  Future<void> _seekTo(Duration target) async {
    _positionNotifier.value = target;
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

    await _setNativeVolumeGain(_volumeGainPct);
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

  /// Plynulé sčítání sekund (±5 s -> ±10 s -> ±15 s -> ±20 s...) s 450ms debounce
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
    if (downPos != null && (e.localPosition - downPos).distance > 14.0) {
      _didDragInGesture = true;
    }
  }

  /// Okamžitá 0ms odezva při 1. klepnutí; přijde-li do 220 ms 2. klepnutí, vrátí stav HUD
  /// a vykoná akci dvojkliku (±5 s sčítání na krajích, nebo Play/Pause uprostřed).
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
    if (dist > 16.0 || elapsedMs > 280) return;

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

    // 1. Pokračující série (3., 4., 5.+ klepnutí na stejnou stranu přičítá okamžitě ±5 s)
    if (_seekBurstSide != 0 &&
        _seekBurstSide == zone &&
        (_tapBurstResetTimer?.isActive ?? false)) {
      _hudRevertGuardTimer?.cancel();
      _hudRevertGuardNotifier.value = false;
      _tapBurstResetTimer?.cancel();
      _tapBurstResetTimer = Timer(const Duration(milliseconds: 450), () {
        _seekBurstSide = 0;
      });
      _queueAccumulatingSeek(_seekBurstSide * 5);
      return;
    }

    // 2. Druhé klepnutí do 220 ms od prvního -> vrátíme HUD na původní stav a vykonáme dvojklik
    final prevTime = _lastTapUpTime;
    final prevPos = _lastTapUpPos;
    if (prevTime != null &&
        prevPos != null &&
        DateTime.now().difference(prevTime).inMilliseconds <= 220) {
      final prevZone = prevPos.dx < w / 3.0
          ? -1
          : (prevPos.dx > (w * 2.0) / 3.0 ? 1 : 0);
      if (zone == prevZone && (pos - prevPos).distance < 110.0) {
        _hudRevertGuardTimer?.cancel();
        _hudRevertGuardNotifier.value = false;
        final revertTo = _hudVisibleBeforeFirstTap ?? false;
        _hudVisibleBeforeFirstTap = null;
        _lastTapUpTime = null;
        _lastTapUpPos = null;
        _setHudVisible(revertTo, resetTimer: revertTo);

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

    // 3. První klepnutí -> okamžitě (0 ms) přepne HUD a zapamatuje si stav před klepnutím na 220 ms
    _seekBurstSide = 0;
    _hudVisibleBeforeFirstTap = _showControls;
    _lastTapUpTime = DateTime.now();
    _lastTapUpPos = pos;
    _toggleControlsImmediate();

    _hudRevertGuardTimer?.cancel();
    if (_showControls) {
      _hudRevertGuardNotifier.value = true;
      _hudRevertGuardTimer = Timer(const Duration(milliseconds: 220), () {
        _hudRevertGuardNotifier.value = false;
        _hudVisibleBeforeFirstTap = null;
      });
    } else {
      _hudRevertGuardNotifier.value = false;
      _hudRevertGuardTimer = Timer(const Duration(milliseconds: 220), () {
        _hudVisibleBeforeFirstTap = null;
      });
    }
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
        _scrubTargetNotifier.value = _dragStartPos;
        setState(() => _dragAxis = _DragAxis.horizontal);
      } else if (_dragAccumDy.abs() > 12.0 &&
          _dragAccumDy.abs() > _dragAccumDx.abs()) {
        final leftEdgeLimit = size.width * _sideZoneFraction;
        final rightEdgeStart = size.width * (1.0 - _sideZoneFraction);
        if (_dragStartFocal.dx <= leftEdgeLimit) {
          setState(() => _dragAxis = _DragAxis.verticalLeft);
        } else if (_dragStartFocal.dx >= rightEdgeStart) {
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
                color: Colors.white.withValues(alpha: 0.22),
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
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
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
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: sel
                        ? Colors.white.withValues(alpha: 0.88)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    entry.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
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
                    height: 0.6,
                    color: Colors.white.withValues(alpha: 0.22),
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
                          color: Colors.white60,
                          fontSize: 13.5,
                        ),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.24),
                            width: 0.7,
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
                            activeTrackColor: KinoLogoStyle.coral,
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
                              border: Border.all(
                                color: active ? Colors.white : Colors.white38,
                                width: active ? 2.5 : 1.0,
                              ),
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
            color: (color ?? Colors.white).withValues(alpha: 0.24),
            width: 0.7,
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

  @override
  void dispose() {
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
    _tapBurstResetTimer?.cancel();
    _hudRevertGuardTimer?.cancel();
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
    _hudRevertGuardNotifier.dispose();

    unawaited(WakelockPlus.disable());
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
    if (_lastScrobbleState != 'stop') _sendTraktScrobble('stop');
    _saveLocalProgress();
    if (_mediaLoaded) {
      unawaited(_ksChannel.invokeMethod('dispose').catchError((_) => false));
    }
    StorageService.applyPreferredOrientation();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    LiquidGlassRefresh.scheduleRefresh(
      delay: const Duration(milliseconds: 480),
    );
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
          // 1. Nativní video `UiKitView` (Zero-Copy AVSampleBufferDisplayLayer)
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

          // 3. Syrový Listener (okamžitá 0ms reakce + 220ms okno pro dvojklik)
          //    + GestureDetector pouze pro LongPress a Scale/Drag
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

          // 4. Načítací indikátor (pouze před prvním snímkem nebo pokud buffering trvá > 1,5 s)
          if (_showBufferingIndicator &&
              _isBuffering &&
              _dragAxis != _DragAxis.horizontal &&
              !_suppressSpinnerForSeek)
            const Center(
              child: IgnorePointer(
                child: CupertinoActivityIndicator(radius: 16),
              ),
            ),

          // 5. Outplayer-style seek indikátor v levém horním rohu (pod SafeArea)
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

          // 6. Rychlost 2.0x boost badge při podržení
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

          // 7. Indikátor systémového jasu / hlasitosti při tahu v krajních 18 %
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

          // 8. Centrální HUD (200 ms FadeTransition + kompletní odebrání ze stromu při skrytí)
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
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _hudRevertGuardNotifier,
                    builder: (_, revertGuardActive, __) {
                      final hudBlocked =
                          !controlsInteractive || revertGuardActive;
                      return Stack(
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

                          // Horní lišta
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              ignoring: hudBlocked,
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
                                        onTap: () =>
                                            Navigator.of(context).pop(),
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
                                                  decoration:
                                                      TextDecoration.none,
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
                                            _badgeChip(
                                              widget.stream.codecShort,
                                            ),
                                          ],
                                        ),
                                      ),
                                      PlayerGlassIconButton(
                                        icon: CupertinoIcons
                                            .rectangle_on_rectangle,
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
                                            _activePopover =
                                                _ActivePopover.none;
                                            _isLocked = true;
                                          });
                                          _setHudVisible(true,
                                              resetTimer: true);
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

                          // Středová tlačítka (-10 s / Play-Pause / +10 s)
                          if (_activePopover == _ActivePopover.none)
                            Center(
                              child: IgnorePointer(
                                ignoring: hudBlocked,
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
                                      onTap: () =>
                                          unawaited(_togglePlayPause()),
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

                          // Spodní lišta s relativní drag-only časovou osou
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              ignoring: hudBlocked,
                              child: SafeArea(
                                top: false,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(18, 0, 18, 10),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ValueListenableBuilder<Duration?>(
                                        valueListenable: _scrubTargetNotifier,
                                        builder: (_, scrubTarget, __) {
                                          return ValueListenableBuilder<
                                              Duration>(
                                            valueListenable: _positionNotifier,
                                            builder: (_, pos, ___) {
                                              return ValueListenableBuilder<
                                                  Duration>(
                                                valueListenable:
                                                    _bufferedNotifier,
                                                builder: (_, buffered, ____) {
                                                  final shown =
                                                      scrubTarget ?? pos;
                                                  final maxMs = _duration
                                                      .inMilliseconds
                                                      .toDouble()
                                                      .clamp(
                                                          1.0, double.infinity);
                                                  final progress = (shown
                                                              .inMilliseconds
                                                              .toDouble() /
                                                          maxMs)
                                                      .clamp(0.0, 1.0);
                                                  final bufferedRatio =
                                                      (buffered.inMilliseconds
                                                                  .toDouble() /
                                                              maxMs)
                                                          .clamp(0.0, 1.0);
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
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontFeatures: [
                                                            FontFeature
                                                                .tabularFigures(),
                                                          ],
                                                          decoration:
                                                              TextDecoration
                                                                  .none,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 12),
                                                      Expanded(
                                                        child:
                                                            _DragOnlyScrubBar(
                                                          progress: progress,
                                                          buffered:
                                                              bufferedRatio,
                                                          onDragStart: () {
                                                            _hudTimer?.cancel();
                                                            _scrubTargetNotifier
                                                                .value = pos;
                                                          },
                                                          onDragUpdate: (ratio) {
                                                            final t = Duration(
                                                              milliseconds:
                                                                  (ratio *
                                                                          maxMs)
                                                                      .round(),
                                                            );
                                                            _scrubTargetNotifier
                                                                .value = t;
                                                          },
                                                          onDragEnd: (ratio) {
                                                            final t = Duration(
                                                              milliseconds:
                                                                  (ratio *
                                                                          maxMs)
                                                                      .round(),
                                                            );
                                                            AppHaptics
                                                                .selection();
                                                            _scrubTargetNotifier
                                                                .value = null;
                                                            unawaited(
                                                                _seekTo(t));
                                                            _syncNativePipState();
                                                            _resetHudTimer();
                                                          },
                                                          onDragCancel: () {
                                                            _scrubTargetNotifier
                                                                .value = null;
                                                            _resetHudTimer();
                                                          },
                                                        ),
                                                      ),
                                                      const SizedBox(width: 12),
                                                      Text(
                                                        '-${_fmtDuration(rem)}',
                                                        style: const TextStyle(
                                                          color: Colors.white70,
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontFeatures: [
                                                            FontFeature
                                                                .tabularFigures(),
                                                          ],
                                                          decoration:
                                                              TextDecoration
                                                                  .none,
                                                        ),
                                                      ),
                                                    ],
                                                  );
                                                },
                                              );
                                            },
                                          );
                                        },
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
                                                icon: CupertinoIcons
                                                    .captions_bubble,
                                                active: _activePopover ==
                                                        _ActivePopover
                                                            .audioSubs ||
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
                                                icon:
                                                    CupertinoIcons.speedometer,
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
                                              onTap: () => _openPopover(
                                                  _ActivePopover.zoom),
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
                      );
                    },
                  ),
                ),
              );
            },
          ),

          // 9. Popovery
          _buildActivePopoverLayer(context),

          // 10. Tlačítko další epizody
          if (_nextEpisodeRemainingSec >= 0 &&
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
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 11. Kompaktní pilulka „Odemknout“ uprostřed horního okraje (automaticky mizí po 2,5 s)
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

/// Posuvník časové osy reagující VÝHRADNĚ na horizontální tažení prstem:
/// - Klepnutí kamkoliv na lištu je ignorováno.
/// - Tah přímo od jezdce sleduje prst 1:1.
/// - Tah mimo jezdec plynule posouvá relativně od aktuálního času bez náhodného skoku.
class _DragOnlyScrubBar extends StatefulWidget {
  final double progress;
  final double buffered;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;
  final VoidCallback onDragCancel;

  const _DragOnlyScrubBar({
    required this.progress,
    required this.buffered,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
  });

  @override
  State<_DragOnlyScrubBar> createState() => _DragOnlyScrubBarState();
}

class _DragOnlyScrubBarState extends State<_DragOnlyScrubBar> {
  bool _dragging = false;
  double _dragRatio = 0.0;
  double _dragStartRatio = 0.0;
  double _dragStartDx = 0.0;

  double _ratioFromDx(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final activeRatio =
        (_dragging ? _dragRatio : widget.progress).clamp(0.0, 1.0);
    final bufferedRatio = widget.buffered.clamp(activeRatio, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final thumbRadius = _dragging ? 8.5 : 6.5;
        final usableWidth =
            (width - thumbRadius * 2).clamp(1.0, double.infinity);
        final thumbLeft = activeRatio * usableWidth;
        final thumbCenterX = thumbLeft + thumbRadius;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            final dx = details.localPosition.dx;
            final nearThumb = (dx - thumbCenterX).abs() <= 28.0;
            final startRatio =
                nearThumb ? _ratioFromDx(dx, width) : widget.progress;
            setState(() {
              _dragging = true;
              _dragStartDx = dx;
              _dragStartRatio = startRatio;
              _dragRatio = startRatio;
            });
            widget.onDragStart();
            widget.onDragUpdate(startRatio);
          },
          onHorizontalDragUpdate: (details) {
            if (!_dragging || width <= 0) return;
            final deltaRatio = (details.localPosition.dx - _dragStartDx) / width;
            final nextRatio = (_dragStartRatio + deltaRatio).clamp(0.0, 1.0);
            setState(() => _dragRatio = nextRatio);
            widget.onDragUpdate(nextRatio);
          },
          onHorizontalDragEnd: (_) {
            if (!_dragging) return;
            final finalRatio = _dragRatio;
            setState(() => _dragging = false);
            widget.onDragEnd(finalRatio);
          },
          onHorizontalDragCancel: () {
            if (!_dragging) return;
            setState(() => _dragging = false);
            widget.onDragCancel();
          },
          child: SizedBox(
            height: 30,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: _dragging ? 5.0 : 3.8,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: bufferedRatio,
                  child: Container(
                    height: _dragging ? 5.0 : 3.8,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.36),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: activeRatio,
                  child: Container(
                    height: _dragging ? 5.0 : 3.8,
                    decoration: BoxDecoration(
                      gradient: KinoLogoStyle.gradient,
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
                          color: Color(0x55000000),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}