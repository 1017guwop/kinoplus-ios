import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:palette_generator/palette_generator.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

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
  late final PageController _pageCtrl = PageController(viewportFraction: 1.0);
  int _activeIndex = 0;
  double _pageOffset = 0.0;
  final Map<int, Color> _paletteCache = {};
  Color _ambientColor = const Color(0xFF23131A);

  @override
  void initState() {
    super.initState();
    _pageCtrl.addListener(() {
      if (!mounted) return;
      setState(() => _pageOffset = _pageCtrl.page ?? 0.0);
    });
    _extractPaletteForIndex(0);
  }

  @override
  void didUpdateWidget(covariant HeroBillboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length ||
        (widget.items.isNotEmpty &&
            oldWidget.items.isNotEmpty &&
            oldWidget.items.first.id != widget.items.first.id)) {
      _extractPaletteForIndex(_activeIndex.clamp(0, widget.items.length - 1));
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _extractPaletteForIndex(int idx) async {
    if (idx < 0 || idx >= widget.items.length) return;
    final item = widget.items[idx];
    if (_paletteCache.containsKey(item.id)) {
      if (mounted) setState(() => _ambientColor = _paletteCache[item.id]!);
      return;
    }
    final url = item.bestPoster;
    if (url.isEmpty) return;
    try {
      final pal = await PaletteGenerator.fromImageProvider(
        CachedNetworkImageProvider(url),
        maximumColorCount: 8,
      );
      if (!mounted) return;
      final c = pal.darkVibrantColor?.color ??
          pal.vibrantColor?.color ??
          pal.dominantColor?.color;
      if (c != null) {
        final toned = c.withValues(alpha: 0.72);
        _paletteCache[item.id] = toned;
        if (_activeIndex == idx) {
          setState(() => _ambientColor = toned);
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final topPad = mq.padding.top;
    final isLandscape = mq.size.width > mq.size.height;
    final heroHeight = isLandscape ? 300.0 : 445.0;

    return RepaintBoundary(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _ambientColor,
              _ambientColor.withValues(alpha: 0.28),
              NetflixTheme.bgBlack,
            ],
            stops: const [0.0, 0.56, 1.0],
          ),
        ),
        padding: EdgeInsets.only(top: topPad + 102, bottom: 2),
        child: Column(
          children: [
            SizedBox(
              height: heroHeight,
              child: PageView.builder(
                controller: _pageCtrl,
                physics: const BouncingScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (idx) {
                  HapticFeedback.selectionClick();
                  setState(() => _activeIndex = idx);
                  _extractPaletteForIndex(idx);
                },
                itemBuilder: (context, idx) {
                  final item = widget.items[idx];
                  final heroTag = 'hero_${idx}_${item.uniqueKey}';
                  final delta = (idx - _pageOffset).clamp(-1.0, 1.0);
                  final inWl = appState.isInWatchlist(item.mediaType, item.id);
                  final imgUrl = isLandscape
                      ? item.bestBackdrop
                      : (item.poster.isNotEmpty
                          ? item.poster
                          : item.bestBackdrop);

                  return Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: isLandscape ? 48 : 18),
                    child: _IosPressCard(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        widget.onInfo(item, heroTag);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                            width: 0.8,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Transform.translate(
                              offset: Offset(delta * 34, 0),
                              child: Transform.scale(
                                scale: 1.08,
                                child: Hero(
                                  tag: heroTag,
                                  child: imgUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: imgUrl,
                                          fit: BoxFit.cover,
                                          memCacheWidth:
                                              isLandscape ? 960 : 640,
                                          fadeInDuration: const Duration(
                                              milliseconds: 220),
                                          errorWidget: (_, __, ___) =>
                                              Image.asset(
                                            'assets/fanart.jpg',
                                            fit: BoxFit.cover,
                                          ),
                                        )
                                      : Image.asset('assets/fanart.jpg',
                                          fit: BoxFit.cover),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.72),
                                      Colors.black.withValues(alpha: 0.96),
                                    ],
                                    stops: const [0.42, 0.76, 1.0],
                                  ),
                                ),
                              ),
                            ),
                            if (item.langTags.isNotEmpty)
                              Positioned(
                                top: 12,
                                left: 12,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: NetflixTheme.badgeBackground(
                                        item.langTags.first),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    item.langTags.first,
                                    style: TextStyle(
                                      color: NetflixTheme.badgeTextColor(
                                          item.langTags.first),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 16,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.translate(
                                    offset: Offset(-delta * 16, 0),
                                    child: item.clearlogo.isNotEmpty
                                        ? ConstrainedBox(
                                            constraints: const BoxConstraints(
                                                maxWidth: 235, maxHeight: 68),
                                            child: CachedNetworkImage(
                                              imageUrl: item.clearlogo,
                                              fit: BoxFit.contain,
                                              memCacheWidth: 480,
                                              errorWidget: (_, __, ___) => Text(
                                                item.title,
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 27,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.6,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          )
                                        : Text(
                                            item.title,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 27,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.6,
                                              color: Colors.white,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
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
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _HeroActionButton(
                                          backgroundColor: Colors.white,
                                          foregroundColor: Colors.black,
                                          icon: CupertinoIcons.play_fill,
                                          label: 'Přehrát',
                                          onTap: () {
                                            HapticFeedback.mediumImpact();
                                            widget.onPlay(item, heroTag);
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: _HeroActionButton(
                                          backgroundColor: Colors.white
                                              .withValues(alpha: 0.16),
                                          foregroundColor: Colors.white,
                                          icon: inWl
                                              ? CupertinoIcons.checkmark_alt
                                              : CupertinoIcons.plus,
                                          label:
                                              inWl ? 'V seznamu' : 'Můj seznam',
                                          onTap: () {
                                            HapticFeedback.lightImpact();
                                            appState.toggleWatchlist(item);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (widget.items.length > 1) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.items.length, (i) {
                  final active = i == _activeIndex;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: active ? 20 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active ? Colors.white : Colors.white24,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  );
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IosPressCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _IosPressCard({required this.child, required this.onTap});

  @override
  State<_IosPressCard> createState() => _IosPressCardState();
}

class _IosPressCardState extends State<_IosPressCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _HeroActionButton extends StatefulWidget {
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _HeroActionButton({
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_HeroActionButton> createState() => _HeroActionButtonState();
}

class _HeroActionButtonState extends State<_HeroActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: widget.backgroundColor,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, color: widget.foregroundColor, size: 19),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: TextStyle(
                  color: widget.foregroundColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}