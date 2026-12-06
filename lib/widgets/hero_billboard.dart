import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:palette_generator/palette_generator.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

class HeroBillboard extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onPlay;
  final VoidCallback onInfo;

  const HeroBillboard({
    super.key,
    required this.item,
    required this.onPlay,
    required this.onInfo,
  });

  @override
  State<HeroBillboard> createState() => _HeroBillboardState();
}

class _HeroBillboardState extends State<HeroBillboard> {
  Color _ambientColor = const Color(0xFF281216);

  @override
  void initState() {
    super.initState();
    _extractPalette();
  }

  @override
  void didUpdateWidget(covariant HeroBillboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.bestPoster != widget.item.bestPoster) {
      _extractPalette();
    }
  }

  Future<void> _extractPalette() async {
    final url = widget.item.bestPoster;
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
        setState(() => _ambientColor = c.withValues(alpha: 0.72));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = widget.item;
    final inWl = appState.isInWatchlist(item.mediaType, item.id);
    final posterOrFanart =
        item.poster.isNotEmpty ? item.poster : item.bestBackdrop;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _ambientColor,
            _ambientColor.withValues(alpha: 0.35),
            NetflixTheme.bgBlack,
          ],
          stops: const [0.0, 0.58, 1.0],
        ),
      ),
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 108,
        left: 20,
        right: 20,
        bottom: 18,
      ),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onInfo();
        },
        child: AspectRatio(
          aspectRatio: 0.72,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.16),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.7),
                  blurRadius: 32,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (posterOrFanart.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: posterOrFanart,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) =>
                        Image.asset('assets/fanart.jpg', fit: BoxFit.cover),
                  )
                else
                  Image.asset('assets/fanart.jpg', fit: BoxFit.cover),

                // Netflix iOS spodní tmavý gradient
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.12),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.78),
                          Colors.black.withValues(alpha: 0.96),
                        ],
                        stops: const [0.0, 0.42, 0.75, 1.0],
                      ),
                    ),
                  ),
                ),

                // Jazykové štítky nahoře vlevo
                if (item.langTags.isNotEmpty)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Wrap(
                      spacing: 6,
                      children: item.langTags.map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: NetflixTheme.badgeBackground(tag),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              color: NetflixTheme.badgeTextColor(tag),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),

                // Clearlogo, žánry a tlačítka dole
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item.clearlogo.isNotEmpty)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                              maxWidth: 250, maxHeight: 74),
                          child: CachedNetworkImage(
                            imageUrl: item.clearlogo,
                            fit: BoxFit.contain,
                            errorWidget: (_, __, ___) => Text(
                              item.title,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        )
                      else
                        Text(
                          item.title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                            color: Colors.white,
                          ),
                        ),
                      const SizedBox(height: 8),
                      if (item.genres.isNotEmpty || item.year.isNotEmpty)
                        Text(
                          [
                            if (item.year.isNotEmpty) item.year,
                            ...item.genres.take(3),
                            if (item.rating > 0)
                              '${(item.rating * 10).round()} % shoda',
                          ].join(' • '),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: NetflixTheme.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                widget.onPlay();
                              },
                              icon: const Icon(Icons.play_arrow_rounded,
                                  color: Colors.black, size: 24),
                              label: const Text(
                                'Přehrát',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                appState.toggleWatchlist(item);
                              },
                              icon: Icon(
                                inWl ? Icons.check_rounded : Icons.add_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                              label: Text(
                                inWl ? 'V seznamu' : 'Můj seznam',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    const Color(0xFF2B2B2E).withValues(alpha: 0.92),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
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
          ),
        ),
      ),
    );
  }
}
