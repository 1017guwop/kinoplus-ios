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
}) {
  if (tmdbId <= 0 && fallback != null) {
    return showStreamPickerSheet(context, PlayContext.fromMediaItem(fallback));
  }
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => TitleDetailScreen(
        mediaType: mediaType,
        tmdbId: tmdbId,
        fallback: fallback,
      ),
    ),
  );
}

class TitleDetailScreen extends StatefulWidget {
  final String mediaType;
  final int tmdbId;
  final MediaItem? fallback;

  const TitleDetailScreen({
    super.key,
    required this.mediaType,
    required this.tmdbId,
    this.fallback,
  });

  @override
  State<TitleDetailScreen> createState() => _TitleDetailScreenState();
}

class _TitleDetailScreenState extends State<TitleDetailScreen> {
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

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = _detail?.item ?? widget.fallback;
    final bgUrl = item?.bestBackdrop ?? '';

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            expandedHeight: 245,
            pinned: true,
            backgroundColor: NetflixTheme.bgBlack,
            leading: IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back_ios_new_rounded,
                    size: 18, color: Colors.white),
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (bgUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: bgUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) =>
                          Image.asset('assets/fanart.jpg', fit: BoxFit.cover),
                    )
                  else
                    Image.asset('assets/fanart.jpg', fit: BoxFit.cover),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black26,
                          Colors.transparent,
                          Colors.black,
                        ],
                        stops: [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_loading && item == null)
            const SliverFillRemaining(
              child: Center(
                  child: CircularProgressIndicator(
                      color: NetflixTheme.netflixRed)),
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 42),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.clearlogo.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                              maxWidth: 230, maxHeight: 62),
                          child: CachedNetworkImage(
                            imageUrl: item.clearlogo,
                            fit: BoxFit.contain,
                            alignment: Alignment.centerLeft,
                          ),
                        ),
                      ),
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (item.rating > 0)
                          Text(
                            '${(item.rating * 10).round()} % shoda',
                            style: const TextStyle(
                              color: NetflixTheme.matchGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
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
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: NetflixTheme.badgeBackground(tag),
                                borderRadius: BorderRadius.circular(5),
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

                    // Hlavní Přehrát tlačítko
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _playMain,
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
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Akční řada: Můj seznam, Oblíbené, Trailer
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
                          height: 1.45,
                        ),
                      ),
                    if (item.genres.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Žánry: ${item.genres.join(', ')}',
                        style: const TextStyle(
                          color: NetflixTheme.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],

                    // Epizody seriálu
                    if (item.mediaType == 'tv' &&
                        (_detail?.seasons.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Epizody',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          DropdownButton<int>(
                            value: _selectedSeason,
                            dropdownColor: NetflixTheme.bgElevated,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                            underline: const SizedBox.shrink(),
                            items: _detail!.seasons
                                .map((s) => DropdownMenuItem<int>(
                                      value: s.seasonNumber,
                                      child: Text(
                                          '${s.name} (${s.episodeCount} ep.)'),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) _loadEpisodes(val);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_loadingEpisodes)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator(
                                color: NetflixTheme.netflixRed),
                          ),
                        )
                      else
                        ..._episodes.map((ep) {
                          final watched = appState.isEpisodeWatched(
                              item.id, ep.season, ep.episode);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _playEpisode(ep),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 132,
                                      height: 74,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (ep.still.isNotEmpty)
                                            CachedNetworkImage(
                                              imageUrl: ep.still,
                                              fit: BoxFit.cover,
                                            )
                                          else
                                            Image.asset('assets/fanart.jpg',
                                                fit: BoxFit.cover),
                                          Center(
                                            child: Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withValues(alpha: 0.65),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: Colors.white70),
                                              ),
                                              child: const Icon(
                                                Icons.play_arrow_rounded,
                                                color: Colors.white,
                                                size: 20,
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
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                            ),
                                            if (watched)
                                              const Icon(
                                                Icons.check_circle_rounded,
                                                size: 16,
                                                color: NetflixTheme.matchGreen,
                                              ),
                                          ],
                                        ),
                                        if (ep.runtimeMin > 0)
                                          Text(
                                            '${ep.runtimeMin} min',
                                            style: const TextStyle(
                                              color: NetflixTheme.textMuted,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        if (ep.overview.isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              ep.overview,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color:
                                                    NetflixTheme.textSecondary,
                                                fontSize: 12,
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
                        }),
                    ],

                    // Obsazení a tvůrci (klikatelný)
                    if (_detail != null &&
                        (_detail!.cast.isNotEmpty ||
                            _detail!.crew.isNotEmpty)) ...[
                      const SizedBox(height: 20),
                      const Text(
                        'Obsazení a tvůrci',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 152,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: _detail!.crew.length + _detail!.cast.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 10),
                          itemBuilder: (context, idx) {
                            final all = [..._detail!.crew, ..._detail!.cast];
                            final person = all[idx];
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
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
                                width: 92,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: person.profile.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: person.profile,
                                              width: 92,
                                              height: 112,
                                              fit: BoxFit.cover,
                                            )
                                          : Container(
                                              width: 92,
                                              height: 112,
                                              color: NetflixTheme.bgElevated,
                                              child: const Icon(Icons.person,
                                                  size: 36),
                                            ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      person.name,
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

                    // Podobné tituly
                    if (_detail != null && _detail!.similar.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      const Text(
                        'Podobné tituly',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: 0.66,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: _detail!.similar.take(9).length,
                        itemBuilder: (context, idx) {
                          final sim = _detail!.similar[idx];
                          return MediaCard(
                            item: sim,
                            portrait: true,
                            onTap: () => showTitleDetailModal(
                              context,
                              sim.mediaType,
                              sim.id,
                              fallback: sim,
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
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
            Icon(icon, color: Colors.white, size: 24),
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
