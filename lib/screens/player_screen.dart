import 'dart:async';
import 'dart:io';
import 'package:audio_session/audio_session.dart';
import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_picture_in_picture/native_picture_in_picture.dart';
import 'package:native_picture_in_picture/pip_event.dart';
import 'package:path_provider/path_provider.dart';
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
  final double videoScale;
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
    required this.videoScale,
    required this.playbackSpeed,
    required this.volume,
    required this.subDelaySec,
    required this.lastScrobbleState,
  });
}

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
    AppHaptics.light();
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
  static bool _ffmpegInitialized = false;
  static final RegExp _segRouteRe = RegExp(r'^/seg_\d+\.ts$');

  late final Player _player;
  late final VideoController _controller;
  bool _handedOffToInAppPip = false;

  final NativePictureInPicture _nativePip = NativePictureInPicture();
  StreamSubscription<PipEvent>? _pipEventSub;
  bool _pipSupported = false;
  bool _isSystemPipActive = false;
  bool _preparingPip = false;
  bool _exitingSystemPip = false;
  bool _restoringFromPip = false;
  Duration _pipBaseOffset = Duration.zero;

  HttpServer? _localServer;
  Directory? _hlsDir;
  String? _localHlsBaseUrl;
  dynamic _activeFfmpegSession;

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _hudTimer;
  Timer? _saveTimer;
  Timer? _centerToastTimer;
  Timer? _zoomBadgeTimer;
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

  double _videoScale = 1.0;
  double _pinchStartScale = 1.0;
  String? _zoomBadgeText;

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

  Offset? _lastDoubleTapPos;
  int? _doubleTapFeedbackSec;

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
    if (name.endsWith('.mkv') ||
        urlPath.contains('.mkv') ||
        name.endsWith('.avi') ||
        urlPath.contains('.avi')) {
      return false;
    }
    return hasDirectExt(urlPath) || hasDirectExt(name);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    StorageService.applyPreferredOrientation(forceLandscape: true);
    unawaited(WakelockPlus.enable());

    final pip = widget.existingPip;
    if (pip != null) {
      _player = pip.player;
      _controller = pip.controller;
      _videoScale = pip.videoScale;
      _playbackSpeed = pip.playbackSpeed;
      _volume = pip.volume;
      _subDelaySec = pip.subDelaySec;
      _lastScrobbleState = pip.lastScrobbleState;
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

    WidgetsBinding.instance.addPostFrameCallback((_) => _initPlayback());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Při návratu do aplikace ponecháme spuštěné systémové PiP okno běžet dál.
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_isSystemPipActive ||
          _preparingPip ||
          _handedOffToInAppPip ||
          !_appState.settings.autoPipOnBackground) {
        return;
      }
      if (_pipSupported && _isPlaying && _isDirectAvPlayerStream) {
        final pos = _positionNotifier.value;
        _player.pause();
        _pipBaseOffset = Duration.zero;
        unawaited(_nativePip.seekTo(pos));
      }
    }
  }

  void _applyAppSettingsDefaults(AppSettings s) {
    if (widget.existingPip == null) {
      _volume = switch (s.dialogueBoost) {
        1 => 150.0,
        2 => 200.0,
        _ => 100.0,
      };
    }
    _subFontSize = switch (s.subFontSizePreset) {
      0 => 18.0,
      2 => 30.0,
      3 => 36.0,
      _ => 24.0,
    };
    _subFontMode =
        _SubFontMode.values[s.subFontPreset.clamp(0, _SubFontMode.values.length - 1)];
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

  Future<Directory> _ensureCleanHlsDir() async {
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/kp_pip_hls');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await dir.create(recursive: true);
    _hlsDir = dir;
    return dir;
  }

  Future<void> _prepareLocalMkvServer() async {
    if (_localServer != null && _localHlsBaseUrl != null) return;
    if (!_ffmpegInitialized) {
      await FFmpegKitExtended.initialize();
      _ffmpegInitialized = true;
    }
    final dir = _hlsDir ?? await _ensureCleanHlsDir();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _localServer = server;
    _localHlsBaseUrl = 'http://127.0.0.1:${server.port}/index.m3u8';

    server.listen((HttpRequest request) async {
      final reqPath = request.uri.path;
      final activeDir = _hlsDir ?? dir;

      try {
        if (reqPath == '/index.m3u8') {
          final f = File('${activeDir.path}/index.m3u8');
          if (!await f.exists()) {
            request.response.statusCode = HttpStatus.notFound;
            await request.response.close();
            return;
          }
          final bytes = await f.readAsBytes();
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType =
              ContentType('application', 'vnd.apple.mpegurl');
          request.response.headers
              .set(HttpHeaders.cacheControlHeader, 'no-cache');
          request.response.headers.contentLength = bytes.length;
          if (request.method.toUpperCase() != 'HEAD') {
            request.response.add(bytes);
          }
          await request.response.close();
          return;
        }

        if (_segRouteRe.hasMatch(reqPath)) {
          final f = File('${activeDir.path}$reqPath');
          if (!await f.exists()) {
            request.response.statusCode = HttpStatus.notFound;
            await request.response.close();
            return;
          }
          final totalLen = await f.length();
          final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
          request.response.headers.contentType = ContentType('video', 'mp2t');
          request.response.headers
              .set(HttpHeaders.acceptRangesHeader, 'bytes');
          request.response.headers
              .set(HttpHeaders.cacheControlHeader, 'no-cache');

          if (rangeHeader != null &&
              rangeHeader.startsWith('bytes=') &&
              totalLen > 0) {
            final spec = rangeHeader.substring(6).split(',').first.trim();
            final parts = spec.split('-');
            final start = int.tryParse(parts[0]) ?? 0;
            final end = (parts.length > 1 && parts[1].isNotEmpty)
                ? (int.tryParse(parts[1]) ?? (totalLen - 1))
                : (totalLen - 1);
            final clampedStart = start.clamp(0, totalLen - 1);
            final clampedEnd = end.clamp(clampedStart, totalLen - 1);
            final sliceLen = clampedEnd - clampedStart + 1;

            request.response.statusCode = HttpStatus.partialContent;
            request.response.headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $clampedStart-$clampedEnd/$totalLen',
            );
            request.response.headers.contentLength = sliceLen;
            if (request.method.toUpperCase() != 'HEAD') {
              await request.response
                  .addStream(f.openRead(clampedStart, clampedEnd + 1));
            }
            await request.response.close();
            return;
          }

          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentLength = totalLen;
          if (request.method.toUpperCase() != 'HEAD') {
            await request.response.addStream(f.openRead());
          }
          await request.response.close();
          return;
        }

        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } catch (_) {
        try {
          await request.response.close();
        } catch (_) {}
      }
    });
  }

  Future<void> _startMkvHlsAndWaitReady(Duration startPos) async {
    await _cancelFfmpegOnly();
    await _prepareLocalMkvServer();
    final dir = await _ensureCleanHlsDir();

    final startSec = startPos.inSeconds.clamp(0, 86400);
    final safeUrl = widget.resolved.url.replaceAll('"', '\\"');
    final segPattern = '${dir.path}/seg_%03d.ts'.replaceAll('"', '\\"');
    final m3u8Path = '${dir.path}/index.m3u8'.replaceAll('"', '\\"');

    String headersArg = '';
    if (widget.resolved.headers.isNotEmpty) {
      final rawH = widget.resolved.headers.entries
          .map((e) => '${e.key}: ${e.value}')
          .join('\r\n');
      final safeH = '$rawH\r\n'.replaceAll('"', '\\"');
      headersArg = '-headers "$safeH" ';
    }

    final cmd =
        '-ss $startSec -reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 2 '
        '$headersArg-i "$safeUrl" -map 0:v:0 -map 0:a:0 -c:v copy -c:a aac -b:a 192k -ac 2 '
        '-f hls -hls_time 3 -hls_list_size 0 -hls_flags independent_segments '
        '-hls_segment_filename "$segPattern" "$m3u8Path"';

    _activeFfmpegSession = await FFmpegKit.executeAsync(cmd);

    final m3u8File = File('${dir.path}/index.m3u8');
    final seg0File = File('${dir.path}/seg_000.ts');
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    bool ready = false;

    while (DateTime.now().isBefore(deadline) && mounted) {
      if (await m3u8File.exists() &&
          await seg0File.exists() &&
          await m3u8File.length() > 0 &&
          await seg0File.length() > 0) {
        ready = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }

    if (!ready) {
      throw Exception('Lokální HLS stream pro PiP se nepodařilo připravit.');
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
        } else if (event == PipEvent.restoreUI) {
          _restoringFromPip = true;
          await _exitSystemPip(resumeInApp: true);
        } else if (event == PipEvent.didStop) {
          if (_restoringFromPip) {
            _restoringFromPip = false;
            return;
          }
          if (_isSystemPipActive) {
            await _handlePipClosedByUser();
          }
        }
      });

      final autoPip = _appState.settings.autoPipOnBackground;
      if (_isDirectAvPlayerStream) {
        await _nativePip.initialize(widget.resolved.url);
        await _nativePip.setAutoPipEnabled(autoPip);
      } else {
        await _prepareLocalMkvServer();
        await _nativePip.setAutoPipEnabled(false);
      }
    } catch (_) {
      _pipSupported = false;
    }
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
      onPlay: () async => _player.play(),
      onPause: () async => _player.pause(),
      onSeek: (pos) async => _player.seek(pos),
      onSkip: (sec) async => _seekRelative(sec),
    );
  }

  Future<void> _initPlayback() async {
    if (!mounted) return;
    _appState = AppStateScope.of(context);
    _applyAppSettingsDefaults(_appState.settings);
    unawaited(_ensureAudioSessionPlayback());
    _attachSystemNowPlaying();

    try {
      final dynamic platform = _player.platform;
      await platform.setProperty('volume-max', '200');
    } catch (_) {}

    _subs.add(_player.stream.playing.listen((v) {
      if (!mounted) return;
      setState(() => _isPlaying = v);
      AudioNowPlayingService.instance.updatePlaybackState(
        playing: v,
        position: _positionNotifier.value,
        speed: _playbackSpeed,
        buffering: _isBuffering,
      );
      if (v && _lastScrobbleState != 'start') {
        _lastScrobbleState = 'start';
        _sendTraktScrobble('start');
      } else if (!v && _lastScrobbleState == 'start') {
        _lastScrobbleState = 'pause';
        _sendTraktScrobble('pause');
      }
    }));
    _subs.add(_player.stream.buffering.listen((v) {
      if (!mounted) return;
      setState(() => _isBuffering = v);
      AudioNowPlayingService.instance.updatePlaybackState(
        playing: _isPlaying,
        position: _positionNotifier.value,
        speed: _playbackSpeed,
        buffering: v,
      );
    }));
    _subs.add(_player.stream.position.listen((pos) {
      if (!mounted) return;
      if (_scrubTargetNotifier.value == null) {
        _positionNotifier.value = pos;
      }
      _updateNextEpisodeCountdown(pos);
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
      _attachSystemNowPlaying();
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
        } else if (_appState.settings.autoPlayNextEpisode &&
            _nextEpisode != null) {
          _goToNextEpisode();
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
      if (_appState.settings.autoSubtitlesForeign) {
        unawaited(_loadExternalSubtitles());
      }
      unawaited(_checkTraktResumeProgress());
    }

    unawaited(_initNativePip());

    _resetHudTimer();
    _saveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) {
        _saveLocalProgress();
        AudioNowPlayingService.instance.updatePlaybackState(
          playing: _isPlaying,
          position: _positionNotifier.value,
          speed: _playbackSpeed,
          buffering: _isBuffering,
        );
      },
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

    if (_appState.settings.autoSubtitlesForeign &&
        _appState.settings.subtitleMode != 2) {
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

  Future<void> _handlePipButton() async {
    if (_isSystemPipActive || _preparingPip) return;
    AppHaptics.medium();

    if (!_pipSupported && !Platform.isIOS) {
      _enterInAppPipFallback();
      return;
    }

    _hudTimer?.cancel();
    final curPos = _positionNotifier.value;

    try {
      await _player.pause();
      if (_isDirectAvPlayerStream) {
        _pipBaseOffset = Duration.zero;
        await _nativePip.initialize(widget.resolved.url);
        await _nativePip.seekTo(curPos);
        await Future<void>.delayed(const Duration(milliseconds: 450));
      } else {
        if (mounted) setState(() => _preparingPip = true);
        _pipBaseOffset = curPos;
        await _startMkvHlsAndWaitReady(curPos);
        if (!mounted) return;
        await _nativePip.initialize(_localHlsBaseUrl!);
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
      if (!mounted) return;
      setState(() {
        _preparingPip = false;
        _isSystemPipActive = true;
      });
      await _nativePip.startPiP();
    } catch (_) {
      if (!mounted) return;
      await _cancelFfmpegOnly();
      setState(() {
        _preparingPip = false;
        _isSystemPipActive = false;
        _pipBaseOffset = Duration.zero;
      });
      await _player.play();
      _enterInAppPipFallback();
    }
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
            'Vyberte AirPlay zařízení v Ovládacím centru iPhonu (přejeďte prstem z pravého horního rohu) nebo otevřete stream přímo v Outplayeru.',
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
    showStreamPickerSheet(
      context,
      widget.ctx,
      replaceCurrentPlayer: true,
    ).whenComplete(() {
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  Future<Duration> _readCurrentPipPosition() async {
    Duration pipPos = Duration.zero;
    try {
      pipPos = await _nativePip.getPosition();
    } catch (_) {}
    final rawTarget = _pipBaseOffset + pipPos;
    return rawTarget < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && rawTarget > _duration
            ? _duration
            : rawTarget);
  }

  Future<void> _handlePipClosedByUser() async {
    if (!_isSystemPipActive || _exitingSystemPip) return;
    _exitingSystemPip = true;

    final targetPos = await _readCurrentPipPosition();
    try {
      await _nativePip.pause();
    } catch (_) {}
    if (!_isDirectAvPlayerStream) {
      await _cancelFfmpegOnly();
    }

    _pipBaseOffset = Duration.zero;
    _positionNotifier.value = targetPos;
    await _player.seek(targetPos);
    await _player.pause();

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
    _exitingSystemPip = false;
  }

  Future<void> _exitSystemPip({required bool resumeInApp}) async {
    if (!_isSystemPipActive || _exitingSystemPip) return;
    _exitingSystemPip = true;

    final targetPos = await _readCurrentPipPosition();
    try {
      await _nativePip.pause();
    } catch (_) {}

    if (!_isDirectAvPlayerStream) {
      await _cancelFfmpegOnly();
    }

    _pipBaseOffset = Duration.zero;
    _positionNotifier.value = targetPos;
    await _player.seek(targetPos);

    if (mounted) {
      setState(() {
        _isSystemPipActive = false;
        _showControls = true;
      });
    }

    if (_pipSupported) {
      try {
        await _nativePip.setAutoPipEnabled(
          _isDirectAvPlayerStream && _appState.settings.autoPipOnBackground,
        );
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
    AppHaptics.light();
    _restoringFromPip = true;
    try {
      await _nativePip.stopPiP();
    } catch (_) {}
    await _exitSystemPip(resumeInApp: true);
    _restoringFromPip = false;
  }

  Future<void> _cancelFfmpegOnly() async {
    final sess = _activeFfmpegSession;
    _activeFfmpegSession = null;
    if (sess != null) {
      try {
        FFmpegKit.cancel(sess);
      } catch (_) {}
    }
  }

  Future<void> _stopMkvHlsServer() async {
    await _cancelFfmpegOnly();
    final srv = _localServer;
    _localServer = null;
    _localHlsBaseUrl = null;
    if (srv != null) {
      try {
        await srv.close(force: true);
      } catch (_) {}
    }
    final dir = _hlsDir;
    _hlsDir = null;
    if (dir != null) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  void _enterInAppPipFallback() {
    if (_handedOffToInAppPip) return;
    AppHaptics.medium();
    _handedOffToInAppPip = true;

    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _zoomBadgeTimer?.cancel();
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
        videoScale: _videoScale,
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
    final text = scale <= 1.02 ? 'Přizpůsobit (100 %)' : 'Vyplnit ($pct %)';
    setState(() => _zoomBadgeText = text);
    if (autoHide) {
      _zoomBadgeTimer = Timer(const Duration(seconds: 1), () {
        if (mounted) setState(() => _zoomBadgeText = null);
      });
    }
  }

  void _toggleZoomPreset() {
    if (!_appState.settings.enablePinchToZoom) return;
    AppHaptics.selection();
    final next = _videoScale > 1.08 ? 1.0 : 1.28;
    setState(() => _videoScale = next);
    _showZoomBadge(next, autoHide: true);
    if (_showControls) _resetHudTimer();
  }

  void _seekRelative(int seconds, {bool showRipple = false}) {
    AppHaptics.light();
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

    if (pos.dx < w / 3.0) {
      _seekRelative(-10, showRipple: true);
    } else if (pos.dx > (w * 2.0) / 3.0) {
      _seekRelative(10, showRipple: true);
    } else {
      AppHaptics.light();
      _player.playOrPause();
      _showCenterToast(
        _isPlaying ? 'Pozastaveno' : 'Přehrávání',
        _isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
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
    _pinchStartScale = _videoScale;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_isLocked || _isSystemPipActive) return;
    final size = MediaQuery.of(context).size;

    if ((details.pointerCount >= 2 || _dragAxis == _DragAxis.pinch) &&
        _appState.settings.enablePinchToZoom) {
      final nextScale =
          (_pinchStartScale * details.scale).clamp(1.0, 1.35).toDouble();
      setState(() {
        _dragAxis = _DragAxis.pinch;
        _videoScale = nextScale;
      });
      _showZoomBadge(nextScale, autoHide: false);
      return;
    }

    final dx = details.focalPointDelta.dx;
    final dy = details.focalPointDelta.dy;
    _dragAccumDx += dx;
    _dragAccumDy += dy;

    if (_dragAxis == _DragAxis.none) {
      if (_dragAccumDx.abs() > 10.0 && _dragAccumDx.abs() > _dragAccumDy.abs()) {
        _scrubTargetNotifier.value = _dragStartPos;
        setState(() => _dragAxis = _DragAxis.horizontal);
      } else if (_dragAccumDy.abs() > 10.0 &&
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
      final screenW = size.width.clamp(240.0, 2000.0).toDouble();
      final deltaSec = (_dragAccumDx / screenW) * 90.0;
      final raw =
          _dragStartPos + Duration(milliseconds: (deltaSec * 1000).round());
      final clamped = raw < Duration.zero
          ? Duration.zero
          : (_duration > Duration.zero && raw > _duration ? _duration : raw);
      _scrubTargetNotifier.value = clamped;
    } else if (_dragAxis == _DragAxis.verticalLeft) {
      final screenH = size.height.clamp(200.0, 1400.0).toDouble();
      final delta = -(_dragAccumDy / (screenH * 0.65));
      setState(() {
        _brightness = (_dragStartBrightness + delta).clamp(0.25, 1.0).toDouble();
      });
    } else if (_dragAxis == _DragAxis.verticalRight) {
      final screenH = size.height.clamp(200.0, 1400.0).toDouble();
      final delta = -(_dragAccumDy / (screenH * 0.65)) * 200.0;
      final nextVol = (_dragStartVolume + delta).clamp(0.0, 200.0).toDouble();
      setState(() => _volume = nextVol);
      _player.setVolume(nextVol);
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_isLocked || _isSystemPipActive) return;
    final finishedAxis = _dragAxis;
    if (finishedAxis == _DragAxis.horizontal) {
      final target = _scrubTargetNotifier.value ?? _dragStartPos;
      AppHaptics.selection();
      _positionNotifier.value = target;
      _scrubTargetNotifier.value = null;
      _player.seek(target);
    } else if (finishedAxis == _DragAxis.pinch) {
      AppHaptics.selection();
      final snapped = _videoScale < 1.03 ? 1.0 : _videoScale;
      setState(() => _videoScale = snapped);
      _showZoomBadge(snapped, autoHide: true);
    }
    setState(() => _dragAxis = _DragAxis.none);
    if (_showControls) _resetHudTimer();
  }

  Future<void> _setSpeed(double rate) async {
    AppHaptics.selection();
    setState(() => _playbackSpeed = rate);
    await _player.setRate(rate);
  }

  Future<void> _setVolumePreset(double vol) async {
    AppHaptics.selection();
    setState(() => _volume = vol);
    await _player.setVolume(vol);
  }

  Future<void> _shiftSubDelay(double delta) async {
    AppHaptics.selection();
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
    AppHaptics.selection();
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
      _showCenterToast(
        'Časovač vypnutí: $minutes min',
        CupertinoIcons.moon_fill,
      );
    } else if (atEpisodeEnd) {
      _showCenterToast(
        'Vypnout po konci epizody',
        CupertinoIcons.moon_fill,
      );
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
      vodInfo: widget.ctx.vodInfo,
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

  String _formatLangName(String? rawLang) {
    final l = (rawLang ?? '').trim().toLowerCase();
    if (l.isEmpty) return '';
    if (l == 'cs' || l == 'ces' || l == 'cze' || l == 'czech') return 'Čeština';
    if (l == 'sk' || l == 'slk' || l == 'slo' || l == 'slovak') {
      return 'Slovenština';
    }
    if (l == 'en' || l == 'eng' || l == 'english') return 'Angličtina';
    if (l == 'de' || l == 'ger' || l == 'deu') return 'Němčina';
    if (l == 'fr' || l == 'fra' || l == 'fre') return 'Francouzština';
    if (l == 'es' || l == 'spa') return 'Španělština';
    if (l == 'pl' || l == 'pol') return 'Polština';
    return rawLang!.toUpperCase();
  }

  String _formatTrackLabel({
    required String? title,
    required String? language,
    required String id,
    required int fallbackIndex,
    required bool isDuplicateLangWithoutTitle,
    required String prefixFallback,
  }) {
    final t = (title ?? '').trim();
    final langNice = _formatLangName(language);
    if (t.isNotEmpty && langNice.isNotEmpty) {
      if (t.toLowerCase() == langNice.toLowerCase()) return langNice;
      return '$langNice • $t';
    }
    if (t.isNotEmpty) return t;
    if (langNice.isNotEmpty) {
      return isDuplicateLangWithoutTitle
          ? '$langNice • Stopa $fallbackIndex'
          : langNice;
    }
    return '$prefixFallback $id';
  }

  void _openAudioAndSubtitleSheet() {
    _hudTimer?.cancel();

    final baseName = widget.ctx.titleOrig.isNotEmpty
        ? widget.ctx.titleOrig
        : widget.ctx.titleCs;
    final defaultQuery = (widget.ctx.mediaType == 'tv' &&
            widget.ctx.season != null &&
            widget.ctx.episode != null)
        ? '$baseName S${widget.ctx.season.toString().padLeft(2, '0')}E${widget.ctx.episode.toString().padLeft(2, '0')}'
        : baseName;

    final titulkyQueryCtrl = TextEditingController(text: defaultQuery);
    bool showTitulkySearch = false;
    bool searchingTitulky = false;
    String? titulkyError;
    String? downloadingTitulkyId;
    List<TitulkyItem> titulkyResults = [];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NetflixTheme.bgDeep,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isLandscape =
              MediaQuery.of(ctx).orientation == Orientation.landscape;

          Future<void> runTitulkySearch() async {
            final q = titulkyQueryCtrl.text.trim();
            if (q.isEmpty) return;
            setModalState(() {
              searchingTitulky = true;
              titulkyError = null;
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
                titulkyResults = res;
                searchingTitulky = false;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                titulkyError = e.toString().replaceFirst('Exception: ', '');
                searchingTitulky = false;
              });
            }
          }

          Future<void> activateTitulkyItem(TitulkyItem item) async {
            if (downloadingTitulkyId != null) return;
            AppHaptics.medium();
            setModalState(() {
              downloadingTitulkyId = item.id;
              titulkyError = null;
            });
            try {
              final localPath = await _appState.titulky.downloadAndSaveSubtitle(
                _appState.settings,
                item,
              );
              if (!mounted) return;
              await _player.setSubtitleTrack(
                SubtitleTrack.uri(
                  Uri.file(localPath).toString(),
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
                downloadingTitulkyId = null;
                titulkyError = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          Widget pillBtn(String label, bool active, VoidCallback onTap) {
            return LiquidGlassPill(
              label: label,
              active: active,
              onTap: () {
                onTap();
                setModalState(() {});
              },
            );
          }

          Widget trackCheckRow({
            required String label,
            required bool selected,
            required VoidCallback onTap,
          }) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                AppHaptics.selection();
                onTap();
                setModalState(() {});
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.only(bottom: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? Colors.white : Colors.white70,
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (selected)
                      const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Icon(
                          CupertinoIcons.checkmark_alt,
                          color: NetflixTheme.iosBlue,
                          size: 19,
                        ),
                      ),
                  ],
                ),
              ),
            );
          }

          final audioTracks = _tracks.audio
              .where((tr) => tr.id != 'no' && tr.id != 'auto')
              .toList();
          final subTracks = _tracks.subtitle
              .where((tr) => tr.id != 'no' && tr.id != 'auto')
              .toList();

          final audioLangCounts = <String, int>{};
          for (final tr in audioTracks) {
            final l = _formatLangName(tr.language);
            if (l.isNotEmpty) {
              audioLangCounts[l] = (audioLangCounts[l] ?? 0) + 1;
            }
          }

          final subLangCounts = <String, int>{};
          for (final tr in subTracks) {
            final l = _formatLangName(tr.language);
            if (l.isNotEmpty) {
              subLangCounts[l] = (subLangCounts[l] ?? 0) + 1;
            }
          }

          final audioSection = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Zvuková stopa & Zesílení dialogů',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: NetflixTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  pillBtn('100 %', (_volume - 100).abs() < 5,
                      () => _setVolumePreset(100.0)),
                  pillBtn('Zesílit 150 %', (_volume - 150).abs() < 5,
                      () => _setVolumePreset(150.0)),
                  pillBtn('Max 200 %', (_volume - 200).abs() < 5,
                      () => _setVolumePreset(200.0)),
                ],
              ),
              const SizedBox(height: 12),
              if (audioTracks.isEmpty)
                const Text(
                  'Výchozí zvuková stopa',
                  style:
                      TextStyle(color: NetflixTheme.textMuted, fontSize: 13),
                )
              else
                ...List.generate(audioTracks.length, (i) {
                  final tr = audioTracks[i];
                  final langNice = _formatLangName(tr.language);
                  final isDup = (audioLangCounts[langNice] ?? 0) > 1 &&
                      (tr.title ?? '').trim().isEmpty;
                  final label = _formatTrackLabel(
                    title: tr.title,
                    language: tr.language,
                    id: tr.id,
                    fallbackIndex: i + 1,
                    isDuplicateLangWithoutTitle: isDup,
                    prefixFallback: 'Zvuková stopa',
                  );
                  return trackCheckRow(
                    label: label,
                    selected: tr == _activeAudio,
                    onTap: () => _player.setAudioTrack(tr),
                  );
                }),
            ],
          );

          final subtitleSection = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Titulky',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: NetflixTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              trackCheckRow(
                label: 'Vypnuto',
                selected: _activeSub == SubtitleTrack.no(),
                onTap: () => _player.setSubtitleTrack(SubtitleTrack.no()),
              ),
              ...List.generate(subTracks.length, (i) {
                final tr = subTracks[i];
                final langNice = _formatLangName(tr.language);
                final isDup = (subLangCounts[langNice] ?? 0) > 1 &&
                    (tr.title ?? '').trim().isEmpty;
                final label = _formatTrackLabel(
                  title: tr.title,
                  language: tr.language,
                  id: tr.id,
                  fallbackIndex: i + 1,
                  isDuplicateLangWithoutTitle: isDup,
                  prefixFallback: 'Titulky',
                );
                return trackCheckRow(
                  label: label,
                  selected: tr == _activeSub,
                  onTap: () => _player.setSubtitleTrack(tr),
                );
              }),
              const SizedBox(height: 10),
              LiquidGlassPressable(
                onTap: () {
                  AppHaptics.light();
                  final nextShow = !showTitulkySearch;
                  setModalState(() => showTitulkySearch = nextShow);
                  if (nextShow &&
                      titulkyResults.isEmpty &&
                      !searchingTitulky) {
                    runTitulkySearch();
                  }
                },
                haptic: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: showTitulkySearch
                        ? NetflixTheme.iosBlue.withValues(alpha: 0.16)
                        : NetflixTheme.bgElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: showTitulkySearch
                          ? NetflixTheme.iosBlue.withValues(alpha: 0.45)
                          : NetflixTheme.borderSubtle,
                      width: 0.8,
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(CupertinoIcons.cloud_download_fill,
                          color: NetflixTheme.iosBlue, size: 17),
                      SizedBox(width: 8),
                      Text(
                        'Hledat titulky na Titulky.com',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (showTitulkySearch) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: NetflixTheme.bgElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: NetflixTheme.borderSubtle, width: 0.7),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: CupertinoTextField(
                              controller: titulkyQueryCtrl,
                              textInputAction: TextInputAction.search,
                              placeholder: 'Název filmu nebo seriálu...',
                              placeholderStyle: const TextStyle(
                                color: NetflixTheme.textMuted,
                                fontSize: 13,
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color: NetflixTheme.bgDeep,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              onSubmitted: (_) => runTitulkySearch(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: searchingTitulky ? null : runTitulkySearch,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 13, vertical: 9.5),
                              decoration: BoxDecoration(
                                color: NetflixTheme.iosBlue,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: const Icon(CupertinoIcons.search,
                                  color: Colors.white, size: 17),
                            ),
                          ),
                        ],
                      ),
                      if (titulkyError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          titulkyError!,
                          style: const TextStyle(
                            color: NetflixTheme.netflixRed,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (searchingTitulky)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 14),
                          child: Center(child: CupertinoActivityIndicator()),
                        )
                      else if (titulkyResults.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Nebyly nalezeny žádné titulky. Zkuste upravit název.',
                            style: TextStyle(
                              color: NetflixTheme.textMuted,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220),
                          child: ListView.separated(
                            shrinkWrap: true,
                            physics: const BouncingScrollPhysics(),
                            itemCount: titulkyResults.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                            itemBuilder: (_, idx) {
                              final item = titulkyResults[idx];
                              final isBusy = downloadingTitulkyId == item.id;
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => activateTitulkyItem(item),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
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
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.releaseName.isNotEmpty
                                                  ? item.releaseName
                                                  : item.title,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (item.downloads.isNotEmpty ||
                                                item.author.isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  [
                                                    if (item.downloads
                                                        .isNotEmpty)
                                                      '↓ ${item.downloads}',
                                                    if (item.author.isNotEmpty)
                                                      'Autor: ${item.author}',
                                                  ].join(' • '),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color:
                                                        NetflixTheme.textMuted,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (isBusy)
                                        const CupertinoActivityIndicator(
                                            radius: 9)
                                      else
                                        const Icon(
                                          CupertinoIcons.arrow_down_circle,
                                          color: NetflixTheme.iosBlue,
                                          size: 19,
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
              ],
              const Divider(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Synchronizace titulků',
                    style: TextStyle(
                      fontSize: 14,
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
                  pillBtn('0.0 s', _subDelaySec == 0.0,
                      () => _shiftSubDelay(0.0)),
                  pillBtn('+0.1 s', false, () => _shiftSubDelay(0.1)),
                  pillBtn('+0.5 s', false, () => _shiftSubDelay(0.5)),
                ],
              ),
              const Divider(height: 24),
              const Text(
                'Vzhled titulků',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: NetflixTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              const Text('Velikost písma',
                  style:
                      TextStyle(color: NetflixTheme.textMuted, fontSize: 12)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in const [
                    ('Malé', 18.0),
                    ('Střední', 24.0),
                    ('Velké', 30.0),
                    ('Obří', 36.0),
                  ])
                    pillBtn(entry.$1, _subFontSize == entry.$2, () {
                      setState(() => _subFontSize = entry.$2);
                      unawaited(_persistSubtitleSettings());
                    }),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Styl & Barva',
                  style:
                      TextStyle(color: NetflixTheme.textMuted, fontSize: 12)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ..._SubFontMode.values
                      .map((m) => pillBtn(m.label, _subFontMode == m, () {
                            setState(() => _subFontMode = m);
                            unawaited(_persistSubtitleSettings());
                          })),
                  ...List.generate(
                    _subColors.length,
                    (i) => pillBtn(_subColorNames[i], _subColorIdx == i, () {
                      setState(() => _subColorIdx = i);
                      unawaited(_persistSubtitleSettings());
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Pozadí titulků',
                  style:
                      TextStyle(color: NetflixTheme.textMuted, fontSize: 12)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _SubBgMode.values
                    .map((b) => pillBtn(b.label, _subBgMode == b, () {
                          setState(() => _subBgMode = b);
                          unawaited(_persistSubtitleSettings());
                        }))
                    .toList(),
              ),
            ],
          );

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height *
                  (isLandscape ? 0.88 : 0.84),
              child: Column(
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Zvuk a titulky',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.xmark,
                          size: 32,
                          iconSize: 15,
                          onTap: () {
                            AppHaptics.light();
                            Navigator.of(ctx).pop();
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: isLandscape
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 14, 14, 24),
                                  child: audioSection,
                                ),
                              ),
                              Container(
                                width: 0.6,
                                color: NetflixTheme.borderSubtle,
                              ),
                              Expanded(
                                child: SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 14, 20, 24),
                                  child: subtitleSection,
                                ),
                              ),
                            ],
                          )
                        : SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                audioSection,
                                const Divider(height: 28),
                                subtitleSection,
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      titulkyQueryCtrl.dispose();
      if (mounted && _showControls) _resetHudTimer();
    });
  }

  void _openSpeedAndSleepSheet() {
    _hudTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NetflixTheme.bgDeep,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Widget pill(String label, bool active, VoidCallback onTap) {
            return LiquidGlassPill(
              label: label,
              active: active,
              onTap: () {
                onTap();
                setModalState(() {});
              },
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 18, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Rychlost & Časovač',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      LiquidGlassIconButton(
                        icon: CupertinoIcons.xmark,
                        size: 32,
                        iconSize: 15,
                        onTap: () {
                          AppHaptics.light();
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Rychlost přehrávání',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: NetflixTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [0.75, 1.0, 1.25, 1.5, 2.0]
                        .map((r) => pill('${r}x', _playbackSpeed == r,
                            () => _setSpeed(r)))
                        .toList(),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Časovač vypnutí (Sleep Timer)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: NetflixTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      pill(
                        'Vypnuto',
                        _sleepMinutes == 0 && !_sleepAtEpisodeEnd,
                        () => _setSleepTimer(0),
                      ),
                      for (final m in const [15, 30, 45, 60])
                        pill(
                          '$m min',
                          _sleepMinutes == m,
                          () => _setSleepTimer(m),
                        ),
                      if (widget.ctx.mediaType == 'tv')
                        pill(
                          'Na konci epizody',
                          _sleepAtEpisodeEnd,
                          () => _setSleepTimer(0, atEpisodeEnd: true),
                        ),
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
          color: (color ?? Colors.white).withValues(alpha: 0.25),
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
    WidgetsBinding.instance.removeObserver(this);
    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _centerToastTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    _sleepTimer?.cancel();
    _pipEventSub?.cancel();
    _positionNotifier.dispose();
    _scrubTargetNotifier.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();

    unawaited(WakelockPlus.disable());
    AudioNowPlayingService.instance.clear();
    unawaited(_stopMkvHlsServer());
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
    final maxMs = _duration.inMilliseconds
        .toDouble()
        .clamp(1.0, double.infinity)
        .toDouble();

    if (_isSystemPipActive) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    CupertinoIcons.rectangle_on_rectangle,
                    color: Colors.white70,
                    size: 52,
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
                  LiquidGlassPressable(
                    onTap: _returnFromSystemPipToFullscreen,
                    pressedScale: 1.04,
                    haptic: false,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.arrow_up_left_arrow_down_right,
                            color: Colors.black,
                            size: 17,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Vrátit zpět na celou obrazovku',
                            style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text(
                        'Ukončit přehrávání',
                        style: TextStyle(
                          color: NetflixTheme.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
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
            child: ClipRect(
              child: Transform.scale(
                scale: _videoScale,
                child: LayoutBuilder(
                  builder: (_, constraints) => Video(
                    controller: _controller,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    fit: BoxFit.contain,
                    controls: NoVideoControls,
                    subtitleViewConfiguration: _buildSubtitleConfig(),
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
                AppHaptics.medium();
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

          if (_preparingPip)
            Center(
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.84),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CupertinoActivityIndicator(radius: 10),
                      SizedBox(width: 12),
                      Text(
                        'Připravuji Obraz v obraze...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (_isBuffering && _dragAxis != _DragAxis.horizontal)
            const Center(
              child: IgnorePointer(
                child: CupertinoActivityIndicator(radius: 16),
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
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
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
                    tween: Tween(begin: 0.84, end: 1.0),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (_, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Container(
                      width: 102,
                      height: 102,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.74),
                        shape: BoxShape.circle,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _doubleTapFeedbackSec! < 0
                                ? CupertinoIcons.gobackward_10
                                : CupertinoIcons.goforward_10,
                            color: Colors.white,
                            size: 32,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _doubleTapFeedbackSec! < 0 ? '-10 s' : '+10 s',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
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
                        horizontal: 26,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.84),
                        borderRadius: BorderRadius.circular(18),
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
                                value:
                                    (posMs / maxMs).clamp(0.0, 1.0).toDouble(),
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                valueColor:
                                    const AlwaysStoppedAnimation<Color>(
                                  NetflixTheme.netflixRed,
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
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(16),
                  ),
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
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 110,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: _dragAxis == _DragAxis.verticalLeft
                                ? _brightness.clamp(0.0, 1.0).toDouble()
                                : (_volume / 200.0).clamp(0.0, 1.0).toDouble(),
                            minHeight: 5,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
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

          if (_zoomBadgeText != null)
            Center(
              child: IgnorePointer(
                child: LiquidGlassContainer(
                  borderRadius: 999,
                  shadows: const [],
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.arrow_up_left_arrow_down_right,
                        color: Colors.white,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _zoomBadgeText!,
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

          if (_centerToastLabel != null)
            Center(
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_centerToastIcon != null) ...[
                        Icon(_centerToastIcon, color: Colors.white, size: 18),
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.chevron_back,
                          size: 34,
                          iconSize: 18,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 8),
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
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.rectangle_on_rectangle,
                          size: 34,
                          iconSize: 16,
                          onTap: _handlePipButton,
                        ),
                        const SizedBox(width: 6),
                        LiquidGlassIconButton(
                          icon: Icons.airplay_rounded,
                          size: 34,
                          iconSize: 17,
                          onTap: _handleAirPlayButton,
                        ),
                        const SizedBox(width: 6),
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.lock_open,
                          size: 34,
                          iconSize: 16,
                          onTap: () {
                            AppHaptics.light();
                            setState(() {
                              _isLocked = true;
                              _showControls = true;
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.layers,
                          size: 34,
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
                    LiquidGlassIconButton(
                      icon: CupertinoIcons.gobackward_10,
                      size: 48,
                      iconSize: 24,
                      onTap: () => _seekRelative(-10, showRipple: true),
                    ),
                    const SizedBox(width: 28),
                    LiquidGlassIconButton(
                      icon: _isPlaying
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      size: 68,
                      iconSize: 32,
                      onTap: () {
                        AppHaptics.light();
                        _player.playOrPause();
                        _resetHudTimer();
                      },
                    ),
                    const SizedBox(width: 28),
                    LiquidGlassIconButton(
                      icon: CupertinoIcons.goforward_10,
                      size: 48,
                      iconSize: 24,
                      onTap: () => _seekRelative(10, showRipple: true),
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
                                    .clamp(0.0, maxMs)
                                    .toDouble();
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
                                            final target = Duration(
                                              milliseconds: val.round(),
                                            );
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
                                LiquidGlassPill(
                                  label: 'Zvuk a titulky',
                                  icon: CupertinoIcons.captions_bubble,
                                  active: false,
                                  onTap: _openAudioAndSubtitleSheet,
                                ),
                                const SizedBox(width: 8),
                                LiquidGlassPill(
                                  label: '${_playbackSpeed}x',
                                  icon: CupertinoIcons.speedometer,
                                  active: false,
                                  onTap: _openSpeedAndSleepSheet,
                                ),
                              ],
                            ),
                            if (_appState.settings.enablePinchToZoom)
                              LiquidGlassPill(
                                label:
                                    _videoScale > 1.08 ? 'Vyplnit' : 'Originál',
                                icon: CupertinoIcons
                                    .arrow_up_left_arrow_down_right,
                                active: _videoScale > 1.08,
                                onTap: _toggleZoomPreset,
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
                      color: Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          CupertinoIcons.play_fill,
                          color: Colors.black,
                          size: 15,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          'Další díl • ${_nextEpisodeRemainingSec}s',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            letterSpacing: -0.2,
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
                child: LiquidGlassIconButton(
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
```

---

### 12. `lib/screens/main_shell.dart`

```dart
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
import 'home_screen.dart';
import 'my_netflix_screen.dart';
import 'news_hot_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  bool _pipControlsVisible = true;
  bool _pipTop = false;
  bool _pipLeft = false;
  Offset? _pipDragOffset;

  static const List<IconData> _idleIcons = [
    CupertinoIcons.house,
    CupertinoIcons.flame,
    CupertinoIcons.search,
    CupertinoIcons.person,
  ];

  static const List<IconData> _activeIcons = [
    CupertinoIcons.house_fill,
    CupertinoIcons.flame_fill,
    CupertinoIcons.search,
    CupertinoIcons.person_fill,
  ];

  static const List<String> _tabLabels = [
    'Domů',
    'Novinky',
    'Hledat',
    'Můj profil',
  ];

  @override
  void initState() {
    super.initState();
    PipController.instance.addListener(_onPipChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppStateScope.of(context).loadHome();
    });
  }

  @override
  void dispose() {
    PipController.instance.removeListener(_onPipChanged);
    super.dispose();
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  void _switchTab(int idx) {
    if (_tabIndex == idx) return;
    AppHaptics.light();
    setState(() => _tabIndex = idx);
  }

  Future<void> _maximizePip() async {
    final session = PipController.instance.detachForMaximize();
    if (session == null || !mounted) return;
    AppHaptics.medium();
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PlayerScreen(
          ctx: session.ctx,
          stream: session.stream,
          resolved: session.resolved,
          existingPip: session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomPad = mq.padding.bottom;
    final topPad = mq.padding.top;
    final pipSession = PipController.instance.session;

    const double pipW = 204.0;
    const double pipH = 115.0;
    final double minX = mq.padding.left + 14.0;
    final double maxX =
        (mq.size.width - pipW - mq.padding.right - 14.0).clamp(minX, 2000.0);
    final double minY = topPad + 64.0;
    final double maxY =
        (mq.size.height - pipH - bottomPad - 84.0).clamp(minY, 2000.0);

    final double snapX = _pipLeft ? minX : maxX;
    final double snapY = _pipTop ? minY : maxY;
    final double curX = (_pipDragOffset?.dx ?? snapX).clamp(minX, maxX);
    final double curY = (_pipDragOffset?.dy ?? snapY).clamp(minY, maxY);

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: [
              ColoredBox(
                color: NetflixTheme.bgBlack,
                child: HomeScreen(onOpenSearchTab: () => _switchTab(2)),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: NewsHotScreen(),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: SearchScreen(),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: MyNetflixScreen(),
              ),
            ],
          ),

          if (pipSession != null)
            AnimatedPositioned(
              duration: _pipDragOffset == null
                  ? const Duration(milliseconds: 280)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: curX,
              top: curY,
              width: pipW,
              height: pipH,
              child: GestureDetector(
                onTap: () =>
                    setState(() => _pipControlsVisible = !_pipControlsVisible),
                onPanStart: (_) {
                  setState(() {
                    _pipDragOffset = Offset(curX, curY);
                  });
                },
                onPanUpdate: (details) {
                  final prev = _pipDragOffset ?? Offset(curX, curY);
                  setState(() {
                    _pipDragOffset = Offset(
                      (prev.dx + details.delta.dx).clamp(minX, maxX),
                      (prev.dy + details.delta.dy).clamp(minY, maxY),
                    );
                  });
                },
                onPanEnd: (_) {
                  final pos = _pipDragOffset ?? Offset(curX, curY);
                  final centerX = pos.dx + pipW / 2;
                  final centerY = pos.dy + pipH / 2;
                  AppHaptics.selection();
                  setState(() {
                    _pipLeft = centerX < mq.size.width / 2;
                    _pipTop = centerY < mq.size.height / 2;
                    _pipDragOffset = null;
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.8),
                        blurRadius: 26,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Video(
                        controller: pipSession.controller,
                        fit: BoxFit.cover,
                        controls: NoVideoControls,
                      ),
                      AnimatedOpacity(
                        opacity: _pipControlsVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 160),
                        child: IgnorePointer(
                          ignoring: !_pipControlsVisible,
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.42),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 5,
                                  left: 5,
                                  child: LiquidGlassIconButton(
                                    icon: CupertinoIcons
                                        .arrow_up_left_arrow_down_right,
                                    size: 28,
                                    iconSize: 13,
                                    onTap: _maximizePip,
                                  ),
                                ),
                                Positioned(
                                  top: 5,
                                  right: 5,
                                  child: LiquidGlassIconButton(
                                    icon: CupertinoIcons.xmark,
                                    size: 28,
                                    iconSize: 13,
                                    onTap: () =>
                                        PipController.instance.closePip(),
                                  ),
                                ),
                                Center(
                                  child: LiquidGlassIconButton(
                                    icon: PipController.instance.isPlaying
                                        ? CupertinoIcons.pause_fill
                                        : CupertinoIcons.play_fill,
                                    size: 38,
                                    iconSize: 18,
                                    onTap: () => PipController.instance
                                        .togglePlayPause(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Plovoucí LiquidTabBar bez ostrých bílých rámečků a s tmavou zapuštěnou kapkou
          Positioned(
            left: 16,
            right: 16,
            bottom: (bottomPad > 0.0 ? bottomPad : 12.0).toDouble(),
            child: LiquidTabBar(
              tabCount: 4,
              selectedIndex: _tabIndex,
              onSelected: _switchTab,
              style: GlassStyle.clear,
              shareBackdrop: true,
              rim: false,
              edge: false,
              shadows: const [
                BoxShadow(
                  color: Color(0x45000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
              metrics: LiquidTabBarMetrics.stacked.copyWith(
                thickness: 62,
                tabExtent: double.infinity,
              ),
              lens: const LiquidTabBarLens(
                tint: Color(0xCC0A0A0E),
                specular: 0.0,
                magnification: 1.15,
                liftedExtent: 1.15,
              ),
              motion: LiquidTabBarMotion.standard,
              onTick: (_) => AppHaptics.light(),
              tabBuilder: (context, index, active) {
                final color =
                    active ? Colors.white : const Color(0xFF8E8E93);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      active ? _activeIcons[index] : _idleIcons[index],
                      color: color,
                      size: 22,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _tabLabels[index],
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: color,
                        fontSize: 10.5,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        letterSpacing: -0.2,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}