import 'package:cached_network_image/cached_network_image.dart';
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
      transitionDuration: const Duration(milliseconds: 320),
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
          curve: Curves.fastOutSlowIn,
          reverseCurve: Curves.easeInQuad,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.10),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              child: child,
            ),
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
              color: Colors.transparent,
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

  void _playMain() {
    final item = _detail?.item ?? widget.fallback;
    if (item == null) return;
    if (item.mediaType == 'tv') {
      if (_episodes.isNotEmpty) {
        _playEpisode(_episodes.first);
      } else {
        showStreamPickerSheet(
          context,
          PlayContext.fromMediaItem(item, season: 1, episode: 1),
        );
      }
    } else {
      showStreamPickerSheet(context, PlayContext.fromMediaItem(item));
    }
  }

  void _playEpisode(TvEpisode ep) {
    final item = _detail?.item ?? widget.fallback;
    if (item == null) return;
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

    Widget headerImg = bgUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: bgUrl,
            fit: BoxFit.cover,
            memCacheWidth: 960,
            fadeInDuration: const Duration(milliseconds: 250),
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
                height: isLandscape ? 200 : 255,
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
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded,
                        color: Colors.white, size: 19),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_loading && item == null)
          const SliverFillRemaining(
            child: Center(
                child:
                    CircularProgressIndicator(color: NetflixTheme.netflixRed)),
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
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Skrytí duplicitního textového názvu, pokud existuje a načte se clearlogo
                  if (item.clearlogo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 240, maxHeight: 62),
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

                  const SizedBox(height: 4),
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
                                NetflixTheme.matchGreen.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${(item.rating * 10).round()} % shoda',
                            style: const TextStyle(
                              color: NetflixTheme.matchGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      if (item.year.isNotEmpty)
                        Text(item.year,
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 13)),
                      if (item.duration > 0)
                        Text('${(item.duration / 60).round()} min',
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 13)),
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
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        _playMain();
                      },
                      icon: const Icon(Icons.play_arrow_rounded,
                          color: Colors.black, size: 26),
                      label: Text(
                        item.mediaType == 'tv'
                            ? 'Přehrát S${_selectedSeason.toString().padLeft(2, '0')}E01'
                            : 'Přehrát',
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _actionIconBtn(
                        icon: appState.isInWatchlist(item.mediaType, item.id)
                            ? Icons.check_rounded
                            : Icons.add_rounded,
                        label: 'Můj seznam',
                        onTap: () {
                          HapticFeedback.lightImpact();
                          appState.toggleWatchlist(item);
                        },
                      ),
                      _actionIconBtn(
                        icon: appState.isInFavorites(item.mediaType, item.id)
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        label: 'Oblíbené',
                        onTap: () {
                          HapticFeedback.lightImpact();
                          appState.toggleFavorite(item);
                        },
                      ),
                      if ((_detail?.trailerKey ?? '').isNotEmpty)
                        _actionIconBtn(
                          icon: Icons.ondemand_video_rounded,
                          label: 'Trailer',
                          onTap: () => launchUrl(
                            Uri.parse(
                                'https://www.youtube.com/watch?v=${_detail!.trailerKey}'),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  if (item.overview.isNotEmpty)
                    Text(
                      item.overview,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  if (item.genres.isNotEmpty) ...[
                    const SizedBox(height: 10),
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
                    const SizedBox(height: 24),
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
                    const SizedBox(height: 14),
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
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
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
                                                  )
                                                else
                                                  Image.asset(
                                                      'assets/fanart.jpg',
                                                      fit: BoxFit.cover),
                                                Center(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(6),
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
                                                      Icons.play_arrow_rounded,
                                                      color: Colors.white,
                                                      size: 19,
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
                                                        fontSize: 13.5,
                                                      ),
                                                    ),
                                                  ),
                                                  if (watched)
                                                    const Padding(
                                                      padding: EdgeInsets.only(
                                                          left: 6),
                                                      child: Icon(
                                                        Icons
                                                            .check_circle_rounded,
                                                        size: 16,
                                                        color: NetflixTheme
                                                            .matchGreen,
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
                                                    fontSize: 11.5,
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
                                                      fontSize: 12,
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
                    const SizedBox(height: 22),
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
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).push(
                                MaterialPageRoute(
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
                                  Container(
                                    width: 76,
                                    height: 76,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white12, width: 1),
                                    ),
                                    child: ClipOval(
                                      child: person.profile.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: person.profile,
                                              memCacheWidth: 220,
                                              fit: BoxFit.cover,
                                              fadeInDuration: const Duration(
                                                  milliseconds: 200),
                                            )
                                          : Container(
                                              color: NetflixTheme.bgElevated,
                                              child: const Icon(Icons.person,
                                                  size: 32),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    person.name,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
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
                                      fontSize: 10.5,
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
                    const SizedBox(height: 22),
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
                        childAspectRatio: 0.66,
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

  Widget _actionIconBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 23),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: NetflixTheme.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}