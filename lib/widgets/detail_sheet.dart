import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../screens/person_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'media_card.dart';
import 'stream_sheet.dart';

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
              begin: const Offset(0, 0.14),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _TitleDetailModalRoute extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          onTap: () {},
          child: Container(
            width: isLandscape ? 740 : double.infinity,
            height: mq.size.height * (isLandscape ? 0.94 : 0.92),
            decoration: const BoxDecoration(
              color: NetflixTheme.bgDeep,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: _TitleDetailSheetBody(
                mediaType: mediaType,
                tmdbId: tmdbId,
                fallback: fallback,
                heroTag: heroTag,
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

  const _TitleDetailSheetBody({
    required this.mediaType,
    required this.tmdbId,
    this.fallback,
    this.heroTag,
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
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white38,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 0.6,
                      ),
                    ),
                    child: const Icon(CupertinoIcons.xmark,
                        color: Colors.white, size: 17),
                  ),
                ),
              ),
            ],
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
                (mq.padding.bottom > 0 ? mq.padding.bottom : 18) + 22,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.clearlogo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 240, maxHeight: 58),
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
                  _PrimaryPlayButton(
                    label: item.mediaType == 'tv'
                        ? 'Přehrát S${_selectedSeason.toString().padLeft(2, '0')}E01'
                        : 'Přehrát',
                    onTap: _openStreamsMain,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _IosSecondaryActionBtn(
                          icon: appState.isInWatchlist(item.mediaType, item.id)
                              ? CupertinoIcons.checkmark_alt
                              : CupertinoIcons.plus,
                          label: appState.isInWatchlist(item.mediaType, item.id)
                              ? 'V seznamu'
                              : 'Můj seznam',
                          active:
                              appState.isInWatchlist(item.mediaType, item.id),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            appState.toggleWatchlist(item);
                          },
                        ),
                      ),
                      if ((_detail?.trailerKey ?? '').isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _IosSecondaryActionBtn(
                            icon: CupertinoIcons.film,
                            label: 'Trailer',
                            onTap: () {
                              HapticFeedback.lightImpact();
                              launchUrl(
                                Uri.parse(
                                    'https://www.youtube.com/watch?v=${_detail!.trailerKey}'),
                                mode: LaunchMode.externalApplication,
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: _IosSecondaryActionBtn(
                          icon: CupertinoIcons.layers,
                          label: 'Zdroje',
                          onTap: _openStreamsMain,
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
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _loadEpisodes(s.seasonNumber);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: active
                                    ? Colors.white
                                    : NetflixTheme.bgElevated,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${s.name} (${s.episodeCount})',
                                style: TextStyle(
                                  color: active ? Colors.black : Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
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
                      height: 124,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _detail!.crew.length + _detail!.cast.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, idx) {
                          final all = [..._detail!.crew, ..._detail!.cast];
                          final person = all[idx];
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).push(
                                CupertinoPageRoute<void>(
                                  fullscreenDialog: true,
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
                        childAspectRatio: 2 / 3,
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
                            Navigator.of(context).pop();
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

class _PrimaryPlayButton extends StatefulWidget {
  final String label;
  final VoidCallback onTap;
  const _PrimaryPlayButton({required this.label, required this.onTap});

  @override
  State<_PrimaryPlayButton> createState() => _PrimaryPlayButtonState();
}

class _PrimaryPlayButtonState extends State<_PrimaryPlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12.5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(CupertinoIcons.play_fill,
                  color: Colors.black, size: 19),
              const SizedBox(width: 7),
              Text(
                widget.label,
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
    );
  }
}

class _IosSecondaryActionBtn extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _IosSecondaryActionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  State<_IosSecondaryActionBtn> createState() => _IosSecondaryActionBtnState();
}

class _IosSecondaryActionBtnState extends State<_IosSecondaryActionBtn> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9.5, horizontal: 10),
          decoration: BoxDecoration(
            color: widget.active
                ? Colors.white.withValues(alpha: 0.16)
                : NetflixTheme.bgElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.09),
              width: 0.6,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, color: Colors.white, size: 17),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}