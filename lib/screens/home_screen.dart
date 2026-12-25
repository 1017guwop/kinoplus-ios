import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/csfd_service.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/hero_billboard.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_card.dart';
import '../widgets/profile_header_actions.dart';
import '../widgets/stream_sheet.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenSearchTab;

  const HomeScreen({super.key, required this.onOpenSearchTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _activeFilter;

  final ScrollController _homeScroll = ScrollController();
  final ScrollController _gridScroll = ScrollController();
  final ValueNotifier<bool> _filtersVisibleNotifier = ValueNotifier<bool>(true);
  // Dynamické ztmavení horní lišty: při scrollování plně neprůhledný podklad pod hodinami (09:31) i KINO+
  final ValueNotifier<double> _headerFadeNotifier = ValueNotifier<double>(0.0);
  double _lastScrollOffset = 0.0;
  String _lastCsfdPrefetchSig = '';
  bool _csfdPrefetchScheduled = false;

  List<MediaItem> _gridItems = [];
  int _gridPage = 1;
  int _gridTmdbPage = 1;
  bool _gridHasNext = false;
  bool _gridLoading = false;
  String? _gridError;

  String _genreMediaType = 'movie';
  int? _selectedGenreId;

  @override
  void initState() {
    super.initState();
    _homeScroll.addListener(() => _handleCollapsibleScroll(_homeScroll));
    _gridScroll.addListener(() {
      _handleCollapsibleScroll(_gridScroll);
      _onGridScroll();
    });
  }

  @override
  void dispose() {
    _homeScroll.dispose();
    _gridScroll.dispose();
    _filtersVisibleNotifier.dispose();
    _headerFadeNotifier.dispose();
    super.dispose();
  }

  String _filterTitle(String? id) {
    switch (id) {
      case 'movies':
        return 'Filmy';
      case 'tv':
        return 'Seriály';
      case 'dubbed':
        return 'Novinky dabované';
      case 'csfd':
        return 'ČSFD TV tipy';
      case 'genres':
        return 'Žánry';
      default:
        return 'KinoPlus';
    }
  }

  void _handleCollapsibleScroll(ScrollController ctrl) {
    if (!ctrl.hasClients) return;
    final offset = ctrl.position.pixels;

    final fadeT = ((offset - 8.0) / 48.0).clamp(0.0, 1.0).toDouble();
    if ((fadeT - _headerFadeNotifier.value).abs() > 0.02 ||
        fadeT == 0.0 ||
        fadeT == 1.0) {
      _headerFadeNotifier.value = fadeT;
    }

    if (offset <= 24) {
      if (!_filtersVisibleNotifier.value) _filtersVisibleNotifier.value = true;
      _lastScrollOffset = offset;
      return;
    }
    final dir = ctrl.position.userScrollDirection;
    if (dir == ScrollDirection.reverse && offset - _lastScrollOffset > 14) {
      if (_filtersVisibleNotifier.value) _filtersVisibleNotifier.value = false;
      _lastScrollOffset = offset;
    } else if (dir == ScrollDirection.forward &&
        _lastScrollOffset - offset > 8) {
      if (!_filtersVisibleNotifier.value) _filtersVisibleNotifier.value = true;
      _lastScrollOffset = offset;
    } else {
      _lastScrollOffset = offset;
    }
  }

  void _onGridScroll() {
    if (_activeFilter == null || _gridLoading || !_gridHasNext) return;
    if (_gridScroll.position.pixels >=
        _gridScroll.position.maxScrollExtent - 500) {
      _loadFilteredGrid(append: true);
    }
  }

  Future<void> _selectFilter(String? filter) async {
    AppHaptics.selection();
    final next = _activeFilter == filter ? null : filter;
    _filtersVisibleNotifier.value = true;
    _headerFadeNotifier.value = next != null ? 1.0 : 0.0;
    setState(() {
      _activeFilter = next;
      _lastScrollOffset = 0.0;
      _gridItems = [];
      _gridPage = 1;
      _gridTmdbPage = 1;
      _gridHasNext = false;
      _gridError = null;
    });
    if (next != null) {
      await _loadFilteredGrid(append: false);
    }
  }

  Future<void> _loadFilteredGrid({required bool append}) async {
    final appState = AppStateScope.of(context);
    if (_gridLoading) return;
    setState(() {
      _gridLoading = true;
      if (!append) _gridError = null;
    });

    try {
      if (_activeFilter == 'csfd') {
        if (appState.csfdTips.isEmpty) {
          await appState.refreshCsfd();
        }
        if (!mounted) return;
        setState(() {
          _gridItems = appState.csfdTips;
          _gridHasNext = false;
          _gridLoading = false;
        });
        return;
      }

      if (_activeFilter == 'genres') {
        if (appState.movieGenres.isEmpty || appState.tvGenres.isEmpty) {
          final res = await Future.wait([
            appState.tmdb.getGenres(appState.settings, mediaType: 'movie'),
            appState.tmdb.getGenres(appState.settings, mediaType: 'tv'),
          ]);
          if (!mounted) return;
          appState.movieGenres = res[0];
          appState.tvGenres = res[1];
        }
        final genres = _genreMediaType == 'tv'
            ? appState.tvGenres
            : appState.movieGenres;
        if (_selectedGenreId == null && genres.isNotEmpty) {
          _selectedGenreId = genres.first.id;
        }
        if (_selectedGenreId == null) {
          if (mounted) setState(() => _gridLoading = false);
          return;
        }
      }

      late FeedPageResult res;
      if (_activeFilter == 'movies') {
        res = await appState.tmdb.fetchFeed(
          appState.settings,
          mediaType: 'movie',
          feed: 'popular',
          page: _gridPage,
        );
      } else if (_activeFilter == 'tv') {
        res = await appState.tmdb.fetchFeed(
          appState.settings,
          mediaType: 'tv',
          feed: 'popular',
          page: _gridPage,
        );
      } else if (_activeFilter == 'dubbed') {
        res = await appState.tmdb.collectDubbedReleases(
          appState.settings,
          'movie',
          dispPage: _gridPage,
          startTmdbPage: _gridTmdbPage,
        );
      } else {
        res = await appState.tmdb.fetchFeed(
          appState.settings,
          mediaType: _genreMediaType,
          feed: 'genre',
          genreId: (_selectedGenreId ?? '').toString(),
          page: _gridPage,
        );
      }

      var newItems = res.items;
      if (_activeFilter != 'dubbed' && appState.settings.hasWebshareCreds) {
        newItems = await appState.webshare
            .enrichLanguagesParallel(appState.settings, newItems);
      }

      if (!mounted) return;
      setState(() {
        _gridItems = append ? [..._gridItems, ...newItems] : newItems;
        _gridPage++;
        _gridTmdbPage = res.nextTmdbPage ?? (_gridTmdbPage + 1);
        _gridHasNext = res.hasNext;
        _gridLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gridError = e.toString().replaceFirst('Exception: ', '');
        _gridLoading = false;
      });
    }
  }

  List<MediaItem> _buildHeroItems(AppState appState) {
    final list = <MediaItem>[];
    final seen = <String>{};
    if (appState.heroItem != null) {
      list.add(appState.heroItem!);
      seen.add(appState.heroItem!.uniqueKey);
    }
    for (final it in appState.trending) {
      if (list.length >= 5) break;
      if (seen.add(it.uniqueKey)) list.add(it);
    }
    return list;
  }

  /// Tichá fronta do RAM cache pro až 25 viditelných titulů z obrazovky Domů
  /// (Hero banner, TOP 10, Novinky, Novinky dabované, Populární filmy, Populární seriály),
  /// s rozestupem 250 ms a pouze pokud je ČSFD zapnuté a existuje vyřešená Anubis/session cookie.
  void _scheduleVisibleCsfdPrefetch(AppState appState) {
    if (_activeFilter != null || appState.loadingHome) return;
    final storage = appState.storage;
    final csfdEnabled =
        storage.loadShowCsfdRating() || storage.loadCsfdStarRatingEnabled();
    if (!csfdEnabled) {
      _lastCsfdPrefetchSig = '';
      return;
    }

    final candidates = <MediaItem>[];
    final seen = <String>{};
    void addFrom(Iterable<MediaItem> source) {
      for (final it in source) {
        if (candidates.length >= 25) return;
        if (it.id > 0 && seen.add('${it.mediaType}:${it.id}')) {
          candidates.add(it);
        }
      }
    }

    addFrom(_buildHeroItems(appState));
    addFrom(appState.trending.take(10));
    addFrom(appState.newReleases);
    addFrom(appState.dubbedReleases);
    addFrom(appState.popularMovies);
    addFrom(appState.popularTv);
    if (candidates.isEmpty) return;

    final csfdLogged = CsfdService.instance.isLoggedIn(storage);
    final sig =
        '${csfdLogged ? 1 : 0}|${candidates.map((e) => '${e.mediaType}:${e.id}').join(',')}';
    if (sig == _lastCsfdPrefetchSig || _csfdPrefetchScheduled) return;

    _csfdPrefetchScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _csfdPrefetchScheduled = false;
      if (!mounted) return;
      final hasCookie = storage.loadCsfdAuthCookies().isNotEmpty ||
          storage
              .loadCsfdCookies()
              .keys
              .any((k) => k.toLowerCase().contains('anubis'));
      if (!hasCookie) return;
      _lastCsfdPrefetchSig = sig;
      unawaited(
        CsfdService.instance.prefetchCsfdRatings(
          storage,
          candidates,
          maxItems: 25,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final topPad = mq.padding.top;
    final bottomPad = mq.padding.bottom;

    if (appState.settings.hasTmdbKey) {
      _scheduleVisibleCsfdPrefetch(appState);
    }

    return CupertinoPageScaffold(
      backgroundColor: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: NetflixTheme.mainTabBackgroundGradient,
        ),
        child: Stack(
          children: [
            if (_activeFilter == null)
              _buildHomeFeed(appState, topPad, bottomPad)
            else
              _buildFilteredBody(appState, topPad, bottomPad),

            ValueListenableBuilder<bool>(
              valueListenable: _filtersVisibleNotifier,
              builder: (_, filtersVisible, __) => Stack(
                children: [
                  // Pevný neprůsvitný tmavý podklad pod hodinami (SafeArea) a lištou KINO+ při scrollování
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _headerFadeNotifier,
                        builder: (_, t, ___) {
                          final topSolidAlpha =
                              (0.32 + 0.68 * t).clamp(0.32, 1.0);
                          final barAlpha = (0.0 + 1.0 * t).clamp(0.0, 1.0);
                          final fadeH = topPad +
                              (filtersVisible
                                  ? (106.0 + 18.0 * t)
                                  : (62.0 + 16.0 * t));
                          return Container(
                            height: fadeH,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  const Color(0xFF18191E)
                                      .withValues(alpha: topSolidAlpha),
                                  const Color(0xFF18191E)
                                      .withValues(alpha: barAlpha),
                                  const Color(0xFF18191E)
                                      .withValues(alpha: barAlpha * 0.94),
                                  const Color(0x0018191E),
                                ],
                                stops: [
                                  0.0,
                                  (0.45 + 0.16 * t).clamp(0.0, 0.78),
                                  (0.72 + 0.14 * t).clamp(0.0, 0.90),
                                  1.0,
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: RepaintBoundary(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, topPad + 6.0, 14, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (_activeFilter == null)
                                  Image.asset(
                                    'assets/logo.png',
                                    height: 26,
                                    fit: BoxFit.contain,
                                  )
                                else
                                  LiquidGlassIconButton(
                                    icon: CupertinoIcons.chevron_back,
                                    label: _filterTitle(_activeFilter),
                                    iconSize: 16,
                                    shareBackdrop: true,
                                    onTap: () => _selectFilter(null),
                                  ),
                                const ProfileHeaderActions(),
                              ],
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              child: filtersVisible
                                  ? Padding(
                                      padding: const EdgeInsets.only(
                                          top: 9, bottom: 8),
                                      child: SizedBox(
                                        height: 35,
                                        child: ListView(
                                          scrollDirection: Axis.horizontal,
                                          physics:
                                              const BouncingScrollPhysics(),
                                          clipBehavior: Clip.none,
                                          children: [
                                            LiquidGlassPill(
                                              label: 'Filmy',
                                              active:
                                                  _activeFilter == 'movies',
                                              onTap: () =>
                                                  _selectFilter('movies'),
                                            ),
                                            const SizedBox(width: 8),
                                            LiquidGlassPill(
                                              label: 'Seriály',
                                              active: _activeFilter == 'tv',
                                              onTap: () => _selectFilter('tv'),
                                            ),
                                            const SizedBox(width: 8),
                                            LiquidGlassPill(
                                              label: 'Novinky dabované',
                                              active:
                                                  _activeFilter == 'dubbed',
                                              onTap: () =>
                                                  _selectFilter('dubbed'),
                                            ),
                                            const SizedBox(width: 8),
                                            LiquidGlassPill(
                                              label: 'ČSFD tipy',
                                              active: _activeFilter == 'csfd',
                                              onTap: () =>
                                                  _selectFilter('csfd'),
                                            ),
                                            const SizedBox(width: 8),
                                            LiquidGlassPill(
                                              label: 'Žánry',
                                              active:
                                                  _activeFilter == 'genres',
                                              onTap: () =>
                                                  _selectFilter('genres'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : const SizedBox(width: double.infinity),
                            ),
                          ],
                        ),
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
  }

  Widget _buildHomeShimmer(double topPad, double bottomPad) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20, topPad + 110.0, 20, bottomPad + 96.0),
      children: const [
        ShimmerSkeleton(aspectRatio: 3 / 4, borderRadius: 18),
        SizedBox(height: 18),
        SizedBox(
          height: 170,
          child: Row(
            children: [
              Expanded(child: ShimmerSkeleton(aspectRatio: 2.0 / 3.0)),
              SizedBox(width: 10),
              Expanded(child: ShimmerSkeleton(aspectRatio: 2.0 / 3.0)),
              SizedBox(width: 10),
              Expanded(child: ShimmerSkeleton(aspectRatio: 2.0 / 3.0)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHomeFeed(AppState appState, double topPad, double bottomPad) {
    if (appState.loadingHome && appState.trending.isEmpty) {
      return _buildHomeShimmer(topPad, bottomPad);
    }

    if (!appState.settings.hasTmdbKey) {
      return ListView(
        controller: _homeScroll,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          18,
          topPad + 116.0,
          18,
          bottomPad + 96.0,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Vítejte v KinoPlus',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFFFFFF),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Aplikace běží 100% lokálně v iPhonu bez jakéhokoliv serveru. Pro zobrazení katalogu zadejte svůj TMDB API klíč v Nastavení účtu.',
                  style: TextStyle(
                    color: Color(0xFF8E8E93),
                    height: 1.45,
                    fontSize: 14,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 16),
                LiquidGlassPressable(
                  onTap: () {
                    AppHaptics.light();
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const SettingsScreen(),
                      ),
                    );
                  },
                  haptic: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.gear_solid,
                          color: Color(0xFF0A0A0C),
                          size: 17,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Otevřít Nastavení',
                          style: TextStyle(
                            color: Color(0xFF0A0A0C),
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (appState.homeError != null && appState.trending.isEmpty) {
      return SafeArea(
        bottom: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  appState.homeError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 14),
                LiquidGlassPressable(
                  onTap: () {
                    AppHaptics.light();
                    appState.loadHome(forceRefresh: true);
                  },
                  haptic: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: const Text(
                      'Zkusit znovu',
                      style: TextStyle(
                        color: Color(0xFF0A0A0C),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final heroItems = _buildHeroItems(appState);
    final double feedBottomHeight =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();

    return CustomScrollView(
      controller: _homeScroll,
      cacheExtent: 500,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(
          onRefresh: () => appState.loadHome(forceRefresh: true),
        ),
        if (heroItems.isNotEmpty)
          SliverToBoxAdapter(
            child: RepaintBoundary(
              child: HeroBillboard(
                items: heroItems,
                onPlay: (item, heroTag) {
                  if (item.mediaType == 'tv') {
                    showTitleDetailModal(
                      context,
                      item.mediaType,
                      item.id,
                      fallback: item,
                      heroTag: heroTag,
                    );
                  } else {
                    showStreamPickerSheet(
                      context,
                      PlayContext.fromMediaItem(item),
                    );
                  }
                },
                onInfo: (item, heroTag) => showTitleDetailModal(
                  context,
                  item.mediaType,
                  item.id,
                  fallback: item,
                  heroTag: heroTag,
                ),
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            child: SizedBox(height: topPad + 112.0),
          ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Přesných 5 kategorií na obrazovce Domů
              _buildCarousel(
                'TOP 10 Právě letí',
                'home_top10',
                appState.trending.take(10).toList(),
                rankedTop10: true,
                isFirst: true,
              ),
              _buildCarousel('Novinky', 'home_new', appState.newReleases),
              if (appState.dubbedReleases.isNotEmpty)
                _buildCarousel(
                  'Novinky dabované',
                  'home_dub',
                  appState.dubbedReleases,
                ),
              _buildCarousel(
                'Populární filmy',
                'home_popm',
                appState.popularMovies,
              ),
              _buildCarousel(
                'Populární seriály',
                'home_poptv',
                appState.popularTv,
              ),
              SizedBox(height: feedBottomHeight),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCarousel(
    String title,
    String scopeKey,
    List<MediaItem> items, {
    bool portrait = true,
    bool rankedTop10 = false,
    bool isFirst = false,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cardWidth = portrait ? 114.0 : 216.0;
    final listHeight = (portrait ? 171.0 : 122.0) + (rankedTop10 ? 12.0 : 0.0);

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(top: isFirst ? 12.0 : 22.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: NetflixTheme.displayFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: Color(0xFFFFFFFF),
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: listHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                cacheExtent: 450,
                addRepaintBoundaries: true,
                physics: const BouncingScrollPhysics(),
                clipBehavior: rankedTop10 ? Clip.none : Clip.hardEdge,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, idx) {
                  final it = items[idx];
                  final heroTag = '${scopeKey}_${idx}_${it.uniqueKey}';
                  return MediaCard(
                    item: it,
                    width: cardWidth,
                    portrait: portrait,
                    rankNumber: (rankedTop10 && idx < 10) ? idx + 1 : null,
                    heroTag: heroTag,
                    onTap: () => showTitleDetailModal(
                      context,
                      it.mediaType,
                      it.id,
                      fallback: it,
                      heroTag: heroTag,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilteredBody(
    AppState appState,
    double topPad,
    double bottomPad,
  ) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final genres =
        _genreMediaType == 'tv' ? appState.tvGenres : appState.movieGenres;
    final double headerPad = topPad + 106.0;
    final isCsfd = _activeFilter == 'csfd';
    final cols = isCsfd ? (isLandscape ? 3 : 2) : (isLandscape ? 5 : 3);
    final double gridBottomPad =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();
    final double ratio = (isCsfd ? (16.0 / 9.0) : (2.0 / 3.0)).toDouble();

    return Column(
      children: [
        SizedBox(height: headerPad),
        if (_activeFilter == 'genres') ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                LiquidGlassPill(
                  label: 'Filmy',
                  active: _genreMediaType == 'movie',
                  onTap: () {
                    setState(() {
                      _genreMediaType = 'movie';
                      _selectedGenreId = appState.movieGenres.isNotEmpty
                          ? appState.movieGenres.first.id
                          : null;
                      _gridPage = 1;
                      _gridItems = [];
                    });
                    _loadFilteredGrid(append: false);
                  },
                ),
                const SizedBox(width: 8),
                LiquidGlassPill(
                  label: 'Seriály',
                  active: _genreMediaType == 'tv',
                  onTap: () {
                    setState(() {
                      _genreMediaType = 'tv';
                      _selectedGenreId = appState.tvGenres.isNotEmpty
                          ? appState.tvGenres.first.id
                          : null;
                      _gridPage = 1;
                      _gridItems = [];
                    });
                    _loadFilteredGrid(append: false);
                  },
                ),
              ],
            ),
          ),
          if (genres.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                cacheExtent: 350,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: genres.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final g = genres[idx];
                  final sel = g.id == _selectedGenreId;
                  return LiquidGlassPill(
                    label: g.name,
                    active: sel,
                    onTap: () {
                      setState(() {
                        _selectedGenreId = g.id;
                        _gridPage = 1;
                        _gridItems = [];
                      });
                      _loadFilteredGrid(append: false);
                    },
                  );
                },
              ),
            ),
        ],
        Expanded(
          child: _gridLoading && _gridItems.isEmpty
              ? GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(16, 12, 16, gridBottomPad),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    childAspectRatio: ratio,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: 12,
                  itemBuilder: (_, __) => ShimmerSkeleton(
                    aspectRatio: ratio,
                  ),
                )
              : _gridError != null && _gridItems.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _gridError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF8E8E93),
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      controller: _gridScroll,
                      cacheExtent: 450,
                      addRepaintBoundaries: true,
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(16, 12, 16, gridBottomPad),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        childAspectRatio: ratio,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: _gridItems.length + (_gridLoading ? 3 : 0),
                      itemBuilder: (context, idx) {
                        if (idx >= _gridItems.length) {
                          return ShimmerSkeleton(
                            aspectRatio: ratio,
                          );
                        }
                        final it = _gridItems[idx];
                        final heroTag =
                            'home_grid_${_activeFilter}_${idx}_${it.uniqueKey}';
                        return MediaCard(
                          item: it,
                          portrait: !isCsfd,
                          heroTag: heroTag,
                          onTap: () => showTitleDetailModal(
                            context,
                            it.mediaType,
                            it.id,
                            fallback: it,
                            heroTag: heroTag,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}