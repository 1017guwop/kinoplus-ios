import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/stream_sheet.dart';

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

  bool _hudVisible = true;
  bool _isPlaying = true;
  bool _isBuffering = true;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Tracks _tracks = const Tracks();
  AudioTrack _activeAudio = AudioTrack.auto();
  SubtitleTrack _activeSub = SubtitleTrack.auto();

  int? _pendingResumeSec;
  bool _resumePromptDismissed = false;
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

    // Automatické vyhledání a připojení CZ/SK titulků na pozadí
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
          !_resumePromptDismissed &&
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
      if (mounted && _isPlaying) {
        setState(() => _hudVisible = false);
      }
    });
  }

  void _toggleHud() {
    setState(() => _hudVisible = !_hudVisible);
    if (_hudVisible) _resetHudTimer();
  }

  void _seekRelative(int seconds) {
    HapticFeedback.selectionClick();
    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration && _duration > Duration.zero ? _duration : target);
    _player.seek(clamped);
    _resetHudTimer();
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
      backgroundColor: NetflixTheme.bgSurface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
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
                    if ((tr.language ?? '').isNotEmpty) tr.language!.toUpperCase(),
                  ].join(' • ');
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: selected ? NetflixTheme.netflixRed : Colors.white54,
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
      if (mounted) _resetHudTimer();
    });
  }

  String _fmtDuration(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _saveTimer?.cancel();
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
    final maxMs = _duration.inMilliseconds.toDouble().clamp(1.0, double.infinity);
    final posMs = _position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Video(
              controller: _controller,
              controls: NoVideoControls,
              subtitleViewConfiguration: const SubtitleViewConfiguration(
                style: TextStyle(
                  fontSize: 22,
                  height: 1.35,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  shadows: [
                    Shadow(color: Colors.black, blurRadius: 8, offset: Offset(0, 1)),
                    Shadow(color: Colors.black, blurRadius: 3, offset: Offset(1, 1)),
                  ],
                ),
              ),
            ),
          ),

          // Gesta klepnutí & dvojitého klepnutí ±10 s
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleHud,
                  onDoubleTap: () => _seekRelative(-10),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleHud,
                  onDoubleTap: () => _seekRelative(10),
                ),
              ),
            ],
          ),

          if (_isBuffering)
            const Center(
              child: CircularProgressIndicator(color: NetflixTheme.netflixRed),
            ),

          // Netflix HUD overlay
          AnimatedOpacity(
            opacity: _hudVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 220),
            child: IgnorePointer(
              ignoring: !_hudVisible,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.78),
                      Colors.black.withValues(alpha: 0.25),
                      Colors.black.withValues(alpha: 0.85),
                    ],
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Horní lišta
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
                            IconButton(
                              icon: const Icon(Icons.subtitles_rounded,
                                  color: Colors.white),
                              tooltip: 'Zvuk a titulky',
                              onPressed: _openTracksSheet,
                            ),
                          ],
                        ),
                      ),

                      // Střední tlačítka: -10s / Play-Pause / +10s
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: 40,
                            color: Colors.white,
                            icon: const Icon(Icons.replay_10_rounded),
                            onPressed: () => _seekRelative(-10),
                          ),
                          const SizedBox(width: 28),
                          IconButton(
                            iconSize: 64,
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
                          const SizedBox(width: 28),
                          IconButton(
                            iconSize: 40,
                            color: Colors.white,
                            icon: const Icon(Icons.forward_10_rounded),
                            onPressed: () => _seekRelative(10),
                          ),
                        ],
                      ),

                      // Spodní časová osa + tlačítko Zvuk/Titulky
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
                                      color: Colors.white, fontSize: 12),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: NetflixTheme.netflixRed,
                                      inactiveTrackColor: Colors.white24,
                                      thumbColor: NetflixTheme.netflixRed,
                                      trackHeight: 3,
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
                                      color: Colors.white70, fontSize: 12),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
          if (_showNextEpisodeButton)
            Positioned(
              right: 20,
              bottom: 92,
              child: SafeArea(
                child: ElevatedButton.icon(
                  onPressed: _goToNextEpisode,
                  icon: const Icon(Icons.skip_next_rounded, color: Colors.black),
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