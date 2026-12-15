import 'package:flutter/cupertino.dart';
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
  int _segment = 0; // 0 = Trendy, 1 = Novinky, 2 = ČSFD tipy

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final bottomPad = mq.padding.bottom;
    final List<MediaItem> items = _segment == 0
        ? appState.trending
        : (_segment == 1 ? appState.newReleases : appState.csfdTips);
    final isCsfd = _segment == 2;
    final cols = isCsfd ? (isLandscape ? 3 : 2) : (isLandscape ? 5 : 3);

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: SafeArea(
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
                  if (isCsfd)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        appState.refreshCsfd();
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(CupertinoIcons.refresh,
                            color: Colors.white, size: 22),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: NetflixTheme.borderSubtle,
                    width: 0.7,
                  ),
                ),
                child: Row(
                  children: [
                    _segItem(0, CupertinoIcons.flame_fill, 'Trendy'),
                    _segItem(1, CupertinoIcons.film_fill, 'Novinky'),
                    _segItem(2, CupertinoIcons.tv_fill, 'ČSFD tipy'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _buildActiveSegmentBody(
                  appState, items, cols, isCsfd, bottomPad),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveSegmentBody(
    AppState appState,
    List<MediaItem> items,
    int cols,
    bool isCsfd,
    double bottomPad,
  ) {
    final double gridBottomPad =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble();
    final double ratio = (isCsfd ? (16.0 / 9.0) : (2.0 / 3.0)).toDouble();

    if (appState.loadingHome && items.isEmpty) {
      return GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 4, 16, gridBottomPad),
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
      );
    }

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            isCsfd
                ? 'Žádné TV tipy zatím nejsou načteny.'
                : 'Zadejte TMDB API klíč v Nastavení.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: NetflixTheme.textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }

    return CustomScrollView(
      key: ValueKey('news_grid_$_segment'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(
          onRefresh: () => isCsfd
              ? appState.refreshCsfd()
              : appState.loadHome(forceRefresh: true),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, gridBottomPad),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              childAspectRatio: ratio,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, idx) {
                final it = items[idx];
                final heroTag = 'news_${_segment}_${idx}_${it.uniqueKey}';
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
              childCount: items.length,
            ),
          ),
        ),
      ],
    );
  }

  Widget _segItem(int idx, IconData icon, String label) {
    final active = _segment == idx;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _segment = idx);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(9.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? Colors.black : Colors.white70,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.black : Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}