import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';
import 'person_screen.dart';

class _GenreTile {
  final int id;
  final String name;
  final List<Color> colors;
  final IconData icon;
  const _GenreTile(this.id, this.name, this.colors, this.icon);
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const List<_GenreTile> _genreTiles = [
    _GenreTile(28, 'Akční', [Color(0xFFB91C1C), Color(0xFF450A0A)], Icons.local_fire_department_rounded),
    _GenreTile(878, 'Sci-Fi', [Color(0xFF1D4ED8), Color(0xFF0F172A)], Icons.rocket_launch_rounded),
    _GenreTile(35, 'Komedie', [Color(0xFFD97706), Color(0xFF451A03)], Icons.sentiment_very_satisfied_rounded),
    _GenreTile(27, 'Horory', [Color(0xFF7E22CE), Color(0xFF1E1B4B)], Icons.nights_stay_rounded),
    _GenreTile(53, 'Thrillery', [Color(0xFF0F766E), Color(0xFF042F2E)], Icons.visibility_rounded),
    _GenreTile(16, 'Animované', [Color(0xFFDB2777), Color(0xFF500724)], Icons.auto_awesome_rounded),
    _GenreTile(80, 'Krimi', [Color(0xFF475569), Color(0xFF0F172A)], Icons.gavel_rounded),
    _GenreTile(12, 'Dobrodružné', [Color(0xFF15803D), Color(0xFF052E16)], Icons.explore_rounded),
    _GenreTile(14, 'Fantasy', [Color(0xFF6D28D9), Color(0xFF2E1065)], Icons.auto_fix_high_rounded),
    _GenreTile(10749, 'Romantické', [Color(0xFFE11D48), Color(0xFF4C0519)], Icons.favorite_rounded),
  ];

  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String _mode = 'multi';
  bool _loading = false;
  String? _error;
  List<MediaItem> _mediaResults = [];
  List<PersonSearchItem> _peopleResults = [];
  int _page = 1;
  bool _hasNext = false;
  _GenreTile? _activeGenre;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || !_hasNext || _mode == 'person') return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 500) {
      if (_activeGenre != null) {
        _openGenre(_activeGenre!, append: true);
      } else {
        _runSearch(append: true);
      }
    }
  }

  Future<void> _openGenre(_GenreTile tile, {bool append = false}) async {
    final appState = AppStateScope.of(context);
    HapticFeedback.selectionClick();
    if (!append) {
      FocusScope.of(context).unfocus();
      setState(() {
        _activeGenre = tile;
        _mode = 'movie';
        _page = 1;
        _mediaResults = [];
        _peopleResults = [];
        _hasNext = false;
        _error = null;
      });
    }
    setState(() => _loading = true);
    try {
      final res = await appState.tmdb.fetchFeed(
        appState.settings,
        mediaType: 'movie',
        feed: 'genre',
        genreId: tile.id.toString(),
        page: _page,
      );
      var items = res.items;
      if (appState.settings.hasWebshareCreds && items.isNotEmpty) {
        items = await appState.webshare
            .enrichLanguagesParallel(appState.settings, items);
      }
      if (!mounted) return;
      setState(() {
        _mediaResults = append ? [..._mediaResults, ...items] : items;
        _page++;
        _hasNext = res.hasNext;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _runSearch({bool append = false}) async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    final appState = AppStateScope.of(context);

    if (!append) {
      FocusScope.of(context).unfocus();
      await appState.addSearchHistory(_mode, q);
      if (!mounted) return;
      setState(() {
        _activeGenre = null;
        _page = 1;
        _mediaResults = [];
        _peopleResults = [];
        _hasNext = false;
        _error = null;
      });
    }

    setState(() => _loading = true);
    try {
      if (_mode == 'person') {
        final people = await appState.tmdb.searchPeople(appState.settings, q);
        if (!mounted) return;
        setState(() {
          _peopleResults = people;
          _hasNext = false;
          _loading = false;
        });
      } else {
        final res = await appState.tmdb.searchMedia(
          appState.settings,
          mode: _mode,
          query: q,
          page: _page,
        );
        var items = res.items;
        if (appState.settings.hasWebshareCreds && items.isNotEmpty) {
          items = await appState.webshare
              .enrichLanguagesParallel(appState.settings, items);
        }
        if (!mounted) return;
        setState(() {
          _mediaResults = append ? [..._mediaResults, ...items] : items;
          _page++;
          _hasNext = res.hasNext;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _deleteHistoryItem(AppState appState, int idx) async {
    HapticFeedback.selectionClick();
    appState.searchHistory.removeAt(idx);
    await appState.storage.saveSearchHistory(appState.searchHistory);
    if (mounted) setState(() {});
  }

  Widget _staggerReveal(int idx, Widget child) {
    final delayMs = 200 + (idx % 9) * 28;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: delayMs),
      curve: Curves.easeOutQuart,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1.0 - t) * 12),
          child: c,
        ),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final posterCols = isLandscape ? 5 : 3;
    final genreCols = isLandscape ? 4 : 2;
    final hasResults =
        _mediaResults.isNotEmpty || _peopleResults.isNotEmpty;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.search,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Hledat filmy, seriály, herce...',
                hintStyle: const TextStyle(color: NetflixTheme.textMuted),
                prefixIcon:
                    const Icon(Icons.search_rounded, color: Colors.white70),
                suffixIcon: (_ctrl.text.isNotEmpty || _activeGenre != null)
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded,
                            color: Colors.white70),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() {
                            _activeGenre = null;
                            _mediaResults = [];
                            _peopleResults = [];
                            _error = null;
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: NetflixTheme.bgElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _runSearch(append: false),
            ),
          ),
          if (_activeGenre != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ActionChip(
                avatar: const Icon(Icons.arrow_back_rounded,
                    color: Colors.white, size: 16),
                label: Text(_activeGenre!.name,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
                backgroundColor: NetflixTheme.netflixRed,
                side: BorderSide.none,
                onPressed: () => setState(() {
                  _activeGenre = null;
                  _mediaResults = [];
                }),
              ),
            )
          else
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _modeChip('multi', 'Vše'),
                  const SizedBox(width: 8),
                  _modeChip('movie', 'Filmy'),
                  const SizedBox(width: 8),
                  _modeChip('tv', 'Seriály'),
                  const SizedBox(width: 8),
                  _modeChip('person', 'Herci / Režiséři'),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutQuart,
              child: _loading && !hasResults
                  ? GridView.builder(
                      key: const ValueKey('search_loading'),
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: posterCols,
                        childAspectRatio: 0.66,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: 12,
                      itemBuilder: (_, __) => const ShimmerSkeleton(),
                    )
                  : _error != null && !hasResults
                      ? Center(
                          key: const ValueKey('search_error'),
                          child: Text(_error!,
                              style: const TextStyle(
                                  color: NetflixTheme.textSecondary)),
                        )
                      : !hasResults
                          ? KeyedSubtree(
                              key: const ValueKey('search_genres_view'),
                              child: _buildHistoryAndGenres(appState, genreCols),
                            )
                          : _mode == 'person'
                              ? GridView.builder(
                                  key: const ValueKey('search_people_grid'),
                                  physics: const BouncingScrollPhysics(),
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 114),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: posterCols,
                                    childAspectRatio: 0.72,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 16,
                                  ),
                                  itemCount: _peopleResults.length,
                                  itemBuilder: (context, idx) {
                                    final p = _peopleResults[idx];
                                    return _staggerReveal(
                                      idx,
                                      GestureDetector(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => PersonScreen(
                                                personId: p.id,
                                                initialName: p.name,
                                              ),
                                            ),
                                          );
                                        },
                                        child: Column(
                                          children: [
                                            AspectRatio(
                                              aspectRatio: 1,
                                              child: ClipOval(
                                                child: p.poster.isNotEmpty
                                                    ? CachedNetworkImage(
                                                        imageUrl: p.poster,
                                                        memCacheWidth: 260,
                                                        fit: BoxFit.cover,
                                                      )
                                                    : Container(
                                                        color: NetflixTheme
                                                            .bgElevated,
                                                        child: const Icon(
                                                            Icons.person,
                                                            size: 40),
                                                      ),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              p.name,
                                              textAlign: TextAlign.center,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12,
                                              ),
                                            ),
                                            Text(
                                              p.department,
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
                                )
                              : GridView.builder(
                                  key: ValueKey(
                                      'search_media_grid_${_activeGenre?.id ?? _mode}'),
                                  controller: _scroll,
                                  physics: const BouncingScrollPhysics(),
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 4, 16, 114),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: posterCols,
                                    childAspectRatio: 0.66,
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 12,
                                  ),
                                  itemCount:
                                      _mediaResults.length + (_loading ? 3 : 0),
                                  itemBuilder: (context, idx) {
                                    if (idx >= _mediaResults.length) {
                                      return const ShimmerSkeleton();
                                    }
                                    final it = _mediaResults[idx];
                                    final heroTag =
                                        'search_${_activeGenre?.id ?? _mode}_${idx}_${it.uniqueKey}';
                                    return _staggerReveal(
                                      idx,
                                      MediaCard(
                                        item: it,
                                        portrait: true,
                                        heroTag: heroTag,
                                        onTap: () => showTitleDetailModal(
                                          context,
                                          it.mediaType,
                                          it.id,
                                          fallback: it,
                                          heroTag: heroTag,
                                        ),
                                      ),
                                    );
                                  },
                                ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip(String mode, String label) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _mode = mode);
        if (_ctrl.text.trim().isNotEmpty) {
          _runSearch(append: false);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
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

  Widget _buildHistoryAndGenres(AppState appState, int genreCols) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 114),
      children: [
        if (appState.searchHistory.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Nedávná hledání',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              TextButton(
                onPressed: () => appState.clearSearchHistory(),
                child: const Text('Vymazat vše',
                    style: TextStyle(
                        color: NetflixTheme.textSecondary, fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(appState.searchHistory.length, (i) {
              final h = appState.searchHistory[i];
              final q = h['query'] ?? '';
              final m = h['mode'] ?? 'multi';
              return InputChip(
                label: Text(q),
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
                backgroundColor: NetflixTheme.bgElevated,
                deleteIcon: const Icon(Icons.close_rounded,
                    size: 16, color: Colors.white60),
                onDeleted: () => _deleteHistoryItem(appState, i),
                side: const BorderSide(color: NetflixTheme.borderSubtle),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                onPressed: () {
                  setState(() => _mode = m);
                  _ctrl.text = q;
                  _runSearch(append: false);
                },
              );
            }),
          ),
          const SizedBox(height: 22),
        ],
        const Text(
          'Procházet žánry',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 17.5,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: genreCols,
            childAspectRatio: 2.05,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: _genreTiles.length,
          itemBuilder: (_, idx) {
            final g = _genreTiles[idx];
            return GestureDetector(
              onTap: () => _openGenre(g),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: g.colors,
                  ),
                ),
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: Text(
                        g.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Icon(
                        g.icon,
                        color: Colors.white.withValues(alpha: 0.35),
                        size: 32,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
