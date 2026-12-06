import 'dart:ui';
import 'package:flutter/material.dart';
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
  // null = Domů; 'movies' | 'tv' | 'dubbed' | 'csfd' | 'genres'
  String? _activeFilter;

  final ScrollController _gridScroll = ScrollController();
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
    _gridScroll.addListener(_onGridScroll);
  }

  @override
  void dispose() {
    _gridScroll.dispose();
    super.dispose();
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
          setState(() => _gridLoading = false);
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

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final topPad = MediaQuery.of(context).padding.top;

    return Stack(
      children: [
        if (_activeFilter == null)
          _buildHomeFeed(appState)
        else
          _buildFilteredBody(appState, topPad),

        // Horní plovoucí skleněná lišta
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                padding: EdgeInsets.fromLTRB(16, topPad + 8, 12, 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  border: const Border(
                    bottom:
                        BorderSide(color: NetflixTheme.borderSubtle, width: 0.5),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        GestureDetector(
                          onTap: () => _selectFilter(null),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.asset(
                                  'assets/icon.png',
                                  width: 30,
                                  height: 30,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'KinoPlus',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.search_rounded,
                              color: Colors.white, size: 26),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            widget.onOpenSearchTab();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 34,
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
                          _filterPill('csfd', 'ČSFD TV tipy'),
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
    );
  }

  Widget _filterPill(String id, String label) {
    final active = _activeFilter == id;
    return GestureDetector(
      onTap: () => _selectFilter(id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? Colors.white
                : Colors.white.withValues(alpha: 0.24),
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

  Widget _buildHomeFeed(AppState appState) {
    if (appState.loadingHome && appState.trending.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: NetflixTheme.netflixRed),
      );
    }

    if (!appState.settings.hasTmdbKey) {
      return ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
            18, MediaQuery.of(context).padding.top + 124, 18, 110),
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
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                  icon: const Icon(Icons.settings_rounded),
                  label: const Text('Otevřít Nastavení'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NetflixTheme.netflixRed,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (appState.csfdTips.isNotEmpty) ...[
            const SizedBox(height: 24),
            _buildCarousel('ČSFD TV tipy dne', appState.csfdTips,
                portrait: false),
          ],
        ],
      );
    }

    if (appState.homeError != null && appState.trending.isEmpty) {
      return Center(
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
              ElevatedButton(
                onPressed: () => appState.loadHome(forceRefresh: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: NetflixTheme.netflixRed,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Zkusit znovu'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: NetflixTheme.netflixRed,
      backgroundColor: NetflixTheme.bgElevated,
      onRefresh: () => appState.loadHome(forceRefresh: true),
      child: ListView(
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.only(bottom: 105),
        children: [
          if (appState.heroItem != null)
            HeroBillboard(
              item: appState.heroItem!,
              onPlay: () {
                final h = appState.heroItem!;
                if (h.mediaType == 'tv') {
                  showTitleDetailModal(context, h.mediaType, h.id, fallback: h);
                } else {
                  showStreamPickerSheet(context, PlayContext.fromMediaItem(h));
                }
              },
              onInfo: () {
                final h = appState.heroItem!;
                showTitleDetailModal(context, h.mediaType, h.id, fallback: h);
              },
            )
          else
            SizedBox(height: MediaQuery.of(context).padding.top + 115),
          if (appState.history.isNotEmpty)
            _buildCarousel('Pokračovat ve sledování', appState.history,
                showProgress: true),
          if (appState.watchlist.isNotEmpty)
            _buildCarousel('Můj seznam', appState.watchlist),
          _buildCarousel('Právě letí', appState.trending),
          _buildCarousel('Novinky', appState.newReleases),
          if (appState.dubbedReleases.isNotEmpty)
            _buildCarousel('Novinky dabované', appState.dubbedReleases),
          _buildCarousel('Populární filmy', appState.popularMovies),
          _buildCarousel('Populární seriály', appState.popularTv),
          if (appState.csfdTips.isNotEmpty)
            _buildCarousel('ČSFD TV tipy dne', appState.csfdTips,
                portrait: false),
        ],
      ),
    );
  }

  Widget _buildCarousel(
    String title,
    List<MediaItem> items, {
    bool portrait = true,
    bool showProgress = false,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cardWidth = portrait ? 116.0 : 210.0;
    final listHeight = portrait ? 174.0 : 120.0;

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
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
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (context, idx) {
                final it = items[idx];
                return MediaCard(
                  item: it,
                  width: cardWidth,
                  portrait: portrait,
                  showProgress: showProgress,
                  onTap: () => showTitleDetailModal(
                    context,
                    it.mediaType,
                    it.id,
                    fallback: it,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredBody(AppState appState, double topPad) {
    final genres =
        _genreMediaType == 'tv' ? appState.tvGenres : appState.movieGenres;
    final headerPad = topPad + 112;

    return Column(
      children: [
        SizedBox(height: headerPad),
        if (_activeFilter == 'genres') ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Filmy'),
                  selected: _genreMediaType == 'movie',
                  onSelected: (_) {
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
                  selectedColor: NetflixTheme.netflixRed,
                  backgroundColor: NetflixTheme.bgElevated,
                  side: BorderSide.none,
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Seriály'),
                  selected: _genreMediaType == 'tv',
                  onSelected: (_) {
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
                  selectedColor: NetflixTheme.netflixRed,
                  backgroundColor: NetflixTheme.bgElevated,
                  side: BorderSide.none,
                ),
              ],
            ),
          ),
          if (genres.isNotEmpty)
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: genres.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final g = genres[idx];
                  final sel = g.id == _selectedGenreId;
                  return ChoiceChip(
                    label: Text(g.name),
                    selected: sel,
                    onSelected: (_) {
                      setState(() {
                        _selectedGenreId = g.id;
                        _gridPage = 1;
                        _gridItems = [];
                      });
                      _loadFilteredGrid(append: false);
                    },
                    selectedColor: Colors.white,
                    backgroundColor: NetflixTheme.bgElevated,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                    side: BorderSide.none,
                  );
                },
              ),
            ),
        ],
        Expanded(
          child: _gridLoading && _gridItems.isEmpty
              ? const Center(
                  child: CircularProgressIndicator(
                      color: NetflixTheme.netflixRed))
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
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _activeFilter == 'csfd' ? 2 : 3,
                        childAspectRatio:
                            _activeFilter == 'csfd' ? 1.55 : 0.65,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: _gridItems.length + (_gridLoading ? 1 : 0),
                      itemBuilder: (context, idx) {
                        if (idx >= _gridItems.length) {
                          return const Center(
                            child: CircularProgressIndicator(
                                color: NetflixTheme.netflixRed),
                          );
                        }
                        final it = _gridItems[idx];
                        return MediaCard(
                          item: it,
                          portrait: _activeFilter != 'csfd',
                          onTap: () => showTitleDetailModal(
                            context,
                            it.mediaType,
                            it.id,
                            fallback: it,
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
