import 'dart:async';
import 'package:flutter/cupertino.dart';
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
    _GenreTile(28, 'Akční', [Color(0xFFB91C1C), Color(0xFF450A0A)],
        CupertinoIcons.flame_fill),
    _GenreTile(878, 'Sci-Fi', [Color(0xFF1D4ED8), Color(0xFF0F172A)],
        CupertinoIcons.sparkles),
    _GenreTile(35, 'Komedie', [Color(0xFFD97706), Color(0xFF451A03)],
        CupertinoIcons.smiley_fill),
    _GenreTile(27, 'Horory', [Color(0xFF7E22CE), Color(0xFF1E1B4B)],
        CupertinoIcons.moon_stars_fill),
    _GenreTile(53, 'Thrillery', [Color(0xFF0F766E), Color(0xFF042F2E)],
        CupertinoIcons.eye_fill),
    _GenreTile(16, 'Animované', [Color(0xFFDB2777), Color(0xFF500724)],
        CupertinoIcons.wand_stars),
    _GenreTile(80, 'Krimi', [Color(0xFF475569), Color(0xFF0F172A)],
        CupertinoIcons.shield_lefthalf_fill),
    _GenreTile(12, 'Dobrodružné', [Color(0xFF15803D), Color(0xFF052E16)],
        CupertinoIcons.compass_fill),
    _GenreTile(14, 'Fantasy', [Color(0xFF6D28D9), Color(0xFF2E1065)],
        CupertinoIcons.bolt_fill),
    _GenreTile(10749, 'Romantické', [Color(0xFFE11D48), Color(0xFF4C0519)],
        CupertinoIcons.heart_fill),
  ];

  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _debounce;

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
    _debounce?.cancel();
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
        _runSearch(append: true, recordHistory: false);
      }
    }
  }

  void _onQueryChanged(String val) {
    setState(() {});
    _debounce?.cancel();
    final q = val.trim();
    if (q.isEmpty) {
      setState(() {
        _mediaResults = [];
        _peopleResults = [];
        _error = null;
        _hasNext = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _runSearch(append: false, recordHistory: false);
    });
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

  Future<void> _runSearch({
    bool append = false,
    bool recordHistory = true,
  }) async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    final appState = AppStateScope.of(context);

    if (!append) {
      if (recordHistory) {
        FocusScope.of(context).unfocus();
        await appState.addSearchHistory(_mode, q);
      }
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

  void _clearSearch() {
    _debounce?.cancel();
    HapticFeedback.lightImpact();
    _ctrl.clear();
    setState(() {
      _activeGenre = null;
      _mediaResults = [];
      _peopleResults = [];
      _error = null;
      _hasNext = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final bottomPad = mq.padding.bottom;
    final posterCols = isLandscape ? 5 : 3;
    final genreCols = isLandscape ? 4 : 2;
    final hasResults =
        _mediaResults.isNotEmpty || _peopleResults.isNotEmpty;

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: CupertinoTextField(
                controller: _ctrl,
                textInputAction: TextInputAction.search,
                placeholder: 'Hledat filmy, seriály, herce...',
                placeholderStyle: const TextStyle(
                  color: NetflixTheme.textMuted,
                  fontSize: 15,
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                ),
                cursorColor: NetflixTheme.netflixRed,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                decoration: BoxDecoration(
                  color: NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: NetflixTheme.borderSubtle,
                    width: 0.7,
                  ),
                ),
                prefix: const Padding(
                  padding: EdgeInsets.only(left: 12),
                  child: Icon(
                    CupertinoIcons.search,
                    color: NetflixTheme.textSecondary,
                    size: 19,
                  ),
                ),
                suffix: (_ctrl.text.isNotEmpty || _activeGenre != null)
                    ? GestureDetector(
                        onTap: _clearSearch,
                        child: const Padding(
                          padding: EdgeInsets.only(right: 11),
                          child: Icon(
                            CupertinoIcons.clear_thick_circled,
                            color: NetflixTheme.textMuted,
                            size: 18,
                          ),
                        ),
                      )
                    : null,
                onChanged: _onQueryChanged,
                onSubmitted: (_) {
                  _debounce?.cancel();
                  _runSearch(append: false, recordHistory: true);
                },
              ),
            ),
            if (_activeGenre != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    setState(() {
                      _activeGenre = null;
                      _mediaResults = [];
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: NetflixTheme.netflixRed,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(CupertinoIcons.chevron_back,
                            color: Colors.white, size: 15),
                        const SizedBox(width: 4),
                        Text(
                          _activeGenre!.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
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
              child: _buildActiveSearchBody(
                  appState, hasResults, posterCols, genreCols, bottomPad),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveSearchBody(
    AppState appState,
    bool hasResults,
    int posterCols,
    int genreCols,
    double bottomPad,
  ) {
    final double gridBottomPad =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();
    const double posterRatio = 2.0 / 3.0;

    if (_loading && !hasResults) {
      return GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, gridBottomPad),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: posterCols,
          childAspectRatio: posterRatio,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
        ),
        itemCount: 12,
        itemBuilder: (_, __) => const ShimmerSkeleton(),
      );
    }

    if (_error != null && !hasResults) {
      return Center(
        child: Text(_error!,
            style: const TextStyle(color: NetflixTheme.textSecondary)),
      );
    }

    if (!hasResults) {
      return _buildHistoryAndGenres(appState, genreCols, gridBottomPad);
    }

    if (_mode == 'person') {
      return GridView.builder(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, gridBottomPad),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: posterCols,
          childAspectRatio: 0.72,
          crossAxisSpacing: 12,
          mainAxisSpacing: 16,
        ),
        itemCount: _peopleResults.length,
        itemBuilder: (context, idx) {
          final p = _peopleResults[idx];
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              if (_ctrl.text.trim().isNotEmpty) {
                appState.addSearchHistory(_mode, _ctrl.text.trim());
              }
              Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  fullscreenDialog: true,
                  builder: (_) => PersonScreen(
                    personId: p.id,
                    initialName: p.name,
                  ),
                ),
              );
            },
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (_, c) => PersonInitialsAvatar(
                    name: p.name,
                    imageUrl: p.poster,
                    size: c.maxWidth.clamp(68.0, 112.0).toDouble(),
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
                    fontSize: 12.5,
                  ),
                ),
                Text(
                  p.department,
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
          );
        },
      );
    }

    return GridView.builder(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, gridBottomPad),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: posterCols,
        childAspectRatio: posterRatio,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
      ),
      itemCount: _mediaResults.length + (_loading ? 3 : 0),
      itemBuilder: (context, idx) {
        if (idx >= _mediaResults.length) {
          return const ShimmerSkeleton();
        }
        final it = _mediaResults[idx];
        final heroTag =
            'search_${_activeGenre?.id ?? _mode}_${idx}_${it.uniqueKey}';
        return MediaCard(
          item: it,
          portrait: true,
          heroTag: heroTag,
          onTap: () {
            if (_ctrl.text.trim().isNotEmpty) {
              appState.addSearchHistory(_mode, _ctrl.text.trim());
            }
            showTitleDetailModal(
              context,
              it.mediaType,
              it.id,
              fallback: it,
              heroTag: heroTag,
            );
          },
        );
      },
    );
  }

  Widget _modeChip(String mode, String label) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _mode = mode);
        if (_ctrl.text.trim().isNotEmpty) {
          _runSearch(append: false, recordHistory: false);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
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

  Widget _buildHistoryAndGenres(
    AppState appState,
    int genreCols,
    double gridBottomPad,
  ) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 6, 16, gridBottomPad),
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
                  fontSize: 16.5,
                ),
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  appState.clearSearchHistory();
                },
                child: const Text(
                  'Vymazat vše',
                  style: TextStyle(
                    color: NetflixTheme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(appState.searchHistory.length, (i) {
              final h = appState.searchHistory[i];
              final q = h['query'] ?? '';
              final m = h['mode'] ?? 'multi';
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _mode = m);
                  _ctrl.text = q;
                  _runSearch(append: false, recordHistory: false);
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                  decoration: BoxDecoration(
                    color: NetflixTheme.bgElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: NetflixTheme.borderSubtle,
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        q,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _deleteHistoryItem(appState, i),
                        child: const Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 16,
                          color: NetflixTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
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
                        size: 30,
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