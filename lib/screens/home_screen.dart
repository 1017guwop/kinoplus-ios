import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/hero_billboard.dart';
import '../widgets/media_card.dart';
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
  bool _headerVisible = true;
  double _lastScrollOffset = 0.0;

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
    if (offset <= 24) {
      if (!_headerVisible) setState(() => _headerVisible = true);
      _lastScrollOffset = offset;
      return;
    }
    final dir = ctrl.position.userScrollDirection;
    if (dir == ScrollDirection.reverse && offset - _lastScrollOffset > 14) {
      if (_headerVisible) setState(() => _headerVisible = false);
      _lastScrollOffset = offset;
    } else if (dir == ScrollDirection.forward &&
        _lastScrollOffset - offset > 8) {
      if (!_headerVisible) setState(() => _headerVisible = true);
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
    HapticFeedback.selectionClick();
    final next = _activeFilter == filter ? null : filter;
    setState(() {
      _activeFilter = next;
      _headerVisible = true;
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
    final seen = <int>{};
    if (appState.heroItem != null) {
      list.add(appState.heroItem!);
      seen.add(appState.heroItem!.id);
    }
    for (final it in appState.trending) {
      if (list.length >= 5) break;
      if (seen.add(it.id)) list.add(it);
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final topPad = mq.padding.top;
    final bottomPad = mq.padding.bottom;
    final headerHeight = topPad + 102.0;

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: Stack(
        children: [
          if (_activeFilter == null)
            _buildHomeFeed(appState, bottomPad)
          else
            _buildFilteredBody(appState, topPad, bottomPad),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            top: _headerVisible ? 0 : -headerHeight,
            left: 0,
            right: 0,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  padding: EdgeInsets.fromLTRB(16, topPad + 8.0, 12, 10),
                  decoration: const BoxDecoration(
                    color: Color(0xBF0A0A0C),
                    border: Border(
                      bottom: BorderSide(
                          color: NetflixTheme.borderSubtle, width: 0.5),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (_activeFilter == null)
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.asset(
                                    'assets/icon.png',
                                    width: 28,
                                    height: 28,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Text(
                                  'KinoPlus',
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            )
                          else
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _selectFilter(null),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    CupertinoIcons.chevron_back,
                                    color: Colors.white,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _filterTitle(_activeFilter),
                                    style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              Navigator.of(context).push(
                                CupertinoPageRoute<void>(
                                  builder: (_) => const SettingsScreen(),
                                ),
                              );
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(
                                CupertinoIcons.gear_solid,
                                color: Colors.white,
                                size: 23,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 33,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          children: [
                            _filterPill('movies', 'Filmy'),
                            const SizedBox(width: 8),
                            _filterPill('tv', 'Seriály'),
                            const SizedBox(width: 8),
                            _filterPill('dubbed', 'Novinky dabované'),
                            const SizedBox(width: 8),
                            _filterPill('csfd', 'ČSFD tipy'),
                            const SizedBox(width: 8),
                            _filterPill('genres', 'Žánry'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterPill(String id, String label) {
    final active = _activeFilter == id;
    return GestureDetector(
      onTap: () => _selectFilter(id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.16),
            width: 0.7,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.black : Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeShimmer(double bottomPad) {
    final topPad = MediaQuery.of(context).padding.top;
    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, topPad + 106.0, 20, bottomPad + 96.0),
        children: const [
          ShimmerSkeleton(aspectRatio: 0.72, borderRadius: 18),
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
      ),
    );
  }

  Widget _buildHomeFeed(AppState appState, double bottomPad) {
    if (appState.loadingHome && appState.trending.isEmpty) {
      return _buildHomeShimmer(bottomPad);
    }

    if (!appState.settings.hasTmdbKey) {
      return ColoredBox(
        color: NetflixTheme.bgBlack,
        child: ListView(
          controller: _homeScroll,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18,
              MediaQuery.of(context).padding.top + 120.0, 18, bottomPad + 96.0),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: NetflixTheme.bgElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: NetflixTheme.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vítejte v KinoPlus',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Aplikace běží 100% lokálně v iPhonu bez jakéhokoliv serveru. Pro zobrazení katalogu zadejte svůj TMDB API klíč a přihlášení Webshare.cz v Nastavení.',
                    style: TextStyle(
                      color: NetflixTheme.textSecondary,
                      height: 1.45,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                            builder: (_) => const SettingsScreen()),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 11),
                      decoration: BoxDecoration(
                        color: NetflixTheme.netflixRed,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.gear_solid,
                              color: Colors.white, size: 17),
                          SizedBox(width: 8),
                          Text(
                            'Otevřít Nastavení',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (appState.csfdTips.isNotEmpty) ...[
              const SizedBox(height: 18),
              _buildCarousel('ČSFD TV tipy dne', 'home_no_key_csfd',
                  appState.csfdTips,
                  portrait: false, isFirst: true),
            ],
          ],
        ),
      );
    }

    if (appState.homeError != null && appState.trending.isEmpty) {
      return ColoredBox(
        color: NetflixTheme.bgBlack,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  appState.homeError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: NetflixTheme.textSecondary),
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    appState.loadHome(forceRefresh: true);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 11),
                    decoration: BoxDecoration(
                      color: NetflixTheme.netflixRed,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Text(
                      'Zkusit znovu',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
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

    final hasHistory = appState.history.isNotEmpty;
    final hasWatchlist = appState.watchlist.isNotEmpty;
    final double feedBottomHeight =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: CustomScrollView(
        controller: _homeScroll,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          CupertinoSliverRefreshControl(
            onRefresh: () => appState.loadHome(forceRefresh: true),
          ),
          if (heroItems.isNotEmpty)
            SliverToBoxAdapter(
              child: HeroBillboard(
                items: heroItems,
                onPlay: (item, heroTag) {
                  if (item.mediaType == 'tv') {
                    showTitleDetailModal(context, item.mediaType, item.id,
                        fallback: item, heroTag: heroTag);
                  } else {
                    showStreamPickerSheet(
                        context, PlayContext.fromMediaItem(item));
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
            )
          else
            SliverToBoxAdapter(
              child:
                  SizedBox(height: MediaQuery.of(context).padding.top + 106.0),
            ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasHistory)
                  _buildCarousel(
                    'Rozkoukané',
                    'home_hist',
                    appState.history,
                    portrait: false,
                    showProgress: true,
                    isFirst: true,
                  ),
                if (hasWatchlist)
                  _buildCarousel(
                    'Můj seznam',
                    'home_wl',
                    appState.watchlist,
                    isFirst: !hasHistory,
                  ),
                _buildCarousel(
                  'TOP 10 Právě letí',
                  'home_top10',
                  appState.trending,
                  rankedTop10: true,
                  isFirst: !hasHistory && !hasWatchlist,
                ),
                _buildCarousel('Novinky', 'home_new', appState.newReleases),
                if (appState.dubbedReleases.isNotEmpty)
                  _buildCarousel(
                      'Novinky dabované', 'home_dub', appState.dubbedReleases),
                _buildCarousel(
                    'Populární filmy', 'home_popm', appState.popularMovies),
                _buildCarousel(
                    'Populární seriály', 'home_poptv', appState.popularTv),
                if (appState.csfdTips.isNotEmpty)
                  _buildCarousel(
                      'ČSFD TV tipy dne', 'home_csfd', appState.csfdTips,
                      portrait: false),
                SizedBox(height: feedBottomHeight),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCarousel(
    String title,
    String scopeKey,
    List<MediaItem> items, {
    bool portrait = true,
    bool showProgress = false,
    bool rankedTop10 = false,
    bool isFirst = false,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cardWidth = portrait ? 114.0 : 216.0;
    final listHeight = portrait ? 171.0 : 122.0;

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(top: isFirst ? 10 : 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.35,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: listHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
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
                    showProgress: showProgress,
                    rankNumber: (rankedTop10 && idx < 10) ? idx + 1 : null,
                    heroTag: heroTag,
                    onTap: () {
                      if (showProgress &&
                          ((it.mediaType == 'tv' &&
                                  it.season != null &&
                                  it.episode != null) ||
                              it.mediaType == 'movie')) {
                        showStreamPickerSheet(
                            context, PlayContext.fromMediaItem(it));
                      } else {
                        showTitleDetailModal(
                          context,
                          it.mediaType,
                          it.id,
                          fallback: it,
                          heroTag: heroTag,
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iosPillTab(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.white : NetflixTheme.borderSubtle,
            width: 0.7,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _buildFilteredBody(
      AppState appState, double topPad, double bottomPad) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final genres =
        _genreMediaType == 'tv' ? appState.tvGenres : appState.movieGenres;
    final double headerPad = topPad + 104.0;
    final isCsfd = _activeFilter == 'csfd';
    final cols = isCsfd ? (isLandscape ? 3 : 2) : (isLandscape ? 5 : 3);
    final double gridBottomPad =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();
    final double ratio = (isCsfd ? (16.0 / 9.0) : (2.0 / 3.0)).toDouble();

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: Column(
        children: [
          SizedBox(height: headerPad),
          if (_activeFilter == 'genres') ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  _iosPillTab(
                    'Filmy',
                    _genreMediaType == 'movie',
                    () {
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
                  _iosPillTab(
                    'Seriály',
                    _genreMediaType == 'tv',
                    () {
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
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: genres.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final g = genres[idx];
                    final sel = g.id == _selectedGenreId;
                    return _iosPillTab(g.name, sel, () {
                      setState(() {
                        _selectedGenreId = g.id;
                        _gridPage = 1;
                        _gridItems = [];
                      });
                      _loadFilteredGrid(append: false);
                    });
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
                                color: NetflixTheme.textSecondary),
                          ),
                        ),
                      )
                    : GridView.builder(
                        controller: _gridScroll,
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
      ),
    );
  }
}