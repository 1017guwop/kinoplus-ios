import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../screens/person_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';
import 'media_card.dart';
import 'stream_sheet.dart';
import 'trailer_player_sheet.dart';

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
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => _TitleDetailModalRoute(
        mediaType: mediaType,
        tmdbId: tmdbId,
        fallback: fallback,
        heroTag: heroTag,
      ),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.12),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _TitleDetailModalRoute extends StatefulWidget {
  final String mediaType;
  final int tmdbId;
  final MediaItem? fallback;
  final String? heroTag;

  const _TitleDetailModalRoute({
    required this.mediaType,
    required this.tmdbId,
    this.fallback,
    this.heroTag,
  });

  @override
  State<_TitleDetailModalRoute> createState() => _TitleDetailModalRouteState();
}

class _TitleDetailModalRouteState extends State<_TitleDetailModalRoute> {
  double _dragOffsetY = 0.0;
  bool _isDragging = false;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (details.primaryDelta != null && details.primaryDelta! > 0) {
      setState(() {
        _isDragging = true;
        _dragOffsetY = (_dragOffsetY + details.primaryDelta!).clamp(0.0, 400.0);
      });
    } else if (details.primaryDelta != null && details.primaryDelta! < 0 && _dragOffsetY > 0) {
      setState(() {
        _dragOffsetY = (_dragOffsetY + details.primaryDelta!).clamp(0.0, 400.0);
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_dragOffsetY > 120.0 || (details.primaryVelocity != null && details.primaryVelocity! > 600.0)) {
      HapticFeedback.lightImpact();
      Navigator.of(context).pop();
    } else {
      setState(() {
        _dragOffsetY = 0.0;
        _isDragging = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final topOffset = _dragOffsetY;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          onTap: () {},
          child: AnimatedContainer(
            duration: _isDragging ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0.0, topOffset, 0.0),
            width: isLandscape ? 740 : double.infinity,
            height: mq.size.height * (isLandscape ? 0.94 : 0.92),
            decoration: const BoxDecoration(
              color: NetflixTheme.bgDeep,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification is OverscrollNotification && notification.overscroll < 0) {
                    setState(() {
                      _isDragging = true;
                      _dragOffsetY = (_dragOffsetY - notification.overscroll * 0.6).clamp(0.0, 400.0);
                    });
                  } else if (notification is ScrollEndNotification && _dragOffsetY > 0) {
                    if (_dragOffsetY > 110.0) {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                    } else {
                      setState(() {
                        _dragOffsetY = 0.0;
                        _isDragging = false;
                      });
                    }
                  }
                  return false;
                },
                child: _TitleDetailSheetBody(
                  mediaType: widget.mediaType,
                  tmdbId: widget.tmdbId,
                  fallback: widget.fallback,
                  heroTag: widget.heroTag,
                  onHeaderDragUpdate: _onVerticalDragUpdate,
                  onHeaderDragEnd: _onVerticalDragEnd,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleDetailSheetBody extends StatefulWidget {
  final String mediaType;
  final int tmdbId;
  final MediaItem? fallback;
  final String? heroTag;
  final GestureDragUpdateCallback onHeaderDragUpdate;
  final GestureDragEndCallback onHeaderDragEnd;

  const _TitleDetailSheetBody({
    required this.mediaType,
    required this.tmdbId,
    this.fallback,
    this.heroTag,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
  });

  @override
  State<_TitleDetailSheetBody> createState() => _TitleDetailSheetBodyState();
}

class _TitleDetailSheetBodyState extends State<_TitleDetailSheetBody> {
  MediaDetail? _detail;
  bool _loading = true;
  String? _error;

  int _selectedSeason = 1;
  List<TvEpisode> _episodes = [];
  bool _loadingEpisodes = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
  }

  Future<void> _loadDetail() async {
    final appState = AppStateScope.of(context);
    try {
      final det = await appState.tmdb.getFullMediaDetail(
        appState.settings,
        widget.mediaType,
        widget.tmdbId,
      );
      if (!mounted) return;
      setState(() {
        _detail = det;
        _loading = false;
        if (det.seasons.isNotEmpty) {
          _selectedSeason = det.seasons.first.seasonNumber;
        }
      });
      if (widget.mediaType == 'tv' && det.seasons.isNotEmpty) {
        await _loadEpisodes(_selectedSeason);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _loadEpisodes(int seasonNum) async {
    final appState = AppStateScope.of(context);
    setState(() {
      _selectedSeason = seasonNum;
      _loadingEpisodes = true;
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
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingEpisodes = false);
    }
  }

  void _openStreamsMain() {
    final item = _detail?.item ?? widget.fallback;
    if (item == null) return;
    HapticFeedback.lightImpact();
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
    HapticFeedback.lightImpact();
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

  Widget _buildFallbackTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: Colors.white,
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
    final vod = item?.vodInfo;
    final canGoBack = Navigator.of(context).canPop();

    Widget headerImg = bgUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: bgUrl,
            fit: BoxFit.cover,
            memCacheWidth: 960,
            fadeInDuration: const Duration(milliseconds: 220),
            errorWidget: (_, __, ___) =>
                Image.asset('assets/fanart.jpg', fit: BoxFit.cover),
          )
        : Image.asset('assets/fanart.jpg', fit: BoxFit.cover);

    if (widget.heroTag != null) {
      headerImg = Hero(
        tag: widget.heroTag!,
        child: headerImg,
      );
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: widget.onHeaderDragUpdate,
            onVerticalDragEnd: widget.onHeaderDragEnd,
            child: Stack(
              children: [
                SizedBox(
                  height: isLandscape ? 195 : 240,
                  width: double.infinity,
                  child: ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Colors.white, Colors.transparent],
                      stops: [0.0, 0.45, 1.0],
                    ).createShader(rect),
                    blendMode: BlendMode.dstIn,
                    child: headerImg,
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.38),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
                if (canGoBack)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: LiquidGlassLensButton(
                      icon: CupertinoIcons.chevron_back,
                      label: 'Zpět',
                      iconSize: 16,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: LiquidGlassLensButton(
                    icon: CupertinoIcons.xmark,
                    size: 34,
                    iconSize: 15,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_loading && item == null)
          const SliverFillRemaining(
            child: Center(child: CupertinoActivityIndicator(radius: 15)),
          )
        else if (_error != null && item == null)
          SliverFillRemaining(
            child: Center(
              child: Text(_error!,
                  style: const TextStyle(color: NetflixTheme.textSecondary)),
            ),
          )
        else if (item != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                0,
                18,
                (mq.padding.bottom > 0.0 ? mq.padding.bottom : 18.0) + 24.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.clearlogo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 240, maxHeight: 60),
                        child: CachedNetworkImage(
                          imageUrl: item.clearlogo,
                          fit: BoxFit.contain,
                          alignment: Alignment.centerLeft,
                          memCacheWidth: 480,
                          fadeInDuration: const Duration(milliseconds: 220),
                          errorWidget: (_, __, ___) =>
                              _buildFallbackTitle(item.title),
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _buildFallbackTitle(item.title),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.rating > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color:
                                NetflixTheme.iosGreen.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${(item.rating * 10).round()} % shoda',
                            style: const TextStyle(
                              color: NetflixTheme.iosGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      if (item.year.isNotEmpty)
                        Text(item.year,
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600)),
                      if (item.duration > 0)
                        Text('${(item.duration / 60).round()} min',
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600)),
                      if (vod != null && vod.vodLabel.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: vod.isOnVod
                                ? NetflixTheme.badgeBackground('VOD')
                                : NetflixTheme.iosAmber.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            vod.vodLabel,
                            style: TextStyle(
                              color: vod.isOnVod
                                  ? NetflixTheme.badgeTextColor('VOD')
                                  : NetflixTheme.iosAmber,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ...item.langTags.map((tag) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: NetflixTheme.badgeBackground(tag),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                color: NetflixTheme.badgeTextColor(tag),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LiquidGlassPressable(
                    pressedScale: 0.96,
                    onTap: _openStreamsMain,
                    haptic: false,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 12.5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(CupertinoIcons.play_fill,
                              color: Colors.black, size: 19),
                          const SizedBox(width: 7),
                          Text(
                            item.mediaType == 'tv'
                                ? 'Přehrát S${_selectedSeason.toString().padLeft(2, '0')}E01'
                                : 'Přehrát',
                            style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: LiquidGlassPressable(
                          pressedScale: 0.95,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            appState.toggleWatchlist(item);
                          },
                          haptic: false,
                          child: LiquidGlassContainer(
                            borderRadius: 11,
                            blurSigma: 20,
                            activeHighlight: appState.isInWatchlist(item.mediaType, item.id),
                            tintColor: appState.isInWatchlist(item.mediaType, item.id)
                                ? Colors.white.withValues(alpha: 0.20)
                                : const Color(0x5616161C),
                            shadows: const [],
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  appState.isInWatchlist(item.mediaType, item.id)
                                      ? CupertinoIcons.checkmark_alt
                                      : CupertinoIcons.plus,
                                  color: Colors.white,
                                  size: 17,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  appState.isInWatchlist(item.mediaType, item.id)
                                      ? 'V seznamu'
                                      : 'Můj seznam',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if ((_detail?.trailerKey ?? '').isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: LiquidGlassPressable(
                            pressedScale: 0.95,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              showTrailerPlayerModal(
                                context,
                                trailerKey: _detail!.trailerKey,
                                title: item.title,
                              );
                            },
                            haptic: false,
                            child: const LiquidGlassContainer(
                              borderRadius: 11,
                              blurSigma: 20,
                              tintColor: Color(0x5616161C),
                              shadows: [],
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(CupertinoIcons.film,
                                      color: Colors.white, size: 17),
                                  SizedBox(width: 5),
                                  Text(
                                    'Trailer',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: LiquidGlassPressable(
                          pressedScale: 0.95,
                          onTap: _openStreamsMain,
                          haptic: false,
                          child: const LiquidGlassContainer(
                            borderRadius: 11,
                            blurSigma: 20,
                            tintColor: Color(0x5616161C),
                            shadows: [],
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(CupertinoIcons.layers,
                                    color: Colors.white, size: 17),
                                SizedBox(width: 5),
                                Text(
                                  'Zdroje',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (item.overview.isNotEmpty)
                    Text(
                      item.overview,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.48,
                      ),
                    ),
                  if (item.genres.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      item.genres.take(4).join(' • '),
                      style: const TextStyle(
                        color: NetflixTheme.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (item.mediaType == 'tv' &&
                      (_detail?.seasons.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Epizody',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _detail!.seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final s = _detail!.seasons[idx];
                          final active = s.seasonNumber == _selectedSeason;
                          return LiquidGlassPill(
                            label: '${s.name} (${s.episodeCount})',
                            active: active,
                            onTap: () => _loadEpisodes(s.seasonNumber),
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
                                final watched = appState.isEpisodeWatched(
                                    item.id, ep.season, ep.episode);
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _playEpisode(ep),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                          child: SizedBox(
                                            width: 136,
                                            height: 76,
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                if (ep.still.isNotEmpty)
                                                  CachedNetworkImage(
                                                    imageUrl: ep.still,
                                                    memCacheWidth: 340,
                                                    fit: BoxFit.cover,
                                                    fadeInDuration:
                                                        const Duration(
                                                            milliseconds: 200),
                                                    errorWidget: (_, __, ___) =>
                                                        Image.asset(
                                                            'assets/fanart.jpg',
                                                            fit: BoxFit.cover),
                                                  )
                                                else
                                                  Image.asset(
                                                      'assets/fanart.jpg',
                                                      fit: BoxFit.cover),
                                                Center(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(7),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withValues(
                                                              alpha: 0.65),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                          color:
                                                              Colors.white70),
                                                    ),
                                                    child: const Icon(
                                                      CupertinoIcons.play_fill,
                                                      color: Colors.white,
                                                      size: 16,
                                                    ),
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
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontSize: 14,
                                                      ),
                                                    ),
                                                  ),
                                                  if (watched)
                                                    const Padding(
                                                      padding: EdgeInsets.only(
                                                          left: 6),
                                                      child: Icon(
                                                        CupertinoIcons
                                                            .checkmark_alt_circle_fill,
                                                        size: 16,
                                                        color: NetflixTheme
                                                            .iosGreen,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              if (ep.runtimeMin > 0)
                                                Text(
                                                  '${ep.runtimeMin} min',
                                                  style: const TextStyle(
                                                    color:
                                                        NetflixTheme.textMuted,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              if (ep.overview.isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 4),
                                                  child: Text(
                                                    ep.overview,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: NetflixTheme
                                                          .textSecondary,
                                                      fontSize: 12.5,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                  ],
                  if (_detail != null &&
                      (_detail!.cast.isNotEmpty ||
                          _detail!.crew.isNotEmpty)) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Obsazení a tvůrci',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 126,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _detail!.crew.length + _detail!.cast.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, idx) {
                          final all = [..._detail!.crew, ..._detail!.cast];
                          final person = all[idx];
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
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
                              width: 82,
                              child: Column(
                                children: [
                                  PersonInitialsAvatar(
                                    name: person.name,
                                    imageUrl: person.profile,
                                    size: 74,
                                    borderWidth: 1.2,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    person.name,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    person.role,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: NetflixTheme.textMuted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  if (_detail != null && _detail!.similar.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Podobné tituly',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: isLandscape ? 5 : 3,
                        childAspectRatio: 2.0 / 3.0,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: _detail!.similar.take(9).length,
                      itemBuilder: (context, idx) {
                        final sim = _detail!.similar[idx];
                        final simTag =
                            'detail_sim_${widget.tmdbId}_${idx}_${sim.uniqueKey}';
                        return MediaCard(
                          item: sim,
                          portrait: true,
                          heroTag: simTag,
                          onTap: () {
                            showTitleDetailModal(
                              context,
                              sim.mediaType,
                              sim.id,
                              fallback: sim,
                              heroTag: simTag,
                            );
                          },
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}