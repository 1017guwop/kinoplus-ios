import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_picture_in_picture/native_picture_in_picture.dart';
import 'package:native_picture_in_picture/pip_event.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/storage_service.dart';
import '../theme/netflix_theme.dart';
import '../widgets/stream_sheet.dart';

enum _AspectMode {
  fit('Originál', BoxFit.contain, Icons.fit_screen_rounded),
  cover('Na celý displej', BoxFit.cover, Icons.crop_free_rounded),
  fill('Roztáhnout', BoxFit.fill, Icons.aspect_ratio_rounded);

  final String label;
  final BoxFit boxFit;
  final IconData icon;
  const _AspectMode(this.label, this.boxFit, this.icon);
}

enum _DragAxis { none, horizontal, verticalLeft, verticalRight, pinch }

enum _SubBgMode {
  shadow('Stín bez pozadí'),
  translucent('Poloprůhledný box'),
  solid('Plný černý box');

  final String label;
  const _SubBgMode(this.label);
}

enum _SubFontMode {
  sans('Moderní Sans'),
  bold('Tučné (Bold)'),
  serif('Filmové Serif');

  final String label;
  const _SubFontMode(this.label);
}

class PipSession {
  final Player player;
  final VideoController controller;
  final PlayContext ctx;
  final StreamItem stream;
  final ResolvedStream resolved;
  final AppState appState;
  final BoxFit boxFit;
  final double playbackSpeed;
  final double volume;
  final double subDelaySec;
  String lastScrobbleState;

  PipSession({
    required this.player,
    required this.controller,
    required this.ctx,
    required this.stream,
    required this.resolved,
    required this.appState,
    required this.boxFit,
    required this.playbackSpeed,
    required this.volume,
    required this.subDelaySec,
    required this.lastScrobbleState,
  });
}

/// Záložní správce plovoucího mini-okna uvnitř aplikace (pro zařízení bez systémového PiP)
class PipController extends ChangeNotifier {
  static final PipController instance = PipController._();
  PipController._();

  PipSession? _session;
  PipSession? get session => _session;
  bool get hasActivePip => _session != null;

  bool isPlaying = true;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _saveTimer;

  void enterPip(PipSession session) {
    _clearSubsAndTimer();
    _session = session;
    isPlaying = session.player.state.playing;

    _subs.add(session.player.stream.playing.listen((v) {
      isPlaying = v;
      notifyListeners();
    }));
    _subs.add(session.player.stream.completed.listen((done) {
      if (done && _session != null) {
        _saveAndScrobbleStop(_session!);
      }
    }));

    _saveTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      final s = _session;
      if (s == null) return;
      s.appState.recordWatchProgress(
        s.ctx,
        positionSec: s.player.state.position.inSeconds,
        durationSec: s.player.state.duration.inSeconds,
      );
    });
    notifyListeners();
  }

  PipSession? detachForMaximize() {
    _clearSubsAndTimer();
    final s = _session;
    _session = null;
    notifyListeners();
    return s;
  }

  Future<void> togglePlayPause() async {
    final s = _session;
    if (s == null) return;
    HapticFeedback.lightImpact();
    await s.player.playOrPause();
  }

  Future<void> closePip() async {
    final s = _session;
    if (s == null) return;
    _clearSubsAndTimer();
    _session = null;
    notifyListeners();
    await _saveAndScrobbleStop(s);
    try {
      await s.player.dispose();
    } catch (_) {}
  }

  Future<void> _saveAndScrobbleStop(PipSession s) async {
    final pos = s.player.state.position;
    final dur = s.player.state.duration;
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

  void _clearSubsAndTimer() {
    _saveTimer?.cancel();
    _saveTimer = null;
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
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
  static const _kSubSizeKey = 'kp_sub_size_v1';
  static const _kSubFontKey = 'kp_sub_font_v1';
  static const _kSubColorKey = 'kp_sub_color_v1';
  static const _kSubBgKey = 'kp_sub_bg_v1';

  static bool _ffmpegInitialized = false;

  late final Player _player;
  late final VideoController _controller;
  bool _handedOffToInAppPip = false;

  // Systémový iOS PiP + lokální FFmpeg HTTP server pro .mkv
  final NativePictureInPicture _nativePip = NativePictureInPicture();
  StreamSubscription<PipEvent>? _pipEventSub;
  bool _pipSupported = false;
  bool _isSystemPipActive = false;
  bool _preparingPip = false;
  bool _exitingSystemPip = false;
  Duration _pipBaseOffset = Duration.zero;
  HttpServer? _localServer;
  dynamic _activeFfmpegSession;
  String? _activePipePath;

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _hudTimer;
  Timer? _saveTimer;
  Timer? _centerToastTimer;
  Timer? _doubleTapFeedbackTimer;
  Timer? _sleepTimer;

  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier(Duration.zero);
  final ValueNotifier<Duration?> _scrubTargetNotifier = ValueNotifier(null);

  bool _showControls = true;
  bool _isLocked = false;
  bool _isPlaying = true;
  bool _isBuffering = false;
  Duration _duration = Duration.zero;
  Tracks _tracks = const Tracks();
  AudioTrack _activeAudio = AudioTrack.auto();
  SubtitleTrack _activeSub = SubtitleTrack.auto();
  bool _didAutoSelectTracks = false;

  _AspectMode _aspectMode = _AspectMode.fit;
  String? _centerToastLabel;
  IconData? _centerToastIcon;

  double _playbackSpeed = 1.0;
  bool _isSpeedBoostActive = false;

  double _brightness = 1.0;
  double _volume = 100.0;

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
  double _pinchLastScale = 1.0;

  Offset? _lastDoubleTapPos;
  int? _doubleTapFeedbackSec;

  int? _pendingResumeSec;
  String _lastScrobbleState = '';
  bool _navigatedNextEpisode = false;
  bool _introSkipped = false;
  bool _showSkipIntroState = false;
  bool _showNextEpisodeState = false;
  late AppState _appState;

  static const List<Color> _subColors = [
    Colors.white,
    Color(0xFFFFE066),
    Color(0xFF7DD3FC),
  ];
  static const List<String> _subColorNames = [
    'Bílá',
    'Žlutá (kino)',
    'Světle modrá',
  ];

  bool get _isDirectAvPlayerStream {
    final urlPath =
        (Uri.tryParse(widget.resolved.url)?.path ?? widget.resolved.url)
            .toLowerCase();
    final name = widget.stream.name.toLowerCase();
    bool hasDirectExt(String s) =>
        s.endsWith('.mp4') ||
        s.endsWith('.m4v') ||
        s.endsWith('.mov') ||
        s.endsWith('.m3u8');
    if (name.endsWith('.mkv') || urlPath.contains('.mkv')) return false;
    return hasDirectExt(urlPath) || hasDirectExt(name);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    StorageService.applyPreferredOrientation(forceLandscape: true);

    final pip = widget.existingPip;
    if (pip != null) {
      _player = pip.player;
      _controller = pip.controller;
      _playbackSpeed = pip.playbackSpeed;
      _volume = pip.volume;
      _subDelaySec = pip.subDelaySec;
      _lastScrobbleState = pip.lastScrobbleState;
      _aspectMode = _AspectMode.values.firstWhere(
        (m) => m.boxFit == pip.boxFit,
        orElse: () => _AspectMode.fit,
      );
      _didAutoSelectTracks = true;
      _positionNotifier.value = _player.state.position;
      _duration = _player.state.duration;
      _isPlaying = _player.state.playing;
      _tracks = _player.state.tracks;
      _activeAudio = _player.state.track.audio;
      _activeSub = _player.state.track.subtitle;
    } else {
      _player = Player();
      _controller = VideoController(_player);
      _isBuffering = true;
    }

    _loadSubtitlePrefs();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initPlayback());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isSystemPipActive || _handedOffToInAppPip || _preparingPip) return;
      if (_isDirectAvPlayerStream && _pipSupported && _isPlaying) {
        final pos = _positionNotifier.value;
        _pipBaseOffset = Duration.zero;
        _player.pause();
        unawaited(_nativePip.seekTo(pos));
      }
    }
  }

  Future<void> _loadSubtitlePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _subFontSize = prefs.getDouble(_kSubSizeKey) ?? 24.0;
        final fIdx = (prefs.getInt(_kSubFontKey) ?? 0)
            .clamp(0, _SubFontMode.values.length - 1);
        _subFontMode = _SubFontMode.values[fIdx];
        _subColorIdx = (prefs.getInt(_kSubColorKey) ?? 0).clamp(0, 2);
        final bIdx = (prefs.getInt(_kSubBgKey) ?? 0)
            .clamp(0, _SubBgMode.values.length - 1);
        _subBgMode = _SubBgMode.values[bIdx];
      });
    } catch (_) {}
  }

  Future<void> _saveSubtitlePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kSubSizeKey, _subFontSize);
      await prefs.setInt(_kSubFontKey, _subFontMode.index);
      await prefs.setInt(_kSubColorKey, _subColorIdx);
      await prefs.setInt(_kSubBgKey, _subBgMode.index);
    } catch (_) {}
  }

  void _updateSmartButtons(Duration pos) {
    final nextSkip = widget.ctx.mediaType == 'tv' &&
        !_introSkipped &&
        _duration.inSeconds > 300 &&
        pos.inSeconds >= 5 &&
        pos.inSeconds <= 240;

    final nextEp = _nextEpisode != null &&
        _duration.inSeconds >= 120 &&
        (_duration.inSeconds - pos.inSeconds) <= 45;

    if (nextSkip != _showSkipIntroState || nextEp != _showNextEpisodeState) {
      if (!mounted) return;
      setState(() {
        _showSkipIntroState = nextSkip;
        _showNextEpisodeState = nextEp;
      });
    }
  }

  Future<void> _initNativePip() async {
    try {
      final supported = await _nativePip.isPipSupported();
      if (!mounted) return;
      _pipSupported = supported;
      if (!supported) return;

      _pipEventSub = _nativePip.onPipEvent.listen((PipEvent event) async {
        if (!mounted) return;
        if (event == PipEvent.willStart) {
          if (!_isSystemPipActive) {
            final curPos = _positionNotifier.value;
            await _player.pause();
            if (_isDirectAvPlayerStream) {
              _pipBaseOffset = Duration.zero;
              await _nativePip.seekTo(curPos);
            }
            if (mounted) {
              setState(() => _isSystemPipActive = true);
            }
          }
        } else if (event == PipEvent.restoreUI || event == PipEvent.didStop) {
          await _exitSystemPip(resumeInApp: event == PipEvent.restoreUI);
        }
      });

      if (_isDirectAvPlayerStream) {
        await _nativePip.initialize(widget.resolved.url);
        await _nativePip.setAutoPipEnabled(true);
      }
    } catch (_) {
      _pipSupported = false;
    }
  }

  Future<void> _initPlayback() async {
    if (!mounted) return;
    _appState = AppStateScope.of(context);

    try {
      final dynamic platform = _player.platform;
      await platform.setProperty('volume-max', '200');
    } catch (_) {}

    _subs.add(_player.stream.playing.listen((v) {
      if (!mounted) return;
      setState(() => _isPlaying = v);
      if (v && _lastScrobbleState != 'start') {
        _lastScrobbleState = 'start';
        _sendTraktScrobble('start');
      } else if (!v && _lastScrobbleState == 'start') {
        _lastScrobbleState = 'pause';
        _sendTraktScrobble('pause');
      }
    }));
    _subs.add(_player.stream.buffering.listen((v) {
      if (mounted) setState(() => _isBuffering = v);
    }));
    _subs.add(_player.stream.position.listen((pos) {
      if (!mounted) return;
      if (_scrubTargetNotifier.value == null) {
        _positionNotifier.value = pos;
      }
      _updateSmartButtons(pos);
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
      if (_pendingResumeSec != null &&
          dur.inSeconds > 60 &&
          _positionNotifier.value.inSeconds < 10) {
        final target = _pendingResumeSec!;
        _pendingResumeSec = null;
        _player.seek(Duration(seconds: target));
      }
    }));
    _subs.add(_player.stream.tracks.listen((t) {
      if (!mounted) return;
      setState(() => _tracks = t);
      if (!_didAutoSelectTracks &&
          (t.audio.length > 2 || t.subtitle.length > 2)) {
        _didAutoSelectTracks = true;
        _autoSelectAudioAndSubtitles(t);
      }
    }));
    _subs.add(_player.stream.track.listen((t) {
      if (mounted) {
        setState(() {
          _activeAudio = t.audio;
          _activeSub = t.subtitle;
        });
      }
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done && mounted) {
        _lastScrobbleState = 'stop';
        _sendTraktScrobble('stop');
        _saveLocalProgress();
        if (_sleepAtEpisodeEnd) {
          Navigator.of(context).pop();
        }
      }
    }));

    if (widget.existingPip == null) {
      final savedSec = _appState.getSavedPositionSec(widget.ctx);
      if (savedSec > 10) {
        _pendingResumeSec = savedSec;
      }

      await _player.open(
        Media(widget.resolved.url, httpHeaders: widget.resolved.headers),
      );
      if (!mounted) return;
      await _player.setVolume(_volume);
      unawaited(_loadExternalSubtitles());
      unawaited(_checkTraktResumeProgress());
    }

    unawaited(_initNativePip());

    _resetHudTimer();
    _saveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _saveLocalProgress(),
    );
  }

  Future<void> _autoSelectAudioAndSubtitles(Tracks tracks) async {
    final preferOrig = _appState.settings.preferredLanguage == 2;
    AudioTrack? czAudio;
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
      await _player.setAudioTrack(czAudio);
      if (_appState.settings.subtitleMode == 0) {
        await _player.setSubtitleTrack(SubtitleTrack.no());
      }
      return;
    }

    if (_appState.settings.subtitleMode != 2) {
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
          await _player.setSubtitleTrack(s);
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
      if (path != null && mounted && !_handedOffToInAppPip) {
        await _player.setSubtitleTrack(
          SubtitleTrack.uri(
            Uri.file(path).toString(),
            title: 'CZ / SK titulky',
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
      if (updated != null) {
        await _appState.setTraktSession(updated);
      }
      if (pct != null &&
          mounted &&
          !_handedOffToInAppPip &&
          _duration.inSeconds > 60 &&
          _positionNotifier.value.inSeconds < 15) {
        final targetSec = ((pct / 100.0) * _duration.inSeconds).round();
        if (targetSec > 15) {
          _player.seek(Duration(seconds: targetSec));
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

  // ===========================================================================
  // Systémový iOS PiP (přímé MP4 + bezztrátový FFmpeg remux do paměti pro .MKV)
  // ===========================================================================

  Future<void> _handlePipButton() async {
    if (_preparingPip || _isSystemPipActive) return;
    HapticFeedback.mediumImpact();

    // Záložní in-app PiP pokud systémový iOS PiP není podporován (např. simulátor)
    if (!Platform.isIOS && !_pipSupported) { _enterInAppPipFallback(); return; }

    _hudTimer?.cancel();
    if (_isDirectAvPlayerStream) {
      await _startDirectMp4SystemPip();
    } else {
      await _startMkvRemuxSystemPip();
    }
  }

  Future<void> _startDirectMp4SystemPip() async {
    setState(() => _preparingPip = true);
    try {
      final curPos = _positionNotifier.value;
      _pipBaseOffset = Duration.zero;
      await _player.pause();
      await _nativePip.initialize(widget.resolved.url);
      await _nativePip.setAutoPipEnabled(true);
      await _nativePip.seekTo(curPos);
      if (!mounted) return;
      setState(() {
        _isSystemPipActive = true;
        _preparingPip = false;
      });
      await _nativePip.startPiP();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSystemPipActive = false;
        _preparingPip = false;
      });
      await _player.play();
      _showCenterToast('PiP se nepodařilo spustit', Icons.error_outline_rounded);
    }
  }

  Future<void> _startMkvRemuxSystemPip() async {
    setState(() => _preparingPip = true);
    try {
      if (!_ffmpegInitialized) {
        await FFmpegKitExtended.initialize();
        _ffmpegInitialized = true;
      }
      await _stopMkvRemuxServer();

      final startPos = _positionNotifier.value;
      _pipBaseOffset = startPos;
      await _player.pause();

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _localServer = server;
      final port = server.port;

      server.listen((HttpRequest request) async {
        if (request.uri.path != '/stream.mp4') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }

        request.response.statusCode = HttpStatus.ok;
        request.response.headers
            .set(HttpHeaders.contentTypeHeader, 'video/mp4');
        request.response.headers
            .set(HttpHeaders.connectionHeader, 'keep-alive');
        request.response.headers
            .set(HttpHeaders.cacheControlHeader, 'no-cache');

        if (request.method.toUpperCase() == 'HEAD') {
          await request.response.close();
          return;
        }

        // Ukončit případný předchozí FFmpeg probe požadavek
        await _cancelFfmpegOnly();

        final String? pipePath = await FFmpegKitConfig.registerNewFFmpegPipe();
        if (pipePath == null) {
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
          return;
        }
        _activePipePath = pipePath;

        final startSec = startPos.inSeconds;
        final safeUrl = widget.resolved.url.replaceAll('"', '\\"');
        final cmd =
            '-ss $startSec -reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 2 '
            '-i "$safeUrl" -map 0:v:0 -map 0:a:0 -c:v copy -c:a aac -b:a 192k '
            '-f mp4 -movflags frag_keyframe+empty_moov+default_base_moof "$pipePath"';

        final session = await FFmpegKit.executeAsync(cmd);
        _activeFfmpegSession = session;

        try {
          await request.response.addStream(File(pipePath).openRead());
          await request.response.close();
        } catch (_) {
          // AVPlayer spojení uzavřel předčasně
        } finally {
          await _closePipeSafe(pipePath);
        }
      });

      final localUrl = 'http://127.0.0.1:$port/stream.mp4';
      await _nativePip.initialize(localUrl);
      await _nativePip.setAutoPipEnabled(false);

      if (!mounted) {
        await _stopMkvRemuxServer();
        return;
      }
      setState(() {
        _isSystemPipActive = true;
        _preparingPip = false;
      });
      await _nativePip.startPiP();
    } catch (_) {
      await _stopMkvRemuxServer();
      if (!mounted) return;
      setState(() {
        _isSystemPipActive = false;
        _preparingPip = false;
        _pipBaseOffset = Duration.zero;
      });
      await _player.play();
      _showCenterToast('Remux pro PiP selhal', Icons.error_outline_rounded);
    }
  }

  Future<void> _exitSystemPip({required bool resumeInApp}) async {
    if (!_isSystemPipActive || _exitingSystemPip) return;
    _exitingSystemPip = true;

    Duration pipPos = Duration.zero;
    try {
      pipPos = await _nativePip.getPosition();
    } catch (_) {}
    try {
      await _nativePip.pause();
    } catch (_) {}

    await _stopMkvRemuxServer();

    final rawTarget = _pipBaseOffset + pipPos;
    final targetPos = rawTarget < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && rawTarget > _duration
            ? _duration
            : rawTarget);

    _pipBaseOffset = Duration.zero;
    _positionNotifier.value = targetPos;
    await _player.seek(targetPos);

    if (mounted) {
      setState(() {
        _isSystemPipActive = false;
        _preparingPip = false;
        _showControls = true;
      });
    }

    if (_isDirectAvPlayerStream && _pipSupported) {
      try {
        await _nativePip.setAutoPipEnabled(true);
      } catch (_) {}
    }

    if (resumeInApp && mounted) {
      await _player.play();
      _resetHudTimer();
    }
    _exitingSystemPip = false;
  }

  Future<void> _returnFromSystemPipToFullscreen() async {
    if (!_isSystemPipActive) return;
    HapticFeedback.lightImpact();
    try {
      await _nativePip.stopPiP();
    } catch (_) {}
    await _exitSystemPip(resumeInApp: true);
  }

  Future<void> _cancelFfmpegOnly() async {
    final sess = _activeFfmpegSession;
    _activeFfmpegSession = null;
    if (sess != null) {
      try {
        FFmpegKit.cancel(sess);
      } catch (_) {}
    }
    final pipe = _activePipePath;
    _activePipePath = null;
    if (pipe != null) {
      await _closePipeSafe(pipe);
    }
  }

  Future<void> _closePipeSafe(String pipePath) async {
    try {
      FFmpegKitConfig.closeFFmpegPipe(pipePath);
    } catch (_) {}
    if (_activePipePath == pipePath) _activePipePath = null;
  }

  Future<void> _stopMkvRemuxServer() async {
    await _cancelFfmpegOnly();
    final srv = _localServer;
    _localServer = null;
    if (srv != null) {
      try {
        await srv.close(force: true);
      } catch (_) {}
    }
  }

  void _enterInAppPipFallback() {
    if (_handedOffToInAppPip) return;
    HapticFeedback.mediumImpact();
    _handedOffToInAppPip = true;

    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _sleepTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();

    PipController.instance.enterPip(
      PipSession(
        player: _player,
        controller: _controller,
        ctx: widget.ctx,
        stream: widget.stream,
        resolved: widget.resolved,
        appState: _appState,
        boxFit: _aspectMode.boxFit,
        playbackSpeed: _playbackSpeed,
        volume: _volume,
        subDelaySec: _subDelaySec,
        lastScrobbleState: _lastScrobbleState,
      ),
    );
    Navigator.of(context).pop();
  }

  void _resetHudTimer() {
    _hudTimer?.cancel();
    if (!_isPlaying ||
        _dragAxis != _DragAxis.none ||
        _isLocked ||
        _isSystemPipActive) {
      return;
    }
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted &&
          _isPlaying &&
          _dragAxis == _DragAxis.none &&
          !_isSystemPipActive) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControlsImmediate() {
    _hudTimer?.cancel();
    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) _resetHudTimer();
  }

  void _showCenterToast(String label, IconData icon) {
    _centerToastTimer?.cancel();
    setState(() {
      _centerToastLabel = label;
      _centerToastIcon = icon;
    });
    _centerToastTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _centerToastLabel = null;
          _centerToastIcon = null;
        });
      }
    });
  }

  void _setAspectMode(_AspectMode mode) {
    if (_aspectMode == mode) return;
    HapticFeedback.selectionClick();
    setState(() => _aspectMode = mode);
    _showCenterToast('Poměr stran: ${mode.label}', mode.icon);
    if (_showControls) _resetHudTimer();
  }

  void _cycleAspectMode() {
    final values = _AspectMode.values;
    final next = values[(_aspectMode.index + 1) % values.length];
    _setAspectMode(next);
  }

  void _seekRelative(int seconds, {bool showRipple = false}) {
    HapticFeedback.lightImpact();
    final cur = _positionNotifier.value;
    final target = cur + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration
            ? _duration
            : target);
    _positionNotifier.value = clamped;
    _player.seek(clamped);
    if (showRipple) {
      _doubleTapFeedbackTimer?.cancel();
      setState(() => _doubleTapFeedbackSec = seconds);
      _doubleTapFeedbackTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _doubleTapFeedbackSec = null);
      });
    }
    if (_showControls) _resetHudTimer();
  }

  void _handleDoubleTap() {
    if (_isLocked || _isSystemPipActive) return;
    final pos = _lastDoubleTapPos;
    final w = MediaQuery.of(context).size.width;
    if (pos == null || w <= 0) return;

    if (pos.dx < w * 0.35) {
      _seekRelative(-5, showRipple: true);
    } else if (pos.dx > w * 0.65) {
      _seekRelative(5, showRipple: true);
    } else {
      HapticFeedback.lightImpact();
      _player.playOrPause();
      _showCenterToast(
        _isPlaying ? 'Pozastaveno' : 'Přehrávání',
        _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      );
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    if (_isLocked || _isSystemPipActive) return;
    _hudTimer?.cancel();
    _dragAxis = _DragAxis.none;
    _dragStartFocal = details.focalPoint;
    _dragAccumDx = 0.0;
    _dragAccumDy = 0.0;
    _dragStartPos = _positionNotifier.value;
    _dragStartBrightness = _brightness;
    _dragStartVolume = _volume;
    _pinchLastScale = 1.0;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_isLocked || _isSystemPipActive) return;
    final size = MediaQuery.of(context).size;

    if (details.pointerCount >= 2) {
      if (_dragAxis != _DragAxis.pinch) {
        setState(() => _dragAxis = _DragAxis.pinch);
      }
      _pinchLastScale = details.scale;
      return;
    }

    final dx = details.focalPointDelta.dx;
    final dy = details.focalPointDelta.dy;
    _dragAccumDx += dx;
    _dragAccumDy += dy;

    if (_dragAxis == _DragAxis.none) {
      if (_dragAccumDx.abs() > 10 && _dragAccumDx.abs() > _dragAccumDy.abs()) {
        _scrubTargetNotifier.value = _dragStartPos;
        setState(() => _dragAxis = _DragAxis.horizontal);
      } else if (_dragAccumDy.abs() > 10 &&
          _dragAccumDy.abs() > _dragAccumDx.abs()) {
        final isLeft = _dragStartFocal.dx < size.width * 0.5;
        setState(() {
          _dragAxis =
              isLeft ? _DragAxis.verticalLeft : _DragAxis.verticalRight;
        });
      } else {
        return;
      }
    }

    if (_dragAxis == _DragAxis.horizontal) {
      final screenW = size.width.clamp(240.0, 2000.0);
      final deltaSec = (_dragAccumDx / screenW) * 90.0;
      final raw =
          _dragStartPos + Duration(milliseconds: (deltaSec * 1000).round());
      final clamped = raw < Duration.zero
          ? Duration.zero
          : (_duration > Duration.zero && raw > _duration ? _duration : raw);
      _scrubTargetNotifier.value = clamped;
    } else if (_dragAxis == _DragAxis.verticalLeft) {
      final screenH = size.height.clamp(200.0, 1400.0);
      final delta = -(_dragAccumDy / (screenH * 0.65));
      setState(() {
        _brightness = (_dragStartBrightness + delta).clamp(0.25, 1.0);
      });
    } else if (_dragAxis == _DragAxis.verticalRight) {
      final screenH = size.height.clamp(200.0, 1400.0);
      final delta = -(_dragAccumDy / (screenH * 0.65)) * 200.0;
      final nextVol = (_dragStartVolume + delta).clamp(0.0, 200.0);
      setState(() => _volume = nextVol);
      _player.setVolume(nextVol);
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_isLocked || _isSystemPipActive) return;
    final finishedAxis = _dragAxis;
    if (finishedAxis == _DragAxis.horizontal) {
      final target = _scrubTargetNotifier.value ?? _dragStartPos;
      HapticFeedback.selectionClick();
      _positionNotifier.value = target;
      _scrubTargetNotifier.value = null;
      _player.seek(target);
    } else if (finishedAxis == _DragAxis.pinch) {
      if (_pinchLastScale > 1.15) {
        _setAspectMode(_AspectMode.cover);
      } else if (_pinchLastScale < 0.85) {
        _setAspectMode(_AspectMode.fit);
      }
    }
    setState(() => _dragAxis = _DragAxis.none);
    if (_showControls) _resetHudTimer();
  }

  Future<void> _setSpeed(double rate) async {
    HapticFeedback.selectionClick();
    setState(() => _playbackSpeed = rate);
    await _player.setRate(rate);
  }

  Future<void> _setVolumePreset(double vol) async {
    HapticFeedback.selectionClick();
    setState(() => _volume = vol);
    await _player.setVolume(vol);
  }

  Future<void> _shiftSubDelay(double delta) async {
    HapticFeedback.selectionClick();
    final next = delta == 0.0
        ? 0.0
        : double.parse((_subDelaySec + delta).toStringAsFixed(1));
    setState(() => _subDelaySec = next);
    try {
      final dynamic platform = _player.platform;
      await platform.setProperty('sub-delay', next.toStringAsFixed(2));
    } catch (_) {}
  }

  void _setSleepTimer(int minutes, {bool atEpisodeEnd = false}) {
    _sleepTimer?.cancel();
    HapticFeedback.selectionClick();
    setState(() {
      _sleepMinutes = minutes;
      _sleepAtEpisodeEnd = atEpisodeEnd;
    });
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () {
        if (mounted) {
          _player.pause();
          Navigator.of(context).pop();
        }
      });
      _showCenterToast('Časovač vypnutí: $minutes min', Icons.bedtime_rounded);
    } else if (atEpisodeEnd) {
      _showCenterToast('Vypnout po konci epizody', Icons.bedtime_rounded);
    } else {
      _showCenterToast('Časovač vypnut', Icons.bedtime_off_rounded);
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
    HapticFeedback.mediumImpact();
    _lastScrobbleState = 'stop';
    _sendTraktScrobble('stop');
    _saveLocalProgress();
    await _player.stop();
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
    );
    final nav = Navigator.of(context);
    nav.pop();
    showStreamPickerSheet(nav.context, nextCtx);
  }

  SubtitleViewConfiguration _buildSubtitleConfig() {
    final color = _subColors[_subColorIdx];
    final FontWeight weight =
        _subFontMode == _SubFontMode.bold ? FontWeight.w800 : FontWeight.w600;
    final String? family =
        _subFontMode == _SubFontMode.serif ? 'Georgia' : null;
    final Color? bgColor = _subBgMode == _SubBgMode.shadow
        ? null
        : (_subBgMode == _SubBgMode.translucent
            ? Colors.black.withValues(alpha: 0.62)
            : Colors.black);
    final List<Shadow>? shadows = _subBgMode == _SubBgMode.shadow
        ? const [
            Shadow(color: Colors.black, blurRadius: 8, offset: Offset(0, 1.5)),
            Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1)),
          ]
        : null;

    return SubtitleViewConfiguration(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
      style: TextStyle(
        fontSize: _subFontSize,
        height: 1.35,
        color: color,
        fontWeight: weight,
        fontFamily: family,
        backgroundColor: bgColor,
        shadows: shadows,
      ),
    );
  }

  void _openAudioAndSubtitleSheet() {
    _hudTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NetflixTheme.bgDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Widget pillBtn(String label, bool active, VoidCallback onTap) {
            return GestureDetector(
              onTap: () {
                onTap();
                setModalState(() {});
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: active ? Colors.white : NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                      color: active ? Colors.white : Colors.white12),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: active ? Colors.black : Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            );
          }

          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.82,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              builder: (_, scrollCtrl) => ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const Text(
                    'Zvuk a titulky',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Zvuková stopa & Zesílení dialogů',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: NetflixTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      pillBtn('Hlasitost 100 %', (_volume - 100).abs() < 5,
                          () => _setVolumePreset(100.0)),
                      pillBtn('Zesílit 150 %', (_volume - 150).abs() < 5,
                          () => _setVolumePreset(150.0)),
                      pillBtn('Max 200 %', (_volume - 200).abs() < 5,
                          () => _setVolumePreset(200.0)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._tracks.audio
                      .where((tr) => tr.id != 'no' && tr.id != 'auto')
                      .map((tr) {
                    final selected = tr == _activeAudio;
                    final label = [
                      if ((tr.title ?? '').isNotEmpty) tr.title!,
                      if ((tr.language ?? '').isNotEmpty)
                        tr.language!.toUpperCase(),
                    ].join(' • ');
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected
                            ? NetflixTheme.netflixRed
                            : Colors.white54,
                      ),
                      title: Text(
                        label.isNotEmpty ? label : 'Stopa ${tr.id}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      onTap: () {
                        _player.setAudioTrack(tr);
                        setModalState(() {});
                      },
                    );
                  }),
                  const Divider(height: 26),
                  const Text(
                    'Titulky',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: NetflixTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _activeSub == SubtitleTrack.no()
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: _activeSub == SubtitleTrack.no()
                          ? NetflixTheme.netflixRed
                          : Colors.white54,
                    ),
                    title: const Text('Vypnuto',
                        style: TextStyle(color: Colors.white)),
                    onTap: () {
                      _player.setSubtitleTrack(SubtitleTrack.no());
                      setModalState(() {});
                    },
                  ),
                  ..._tracks.subtitle
                      .where((tr) => tr.id != 'no' && tr.id != 'auto')
                      .map((tr) {
                    final selected = tr == _activeSub;
                    final label = [
                      if ((tr.title ?? '').isNotEmpty) tr.title!,
                      if ((tr.language ?? '').isNotEmpty)
                        tr.language!.toUpperCase(),
                    ].join(' • ');
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected
                            ? NetflixTheme.netflixRed
                            : Colors.white54,
                      ),
                      title: Text(
                        label.isNotEmpty ? label : 'Titulky ${tr.id}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      onTap: () {
                        _player.setSubtitleTrack(tr);
                        setModalState(() {});
                      },
                    );
                  }),
                  const Divider(height: 26),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Synchronizace titulků',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: NetflixTheme.textSecondary,
                        ),
                      ),
                      Text(
                        '${_subDelaySec >= 0 ? '+' : ''}${_subDelaySec.toStringAsFixed(1)} s',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      pillBtn('-0.5 s', false, () => _shiftSubDelay(-0.5)),
                      pillBtn('-0.1 s', false, () => _shiftSubDelay(-0.1)),
                      pillBtn('0.0 s (Reset)', _subDelaySec == 0.0,
                          () => _shiftSubDelay(0.0)),
                      pillBtn('+0.1 s', false, () => _shiftSubDelay(0.1)),
                      pillBtn('+0.5 s', false, () => _shiftSubDelay(0.5)),
                    ],
                  ),
                  const Divider(height: 26),
                  const Text(
                    'Vzhled titulků',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: NetflixTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text('Velikost písma',
                      style: TextStyle(
                          color: NetflixTheme.textMuted, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in const [
                        ('Malé (18)', 18.0),
                        ('Střední (24)', 24.0),
                        ('Velké (30)', 30.0),
                        ('Obří (36)', 36.0),
                      ])
                        pillBtn(entry.$1, _subFontSize == entry.$2, () {
                          setState(() => _subFontSize = entry.$2);
                          _saveSubtitlePrefs();
                        }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Styl písma',
                      style: TextStyle(
                          color: NetflixTheme.textMuted, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _SubFontMode.values
                        .map((m) => pillBtn(m.label, _subFontMode == m, () {
                              setState(() => _subFontMode = m);
                              _saveSubtitlePrefs();
                            }))
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('Barva textu',
                      style: TextStyle(
                          color: NetflixTheme.textMuted, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(
                      _subColors.length,
                      (i) => pillBtn(_subColorNames[i], _subColorIdx == i, () {
                        setState(() => _subColorIdx = i);
                        _saveSubtitlePrefs();
                      }),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Pozadí titulků',
                      style: TextStyle(
                          color: NetflixTheme.textMuted, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _SubBgMode.values
                        .map((b) => pillBtn(b.label, _subBgMode == b, () {
                              setState(() => _subBgMode = b);
                              _saveSubtitlePrefs();
                            }))
                        .toList(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  void _openSpeedAndSleepSheet() {
    _hudTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NetflixTheme.bgDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Widget pill(String label, bool active, VoidCallback onTap) {
            return GestureDetector(
              onTap: () {
                onTap();
                setModalState(() {});
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                decoration: BoxDecoration(
                  color: active ? Colors.white : NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                      color: active ? Colors.white : Colors.white12),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: active ? Colors.black : Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const Text(
                    'Rychlost přehrávání',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [0.75, 1.0, 1.25, 1.5, 2.0]
                        .map((r) => pill('${r}x', _playbackSpeed == r,
                            () => _setSpeed(r)))
                        .toList(),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Časovač vypnutí (Sleep Timer)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      pill('Vypnuto',
                          _sleepMinutes == 0 && !_sleepAtEpisodeEnd,
                          () => _setSleepTimer(0)),
                      for (final m in const [15, 30, 45, 60])
                        pill('$m min', _sleepMinutes == m,
                            () => _setSleepTimer(m)),
                      if (widget.ctx.mediaType == 'tv')
                        pill('Na konci epizody', _sleepAtEpisodeEnd,
                            () => _setSleepTimer(0, atEpisodeEnd: true)),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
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

  String _fmtSignedDelta(Duration delta) {
    final sign = delta.isNegative ? '-' : '+';
    final absSec = delta.inSeconds.abs();
    final h = absSec ~/ 3600;
    final m = (absSec % 3600) ~/ 60;
    final s = absSec % 60;
    if (h > 0) {
      return '$sign${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$sign${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _badgeChip(String label, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: (color ?? Colors.white).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
            color: (color ?? Colors.white).withValues(alpha: 0.25), width: 0.7),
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
    WidgetsBinding.instance.removeObserver(this);
    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _pipEventSub?.cancel();
    _positionNotifier.dispose();
    _scrubTargetNotifier.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();

    unawaited(_stopMkvRemuxServer());
    unawaited(() async {
      try {
        await _nativePip.stopPiP();
      } catch (_) {}
      try {
        await _nativePip.dispose();
      } catch (_) {}
    }());

    if (!_handedOffToInAppPip) {
      if (_lastScrobbleState != 'stop') {
        _sendTraktScrobble('stop');
      }
      _saveLocalProgress();
      _player.dispose();
    }

    StorageService.applyPreferredOrientation();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs =
        _duration.inMilliseconds.toDouble().clamp(1.0, double.infinity);

    // Čistá obrazovka při aktivním systémovém PiP nebo přípravě FFmpeg remuxu
    if (_isSystemPipActive || _preparingPip) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_preparingPip) ...[
                    const CircularProgressIndicator(
                        color: NetflixTheme.netflixRed),
                    const SizedBox(height: 16),
                    const Text(
                      'Připravuji systémový Obraz v obraze...',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ] else ...[
                    const Icon(
                      Icons.picture_in_picture_alt_rounded,
                      color: Colors.white70,
                      size: 54,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Přehrává se v okně Obraz v obraze',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.ctx.displayTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: NetflixTheme.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 22),
                    ElevatedButton.icon(
                      onPressed: _returnFromSystemPipToFullscreen,
                      icon: const Icon(Icons.fullscreen_rounded,
                          color: Colors.black),
                      label: const Text(
                        'Vrátit zpět na celou obrazovku',
                        style: TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text(
                        'Ukončit přehrávání',
                        style: TextStyle(color: NetflixTheme.textSecondary),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (_, constraints) => Video(
                controller: _controller,
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                fit: _aspectMode.boxFit,
                controls: NoVideoControls,
                subtitleViewConfiguration: _buildSubtitleConfig(),
              ),
            ),
          ),

          if (_brightness < 0.99)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Colors.black
                      .withValues(alpha: (1.0 - _brightness).clamp(0.0, 0.75)),
                ),
              ),
            ),

          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_isLocked) {
                  setState(() => _showControls = !_showControls);
                  return;
                }
                _toggleControlsImmediate();
              },
              onDoubleTapDown: (d) => _lastDoubleTapPos = d.localPosition,
              onDoubleTap: _handleDoubleTap,
              onLongPressStart: (_) async {
                if (_isLocked) return;
                HapticFeedback.mediumImpact();
                setState(() => _isSpeedBoostActive = true);
                await _player.setRate(2.0);
              },
              onLongPressEnd: (_) async {
                if (!_isSpeedBoostActive) return;
                setState(() => _isSpeedBoostActive = false);
                await _player.setRate(_playbackSpeed);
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
                child:
                    CircularProgressIndicator(color: NetflixTheme.netflixRed),
              ),
            ),

          if (_isSpeedBoostActive)
            Positioned(
              top: 26,
              left: 0,
              right: 0,
              child: Center(
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Text(
                      'Rychlost 2.0x ▶▶',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          if (_doubleTapFeedbackSec != null)
            Positioned(
              left: _doubleTapFeedbackSec! < 0 ? 54 : null,
              right: _doubleTapFeedbackSec! > 0 ? 54 : null,
              top: 0,
              bottom: 0,
              child: Center(
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(_doubleTapFeedbackSec),
                    tween: Tween(begin: 0.82, end: 1.0),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.74),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24, width: 1.2),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _doubleTapFeedbackSec! < 0
                                ? Icons.replay_5_rounded
                                : Icons.forward_5_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _doubleTapFeedbackSec! < 0 ? '-5 s' : '+5 s',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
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
                    final delta = target - _dragStartPos;
                    final posMs =
                        target.inMilliseconds.toDouble().clamp(0.0, maxMs);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 26, vertical: 16),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.84),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_fmtDuration(target)}  (${_fmtSignedDelta(delta)})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: 210,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (posMs / maxMs).clamp(0.0, 1.0),
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                valueColor:
                                    const AlwaysStoppedAnimation<Color>(
                                        NetflixTheme.netflixRed),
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
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _dragAxis == _DragAxis.verticalLeft
                            ? Icons.brightness_6_rounded
                            : (_volume <= 1
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded),
                        color: Colors.white,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 110,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: _dragAxis == _DragAxis.verticalLeft
                                ? _brightness.clamp(0.0, 1.0)
                                : (_volume / 200.0).clamp(0.0, 1.0),
                            minHeight: 5,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _dragAxis == _DragAxis.verticalLeft
                            ? '${(_brightness * 100).round()} %'
                            : '${_volume.round()} %',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          fontFeatures: [FontFeature.tabularFigures()],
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
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_centerToastIcon != null) ...[
                        Icon(_centerToastIcon, color: Colors.white, size: 19),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        _centerToastLabel!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: (_showControls &&
                        !_isLocked &&
                        _dragAxis == _DragAxis.none)
                    ? 1.0
                    : 0.0,
                duration: const Duration(milliseconds: 200),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.78),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.86),
                      ],
                      stops: const [0.0, 0.25, 0.72, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),

          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded,
                              color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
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
                                _badgeChip(widget.stream.hdrLabel,
                                    color: const Color(0xFFFBBF24)),
                              ],
                              const SizedBox(width: 4),
                              _badgeChip(widget.stream.codecShort),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Obraz v obraze (PiP)',
                          icon: const Icon(
                              Icons.picture_in_picture_alt_rounded,
                              color: Colors.white,
                              size: 21),
                          onPressed: _handlePipButton,
                        ),
                        IconButton(
                          tooltip: 'Zamknout dotyky',
                          icon: const Icon(Icons.lock_open_rounded,
                              color: Colors.white, size: 21),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            setState(() {
                              _isLocked = true;
                              _showControls = true;
                            });
                          },
                        ),
                        IconButton(
                          tooltip: 'Rychlost a časovač',
                          icon: const Icon(Icons.speed_rounded,
                              color: Colors.white, size: 22),
                          onPressed: _openSpeedAndSleepSheet,
                        ),
                        GestureDetector(
                          onTap: _cycleAspectMode,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(_aspectMode.icon,
                                    color: Colors.white, size: 16),
                                const SizedBox(width: 5),
                                Text(
                                  _aspectMode.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Zvuk a titulky',
                          icon: const Icon(Icons.subtitles_rounded,
                              color: Colors.white, size: 22),
                          onPressed: _openAudioAndSubtitleSheet,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          Center(
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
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
                    IconButton(
                      iconSize: 42,
                      color: Colors.white,
                      icon: const Icon(Icons.replay_5_rounded),
                      onPressed: () => _seekRelative(-5, showRipple: true),
                    ),
                    const SizedBox(width: 34),
                    IconButton(
                      iconSize: 68,
                      color: Colors.white,
                      icon: Icon(_isPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_filled_rounded),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        _player.playOrPause();
                        _resetHudTimer();
                      },
                    ),
                    const SizedBox(width: 34),
                    IconButton(
                      iconSize: 42,
                      color: Colors.white,
                      icon: const Icon(Icons.forward_5_rounded),
                      onPressed: () => _seekRelative(5, showRipple: true),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring:
                  !_showControls || _isLocked || _dragAxis != _DragAxis.none,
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
                                        fontFeatures: [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor:
                                              NetflixTheme.netflixRed,
                                          inactiveTrackColor: Colors.white24,
                                          thumbColor: NetflixTheme.netflixRed,
                                          trackHeight: 3.5,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                                  enabledThumbRadius: 7),
                                        ),
                                        child: Slider(
                                          min: 0.0,
                                          max: maxMs,
                                          value: posMs,
                                          onChangeStart: (val) {
                                            _hudTimer?.cancel();
                                            _scrubTargetNotifier.value =
                                                Duration(
                                                    milliseconds: val.round());
                                          },
                                          onChanged: (val) {
                                            _scrubTargetNotifier.value =
                                                Duration(
                                                    milliseconds: val.round());
                                          },
                                          onChangeEnd: (val) {
                                            final target = Duration(
                                                milliseconds: val.round());
                                            _positionNotifier.value = target;
                                            _scrubTargetNotifier.value = null;
                                            _player.seek(target);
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
                                TextButton.icon(
                                  onPressed: _openAudioAndSubtitleSheet,
                                  icon: const Icon(Icons.audiotrack_rounded,
                                      color: Colors.white, size: 17),
                                  label: const Text('Zvuk a titulky',
                                      style: TextStyle(
                                          color: Colors.white, fontSize: 12.5)),
                                ),
                                TextButton.icon(
                                  onPressed: _cycleAspectMode,
                                  icon: Icon(_aspectMode.icon,
                                      color: Colors.white70, size: 17),
                                  label: Text(_aspectMode.label,
                                      style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5)),
                                ),
                              ],
                            ),
                            Text(
                              '${_playbackSpeed}x • ${widget.stream.language}',
                              style: const TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 12,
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

          if (_showSkipIntroState &&
              !_isLocked &&
              _dragAxis == _DragAxis.none)
            Positioned(
              right: 22,
              bottom: 94,
              child: SafeArea(
                child: ElevatedButton.icon(
                  onPressed: () {
                    setState(() {
                      _introSkipped = true;
                      _showSkipIntroState = false;
                    });
                    _seekRelative(85);
                  },
                  icon: const Icon(Icons.fast_forward_rounded,
                      color: Colors.white, size: 18),
                  label: const Text(
                    'Přeskočit znělku',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.78),
                    side: const BorderSide(color: Colors.white30),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 15, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ),

          if (_showNextEpisodeState &&
              !_isLocked &&
              _dragAxis == _DragAxis.none)
            Positioned(
              right: 22,
              bottom: 94,
              child: SafeArea(
                child: ElevatedButton.icon(
                  onPressed: _goToNextEpisode,
                  icon:
                      const Icon(Icons.play_arrow_rounded, color: Colors.black),
                  label: Text(
                    'Další díl • E${_nextEpisode!.episode.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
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
                child: ElevatedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    setState(() {
                      _isLocked = false;
                      _showControls = true;
                    });
                    _resetHudTimer();
                  },
                  icon: const Icon(Icons.lock_rounded,
                      color: Colors.black, size: 18),
                  label: const Text(
                    'Odemknout',
                    style: TextStyle(
                        color: Colors.black, fontWeight: FontWeight.w800),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.92),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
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