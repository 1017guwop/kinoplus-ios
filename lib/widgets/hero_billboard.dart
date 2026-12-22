import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';

class HeroBillboard extends StatefulWidget {
  final List<MediaItem> items;
  final void Function(MediaItem item, String heroTag) onPlay;
  final void Function(MediaItem item, String heroTag) onInfo;

  const HeroBillboard({
    super.key,
    required this.items,
    required this.onPlay,
    required this.onInfo,
  });

  @override
  State<HeroBillboard> createState() => _HeroBillboardState();
}

class _HeroBillboardState extends State<HeroBillboard> {
  static const Color _darkText = Color(0xFF0A0A0C);

  late final PageController _pageCtrl = PageController(viewportFraction: 1.0);
  int _activeIndex = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  double _deltaForIndex(int idx) {
    if (!_pageCtrl.hasClients || !_pageCtrl.position.haveDimensions) {
      return 0.0;
    }
    final page = _pageCtrl.page ?? _activeIndex.toDouble();
    return (idx - page).clamp(-1.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final topPad = mq.padding.top;
    final isLandscape = mq.size.width > mq.size.height;
    final double heroHeight = topPad + (isLandscape ? 320.0 : 490.0);

    return RepaintBoundary(
      child: ColoredBox(
        color: NetflixTheme.bgBlack,
        child: Column(
          children: [
            SizedBox(
              height: heroHeight,
              width: double.infinity,
              child: PageView.builder(
                controller: _pageCtrl,
                physics: const BouncingScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (idx) {
                  AppHaptics.selection();
                  if (_activeIndex != idx && mounted) {
                    setState(() => _activeIndex = idx);
                  }
                },
                itemBuilder: (context, idx) {
                  final item = widget.items[idx];
                  final heroTag = 'hero_${idx}_${item.uniqueKey}';
                  final inWl = appState.isInWatchlist(item.mediaType, item.id);
                  final imgUrl = isLandscape
                      ? item.bestBackdrop
                      : (item.poster.isNotEmpty
                          ? item.poster
                          : item.bestBackdrop);

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      AppHaptics.light();
                      widget.onInfo(item, heroTag);
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Parallax animace řízená pouze přes AnimatedBuilder (žádné 120Hz setState!)
                        Positioned.fill(
                          child: ClipRect(
                            child: AnimatedBuilder(
                              animation: _pageCtrl,
                              builder: (_, child) => Transform.translate(
                                offset: Offset(_deltaForIndex(idx) * 20.0, 0),
                                child: child,
                              ),
                              child: Transform.scale(
                                scale: 1.04,
                                alignment: Alignment.center,
                                child: Hero(
                                  tag: heroTag,
                                  child: SizedBox.expand(
                                    child: imgUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: imgUrl,
                                            fit: BoxFit.cover,
                                            alignment: isLandscape
                                                ? Alignment.center
                                                : Alignment.topCenter,
                                            memCacheWidth:
                                                isLandscape ? 1080 : 900,
                                            maxWidthDiskCache: 1080,
                                            filterQuality: FilterQuality.low,
                                            fadeInDuration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            errorWidget: (_, __, ___) =>
                                                Image.asset(
                                              'assets/fanart.jpg',
                                              fit: BoxFit.cover,
                                              alignment: Alignment.center,
                                              cacheWidth: 1080,
                                              filterQuality: FilterQuality.low,
                                            ),
                                          )
                                        : Image.asset(
                                            'assets/fanart.jpg',
                                            fit: BoxFit.cover,
                                            alignment: Alignment.center,
                                            cacheWidth: 1080,
                                            filterQuality: FilterQuality.low,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Plynulý horní a spodní fade přechod do čistě černé
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.70),
                                  Colors.black.withValues(alpha: 0.28),
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.20),
                                  Colors.black.withValues(alpha: 0.72),
                                  Colors.black.withValues(alpha: 0.94),
                                  NetflixTheme.bgBlack,
                                ],
                                stops: const [
                                  0.0,
                                  0.13,
                                  0.26,
                                  0.50,
                                  0.72,
                                  0.89,
                                  1.0,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: 14,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: _pageCtrl,
                                builder: (_, child) => Transform.translate(
                                  offset:
                                      Offset(-_deltaForIndex(idx) * 12.0, 0),
                                  child: child,
                                ),
                                child: item.clearlogo.isNotEmpty
                                    ? ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 270,
                                          maxHeight: 86,
                                        ),
                                        child: CachedNetworkImage(
                                          imageUrl: item.clearlogo,
                                          fit: BoxFit.contain,
                                          memCacheWidth: 540,
                                          maxWidthDiskCache: 600,
                                          filterQuality: FilterQuality.medium,
                                          fadeInDuration: const Duration(
                                            milliseconds: 200,
                                          ),
                                          errorWidget: (_, __, ___) =>
                                              _HeroTextFallback(item.title),
                                        ),
                                      )
                                    : _HeroTextFallback(item.title),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (item.langTags.isNotEmpty) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: NetflixTheme.badgeBackground(
                                          item.langTags.first,
                                        ),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        item.langTags.first,
                                        style: TextStyle(
                                          color: NetflixTheme.badgeTextColor(
                                            item.langTags.first,
                                          ),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Flexible(
                                    child: Text(
                                      [
                                        if (item.year.isNotEmpty) item.year,
                                        ...item.genres.take(2),
                                        if (item.rating > 0)
                                          '${(item.rating * 10).round()} % shoda',
                                      ].join(' • '),
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              // Sjednocená tlačítka s Detailem titulu:
                              // plná bílá pilulka (BorderRadius 28) + hladká tmavá pilulka bez ostrého rámečku
                              Row(
                                children: [
                                  Expanded(
                                    child: LiquidGlassPressable(
                                      pressedScale: 0.95,
                                      onTap: () {
                                        AppHaptics.medium();
                                        widget.onPlay(item, heroTag);
                                      },
                                      haptic: false,
                                      child: Container(
                                        height: 50,
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(28),
                                        ),
                                        child: const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              CupertinoIcons.play_fill,
                                              color: _darkText,
                                              size: 18,
                                            ),
                                            SizedBox(width: 7),
                                            Text(
                                              'Přehrát',
                                              style: TextStyle(
                                                color: _darkText,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 15.5,
                                                letterSpacing: -0.2,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: LiquidGlassPressable(
                                      pressedScale: 0.95,
                                      onTap: () {
                                        AppHaptics.light();
                                        appState.toggleWatchlist(item);
                                      },
                                      haptic: false,
                                      child: Container(
                                        height: 50,
                                        decoration: BoxDecoration(
                                          color: inWl
                                              ? const Color(0xE6282830)
                                              : const Color(0xCC1E1E24),
                                          borderRadius:
                                              BorderRadius.circular(28),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              inWl
                                                  ? CupertinoIcons.checkmark_alt
                                                  : CupertinoIcons.plus,
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 7),
                                            Text(
                                              inWl
                                                  ? 'V seznamu'
                                                  : 'Můj seznam',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                                letterSpacing: -0.2,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (widget.items.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(widget.items.length, (i) {
                    final active = i == _activeIndex;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: active ? 20 : 6,
                      height: 5.5,
                      decoration: BoxDecoration(
                        color: active ? Colors.white : Colors.white24,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeroTextFallback extends StatelessWidget {
  final String title;
  const _HeroTextFallback(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.6,
        color: Colors.white,
        decoration: TextDecoration.none,
        shadows: [
          Shadow(color: Colors.black54, blurRadius: 16),
        ],
      ),
    );
  }
}