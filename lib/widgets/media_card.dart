import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

class MediaCard extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double width;
  final bool portrait;
  final bool showProgress;

  const MediaCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.width = 122,
    this.portrait = true,
    this.showProgress = false,
  });

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = widget.item;
    final watched = item.id > 0 && appState.isWatched(item.mediaType, item.id);
    final imgUrl = widget.portrait ? item.bestPoster : item.bestBackdrop;
    final isCsfd = item.csfdStation.isNotEmpty;
    final isLive = item.csfdStatus == 'live';
    final aspect = widget.portrait ? (2 / 3) : (16 / 9);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: widget.width,
          child: AspectRatio(
            aspectRatio: aspect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                color: NetflixTheme.bgCard,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imgUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: imgUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: widget.portrait ? 340 : 540,
                        placeholder: (_, __) =>
                            Container(color: NetflixTheme.bgCard),
                        errorWidget: (_, __, ___) => Image.asset(
                          'assets/fanart.jpg',
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      Image.asset('assets/fanart.jpg', fit: BoxFit.cover),

                    // Jemný spodní stín pouze u ČSFD nebo rozkoukaných karet
                    if (!widget.portrait ||
                        imgUrl.isEmpty ||
                        isCsfd ||
                        widget.showProgress)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.84),
                              ],
                              stops: const [0.48, 1.0],
                            ),
                          ),
                        ),
                      ),

                    // Vkusný malý odznak jazyka v levém horním rohu
                    if (item.langTags.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2.5),
                          decoration: BoxDecoration(
                            color:
                                NetflixTheme.badgeBackground(item.langTags.first),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            item.langTags.first,
                            style: TextStyle(
                              color: NetflixTheme.badgeTextColor(
                                  item.langTags.first),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),

                    // Minimalistické označení zhlédnutého titulu
                    if (watched && !isCsfd)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color:
                                NetflixTheme.matchGreen.withValues(alpha: 0.94),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            color: Colors.black,
                            size: 12,
                          ),
                        ),
                      ),

                    // ČSFD stanice a čas nahoře vpravo
                    if (isCsfd)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (item.csfdStationLogo.isNotEmpty) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: Container(
                                    color: Colors.white,
                                    padding: const EdgeInsets.all(1),
                                    child: CachedNetworkImage(
                                      imageUrl: item.csfdStationLogo,
                                      height: 11,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text(
                                item.csfdStart,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Spodní titulek pouze tam, kde je potřeba (ČSFD, 16:9 nebo Rozkoukané)
                    if (!widget.portrait ||
                        imgUrl.isEmpty ||
                        isCsfd ||
                        widget.showProgress)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 7,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isLive)
                              Container(
                                margin: const EdgeInsets.only(bottom: 3),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 2),
                                decoration: BoxDecoration(
                                  color: NetflixTheme.netflixRed,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'PRÁVĚ BĚŽÍ',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            Text(
                              item.title +
                                  ((item.mediaType == 'tv' &&
                                          item.season != null &&
                                          item.episode != null)
                                      ? ' • S${item.season.toString().padLeft(2, '0')}E${item.episode.toString().padLeft(2, '0')}'
                                      : ''),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                              ),
                            ),
                            if (isLive) ...[
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: (item.csfdPct / 100.0).clamp(0.0, 1.0),
                                  minHeight: 3,
                                  backgroundColor: Colors.white24,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                          NetflixTheme.netflixRed),
                                ),
                              ),
                            ] else if (widget.showProgress &&
                                item.resumeDurationSec > 0 &&
                                item.resumePositionSec > 0) ...[
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: (item.resumePositionSec /
                                          item.resumeDurationSec)
                                      .clamp(0.02, 1.0),
                                  minHeight: 3,
                                  backgroundColor: Colors.white24,
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                          NetflixTheme.netflixRed),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
