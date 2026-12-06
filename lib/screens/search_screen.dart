import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';
import 'person_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String _mode = 'multi'; // multi | movie | tv | person
  bool _loading = false;
  String? _error;
  List<MediaItem> _mediaResults = [];
  List<PersonSearchItem> _peopleResults = [];
  int _page = 1;
  bool _hasNext = false;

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
      _runSearch(append: true);
    }
  }

  Future<void> _runSearch({bool append = false}) async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    final appState = AppStateScope.of(context);

    if (!append) {
      FocusScope.of(context).unfocus();
      await appState.addSearchHistory(_mode, q);
      setState(() {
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

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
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
                suffixIcon: _ctrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded,
                            color: Colors.white70),
                        onPressed: () {
                          _ctrl.clear();
                          setState(() {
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
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _runSearch(append: false),
            ),
          ),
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
            child: _loading && !hasResults
                ? const Center(
                    child: CircularProgressIndicator(
                        color: NetflixTheme.netflixRed))
                : _error != null && !hasResults
                    ? Center(
                        child: Text(_error!,
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary)),
                      )
                    : !hasResults
                        ? _buildHistoryOrEmpty(appState)
                        : _mode == 'person'
                            ? GridView.builder(
                                physics: const BouncingScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 110),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  childAspectRatio: 0.62,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 12,
                                ),
                                itemCount: _peopleResults.length,
                                itemBuilder: (context, idx) {
                                  final p = _peopleResults[idx];
                                  return GestureDetector(
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => PersonScreen(
                                          personId: p.id,
                                          initialName: p.name,
                                        ),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            child: p.poster.isNotEmpty
                                                ? CachedNetworkImage(
                                                    imageUrl: p.poster,
                                                    width: double.infinity,
                                                    fit: BoxFit.cover,
                                                  )
                                                : Container(
                                                    color:
                                                        NetflixTheme.bgElevated,
                                                    child: const Center(
                                                      child: Icon(Icons.person,
                                                          size: 40),
                                                    ),
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          p.name,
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
                              )
                            : GridView.builder(
                                controller: _scroll,
                                physics: const BouncingScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 4, 16, 110),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  childAspectRatio: 0.65,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                                itemCount:
                                    _mediaResults.length + (_loading ? 1 : 0),
                                itemBuilder: (context, idx) {
                                  if (idx >= _mediaResults.length) {
                                    return const Center(
                                      child: CircularProgressIndicator(
                                          color: NetflixTheme.netflixRed),
                                    );
                                  }
                                  final it = _mediaResults[idx];
                                  return MediaCard(
                                    item: it,
                                    portrait: true,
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

  Widget _modeChip(String mode, String label) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () {
        setState(() => _mode = mode);
        if (_ctrl.text.trim().isNotEmpty) {
          _runSearch(append: false);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? NetflixTheme.netflixRed : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryOrEmpty(AppState appState) {
    if (appState.searchHistory.isEmpty) {
      return const Center(
        child: Text(
          'Zadejte název filmu, seriálu nebo herce.',
          style: TextStyle(color: NetflixTheme.textSecondary),
        ),
      );
    }
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      children: [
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
              child: const Text('Vymazat',
                  style: TextStyle(color: NetflixTheme.textSecondary)),
            ),
          ],
        ),
        ...appState.searchHistory.map((h) {
          final q = h['query'] ?? '';
          final m = h['mode'] ?? 'multi';
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading:
                const Icon(Icons.history_rounded, color: NetflixTheme.textMuted),
            title: Text(q, style: const TextStyle(color: Colors.white)),
            trailing:
                const Icon(Icons.north_west_rounded, color: Colors.white54, size: 18),
            onTap: () {
              setState(() => _mode = m);
              _ctrl.text = q;
              _runSearch(append: false);
            },
          );
        }),
      ],
    );
  }
}
