import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../screens/person_screen.dart';
import '../services/app_state.dart';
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

  MediaDetail? _detail;
  bool _loading = true;
  String? _error;

  int _selectedSeason = 1;
  List<TvEpisode> _episodes = [];
  bool _loadingEpisodes = false;
  int _tvTab = 0; // 0 = Epizody, 1 = Obsazení, 2 = Podobné
  bool _overviewExpanded = false;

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

  Widget _buildFallbackTitle(String title) {
    return Text(
      title,
      textAlign: TextAlign.center,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.08,
        color: Colors.white,
        decoration: TextDecoration.none,
        shadows: [
          Shadow(color: Color(0x99000000), blurRadius: 18),
        ],
      ),
    );
  }

  /// Logo bez pevného ořezu (`BoxFit.contain`, výška až `120 px`),
  /// takže se i dvourádková loga (např. ANGER MANAGEMENT) vykreslí celá bez ořezání.
  Widget _buildLogoOrTitle(MediaItem item) {
    if (item.clearlogo.isNotEmpty) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 290, maxHeight: 120),
        child: CachedNetworkImage(
          imageUrl: item.clearlogo,
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          memCacheWidth: 600,
          maxWidthDiskCache: 640,
          filterQuality: FilterQuality.medium,
          fadeInDuration: const Duration(milliseconds: 200),
          errorWidget: (_, __, ___) => _buildFallbackTitle(item.title),
        ),
      );
    }
    return _buildFallbackTitle(item.title);
  }

  Widget _buildActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    bool disabled = false,
  }) {
    return Expanded(
      child: Opacity(
        opacity: disabled ? 0.42 : 1.0,
        child: LiquidGlassPressable(
          pressedScale: 0.95,
          onTap: onTap,
          haptic: false,
          child: Container(
            height: 68,
            decoration: BoxDecoration(
              color: active ? const Color(0xE6282830) : _actionTileBg,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white, size: 21),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                    decoration: TextDecoration.none,
                  ),
                ),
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
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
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
                  fontSize: 14,
                  height: 1.46,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          if (genresText.isNotEmpty || overview.length > 120) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    genresText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                if (overview.length > 120)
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
                          fontSize: 13,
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
        height: 126,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          cacheExtent: 320,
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
                width: 78,
                child: Column(
                  children: [
                    PersonInitialsAvatar(
                      name: person.name,
                      imageUrl: person.profile,
                      size: 74,
                      borderWidth: 0.6,
                    ),
                    const SizedBox(height: 7),
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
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
                          fontSize: 11,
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

  Widget _buildEpisodesSection(AppState appState, MediaItem item) {
    if (_detail?.seasons.isEmpty ?? true) return const SizedBox.shrink();
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              cacheExtent: 280,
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
                        item.id,
                        ep.season,
                        ep.episode,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: GestureDetector(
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
                                          memCacheWidth: 340,
                                          maxWidthDiskCache: 450,
                                          filterQuality: FilterQuality.low,
                                          fit: BoxFit.cover,
                                          fadeInDuration:
                                              const Duration(milliseconds: 180),
                                          errorWidget: (_, __, ___) =>
                                              Image.asset(
                                            'assets/fanart.jpg',
                                            fit: BoxFit.cover,
                                            cacheWidth: 340,
                                            filterQuality: FilterQuality.low,
                                          ),
                                        )
                                      else
                                        Image.asset(
                                          'assets/fanart.jpg',
                                          fit: BoxFit.cover,
                                          cacheWidth: 340,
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
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ),
                                        if (watched)
                                          const Padding(
                                            padding: EdgeInsets.only(left: 6),
                                            child: Icon(
                                              CupertinoIcons
                                                  .checkmark_alt_circle_fill,
                                              size: 16,
                                              color: Color(0xFF30D158),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (ep.runtimeMin > 0)
                                      Text(
                                        '${ep.runtimeMin} min',
                                        style: const TextStyle(
                                          color: Color(0xFF8E8E93),
                                          fontSize: 12,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    if (ep.overview.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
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
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimilarGrid(bool isLandscape) {
    final similar = _detail?.similar ?? const <MediaItem>[];
    if (similar.isEmpty) return const SizedBox.shrink();
    return RepaintBoundary(
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: isLandscape ? 5 : 3,
          childAspectRatio: 2.0 / 3.0,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
        ),
        itemCount: similar.take(9).length,
        itemBuilder: (context, idx) {
          final sim = similar[idx];
          final simTag = 'detail_sim_${widget.tmdbId}_${idx}_${sim.uniqueKey}';
          return MediaCard(
            item: sim,
            portrait: true,
            heroTag: simTag,
            onTap: () => showTitleDetailModal(
              context,
              sim.mediaType,
              sim.id,
              fallback: sim,
              heroTag: simTag,
            ),
          );
        },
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
    final double headerHeight = topPad + (isLandscape ? 230.0 : 335.0);
    final vod = item?.vodInfo;
    final isTv = (item?.mediaType ?? widget.mediaType) == 'tv';
    final hasTrailer = (_detail?.trailerKey ?? '').isNotEmpty;
    final allPeople = _detail != null
        ? [..._detail!.crew, ..._detail!.cast]
        : const <PersonCredit>[];
    final resumable = item != null ? _findResumableEntry(appState, item) : null;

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

    Widget headerImg = bgUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: bgUrl,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            memCacheWidth: 1080,
            maxWidthDiskCache: 1080,
            filterQuality: FilterQuality.low,
            fadeInDuration: const Duration(milliseconds: 200),
            errorWidget: (_, __, ___) => Image.asset(
              'assets/fanart.jpg',
              fit: BoxFit.cover,
              cacheWidth: 1080,
              filterQuality: FilterQuality.low,
            ),
          )
        : Image.asset(
            'assets/fanart.jpg',
            fit: BoxFit.cover,
            cacheWidth: 1080,
            filterQuality: FilterQuality.low,
          );

    if (widget.heroTag != null) {
      headerImg = Hero(
        tag: widget.heroTag!,
        child: headerImg,
      );
    }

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
                  style: const TextStyle(color: Color(0xFF8E8E93)),
                ),
              ),
            )
          else if (item != null)
            CustomScrollView(
              cacheExtent: 500,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                // Stretchy Parallax obrázek s plynulým přechodem do čistě černé (#0A0A0C)
                SliverAppBar(
                  expandedHeight: headerHeight,
                  stretch: true,
                  pinned: false,
                  floating: false,
                  automaticallyImplyLeading: false,
                  toolbarHeight: 0,
                  elevation: 0,
                  backgroundColor: _bgBlack,
                  flexibleSpace: FlexibleSpaceBar(
                    stretchModes: const [StretchMode.zoomBackground],
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        headerImg,
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.0, 0.20, 0.42, 0.62, 0.82, 1.0],
                              colors: [
                                Color(0x6B000000),
                                Color(0x18000000),
                                Color(0x00000000),
                                Color(0x880A0A0C),
                                Color(0xE60A0A0C),
                                _bgBlack,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Celý spodní blok vč. neoříznutého loga zvednutý nad přechod obrázku
                SliverToBoxAdapter(
                  child: Container(
                    width: double.infinity,
                    color: _bgBlack,
                    child: Transform.translate(
                      offset: const Offset(0, -68),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          0,
                          18,
                          bottomPad > 0 ? bottomPad : 16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Neoříznuté logo přirozeně usazené napůl na obrázku a napůl na čistě černé ploše
                            Center(
                              child: IgnorePointer(
                                child: _buildLogoOrTitle(item),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Vycentrovaný metadatový řádek
                            Center(
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                alignment: WrapAlignment.center,
                                children: [
                                  if (item.rating > 0)
                                    Text(
                                      'TMDB ${(item.rating * 10).round()} %',
                                      style: const TextStyle(
                                        color: Color(0xFF30D158),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  if (item.year.isNotEmpty)
                                    Text(
                                      item.year,
                                      style: const TextStyle(
                                        color: Color(0xFFB5B5BD),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  if (item.duration > 0)
                                    Text(
                                      '${(item.duration / 60).round()} min',
                                      style: const TextStyle(
                                        color: Color(0xFFB5B5BD),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  if (vod != null && vod.vodLabel.isNotEmpty)
                                    Text(
                                      vod.vodLabel,
                                      style: TextStyle(
                                        color: vod.isOnVod
                                            ? const Color(0xFFB5B5BD)
                                            : const Color(0xFFFFD60A),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Široká bílá pilulka ▶ Přehrát / ▶ Pokračovat
                            LiquidGlassPressable(
                              pressedScale: 0.96,
                              onTap: () => _openPrimaryPlay(item, resumable),
                              haptic: false,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: Container(
                                  width: double.infinity,
                                  height: 52,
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
                                                size: 18,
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
                                                    fontSize: 15.5,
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
                            const SizedBox(height: 12),

                            // 3 stejně široké zaoblené skleněné dlaždice vedle sebe
                            Row(
                              children: [
                                _buildActionTile(
                                  icon: appState.isInWatchlist(
                                    item.mediaType,
                                    item.id,
                                  )
                                      ? CupertinoIcons.checkmark_alt
                                      : CupertinoIcons.plus,
                                  label: appState.isInWatchlist(
                                    item.mediaType,
                                    item.id,
                                  )
                                      ? 'V seznamu'
                                      : 'Můj seznam',
                                  active: appState.isInWatchlist(
                                    item.mediaType,
                                    item.id,
                                  ),
                                  onTap: () {
                                    AppHaptics.light();
                                    appState.toggleWatchlist(item);
                                  },
                                ),
                                const SizedBox(width: 10),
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
                                const SizedBox(width: 10),
                                _buildActionTile(
                                  icon: CupertinoIcons.layers,
                                  label: 'Zdroje',
                                  onTap: () => _openSourcesPicker(item),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),

                            _buildSynopsisCard(item),

                            if (isTv) ...[
                              const SizedBox(height: 20),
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
                              const SizedBox(height: 16),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: _tvTab == 0
                                    ? KeyedSubtree(
                                        key: const ValueKey('tv_tab_eps'),
                                        child: _buildEpisodesSection(
                                          appState,
                                          item,
                                        ),
                                      )
                                    : _tvTab == 1
                                        ? KeyedSubtree(
                                            key: const ValueKey('tv_tab_cast'),
                                            child: _buildCastRow(allPeople),
                                          )
                                        : KeyedSubtree(
                                            key: const ValueKey('tv_tab_sim'),
                                            child:
                                                _buildSimilarGrid(isLandscape),
                                          ),
                              ),
                            ] else ...[
                              if (allPeople.isNotEmpty) ...[
                                const SizedBox(height: 22),
                                const Text(
                                  'Obsazení a tvůrci',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: Colors.white,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                _buildCastRow(allPeople),
                              ],
                              if (_detail != null &&
                                  _detail!.similar.isNotEmpty) ...[
                                const SizedBox(height: 24),
                                const Text(
                                  'Podobné tituly',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: Colors.white,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _buildSimilarGrid(isLandscape),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),

          // Pevná kruhová tlačítka Zpět (<) a Zavřít (✕) nahoře
          Positioned(
            top: topPad + 8,
            left: 14,
            child: LiquidGlassIconButton(
              icon: CupertinoIcons.chevron_back,
              size: 38,
              iconSize: 18,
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
              onTap: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ),
        ],
      ),
    );
  }
}