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
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: NetflixTheme.bgDeep,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (_, scrollCtrl) => _TitleDetailSheetBody(
        mediaType: mediaType,
        tmdbId: tmdbId,
        fallback: fallback,
        scrollController: scrollCtrl,
      ),
    ),
  );
}

class _TitleDetailSheetBody extends StatefulWidget {
  final String mediaType;
  final int tmdbId;
  final MediaItem? fallback;
  final ScrollController scrollController;

  const _TitleDetailSheetBody({
    required this.mediaType,
    required this.tmdbId,
    required this.scrollController,
    this.fallback,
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

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = _detail?.item ?? widget.fallback;
    final bgUrl = item?.bestBackdrop ?? '';

    return CustomScrollView(
      controller: widget.scrollController,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Stack(
            children: [
              SizedBox(
                height: 225,
                width: double.infinity,
                child: Stack(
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
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.2),
                            Colors.transparent,
                            NetflixTheme.bgDeep,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ],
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
                    width: 32,
                    height: 32,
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
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.clearlogo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: 220, maxHeight: 56),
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
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.45,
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
                                horizontal: 7, vertical: 2.5),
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
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Čistá akční lišta: Můj seznam, Oblíbené, Trailer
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
                        height: 1.48,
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

                  // Epizody seriálu s přehlednými náhledy
                  if (item.mediaType == 'tv' &&
                      (_detail?.seasons.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Epizody',
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: NetflixTheme.bgElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: DropdownButton<int>(
                            value: _selectedSeason,
                            dropdownColor: NetflixTheme.bgElevated,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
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
                          padding: const EdgeInsets.only(bottom: 14),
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
                      }),
                  ],

                  // Obsazení a tvůrci
                  if (_detail != null &&
                      (_detail!.cast.isNotEmpty ||
                          _detail!.crew.isNotEmpty)) ...[
                    const SizedBox(height: 22),
                    const Text(
                      'Obsazení a tvůrci',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 152,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _detail!.crew.length + _detail!.cast.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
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
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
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
                          onTap: () {
                            Navigator.of(context).pop();
                            showTitleDetailModal(
                              context,
                              sim.mediaType,
                              sim.id,
                              fallback: sim,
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
```

---

### 8. `lib/widgets/stream_sheet.dart`

```dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../screens/player_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

Future<void> showStreamPickerSheet(
  BuildContext context,
  PlayContext ctx,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: NetflixTheme.bgDeep,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.76,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => _StreamPickerBody(
        ctx: ctx,
        scrollController: scrollCtrl,
      ),
    ),
  );
}

class _StreamPickerBody extends StatefulWidget {
  final PlayContext ctx;
  final ScrollController scrollController;

  const _StreamPickerBody({
    required this.ctx,
    required this.scrollController,
  });

  @override
  State<_StreamPickerBody> createState() => _StreamPickerBodyState();
}

class _StreamPickerBodyState extends State<_StreamPickerBody> {
  bool _loading = true;
  String? _error;
  List<StreamItem> _streams = [];
  late PlayContext _enrichedCtx;
  int? _resolvingIndex;
  bool _didAutoPlay = false;

  @override
  void initState() {
    super.initState();
    _enrichedCtx = widget.ctx;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStreams());
  }

  Future<void> _loadStreams() async {
    final appState = AppStateScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (streams, enriched) = await appState.searchAllStreams(widget.ctx);
      if (!mounted) return;
      setState(() {
        _streams = streams;
        _enrichedCtx = enriched;
        _loading = false;
      });
      if (appState.settings.autoPlayBest &&
          streams.isNotEmpty &&
          !streams.first.isKinorip &&
          !_didAutoPlay) {
        _didAutoPlay = true;
        await _playInsideApp(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _playInsideApp(int idx) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.mediumImpact();
    final appState = AppStateScope.of(context);
    final stream = _streams[idx];
    setState(() => _resolvingIndex = idx);

    try {
      final resolved = await appState.resolveAndVerifyStream(stream);
      if (!mounted) return;
      setState(() => _resolvingIndex = null);

      final nav = Navigator.of(context);
      nav.pop();
      await nav.push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PlayerScreen(
            ctx: _enrichedCtx,
            stream: stream,
            resolved: resolved,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorSnack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _launchExternal(int idx, String scheme) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final stream = _streams[idx];
    setState(() => _resolvingIndex = idx);

    try {
      final resolved = await appState.resolveAndVerifyStream(stream);
      await appState.recordWatchProgress(_enrichedCtx);
      if (!mounted) return;
      setState(() => _resolvingIndex = null);

      final uri = Uri.parse('$scheme://${resolved.url}');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _showErrorSnack(
            'Aplikace ${scheme.toUpperCase()} není v iPhonu nainstalována.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorSnack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _showErrorSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: NetflixTheme.netflixRed,
      ),
    );
  }

  Widget _pill(String label, {Color? bg, Color? fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg ?? Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg ?? Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 38,
          height: 4,
          margin: const EdgeInsets.only(top: 10, bottom: 14),
          decoration: BoxDecoration(
            color: Colors.white24,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Výběr streamu',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.ctx.displayTitle +
                          (widget.ctx.year.isNotEmpty
                              ? ' (${widget.ctx.year})'
                              : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: NetflixTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 18),
        Expanded(
          child: _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: NetflixTheme.netflixRed),
                      SizedBox(height: 14),
                      Text(
                        'Hledám nejlepší streamy...',
                        style: TextStyle(color: NetflixTheme.textSecondary),
                      ),
                    ],
                  ),
                )
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const SettingsScreen()),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: NetflixTheme.netflixRed,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Otevřít Nastavení'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _streams.isEmpty
                      ? const Center(
                          child: Text(
                            'Žádný odpovídající stream nebyl nalezen.',
                            style: TextStyle(color: NetflixTheme.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          controller: widget.scrollController,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                          itemCount: _streams.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final st = _streams[idx];
                            final isResolving = _resolvingIndex == idx;
                            final mbps = st.bitrateMbps;
                            final bitrateTxt = mbps >= 0.1
                                ? ' • ${mbps.toStringAsFixed(1)} Mbit/s'
                                : '';

                            return Material(
                              color: st.isKinorip
                                  ? const Color(0xFF1A0D10)
                                  : NetflixTheme.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: st.isKinorip
                                      ? NetflixTheme.netflixRed
                                          .withValues(alpha: 0.35)
                                      : NetflixTheme.borderSubtle,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _playInsideApp(idx),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (st.isKinorip)
                                            _pill(
                                              'KINORIP',
                                              bg: NetflixTheme.badgeBackground(
                                                  'KINORIP'),
                                              fg: NetflixTheme.badgeTextColor(
                                                  'KINORIP'),
                                            ),
                                          _pill(
                                            st.resolution,
                                            bg: Colors.white
                                                .withValues(alpha: 0.14),
                                          ),
                                          _pill(
                                            st.language,
                                            bg: NetflixTheme.badgeBackground(
                                                st.language),
                                            fg: NetflixTheme.badgeTextColor(
                                                st.language),
                                          ),
                                          if (st.hdrLabel.isNotEmpty)
                                            _pill(
                                              st.hdrLabel,
                                              bg: const Color(0x2EF59E0B),
                                              fg: const Color(0xFFFBBF24),
                                            ),
                                          _pill('${st.sizeFormatted}$bitrateTxt'),
                                          _pill(
                                              '${st.codecShort}${st.isDolby ? ' AC3' : ''} • ${st.sourceShort}'),
                                        ],
                                      ),
                                      const SizedBox(height: 9),
                                      Text(
                                        st.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: st.isKinorip
                                              ? const Color(0xFFFCA5A5)
                                              : NetflixTheme.textSecondary,
                                          fontSize: 12,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              onPressed: isResolving
                                                  ? null
                                                  : () => _playInsideApp(idx),
                                              icon: isResolving
                                                  ? const SizedBox(
                                                      width: 14,
                                                      height: 14,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.black,
                                                      ),
                                                    )
                                                  : const Icon(
                                                      Icons.play_arrow_rounded,
                                                      size: 19),
                                              label: Text(isResolving
                                                  ? 'Ověřuji VIP...'
                                                  : 'Přehrát'),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: Colors.black,
                                                elevation: 0,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 9),
                                                textStyle: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () => _launchExternal(
                                                    idx, 'outplayer'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white70,
                                              side: const BorderSide(
                                                  color: Colors.white12),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                              ),
                                            ),
                                            child: const Text('Outplayer',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                          ),
                                          const SizedBox(width: 6),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () =>
                                                    _launchExternal(idx, 'vlc'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white70,
                                              side: const BorderSide(
                                                  color: Colors.white12),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                              ),
                                            ),
                                            child: const Text('VLC',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
