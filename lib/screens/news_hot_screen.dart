import 'package:flutter/cupertino.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_card.dart';
import '../widgets/profile_header_actions.dart';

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

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Novinky a oblíbené',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Color(0xFFFFFFFF),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isCsfd) ...[
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.refresh,
                          size: 38,
                          iconSize: 17,
                          shareBackdrop: true,
                          onTap: () {
                            AppHaptics.light();
                            appState.refreshCsfd();
                          },
                        ),
                        const SizedBox(width: 10),
                      ],
                      const ProfileHeaderActions(),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0x14FFFFFF),
                    width: 0.5,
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
                appState,
                items,
                cols,
                isCsfd,
                bottomPad,
              ),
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
                : 'Zadejte TMDB API klíč v Nastavení účtu.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 15,
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.none,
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
          AppHaptics.selection();
          setState(() => _segment = idx);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFFFFFFF)
                : CupertinoColors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active
                    ? const Color(0xFF000000)
                    : const Color(0xFF8E8E93),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active
                        ? const Color(0xFF000000)
                        : const Color(0xFFFFFFFF),
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    fontSize: 12.5,
                    letterSpacing: -0.2,
                    decoration: TextDecoration.none,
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