import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../screens/person_screen.dart';
import '../services/app_state.dart';
import '../services/csfd_service.dart';
import '../services/log_service.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';
import 'media_card.dart';
import 'stream_sheet.dart';
import 'trailer_player_sheet.dart';

/// Otevírá detail titulu jako full-screen obrazovku (`CupertinoPageRoute`)
/// až pod horní stavový řádek s fungujícím nativním iOS swipe-back gestem.
Future<void> showTitleDetailModal(
  BuildContext context,
  String mediaType,
  int tmdbId, {
  MediaItem? fallback,
  String? heroTag,
}) {
  if (tmdbId <= 0 && fallback != null) {
    return showStreamPickerSheet(context, PlayContext.fromMediaItem(fallback));
  }
  return Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => _TitleDetailScreen(
        mediaType: mediaType,
        tmdbId: tmdbId,
        fallback: fallback,
        heroTag: heroTag,
      ),
    ),
  );
}

class _TitleDetailScreen extends StatefulWidget {
  final String mediaType;
  final int tmdbId;
  final MediaItem? fallback;
  final String? heroTag;

  const _TitleDetailScreen({
    required this.mediaType,
    required this.tmdbId,
    this.fallback,
    this.heroTag,
  });

  @override
  State<_TitleDetailScreen> createState() => _TitleDetailScreenState();
}

class _TitleDetailScreenState extends State<_TitleDetailScreen> {
  static const Color _bgBlack = Color(0xFF0A0A0C);
  static const Color _cardBg = Color(0xFF141418);
  static const Color _actionTileBg = Color(0xCC1E1E24);
  static const MethodChannel _mediaChannel =
      MethodChannel('cz.kinoplus/ios_media');

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _topBarFadeNotifier = ValueNotifier<double>(0.0);

  MediaDetail? _detail;
  bool _loading = true;
  String? _error;

  int _selectedSeason = 1;
  List<TvEpisode> _episodes = [];
  bool _loadingEpisodes = false;
  int _tvTab = 0; // 0 = Epizody, 1 = Obsazení, 2 = Podobné
  bool _overviewExpanded = false;

  CsfdTitleInfo? _csfdInfo;
  bool _csfdFetchInFlight = false;
  bool _ratingBarOpen = false;
  bool _ratingBusy = false;

  /// Stav hodnocení jednotlivých epizod (`s{season}e{episode}` -> `CsfdTitleInfo`).
  final Map<String, CsfdTitleInfo> _episodeCsfdRatings = {};
  final Set<int> _loadedSeasonRatings = {};
  String? _openEpisodeKey;
  String? _episodeRatingBusyKey;
  String? _episodeRatingLoadingKey;

  bool _didInitDeps = false;
  Timer? _prewarmTimer;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    LogService.instance.setScreen(
      'Detail: ${widget.fallback?.title ?? '${widget.mediaType}:${widget.tmdbId}'}',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDetail();
      _schedulePrewarm();
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.position.pixels;
    final t = ((offset - 8.0) / 110.0).clamp(0.0, 1.0).toDouble();
    if ((t - _topBarFadeNotifier.value).abs() > 0.02 || t == 0.0 || t == 1.0) {
      _topBarFadeNotifier.value = t;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didInitDeps) {
      _didInitDeps = true;
      final appState = AppStateScope.of(context);
      if (appState.storage.loadShowCsfdRating() ||
          appState.storage.loadCsfdStarRatingEnabled()) {
        final cached = CsfdService.instance.getCachedTitle(
          appState.storage,
          mediaType: widget.mediaType,
          tmdbId: widget.tmdbId,
          requireAuth: false,
        );
        if (cached != null) {
          _csfdInfo = cached;
        }
      }
    }
  }

  @override
  void dispose() {
    _prewarmTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _topBarFadeNotifier.dispose();
    super.dispose();
  }

  void _schedulePrewarm() {
    _prewarmTimer?.cancel();
    _prewarmTimer = Timer(const Duration(milliseconds: 500), () async {
      if (!mounted) return;
      if (Platform.isIOS) {
        try {
          final netType =
              await _mediaChannel.invokeMethod<String>('getNetworkType');
          if (netType != 'wifi' && netType != 'wired') return;
        } catch (_) {
          return;
        }
      }
      if (!mounted) return;
      final item = _detail?.item ?? widget.fallback;
      if (item == null) return;
      final appState = AppStateScope.of(context);
      final playCtx = PlayContext.fromMediaItem(
        item,
        season: widget.mediaType == 'tv' ? _selectedSeason : null,
        episode: widget.mediaType == 'tv' ? 1 : null,
      );
      unawaited(
        appState
            .searchAllStreams(playCtx)
            .catchError((_) => (<StreamItem>[], playCtx)),
      );
    });
  }

  bool _needsCsfdRefresh(AppState appState) {
    if (_csfdInfo == null || _csfdInfo!.csfdUrl.isEmpty) return true;
    final csfdLogged = CsfdService.instance.isLoggedIn(appState.storage);
    return csfdLogged && !_csfdInfo!.fetchedWithAuth;
  }

  Future<void> _loadDetail() async {
    final appState = AppStateScope.of(context);
    final wantCsfd = appState.storage.loadShowCsfdRating() ||
        appState.storage.loadCsfdStarRatingEnabled();

    if (widget.fallback != null && wantCsfd && _needsCsfdRefresh(appState)) {
      unawaited(_loadCsfdInfo(appState, widget.fallback!));
    }

    try {
      final det = await appState.tmdb.getFullMediaDetail(
        appState.settings,
        widget.mediaType,
        widget.tmdbId,
      );
      if (!mounted) return;
      LogService.instance.setScreen('Detail: ${det.item.title}');
      setState(() {
        _detail = det;
        _loading = false;
        if (det.seasons.isNotEmpty) {
          _selectedSeason = det.seasons.first.seasonNumber;
        }
      });
      if (wantCsfd && _needsCsfdRefresh(appState)) {
        unawaited(_loadCsfdInfo(appState, det.item));
      }
      if (widget.mediaType == 'tv' && det.seasons.isNotEmpty) {
        await _loadEpisodes(_selectedSeason);
      }
    } catch (e, st) {
      LogService.instance.logError('Detail._loadDetail', e, st);
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  /// Synchronizuje stav ČSFD (včetně smazaného hodnocení z PC, kdy server vrátí `null`).
  Future<void> _loadCsfdInfo(
    AppState appState,
    MediaItem item, {
    bool forceRefresh = false,
  }) async {
    if (_csfdFetchInFlight && !forceRefresh) return;
    _csfdFetchInFlight = true;
    try {
      final info = await CsfdService.instance.lookupTitle(
        appState.storage,
        titleCs: item.title,
        titleOrig: item.originalTitle,
        year: item.year,
        mediaType: item.mediaType,
        tmdbId: item.id,
        forceRefresh: forceRefresh,
      );
      if (!mounted || info == null) return;
      setState(() {
        // ČSFD.cz je hlavní zdroj pravdy: pokud web vrátí `userRating100 == null`,
        // okamžitě přepíšeme lokální stav zpět na prázdnou hvězdu „Hodnocení“.
        _csfdInfo = info;
        if (info.isRatingLocked) {
          _ratingBarOpen = false;
        }
      });
      if (item.mediaType == 'tv' &&
          appState.storage.loadCsfdStarRatingEnabled() &&
          CsfdService.instance.isLoggedIn(appState.storage) &&
          _episodes.isNotEmpty) {
        unawaited(
          _loadSeasonEpisodeRatings(
            appState,
            _selectedSeason,
            forceRefresh: forceRefresh,
          ),
        );
      }
    } catch (_) {
    } finally {
      _csfdFetchInFlight = false;
    }
  }

  /// Ruční stažení detailu prstem dolů (`CupertinoSliverRefreshControl`) – čerstvý stav z ČSFD.
  Future<void> _onPullToRefresh() async {
    final appState = AppStateScope.of(context);
    final item = _detail?.item ?? widget.fallback;
    if (item == null) return;
    AppHaptics.light();
    final wantCsfd = appState.storage.loadShowCsfdRating() ||
        appState.storage.loadCsfdStarRatingEnabled();
    if (!wantCsfd) return;
    await _loadCsfdInfo(appState, item, forceRefresh: true);
    if (mounted &&
        item.mediaType == 'tv' &&
        appState.storage.loadCsfdStarRatingEnabled() &&
        CsfdService.instance.isLoggedIn(appState.storage) &&
        _csfdInfo != null &&
        _csfdInfo!.csfdUrl.isNotEmpty) {
      await _loadSeasonEpisodeRatings(
        appState,
        _selectedSeason,
        forceRefresh: true,
      );
    }
  }

  Future<void> _loadSeasonEpisodeRatings(
    AppState appState,
    int seasonNum, {
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      _loadedSeasonRatings.remove(seasonNum);
    }
    if (_loadedSeasonRatings.contains(seasonNum)) return;
    final csfdUrl = _csfdInfo?.csfdUrl ?? '';
    if (csfdUrl.isEmpty) return;
    if (!appState.storage.loadCsfdStarRatingEnabled() ||
        !CsfdService.instance.isLoggedIn(appState.storage)) {
      return;
    }
    _loadedSeasonRatings.add(seasonNum);
    try {
      final ratings = await CsfdService.instance.getSeasonEpisodeRatings(
        appState.storage,
        seriesCsfdUrl: csfdUrl,
        tmdbId: widget.tmdbId,
        season: seasonNum,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      if (ratings.isNotEmpty || forceRefresh) {
        setState(() {
          if (forceRefresh) {
            final prefix = 's${seasonNum}e';
            _episodeCsfdRatings.removeWhere((k, _) => k.startsWith(prefix));
          }
          for (final entry in ratings.entries) {
            _episodeCsfdRatings['s${seasonNum}e${entry.key}'] = entry.value;
          }
        });
      }
    } catch (_) {
      _loadedSeasonRatings.remove(seasonNum);
    }
  }

  Future<void> _submitCsfdRating(
    AppState appState,
    MediaItem item,
    int rating100,
  ) async {
    final info = _csfdInfo;
    if (info == null || info.isRatingLocked || _ratingBusy) return;
    AppHaptics.medium();
    setState(() => _ratingBusy = true);
    try {
      final updated = await CsfdService.instance.rateTitle(
        appState.storage,
        info.csfdUrl,
        rating100,
        cacheKey: '${item.mediaType}:${item.id}',
        forceRefresh: true,
      );
      if (!mounted) return;
      setState(() {
        _csfdInfo = updated;
        _ratingBusy = false;
        _ratingBarOpen = false;
      });
      final labelText = CsfdTitleInfo.formatRating100(rating100);
      final toast = rating100 < 0
          ? 'Hodnocení ČSFD smazáno'
          : (rating100 == 0
              ? 'Ohodnoceno na ČSFD: Odpad!'
              : 'Ohodnoceno na ČSFD: $labelText ★');
      NetflixTheme.showIosToast(context, toast);
    } catch (e) {
      if (!mounted) return;
      final refreshedCache = CsfdService.instance.getCachedTitle(
        appState.storage,
        mediaType: item.mediaType,
        tmdbId: item.id,
        requireAuth: false,
      );
      setState(() {
        _ratingBusy = false;
        if (refreshedCache != null && refreshedCache.isRatingLocked) {
          _csfdInfo = refreshedCache;
          _ratingBarOpen = false;
        }
      });
      NetflixTheme.showIosToast(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  Future<void> _toggleEpisodeRatingBar(
    AppState appState,
    MediaItem item,
    TvEpisode ep,
  ) async {
    AppHaptics.light();
    final epKey = 's${ep.season}e${ep.episode}';
    if (_openEpisodeKey == epKey) {
      setState(() => _openEpisodeKey = null);
      return;
    }

    setState(() {
      _openEpisodeKey = epKey;
      final ramCached = CsfdService.instance
          .getCachedEpisodeRating(item.id, ep.season, ep.episode);
      if (ramCached != null) {
        _episodeCsfdRatings[epKey] = ramCached;
      }
    });

    final csfdUrl = _csfdInfo?.csfdUrl ?? '';
    if (csfdUrl.isEmpty) return;

    final existing = _episodeCsfdRatings[epKey];
    if (existing != null && existing.fetchedWithAuth) return;

    setState(() => _episodeRatingLoadingKey = epKey);
    try {
      final fetched = await CsfdService.instance.getEpisodeRating(
        appState.storage,
        seriesCsfdUrl: csfdUrl,
        tmdbId: item.id,
        season: ep.season,
        episode: ep.episode,
        episodeTitle: ep.name,
      );
      if (!mounted) return;
      setState(() {
        if (_episodeRatingLoadingKey == epKey) {
          _episodeRatingLoadingKey = null;
        }
        if (fetched != null) {
          _episodeCsfdRatings[epKey] = fetched;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (_episodeRatingLoadingKey == epKey) {
          _episodeRatingLoadingKey = null;
        }
      });
    }
  }

  Future<void> _submitEpisodeRating(
    AppState appState,
    MediaItem item,
    TvEpisode ep,
    int rating100,
  ) async {
    final csfdUrl = _csfdInfo?.csfdUrl ?? '';
    final epKey = 's${ep.season}e${ep.episode}';
    if (csfdUrl.isEmpty || _episodeRatingBusyKey != null) return;
    AppHaptics.medium();
    setState(() => _episodeRatingBusyKey = epKey);
    try {
      final updated = await CsfdService.instance.rateEpisode(
        appState.storage,
        seriesCsfdUrl: csfdUrl,
        tmdbId: item.id,
        season: ep.season,
        episode: ep.episode,
        episodeTitle: ep.name,
        rating: rating100,
        forceRefresh: true,
      );
      if (!mounted) return;
      setState(() {
        _episodeCsfdRatings[epKey] = updated;
        _episodeRatingBusyKey = null;
        _openEpisodeKey = null;
      });
      final labelText = CsfdTitleInfo.formatRating100(rating100);
      final toast = rating100 < 0
          ? 'Hodnocení S${ep.season}E${ep.episode} smazáno'
          : (rating100 == 0
              ? 'S${ep.season}E${ep.episode}: Odpad!'
              : 'S${ep.season}E${ep.episode}: $labelText ★');
      NetflixTheme.showIosToast(context, toast);
    } catch (e) {
      if (!mounted) return;
      setState(() => _episodeRatingBusyKey = null);
      NetflixTheme.showIosToast(
        context,
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    }
  }

  Future<void> _loadEpisodes(int seasonNum) async {
    final appState = AppStateScope.of(context);
    setState(() {
      _selectedSeason = seasonNum;
      _loadingEpisodes = true;
      _openEpisodeKey = null;
    });
    try {
      final eps = await appState.tmdb.getTvSeasonEpisodes(
        appState.settings,
        widget.tmdbId,
        seasonNum,
      );
      if (!mounted) return;
      setState(() {
        _episodes = eps;
        _loadingEpisodes = false;
        for (final ep in eps) {
          final cached = CsfdService.instance
              .getCachedEpisodeRating(widget.tmdbId, ep.season, ep.episode);
          if (cached != null) {
            _episodeCsfdRatings['s${ep.season}e${ep.episode}'] = cached;
          }
        }
      });
      if (_csfdInfo != null &&
          _csfdInfo!.csfdUrl.isNotEmpty &&
          appState.storage.loadCsfdStarRatingEnabled() &&
          CsfdService.instance.isLoggedIn(appState.storage)) {
        unawaited(_loadSeasonEpisodeRatings(appState, seasonNum));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingEpisodes = false);
    }
  }

  MediaItem? _findResumableEntry(AppState appState, MediaItem item) {
    for (final h in appState.history) {
      if (h.id != item.id || h.mediaType != item.mediaType) continue;
      if (h.resumePositionSec < 10) continue;
      if (h.resumeDurationSec > 0 &&
          (h.resumePositionSec / h.resumeDurationSec) >= 0.90) {
        continue;
      }
      if (item.mediaType == 'tv' && (h.season == null || h.episode == null)) {
        continue;
      }
      return h;
    }
    return null;
  }

  bool _shouldShowVodLabel(MediaItem item, VodInfo? vod) {
    if (vod == null || vod.vodLabel.isEmpty) return false;
    if (!vod.isOnVod) return true;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final relYear = int.tryParse(item.year.trim());
    if (relYear != null && relYear > now.year) return false;

    if (vod.vodDate.isNotEmpty) {
      final vodDt = DateTime.tryParse(vod.vodDate.trim());
      if (vodDt != null) {
        final normalized = DateTime(vodDt.year, vodDt.month, vodDt.day);
        if (normalized.isAfter(today)) return false;
      }
    }

    if (item.releaseDate.length >= 10) {
      final relDt = DateTime.tryParse(item.releaseDate.substring(0, 10));
      if (relDt != null) {
        final normalizedRel = DateTime(relDt.year, relDt.month, relDt.day);
        if (normalizedRel.isAfter(today)) return false;
        if (vod.vodDate.isEmpty && today.difference(normalizedRel).inDays < 45) {
          return false;
        }
      }
    }

    return true;
  }

  (double, bool) _episodeProgress(
    AppState appState,
    int tvId,
    TvEpisode ep,
  ) {
    final watchedFlag = appState.isEpisodeWatched(tvId, ep.season, ep.episode);
    double ratio = 0.0;
    for (final h in appState.history) {
      if (h.mediaType != 'tv' ||
          h.id != tvId ||
          h.season != ep.season ||
          h.episode != ep.episode) {
        continue;
      }
      final dur = h.resumeDurationSec > 0
          ? h.resumeDurationSec
          : (ep.duration > 0 ? ep.duration : 0);
      if (dur > 0 && h.resumePositionSec > 0) {
        ratio = (h.resumePositionSec / dur).clamp(0.0, 1.0);
      }
      break;
    }
    final completed = watchedFlag || ratio > 0.90;
    if (completed && ratio <= 0.0) {
      ratio = 1.0;
    }
    return (ratio, completed);
  }

  void _openPrimaryPlay(MediaItem item, MediaItem? resumable) {
    AppHaptics.light();
    if (resumable != null) {
      if (item.mediaType == 'tv') {
        showStreamPickerSheet(
          context,
          PlayContext.fromMediaItem(
            item,
            season: resumable.season,
            episode: resumable.episode,
            episodeTitle: resumable.episodeTitle,
            durationOverride: resumable.resumeDurationSec > 0
                ? resumable.resumeDurationSec
                : item.duration,
            stillOverride: resumable.landscape,
            seasonEpisodes: _episodes,
          ),
        );
      } else {
        showStreamPickerSheet(context, PlayContext.fromMediaItem(item));
      }
      return;
    }
    if (item.mediaType == 'tv') {
      if (_episodes.isNotEmpty) {
        _playEpisode(_episodes.first);
      } else {
        showStreamPickerSheet(
          context,
          PlayContext.fromMediaItem(item, season: _selectedSeason, episode: 1),
        );
      }
    } else {
      showStreamPickerSheet(context, PlayContext.fromMediaItem(item));
    }
  }

  void _openSourcesPicker(MediaItem item) {
    AppHaptics.light();
    if (item.mediaType == 'tv') {
      if (_episodes.isNotEmpty) {
        _playEpisode(_episodes.first);
      } else {
        showStreamPickerSheet(
          context,
          PlayContext.fromMediaItem(item, season: _selectedSeason, episode: 1),
        );
      }
    } else {
      showStreamPickerSheet(context, PlayContext.fromMediaItem(item));
    }
  }

  void _playEpisode(TvEpisode ep) {
    final item = _detail?.item ?? widget.fallback;
    if (item == null) return;
    AppHaptics.light();
    showStreamPickerSheet(
      context,
      PlayContext.fromMediaItem(
        item,
        season: ep.season,
        episode: ep.episode,
        episodeTitle: ep.name,
        durationOverride: ep.duration > 0 ? ep.duration : item.duration,
        stillOverride: ep.still,
        seasonEpisodes: _episodes,
      ),
    );
  }

  Color _csfdBadgeColor(int pct) {
    if (pct >= 70) return const Color(0xFFBA0305);
    if (pct >= 30) return const Color(0xFF2581D9);
    return const Color(0xFF48484A);
  }

  static IconData _starIconForRating100(int? rating100) {
    if (rating100 == null) return CupertinoIcons.star;
    if (rating100 == 0) return CupertinoIcons.star_fill;
    if ((rating100 % 20) != 0) return CupertinoIcons.star_lefthalf_fill;
    return CupertinoIcons.star_fill;
  }

  Widget _buildFallbackTitle(String title) {
    return Text(
      title,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontFamily: NetflixTheme.displayFont,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 1.08,
        color: Colors.white,
        decoration: TextDecoration.none,
        shadows: [
          Shadow(color: Color(0x99000000), blurRadius: 18),
        ],
      ),
    );
  }

  Widget _buildLogoOrTitle(MediaItem item) {
    if (item.clearlogo.isNotEmpty) {
      return SizedBox(
        height: 86,
        width: double.infinity,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280, maxHeight: 86),
            child: CachedNetworkImage(
              imageUrl: item.clearlogo,
              fit: BoxFit.contain,
              alignment: Alignment.center,
              memCacheWidth: 560,
              maxWidthDiskCache: 640,
              filterQuality: FilterQuality.medium,
              fadeInDuration: const Duration(milliseconds: 140),
              errorWidget: (_, __, ___) => _buildFallbackTitle(item.title),
            ),
          ),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 86),
      alignment: Alignment.bottomCenter,
      padding: const EdgeInsets.only(bottom: 6),
      child: _buildFallbackTitle(item.title),
    );
  }

  /// Všechny akční dlaždice mají pevné boxy pro ikonu (22 px) i popisek (15 px),
  /// aby byly *Můj seznam*, *Hodnocení* / *Zamčeno*, *Trailer* a *Zdroje* vždy srovnané na stejnou výšku.
  Widget _buildActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    bool disabled = false,
    bool animateToggle = false,
  }) {
    final Widget iconWidget = SizedBox(
      width: 24,
      height: 22,
      child: Center(
        child: Icon(
          icon,
          color: Colors.white,
          size: 20,
        ),
      ),
    );
    final Widget labelWidget = SizedBox(
      height: 15,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            height: 1.1,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.15,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );

    return Expanded(
      child: Opacity(
        opacity: disabled ? 0.48 : 1.0,
        child: LiquidGlassPressable(
          pressedScale: 0.95,
          onTap: onTap,
          haptic: false,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: 60,
            decoration: BoxDecoration(
              color: active ? const Color(0xE6282830) : _actionTileBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (animateToggle)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: anim,
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('icon_${active}_${disabled}_$icon'),
                      child: iconWidget,
                    ),
                  )
                else
                  iconWidget,
                const SizedBox(height: 4),
                if (animateToggle)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale:
                            Tween<double>(begin: 0.92, end: 1.0).animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('label_${active}_${disabled}_$label'),
                      child: labelWidget,
                    ),
                  )
                else
                  labelWidget,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSynopsisCard(MediaItem item) {
    final genresText = item.genres.take(3).join(' · ');
    final overview = item.overview.trim();
    if (overview.isEmpty && genresText.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 11),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (overview.isNotEmpty)
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Text(
                overview,
                maxLines: _overviewExpanded ? null : 3,
                overflow: _overviewExpanded
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFE5E5EA),
                  fontSize: 13.5,
                  height: 1.38,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          if (genresText.isNotEmpty || overview.length > 110) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    genresText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                if (overview.length > 110)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      AppHaptics.selection();
                      setState(() => _overviewExpanded = !_overviewExpanded);
                    },
                    child: Padding(
                      padding:
                          const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                      child: Text(
                        _overviewExpanded ? 'Skrýt' : 'Více',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCastRow(List<PersonCredit> people) {
    if (people.isEmpty) return const SizedBox.shrink();
    return RepaintBoundary(
      child: SizedBox(
        height: 114,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          cacheExtent: 260,
          addRepaintBoundaries: true,
          physics: const BouncingScrollPhysics(),
          itemCount: people.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (context, idx) {
            final person = people[idx];
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                AppHaptics.selection();
                Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => PersonScreen(
                      personId: person.id,
                      initialName: person.name,
                    ),
                  ),
                );
              },
              child: SizedBox(
                width: 74,
                child: Column(
                  children: [
                    PersonInitialsAvatar(
                      name: person.name,
                      imageUrl: person.profile,
                      size: 68,
                      borderWidth: 0.5,
                      memCacheWidth: 200,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (person.role.isNotEmpty)
                      Text(
                        person.role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF8E8E93),
                          fontSize: 10.5,
                          decoration: TextDecoration.none,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildEpisodesSection(
    AppState appState,
    MediaItem item, {
    required bool showEpCsfdControls,
  }) {
    if (_detail?.seasons.isEmpty ?? true) return const SizedBox.shrink();
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              cacheExtent: 260,
              physics: const BouncingScrollPhysics(),
              itemCount: _detail!.seasons.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final s = _detail!.seasons[idx];
                final active = s.seasonNumber == _selectedSeason;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    AppHaptics.selection();
                    _loadEpisodes(s.seasonNumber);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? Colors.white : _cardBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${s.name} (${s.episodeCount})',
                      style: TextStyle(
                        color: active ? _bgBlack : Colors.white,
                        fontSize: 12.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _loadingEpisodes
                ? const Column(
                    key: ValueKey('ep_loading'),
                    children: [
                      ShimmerSkeleton(aspectRatio: 16 / 4.5),
                      SizedBox(height: 10),
                      ShimmerSkeleton(aspectRatio: 16 / 4.5),
                    ],
                  )
                : Column(
                    key: ValueKey('ep_list_$_selectedSeason'),
                    children: _episodes.map((ep) {
                      final (epRatio, watched) =
                          _episodeProgress(appState, item.id, ep);
                      final epKey = 's${ep.season}e${ep.episode}';
                      final epInfo = _episodeCsfdRatings[epKey];
                      final epLocked = epInfo?.isRatingLocked ?? false;
                      final epRating100 =
                          epLocked ? null : epInfo?.effectiveRating100;
                      final epRatingLabel =
                          CsfdTitleInfo.formatRating100(epRating100);
                      final isPickerOpen =
                          showEpCsfdControls && _openEpisodeKey == epKey;
                      final isPickerBusy = _episodeRatingBusyKey == epKey ||
                          _episodeRatingLoadingKey == epKey;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _playEpisode(ep),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: SizedBox(
                                      width: 136,
                                      height: 76,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (ep.still.isNotEmpty)
                                            CachedNetworkImage(
                                              imageUrl: ep.still,
                                              memCacheWidth: 360,
                                              maxWidthDiskCache: 450,
                                              filterQuality: FilterQuality.low,
                                              fit: BoxFit.cover,
                                              fadeInDuration: const Duration(
                                                milliseconds: 140,
                                              ),
                                              errorWidget: (_, __, ___) =>
                                                  Image.asset(
                                                'assets/fanart.jpg',
                                                fit: BoxFit.cover,
                                                cacheWidth: 360,
                                                filterQuality: FilterQuality.low,
                                              ),
                                            )
                                          else
                                            Image.asset(
                                              'assets/fanart.jpg',
                                              fit: BoxFit.cover,
                                              cacheWidth: 360,
                                              filterQuality: FilterQuality.low,
                                            ),
                                          Center(
                                            child: Container(
                                              padding: const EdgeInsets.all(7),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withValues(alpha: 0.62),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                CupertinoIcons.play_fill,
                                                color: Colors.white,
                                                size: 15,
                                              ),
                                            ),
                                          ),
                                          if (epRatio > 0.01)
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              child: LinearProgressIndicator(
                                                value: epRatio,
                                                minHeight: 3.0,
                                                backgroundColor: Colors.white24,
                                                valueColor:
                                                    const AlwaysStoppedAnimation<
                                                        Color>(Colors.white),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${ep.episode}. ${ep.name}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                  decoration:
                                                      TextDecoration.none,
                                                ),
                                              ),
                                            ),
                                            if (watched)
                                              const Padding(
                                                padding: EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                child: Icon(
                                                  CupertinoIcons
                                                      .checkmark_alt_circle_fill,
                                                  size: 16,
                                                  color: Color(0xFF30D158),
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (ep.runtimeMin > 0 ||
                                            showEpCsfdControls)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 1),
                                            child: Row(
                                              children: [
                                                if (ep.runtimeMin > 0)
                                                  Text(
                                                    '${ep.runtimeMin} min',
                                                    style: const TextStyle(
                                                      color: Color(0xFF8E8E93),
                                                      fontSize: 12,
                                                      decoration:
                                                          TextDecoration.none,
                                                    ),
                                                  ),
                                                const Spacer(),
                                                if (showEpCsfdControls)
                                                  GestureDetector(
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onTap: () {
                                                      if (epLocked) {
                                                        AppHaptics.light();
                                                        NetflixTheme
                                                            .showIosToast(
                                                          context,
                                                          'Hodnocení tohoto dílu je na ČSFD zamčeno.',
                                                        );
                                                        return;
                                                      }
                                                      _toggleEpisodeRatingBar(
                                                        appState,
                                                        item,
                                                        ep,
                                                      );
                                                    },
                                                    child: Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 3,
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Icon(
                                                            epLocked
                                                                ? CupertinoIcons
                                                                    .lock
                                                                : _starIconForRating100(
                                                                    epRating100,
                                                                  ),
                                                            size: epRating100 ==
                                                                    null
                                                                ? 15
                                                                : 14,
                                                            color: epRating100 ==
                                                                    null
                                                                ? Colors.white38
                                                                : Colors.white,
                                                          ),
                                                          if (epRatingLabel !=
                                                              null) ...[
                                                            const SizedBox(
                                                              width: 4,
                                                            ),
                                                            Text(
                                                              epRatingLabel,
                                                              style:
                                                                  const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 12,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                decoration:
                                                                    TextDecoration
                                                                        .none,
                                                              ),
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        if (ep.overview.isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 3),
                                            child: Text(
                                              ep.overview,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFF8E8E93),
                                                fontSize: 12.5,
                                                height: 1.35,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: !isPickerOpen
                                    ? SizedBox.shrink(
                                        key: ValueKey('ep_bar_closed_$epKey'),
                                      )
                                    : Padding(
                                        key: ValueKey('ep_bar_open_$epKey'),
                                        padding: const EdgeInsets.only(top: 8),
                                        child: _CsfdStarPickerBar(
                                          currentRating100: epRating100,
                                          busy: isPickerBusy,
                                          headerLabel:
                                              'S${ep.season}E${ep.episode} · ${ep.name}',
                                          onSelect: (r100) =>
                                              _submitEpisodeRating(
                                            appState,
                                            item,
                                            ep,
                                            r100,
                                          ),
                                          onClose: () {
                                            AppHaptics.light();
                                            setState(
                                              () => _openEpisodeKey = null,
                                            );
                                          },
                                        ),
                                      ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimilarSliverGrid(bool isLandscape, double bottomPad) {
    final similar = (_detail?.similar ?? const <MediaItem>[]).take(9).toList();
    if (similar.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        18,
        8,
        18,
        bottomPad > 0 ? bottomPad + 16 : 24,
      ),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: isLandscape ? 5 : 3,
          childAspectRatio: 2.0 / 3.0,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, idx) {
            final sim = similar[idx];
            final simTag = 'detail_sim_${widget.tmdbId}_${idx}_${sim.uniqueKey}';
            return MediaCard(
              item: sim,
              portrait: true,
              heroTag: simTag,
              memCacheWidth: 360,
              onTap: () => showTitleDetailModal(
                context,
                sim.mediaType,
                sim.id,
                fallback: sim,
                heroTag: simTag,
              ),
            );
          },
          childCount: similar.length,
        ),
      ),
    );
  }

  Widget _buildTvTabPill(int idx, String label) {
    final active = _tvTab == idx;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.selection();
          setState(() => _tvTab = idx);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? _bgBlack : Colors.white,
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = _detail?.item ?? widget.fallback;
    final bgUrl = item?.bestBackdrop ?? '';
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final topPad = mq.padding.top;
    final bottomPad = mq.padding.bottom;
    final double backdropHeight = topPad + (isLandscape ? 240.0 : 290.0);
    final double contentTop = backdropHeight - 64.0;
    final vod = item?.vodInfo;
    final showVodLabel = item != null && _shouldShowVodLabel(item, vod);
    final isTv = (item?.mediaType ?? widget.mediaType) == 'tv';
    final hasTrailer = (_detail?.trailerKey ?? '').isNotEmpty;
    final allPeople = _detail != null
        ? [..._detail!.crew, ..._detail!.cast]
        : const <PersonCredit>[];
    final resumable = item != null ? _findResumableEntry(appState, item) : null;
    final inWatchlist =
        item != null && appState.isInWatchlist(item.mediaType, item.id);
    final showSimilarSliver =
        _detail != null && _detail!.similar.isNotEmpty && (!isTv || _tvTab == 2);

    final showTmdb = appState.storage.loadShowTmdbRating();
    final showCsfd = appState.storage.loadShowCsfdRating();
    final csfdStarEnabled = appState.storage.loadCsfdStarRatingEnabled();
    final csfdLogged = CsfdService.instance.isLoggedIn(appState.storage);
    final csfdPct = _csfdInfo?.ratingPct;
    final csfdRatingLocked = _csfdInfo?.isRatingLocked ?? false;

    final showCsfdRateTile = csfdStarEnabled &&
        csfdLogged &&
        _csfdInfo != null &&
        _csfdInfo!.csfdUrl.isNotEmpty &&
        item != null;
    final int? userRating100 =
        csfdRatingLocked ? null : _csfdInfo?.effectiveRating100;
    final String rateTileLabel = csfdRatingLocked
        ? 'Zamčeno'
        : (CsfdTitleInfo.formatRating100(userRating100) ?? 'Hodnocení');

    String playLabel = 'Přehrát';
    double resumeRatio = 0.0;
    if (resumable != null) {
      final remMin = resumable.resumeDurationSec > 0
          ? ((resumable.resumeDurationSec - resumable.resumePositionSec) / 60)
              .round()
          : 0;
      resumeRatio = resumable.resumeDurationSec > 0
          ? (resumable.resumePositionSec / resumable.resumeDurationSec)
              .clamp(0.03, 1.0)
          : 0.0;
      if (isTv && resumable.season != null && resumable.episode != null) {
        final epCode = 'S${resumable.season} E${resumable.episode}';
        playLabel = remMin > 0
            ? 'Pokračovat ($epCode • zbývá $remMin min)'
            : 'Pokračovat ($epCode)';
      } else {
        playLabel =
            remMin > 0 ? 'Pokračovat • zbývá $remMin min' : 'Pokračovat';
      }
    }

    final Widget headerImg = bgUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: bgUrl,
            fit: BoxFit.cover,
            alignment: const Alignment(0.0, -0.35),
            memCacheWidth: 900,
            maxWidthDiskCache: 900,
            filterQuality: FilterQuality.low,
            fadeInDuration: const Duration(milliseconds: 140),
            errorWidget: (_, __, ___) => Image.asset(
              'assets/fanart.jpg',
              fit: BoxFit.cover,
              alignment: const Alignment(0.0, -0.35),
              cacheWidth: 900,
              filterQuality: FilterQuality.low,
            ),
          )
        : Image.asset(
            'assets/fanart.jpg',
            fit: BoxFit.cover,
            alignment: const Alignment(0.0, -0.35),
            cacheWidth: 900,
            filterQuality: FilterQuality.low,
          );

    return CupertinoPageScaffold(
      backgroundColor: _bgBlack,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_loading && item == null)
            const Center(child: CupertinoActivityIndicator(radius: 15))
          else if (_error != null && item == null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            )
          else if (item != null)
            CustomScrollView(
              controller: _scrollController,
              cacheExtent: 400,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                CupertinoSliverRefreshControl(
                  onRefresh: _onPullToRefresh,
                  builder: (
                    context,
                    refreshState,
                    pulledExtent,
                    refreshTriggerPullDistance,
                    refreshIndicatorExtent,
                  ) {
                    return Padding(
                      padding: EdgeInsets.only(top: topPad + 8),
                      child: CupertinoSliverRefreshControl
                          .buildRefreshIndicator(
                        context,
                        refreshState,
                        pulledExtent,
                        refreshTriggerPullDistance,
                        refreshIndicatorExtent,
                      ),
                    );
                  },
                ),
                SliverToBoxAdapter(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: backdropHeight,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            headerImg,
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: [0.0, 0.16, 0.50, 0.74, 0.91, 1.0],
                                  colors: [
                                    Color(0x28000000),
                                    Color(0x00000000),
                                    Color(0x00000000),
                                    Color(0x750A0A0C),
                                    Color(0xE80A0A0C),
                                    _bgBlack,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(18, contentTop, 18, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            IgnorePointer(
                              child: _buildLogoOrTitle(item),
                            ),
                            const SizedBox(height: 10),
                            Center(
                              child: AnimatedSize(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    if (showTmdb && item.rating > 0)
                                      Text(
                                        'TMDB ${(item.rating * 10).round()} %',
                                        style: const TextStyle(
                                          color: Color(0xFF30D158),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    if (showCsfd)
                                      AnimatedSwitcher(
                                        duration:
                                            const Duration(milliseconds: 240),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        transitionBuilder: (child, anim) =>
                                            FadeTransition(
                                          opacity: anim,
                                          child: ScaleTransition(
                                            scale: Tween<double>(
                                              begin: 0.88,
                                              end: 1.0,
                                            ).animate(anim),
                                            child: child,
                                          ),
                                        ),
                                        child: csfdPct == null
                                            ? const SizedBox.shrink(
                                                key: ValueKey('csfd_pct_empty'),
                                              )
                                            : Container(
                                                key: ValueKey(
                                                  'csfd_pct_$csfdPct',
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      _csfdBadgeColor(csfdPct),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  'ČSFD $csfdPct %',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 11.5,
                                                    decoration:
                                                        TextDecoration.none,
                                                  ),
                                                ),
                                              ),
                                      ),
                                    if (item.year.isNotEmpty)
                                      Text(
                                        item.year,
                                        style: const TextStyle(
                                          color: Color(0xFFB5B5BD),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    if (item.duration > 0)
                                      Text(
                                        '${(item.duration / 60).round()} min',
                                        style: const TextStyle(
                                          color: Color(0xFFB5B5BD),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    if (showVodLabel && vod != null)
                                      Text(
                                        vod.vodLabel,
                                        style: TextStyle(
                                          color: vod.isOnVod
                                              ? const Color(0xFFB5B5BD)
                                              : const Color(0xFFFFD60A),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Bílá pilulka ▶ Přehrát / ▶ Pokračovat
                            LiquidGlassPressable(
                              pressedScale: 0.96,
                              onTap: () => _openPrimaryPlay(item, resumable),
                              haptic: false,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: Container(
                                  width: double.infinity,
                                  height: 48,
                                  color: Colors.white,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Center(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                CupertinoIcons.play_fill,
                                                color: _bgBlack,
                                                size: 17,
                                              ),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  playLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: _bgBlack,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 15,
                                                    letterSpacing: -0.2,
                                                    decoration:
                                                        TextDecoration.none,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (resumable != null && resumeRatio > 0)
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          height: 3.5,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: FractionallySizedBox(
                                              widthFactor: resumeRatio,
                                              child: const ColoredBox(
                                                color: _bgBlack,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),

                            // 3 dlaždice (nebo 4 se zarovnanými ikonami i popisky „Hodnocení“ / „Zamčeno“)
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: Row(
                                children: [
                                  _buildActionTile(
                                    icon: inWatchlist
                                        ? CupertinoIcons.checkmark_alt
                                        : CupertinoIcons.plus,
                                    label: inWatchlist
                                        ? 'V seznamu'
                                        : 'Můj seznam',
                                    active: inWatchlist,
                                    animateToggle: true,
                                    onTap: () {
                                      AppHaptics.light();
                                      appState.toggleWatchlist(item);
                                    },
                                  ),
                                  if (showCsfdRateTile) ...[
                                    const SizedBox(width: 8),
                                    _buildActionTile(
                                      icon: csfdRatingLocked
                                          ? CupertinoIcons.lock
                                          : _starIconForRating100(
                                              userRating100,
                                            ),
                                      label: rateTileLabel,
                                      active: !csfdRatingLocked &&
                                          (_ratingBarOpen ||
                                              userRating100 != null),
                                      disabled: csfdRatingLocked,
                                      animateToggle: true,
                                      onTap: () {
                                        AppHaptics.light();
                                        if (csfdRatingLocked) {
                                          NetflixTheme.showIosToast(
                                            context,
                                            'Hodnocení tohoto titulu je na ČSFD zamčeno.',
                                          );
                                          return;
                                        }
                                        setState(
                                          () =>
                                              _ratingBarOpen = !_ratingBarOpen,
                                        );
                                      },
                                    ),
                                  ],
                                  SizedBox(width: showCsfdRateTile ? 8 : 10),
                                  _buildActionTile(
                                    icon: CupertinoIcons.film,
                                    label: 'Trailer',
                                    disabled: !hasTrailer,
                                    onTap: () {
                                      AppHaptics.light();
                                      if (hasTrailer) {
                                        showTrailerPlayerModal(
                                          context,
                                          trailerKey: _detail!.trailerKey,
                                          title: item.title,
                                        );
                                      } else {
                                        NetflixTheme.showIosToast(
                                          context,
                                          'Trailer není k dispozici.',
                                        );
                                      }
                                    },
                                  ),
                                  SizedBox(width: showCsfdRateTile ? 8 : 10),
                                  _buildActionTile(
                                    icon: CupertinoIcons.layers,
                                    label: 'Zdroje',
                                    onTap: () => _openSourcesPicker(item),
                                  ),
                                ],
                              ),
                            ),

                            if (showCsfdRateTile && !csfdRatingLocked)
                              AnimatedSize(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.topCenter,
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 250),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, anim) =>
                                      FadeTransition(
                                    opacity: anim,
                                    child: ScaleTransition(
                                      scale: Tween<double>(
                                        begin: 0.92,
                                        end: 1.0,
                                      ).animate(anim),
                                      child: child,
                                    ),
                                  ),
                                  child: !_ratingBarOpen
                                      ? const SizedBox.shrink(
                                          key: ValueKey('csfd_bar_closed'),
                                        )
                                      : Padding(
                                          key: const ValueKey('csfd_bar_open'),
                                          padding:
                                              const EdgeInsets.only(top: 10),
                                          child: _CsfdStarPickerBar(
                                            currentRating100: userRating100,
                                            busy: _ratingBusy,
                                            onSelect: (r100) =>
                                                _submitCsfdRating(
                                              appState,
                                              item,
                                              r100,
                                            ),
                                            onClose: () {
                                              AppHaptics.light();
                                              setState(
                                                () => _ratingBarOpen = false,
                                              );
                                            },
                                          ),
                                        ),
                                ),
                              ),

                            const SizedBox(height: 10),

                            _buildSynopsisCard(item),

                            if (isTv) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: _cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  children: [
                                    _buildTvTabPill(0, 'Epizody'),
                                    _buildTvTabPill(1, 'Obsazení'),
                                    _buildTvTabPill(2, 'Podobné'),
                                  ],
                                ),
                              ),
                              if (_tvTab != 2) ...[
                                const SizedBox(height: 14),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  child: _tvTab == 0
                                      ? KeyedSubtree(
                                          key: const ValueKey('tv_tab_eps'),
                                          child: _buildEpisodesSection(
                                            appState,
                                            item,
                                            showEpCsfdControls:
                                                showCsfdRateTile,
                                          ),
                                        )
                                      : KeyedSubtree(
                                          key: const ValueKey('tv_tab_cast'),
                                          child: _buildCastRow(allPeople),
                                        ),
                                ),
                              ],
                            ] else ...[
                              if (allPeople.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                const Text(
                                  'Obsazení a tvůrci',
                                  style: TextStyle(
                                    fontFamily: NetflixTheme.displayFont,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                    color: Colors.white,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildCastRow(allPeople),
                              ],
                              if (_detail != null &&
                                  _detail!.similar.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                const Text(
                                  'Podobné tituly',
                                  style: TextStyle(
                                    fontFamily: NetflixTheme.displayFont,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                    color: Colors.white,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                if (showSimilarSliver)
                  _buildSimilarSliverGrid(isLandscape, bottomPad)
                else
                  SliverToBoxAdapter(
                    child: SizedBox(height: bottomPad > 0 ? bottomPad + 16 : 24),
                  ),
              ],
            ),

          // Dynamická ochrana stavového řádku iPhonu (hodiny / 5G / baterie)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: ValueListenableBuilder<double>(
                  valueListenable: _topBarFadeNotifier,
                  builder: (_, t, __) {
                    final topSolidAlpha = (0.52 + 0.48 * t).clamp(0.52, 1.0);
                    final midAlpha = (0.24 + 0.72 * t).clamp(0.24, 0.96);
                    final fadeHeight = topPad + 30.0 + (22.0 * t);
                    return Container(
                      height: fadeHeight,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            _bgBlack.withValues(alpha: topSolidAlpha),
                            _bgBlack.withValues(alpha: midAlpha),
                            _bgBlack.withValues(alpha: 0.0),
                          ],
                          stops: [
                            0.0,
                            (0.45 + 0.25 * t).clamp(0.45, 0.70),
                            1.0,
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          Positioned(
            top: topPad + 8,
            left: 14,
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 38,
              iconSize: 18,
              shareBackdrop: true,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            top: topPad + 8,
            right: 14,
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.xmark,
              size: 38,
              iconSize: 16,
              shareBackdrop: true,
              onTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kompaktní výběr hodnocení ČSFD s plnou podporou půlhvězdiček (`0,5` až `5,0` + `Odpad!`)
/// klepnutím na levou/pravou polovinu hvězdy i plynulým tažením prstem.
class _CsfdStarPickerBar extends StatefulWidget {
  final int? currentRating100;
  final bool busy;
  final String? headerLabel;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;

  const _CsfdStarPickerBar({
    required this.currentRating100,
    required this.busy,
    this.headerLabel,
    required this.onSelect,
    required this.onClose,
  });

  @override
  State<_CsfdStarPickerBar> createState() => _CsfdStarPickerBarState();
}

class _CsfdStarPickerBarState extends State<_CsfdStarPickerBar> {
  static const Color _bgBlack = Color(0xFF0A0A0C);
  static const Color _tileBg = Color(0xCC1E1E24);
  static const double _starCellWidth = 34.0;

  int? _dragPreviewRating100;

  int _rating100FromDragDx(double dx, double totalWidth) {
    if (totalWidth <= 0) return 10;
    final ratio = (dx / totalWidth).clamp(0.0, 0.9999);
    final step = (ratio * 10).floor() + 1;
    return (step * 10).clamp(10, 100);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.currentRating100;
    final shown = _dragPreviewRating100 ?? current;
    final previewText = _dragPreviewRating100 != null
        ? CsfdTitleInfo.formatRating100(_dragPreviewRating100)
        : null;
    final showTopLine =
        previewText != null || (widget.headerLabel?.isNotEmpty ?? false);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: _tileBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 0.6,
        ),
      ),
      child: widget.busy
          ? const SizedBox(
              height: 36,
              child: Center(
                child: CupertinoActivityIndicator(radius: 11),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showTopLine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        if (widget.headerLabel?.isNotEmpty ?? false)
                          Expanded(
                            child: Text(
                              widget.headerLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFB5B5BD),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (previewText != null)
                          Text(
                            '$previewText ★',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              decoration: TextDecoration.none,
                            ),
                          ),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() => _dragPreviewRating100 = null);
                        widget.onSelect(current == 0 ? -1 : 0);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: shown == 0
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Odpad!',
                          style: TextStyle(
                            color: shown == 0 ? _bgBlack : Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: _starCellWidth * 5,
                      height: 36,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (d) {
                          final next = _rating100FromDragDx(
                            d.localPosition.dx,
                            _starCellWidth * 5,
                          );
                          HapticFeedback.selectionClick();
                          setState(() => _dragPreviewRating100 = next);
                        },
                        onHorizontalDragUpdate: (d) {
                          final next = _rating100FromDragDx(
                            d.localPosition.dx,
                            _starCellWidth * 5,
                          );
                          if (next != _dragPreviewRating100) {
                            HapticFeedback.selectionClick();
                            setState(() => _dragPreviewRating100 = next);
                          }
                        },
                        onHorizontalDragEnd: (_) {
                          final chosen = _dragPreviewRating100;
                          setState(() => _dragPreviewRating100 = null);
                          if (chosen != null) {
                            widget.onSelect(chosen);
                          }
                        },
                        onHorizontalDragCancel: () {
                          if (_dragPreviewRating100 != null) {
                            setState(() => _dragPreviewRating100 = null);
                          }
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(5, (idx) {
                            final fullVal = (idx + 1) * 20;
                            final halfVal = fullVal - 10;
                            final isFull = shown != null && shown >= fullVal;
                            final isHalf =
                                !isFull && shown != null && shown >= halfVal;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (details) {
                                final isLeftHalf = details.localPosition.dx <
                                    (_starCellWidth / 2);
                                final chosen100 =
                                    isLeftHalf ? halfVal : fullVal;
                                setState(() => _dragPreviewRating100 = null);
                                widget.onSelect(
                                  current == chosen100 ? -1 : chosen100,
                                );
                              },
                              child: SizedBox(
                                width: _starCellWidth,
                                height: 36,
                                child: Center(
                                  child: AnimatedScale(
                                    scale: isFull
                                        ? 1.12
                                        : (isHalf ? 1.07 : 1.0),
                                    duration:
                                        const Duration(milliseconds: 140),
                                    curve: Curves.easeOutBack,
                                    child: Icon(
                                      isFull
                                          ? CupertinoIcons.star_fill
                                          : (isHalf
                                              ? CupertinoIcons
                                                  .star_lefthalf_fill
                                              : CupertinoIcons.star),
                                      color: (isFull || isHalf)
                                          ? Colors.white
                                          : Colors.white60,
                                      size: 24,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (current != null) ...[
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              setState(() => _dragPreviewRating100 = null);
                              widget.onSelect(-1);
                            },
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: const BoxDecoration(
                                color: Color(0x33FF453A),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                CupertinoIcons.trash,
                                color: Color(0xFFFF6961),
                                size: 13.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() => _dragPreviewRating100 = null);
                            widget.onClose();
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.xmark,
                              color: Colors.white70,
                              size: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}