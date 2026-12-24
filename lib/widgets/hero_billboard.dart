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
    // Výška podle 2. fotky (~540–575 px včetně topPad), pod tlačítky vykukuje TOP 10 Právě letí
    final double heroHeight = isLandscape
        ? (topPad + 260.0)
        : (mq.size.height * 0.65).clamp(535.0, 575.0);

    return RepaintBoundary(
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
                // Na Domů vždy svislý plakát na výšku (posterUrl), širokoúhlý zůstává jen na Detailu
                final imgUrl = item.bestPoster;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    AppHaptics.light();
                    widget.onInfo(item, heroTag);
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Svislý plakát s čistým plynulým spodním fade přechodem
                      Positioned.fill(
                        child: ShaderMask(
                          shaderCallback: (rect) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white,
                              Colors.white,
                              Color(0xD9FFFFFF),
                              Color(0x4DFFFFFF),
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.50, 0.68, 0.85, 1.0],
                          ).createShader(rect),
                          blendMode: BlendMode.dstIn,
                          child: ClipRect(
                            child: AnimatedBuilder(
                              animation: _pageCtrl,
                              builder: (_, child) => Transform.translate(
                                offset: Offset(_deltaForIndex(idx) * 18.0, 0),
                                child: child,
                              ),
                              child: Transform.scale(
                                scale: 1.03,
                                alignment: Alignment.topCenter,
                                child: SizedBox.expand(
                                  child: imgUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: imgUrl,
                                          fit: BoxFit.cover,
                                          alignment: Alignment.topCenter,
                                          memCacheWidth: 900,
                                          maxWidthDiskCache: 900,
                                          filterQuality: FilterQuality.low,
                                          fadeInDuration: const Duration(
                                            milliseconds: 160,
                                          ),
                                          errorWidget: (_, __, ___) =>
                                              Image.asset(
                                            'assets/fanart.jpg',
                                            fit: BoxFit.cover,
                                            alignment: Alignment.center,
                                            cacheWidth: 900,
                                            filterQuality: FilterQuality.low,
                                          ),
                                        )
                                      : Image.asset(
                                          'assets/fanart.jpg',
                                          fit: BoxFit.cover,
                                          alignment: Alignment.center,
                                          cacheWidth: 900,
                                          filterQuality: FilterQuality.low,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Výraznější a vyšší spodní ztmavení od nad polovinou plakátu pro maximální kontrast loga i tlačítek
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: const Alignment(0.0, -0.15),
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.72),
                                  const Color(0xFF0A0A0C),
                                ],
                                stops: const [0.0, 0.55, 0.84],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Jemné a krátké horní ztmavení pod stavovým řádkem (hodiny, signál, baterie)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 108,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.65),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Logo, metadata a tlačítka na původní pozici
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 12,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _pageCtrl,
                              builder: (_, child) => Transform.translate(
                                offset: Offset(-_deltaForIndex(idx) * 12.0, 0),
                                child: child,
                              ),
                              child: item.clearlogo.isNotEmpty
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 265,
                                        maxHeight: 86,
                                      ),
                                      child: CachedNetworkImage(
                                        imageUrl: item.clearlogo,
                                        fit: BoxFit.contain,
                                        memCacheWidth: 560,
                                        maxWidthDiskCache: 640,
                                        filterQuality: FilterQuality.medium,
                                        fadeInDuration: const Duration(
                                          milliseconds: 140,
                                        ),
                                        errorWidget: (_, __, ___) =>
                                            _HeroTextFallback(item.title),
                                      ),
                                    )
                                  : _HeroTextFallback(item.title),
                            ),
                            const SizedBox(height: 8),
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
                            const SizedBox(height: 12),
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
                                      height: 48,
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
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      height: 48,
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
                                          AnimatedSwitcher(
                                            duration: const Duration(
                                              milliseconds: 240,
                                            ),
                                            switchInCurve: Curves.easeOutBack,
                                            switchOutCurve: Curves.easeInCubic,
                                            transitionBuilder: (child, anim) =>
                                                FadeTransition(
                                              opacity: anim,
                                              child: ScaleTransition(
                                                scale: anim,
                                                child: child,
                                              ),
                                            ),
                                            child: Icon(
                                              inWl
                                                  ? CupertinoIcons.checkmark_alt
                                                  : CupertinoIcons.plus,
                                              key: ValueKey('hero_wl_ic_$inWl'),
                                              color: Colors.white,
                                              size: 18,
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          AnimatedSwitcher(
                                            duration: const Duration(
                                              milliseconds: 240,
                                            ),
                                            switchInCurve: Curves.easeOutCubic,
                                            switchOutCurve: Curves.easeInCubic,
                                            transitionBuilder: (child, anim) =>
                                                FadeTransition(
                                              opacity: anim,
                                              child: ScaleTransition(
                                                scale: Tween<double>(
                                                  begin: 0.92,
                                                  end: 1.0,
                                                ).animate(anim),
                                                child: child,
                                              ),
                                            ),
                                            child: Text(
                                              inWl ? 'V seznamu' : 'Můj seznam',
                                              key: ValueKey('hero_wl_tx_$inWl'),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                                letterSpacing: -0.2,
                                                decoration: TextDecoration.none,
                                              ),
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
              padding: const EdgeInsets.only(top: 4, bottom: 2),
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
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: Colors.white,
        decoration: TextDecoration.none,
        shadows: [
          Shadow(color: Colors.black54, blurRadius: 16),
        ],
      ),
    );
  }
}