import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/stream_sheet.dart';

enum _AspectMode {
  fit('Originál', BoxFit.contain),
  cover('Na celý displej', BoxFit.cover),
  fill('Roztáhnout', BoxFit.fill);

  final String label;
  final BoxFit boxFit;
  const _AspectMode(this.label, this.boxFit);
}

class PlayerScreen extends StatefulWidget {
  final PlayContext ctx;
  final StreamItem stream;
  final ResolvedStream resolved;

  const PlayerScreen({
    super.key,
    required this.ctx,
    required this.stream,
    required this.resolved,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);

  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _hudTimer;
  Timer? _saveTimer;
  Timer? _aspectToastTimer;
  Timer? _doubleTapFeedbackTimer;

  bool _hudVisible = true;
  bool _isPlaying = true;
  bool _isBuffering = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Tracks _tracks = const Tracks();
  AudioTrack _activeAudio = AudioTrack.auto();
  SubtitleTrack _activeSub = SubtitleTrack.auto();

  _AspectMode _aspectMode = _AspectMode.fit;
  String? _aspectOverlayLabel;

  // Horizontální tažení prstem po obrazovce (scrubbing)
  bool _isDraggingSeek = false;
  double _dragAccumulatedDx = 0.0;
  Duration _dragStartPos = Duration.zero;
  Duration _dragTargetPos = Duration.zero;

  // Vizuální animace dvojitého poklepání ±5 s
  int? _doubleTapFeedbackSec; // -5 nebo +5

  int? _pendingResumeSec;
  String _lastScrobbleState = '';
  bool _navigatedNextEpisode = false;
  late AppState _appState;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.portraitUp,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initPlayback());
  }

  Future<void> _initPlayback() async {
    _appState = AppStateScope.of(context);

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
      if (mounted) setState(() => _position = pos);
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
      if (_pendingResumeSec != null &&
          dur.inSeconds > 60 &&
          _position.inSeconds < 10) {
        final target = _pendingResumeSec!;
        _pendingResumeSec = null;
        _player.seek(Duration(seconds: target));
      }
    }));
    _subs.add(_player.stream.tracks.listen((t) {
      if (mounted) setState(() => _tracks = t);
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
      }
    }));

    final savedSec = _appState.getSavedPositionSec(widget.ctx);
    if (savedSec > 10) {
      _pendingResumeSec = savedSec;
    }

    await _player.open(
      Media(widget.resolved.url, httpHeaders: widget.resolved.headers),
    );

    _resetHudTimer();
    _saveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _saveLocalProgress(),
    );

    _loadExternalSubtitles();
    _checkTraktResumeProgress();
  }

  Future<void> _loadExternalSubtitles() async {
    try {
      final path = await _appState.subtitles.prepareLocalSubtitleFile(
        _appState.settings,
        stream: widget.stream,
        ctx: widget.ctx,
        ptSubUrl: widget.resolved.prehrajtoSubUrl,
      );
      if (path != null && mounted) {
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
          _duration.inSeconds > 60 &&
          _position.inSeconds < 15) {
        final targetSec = ((pct / 100.0) * _duration.inSeconds).round();
        if (targetSec > 15) {
          _player.seek(Duration(seconds: targetSec));
        }
      }
    } catch (_) {}
  }

  void _sendTraktScrobble(String action) {
    final pct = _duration.inSeconds > 0
        ? (_position.inSeconds / _duration.inSeconds) * 100.0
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
      positionSec: _position.inSeconds,
      durationSec: _duration.inSeconds,
    );
  }

  void _resetHudTimer() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying && !_isDraggingSeek) {
        setState(() => _hudVisible = false);
      }
    });
  }

  void _toggleHudImmediate() {
    _hudTimer?.cancel();
    setState(() {
      _hudVisible = !_hudVisible;
    });
    if (_hudVisible) {
      _resetHudTimer();
    }
  }

  void _cycleAspectMode() {
    HapticFeedback.selectionClick();
    final values = _AspectMode.values;
    final next = values[(_aspectMode.index + 1) % values.length];
    _aspectToastTimer?.cancel();
    setState(() {
      _aspectMode = next;
      _aspectOverlayLabel = 'Poměr stran: ${next.label}';
    });
    _aspectToastTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _aspectOverlayLabel = null);
    });
    _resetHudTimer();
  }

  void _seekRelative(int seconds, {bool fromDoubleTap = false}) {
    HapticFeedback.selectionClick();
    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration && _duration > Duration.zero
            ? _duration
            : target);
    _player.seek(clamped);
    if (fromDoubleTap) {
      _doubleTapFeedbackTimer?.cancel();
      setState(() => _doubleTapFeedbackSec = seconds);
      _doubleTapFeedbackTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _doubleTapFeedbackSec = null);
      });
    } else {
      _resetHudTimer();
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _hudTimer?.cancel();
    setState(() {
      _isDraggingSeek = true;
      _dragAccumulatedDx = 0.0;
      _dragStartPos = _position;
      _dragTargetPos = _position;
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_isDraggingSeek) return;
    final screenW = MediaQuery.of(context).size.width.clamp(200.0, 2000.0);
    _dragAccumulatedDx += details.delta.dx;
    // Celá šířka displeje = ±90 sekund plynulého posunu
    final deltaSec = (_dragAccumulatedDx / screenW) * 90.0;
    final rawTarget =
        _dragStartPos + Duration(milliseconds: (deltaSec * 1000).round());
    final clamped = rawTarget < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && rawTarget > _duration
            ? _duration
            : rawTarget);
    setState(() => _dragTargetPos = clamped);
  }

  void _onHorizontalDragEnd([DragEndDetails? _]) {
    if (!_isDraggingSeek) return;
    final seekTo = _dragTargetPos;
    HapticFeedback.selectionClick();
    setState(() => _isDraggingSeek = false);
    _player.seek(seekTo);
    if (_hudVisible) _resetHudTimer();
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

  bool get _showNextEpisodeButton {
    if (_nextEpisode == null || _duration.inSeconds < 120) return false;
    final remaining = _duration.inSeconds - _position.inSeconds;
    return remaining <= 90 || (_position.inSeconds / _duration.inSeconds) >= 0.9;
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

  void _openTracksSheet() {
    _hudTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NetflixTheme.bgDeep,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const Text(
                  'Zvukové stopy',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white),
                ),
                const SizedBox(height: 8),
                ..._tracks.audio.map((tr) {
                  final selected = tr == _activeAudio;
                  final label = [
                    if ((tr.title ?? '').isNotEmpty) tr.title!,
                    if ((tr.language ?? '').isNotEmpty)
                      tr.language!.toUpperCase(),
                  ].join(' • ');
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color:
                          selected ? NetflixTheme.netflixRed : Colors.white54,
                    ),
                    title: Text(
                      label.isNotEmpty ? label : 'Stopa ${tr.id}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () {
                      _player.setAudioTrack(tr);
                      Navigator.of(ctx).pop();
                    },
                  );
                }),
                const Divider(height: 22),
                const Text(
                  'Titulky',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white),
                ),
                const SizedBox(height: 8),
                ListTile(
                  dense: true,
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
                    Navigator.of(ctx).pop();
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
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color:
                          selected ? NetflixTheme.netflixRed : Colors.white54,
                    ),
                    title: Text(
                      label.isNotEmpty ? label : 'Titulky ${tr.id}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () {
                      _player.setSubtitleTrack(tr);
                      Navigator.of(ctx).pop();
                    },
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      if (mounted && _hudVisible) _resetHudTimer();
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

  @override
  void dispose() {
    _hudTimer?.cancel();
    _saveTimer?.cancel();
    _aspectToastTimer?.cancel();
    _doubleTapFeedbackTimer?.cancel();
    if (_lastScrobbleState != 'stop') {
      _sendTraktScrobble('stop');
    }
    _saveLocalProgress();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs =
        _duration.inMilliseconds.toDouble().clamp(1.0, double.infinity);
    final displayPos = _isDraggingSeek ? _dragTargetPos : _position;
    final posMs = displayPos.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final dragDelta = _dragTargetPos - _dragStartPos;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Video s dynamickým poměrem stran (Originál / Na celý displej / Roztáhnout)
          SizedBox.expand(
            child: Video(
              controller: _controller,
              fit: _aspectMode.boxFit,
              controls: NoVideoControls,
              subtitleViewConfiguration: const SubtitleViewConfiguration(
                style: TextStyle(
                  fontSize: 22,
                  height: 1.35,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  shadows: [
                    Shadow(
                        color: Colors.black,
                        blurRadius: 8,
                        offset: Offset(0, 1)),
                    Shadow(
                        color: Colors.black,
                        blurRadius: 3,
                        offset: Offset(1, 1)),
                  ],
                ),
              ),
            ),
          ),

          // Plnoplošná gesta: okamžité skrytí/zobrazení + double-tap ±5s + tažení prstem po časové ose
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _toggleHudImmediate,
            onHorizontalDragStart: _onHorizontalDragStart,
            onHorizontalDragUpdate: _onHorizontalDragUpdate,
            onHorizontalDragEnd: _onHorizontalDragEnd,
            onHorizontalDragCancel: _onHorizontalDragEnd,
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onDoubleTap: () => _seekRelative(-5, fromDoubleTap: true),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onDoubleTap: () => _seekRelative(5, fromDoubleTap: true),
                  ),
                ),
              ],
            ),
          ),

          if (_isBuffering && !_isDraggingSeek)
            const Center(
              child: CircularProgressIndicator(color: NetflixTheme.netflixRed),
            ),

          // Vizuální animace dvojitého poklepání (-5 s / +5 s)
          if (_doubleTapFeedbackSec != null)
            Positioned(
              left: _doubleTapFeedbackSec! < 0 ? 42 : null,
              right: _doubleTapFeedbackSec! > 0 ? 42 : null,
              top: 0,
              bottom: 0,
              child: Center(
                child: IgnorePointer(
                  child: AnimatedScale(
                    scale: 1.0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _doubleTapFeedbackSec! < 0
                                ? Icons.replay_5_rounded
                                : Icons.forward_5_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _doubleTapFeedbackSec! < 0 ? '-5 s' : '+5 s',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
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

          // Středový ukazatel při plynulém posouvání tahem prstu (Outplayer styl)
          if (_isDraggingSeek)
            Center(
              child: IgnorePointer(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _fmtDuration(_dragTargetPos),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '(${_fmtSignedDelta(dragDelta)})',
                        style: TextStyle(
                          color: dragDelta.isNegative
                              ? const Color(0xFFFF8A8A)
                              : NetflixTheme.matchGreen,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: 180,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (posMs / maxMs).clamp(0.0, 1.0),
                            minHeight: 4,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                NetflixTheme.netflixRed),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Průhledný štítek při přepnutí poměru stran (1 s)
          if (_aspectOverlayLabel != null)
            Center(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _aspectOverlayLabel != null ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text(
                      _aspectOverlayLabel!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Netflix / Outplayer HUD (okamžité zobrazení/skrytí + klepnutí do prázdného prostoru okamžitě skryje)
          AnimatedOpacity(
            opacity: (_hudVisible && !_isDraggingSeek) ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 140),
            child: IgnorePointer(
              ignoring: !_hudVisible || _isDraggingSeek,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.78),
                      Colors.black.withValues(alpha: 0.16),
                      Colors.black.withValues(alpha: 0.84),
                    ],
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Horní lišta s tlačítkem poměru stran a titulků
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back_ios_new_rounded,
                                  color: Colors.white),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                widget.ctx.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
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
                                    const Icon(Icons.aspect_ratio_rounded,
                                        color: Colors.white, size: 17),
                                    const SizedBox(width: 5),
                                    Text(
                                      _aspectMode.label,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              icon: const Icon(Icons.subtitles_rounded,
                                  color: Colors.white),
                              tooltip: 'Zvuk a titulky',
                              onPressed: _openTracksSheet,
                            ),
                          ],
                        ),
                      ),

                      // Střední plocha: tlačítka -5s / Play-Pause / +5s; prázdné místo okolo okamžitě skryje HUD
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _toggleHudImmediate,
                          onHorizontalDragStart: _onHorizontalDragStart,
                          onHorizontalDragUpdate: _onHorizontalDragUpdate,
                          onHorizontalDragEnd: _onHorizontalDragEnd,
                          onHorizontalDragCancel: _onHorizontalDragEnd,
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  iconSize: 40,
                                  color: Colors.white,
                                  icon: const Icon(Icons.replay_5_rounded),
                                  onPressed: () => _seekRelative(-5),
                                ),
                                const SizedBox(width: 30),
                                IconButton(
                                  iconSize: 66,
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
                                const SizedBox(width: 30),
                                IconButton(
                                  iconSize: 40,
                                  color: Colors.white,
                                  icon: const Icon(Icons.forward_5_rounded),
                                  onPressed: () => _seekRelative(5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Spodní časová osa + ovládání stop a poměru stran
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Text(
                                  _fmtDuration(_position),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: NetflixTheme.netflixRed,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: NetflixTheme.netflixRed,
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 7),
                                    ),
                                    child: Slider(
                                      min: 0.0,
                                      max: maxMs,
                                      value: posMs,
                                      onChanged: (val) {
                                        _hudTimer?.cancel();
                                        _player.seek(Duration(
                                            milliseconds: val.round()));
                                      },
                                      onChangeEnd: (_) => _resetHudTimer(),
                                    ),
                                  ),
                                ),
                                Text(
                                  _fmtDuration(_duration),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _openTracksSheet,
                                      icon: const Icon(Icons.audiotrack_rounded,
                                          color: Colors.white, size: 18),
                                      label: const Text(
                                        'Zvuk a titulky',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _cycleAspectMode,
                                      icon: const Icon(
                                          Icons.fit_screen_rounded,
                                          color: Colors.white70,
                                          size: 18),
                                      label: Text(
                                        _aspectMode.label,
                                        style: const TextStyle(
                                            color: Colors.white70),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  '${widget.stream.resolution} • ${widget.stream.language}',
                                  style: const TextStyle(
                                      color: NetflixTheme.textSecondary,
                                      fontSize: 12),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Tlačítko Další díl před koncem epizody
          if (_showNextEpisodeButton && !_isDraggingSeek)
            Positioned(
              right: 20,
              bottom: 96,
              child: SafeArea(
                child: ElevatedButton.icon(
                  onPressed: _goToNextEpisode,
                  icon:
                      const Icon(Icons.skip_next_rounded, color: Colors.black),
                  label: Text(
                    'Další díl • E${_nextEpisode!.episode.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w800,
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
        ],
      ),
    );
  }
}
