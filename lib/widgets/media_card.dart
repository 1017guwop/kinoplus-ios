import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

class MediaCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final watched = item.id > 0 && appState.isWatched(item.mediaType, item.id);
    final imgUrl = portrait ? item.bestPoster : item.bestBackdrop;
    final isCsfd = item.csfdStation.isNotEmpty;
    final isLive = item.csfdStatus == 'live';

    final aspect = portrait ? (2 / 3) : (16 / 9);

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      onLongPress: onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onLongPress!();
            },
      child: SizedBox(
        width: width,
        child: AspectRatio(
          aspectRatio: aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              decoration: BoxDecoration(
                color: NetflixTheme.bgCard,
                border: Border.all(color: NetflixTheme.borderSubtle),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imgUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: imgUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: portrait ? 320 : 520,
                      placeholder: (_, __) => Container(color: NetflixTheme.bgCard),
                      errorWidget: (_, __, ___) => Image.asset(
                        'assets/fanart.jpg',
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Image.asset('assets/fanart.jpg', fit: BoxFit.cover),

                  // Spodní přechod pro čitelnost štítků
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.32),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.88),
                          ],
                          stops: const [0.0, 0.42, 1.0],
                        ),
                      ),
                    ),
                  ),

                  // Horní levé jazykové štítky (CZ / CZ+Tit / SK)
                  if (item.langTags.isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      right: 6,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: item.langTags.take(2).map((tag) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: NetflixTheme.badgeBackground(tag),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                color: NetflixTheme.badgeTextColor(tag),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                  // Zhlédnuto badge (vpravo nahoře)
                  if (watched && !isCsfd)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: NetflixTheme.matchGreen.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '✓',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),

                  // ČSFD stanice nahoře vpravo
                  if (isCsfd)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.white24, width: 0.6),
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

                  // Spodní titulek + ČSFD Live / rozkoukaný progress
                  Positioned(
                    left: 7,
                    right: 7,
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
                        if (!portrait || imgUrl.isEmpty || isCsfd || showProgress)
                          Text(
                            item.title +
                                ((item.mediaType == 'tv' &&
                                        item.season != null &&
                                        item.episode != null)
                                    ? ' • S${item.season.toString().padLeft(2, '0')}E${item.episode.toString().padLeft(2, '0')}'
                                    : ''),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                              shadows: [
                                Shadow(color: Colors.black, blurRadius: 6),
                              ],
                            ),
                          ),
                        if (isLive) ...[
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (item.csfdPct / 100.0).clamp(0.0, 1.0),
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  NetflixTheme.netflixRed),
                            ),
                          ),
                        ] else if (showProgress &&
                            item.resumeDurationSec > 0 &&
                            item.resumePositionSec > 0) ...[
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (item.resumePositionSec /
                                      item.resumeDurationSec)
                                  .clamp(0.02, 1.0),
                              minHeight: 3,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(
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
    );
  }
}
