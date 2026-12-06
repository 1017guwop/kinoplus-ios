import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';

class NewsHotScreen extends StatefulWidget {
  const NewsHotScreen({super.key});

  @override
  State<NewsHotScreen> createState() => _NewsHotScreenState();
}

class _NewsHotScreenState extends State<NewsHotScreen> {
  int _segment = 0; // 0 = Trendy, 1 = Novinky, 2 = ČSFD TV tipy dne

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final List<MediaItem> items = _segment == 0
        ? appState.trending
        : (_segment == 1 ? appState.newReleases : appState.csfdTips);
    final cols = _segment == 2 ? (isLandscape ? 3 : 2) : (isLandscape ? 5 : 3);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Novinky a oblíbené',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: Colors.white,
                  ),
                ),
                if (_segment == 2)
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      appState.refreshCsfd();
                    },
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _segChip(0, Icons.trending_up_rounded, 'Trendy'),
                const SizedBox(width: 8),
                _segChip(1, Icons.movie_filter_outlined, 'Novinky'),
                const SizedBox(width: 8),
                _segChip(2, Icons.live_tv_rounded, 'ČSFD TV tipy dne'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutQuart,
              child: appState.loadingHome && items.isEmpty
                  ? GridView.builder(
                      key: ValueKey('news_shimmer_$_segment'),
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        childAspectRatio: _segment == 2 ? 1.58 : 0.66,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: 12,
                      itemBuilder: (_, __) => ShimmerSkeleton(
                        aspectRatio: _segment == 2 ? 16 / 9 : 2 / 3,
                      ),
                    )
                  : items.isEmpty
                      ? Center(
                          key: ValueKey('news_empty_$_segment'),
                          child: Text(
                            _segment == 2
                                ? 'Žádné TV tipy zatím nejsou načteny.'
                                : 'Zadejte TMDB API klíč v Nastavení.',
                            style: const TextStyle(
                                color: NetflixTheme.textSecondary),
                          ),
                        )
                      : RefreshIndicator(
                          key: ValueKey('news_grid_$_segment'),
                          color: NetflixTheme.netflixRed,
                          backgroundColor: NetflixTheme.bgElevated,
                          onRefresh: () => _segment == 2
                              ? appState.refreshCsfd()
                              : appState.loadHome(forceRefresh: true),
                          child: GridView.builder(
                            physics: const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 114),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              childAspectRatio: _segment == 2 ? 1.58 : 0.66,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 12,
                            ),
                            itemCount: items.length,
                            itemBuilder: (context, idx) {
                              final it = items[idx];
                              final heroTag =
                                  'news_${_segment}_${idx}_${it.uniqueKey}';
                              return MediaCard(
                                item: it,
                                portrait: _segment != 2,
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _segChip(int idx, IconData icon, String label) {
    final active = _segment == idx;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _segment = idx);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.white : NetflixTheme.borderSubtle,
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 15, color: active ? Colors.black : Colors.white70),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.black : Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
