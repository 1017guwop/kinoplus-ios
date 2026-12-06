import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

class ShimmerSkeleton extends StatefulWidget {
  final double aspectRatio;
  final double borderRadius;

  const ShimmerSkeleton({
    super.key,
    this.aspectRatio = 2 / 3,
    this.borderRadius = 12,
  });

  @override
  State<ShimmerSkeleton> createState() => _ShimmerSkeletonState();
}

class _ShimmerSkeletonState extends State<ShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final v = _ctrl.value * 2 - 1;
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                gradient: LinearGradient(
                  begin: Alignment(v - 1, -0.2),
                  end: Alignment(v + 1, 0.2),
                  colors: const [
                    Color(0xFF131318),
                    Color(0xFF21212A),
                    Color(0xFF131318),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class MediaCard extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double width;
  final bool portrait;
  final bool showProgress;
  final int? rankNumber;
  final String? heroTag;

  const MediaCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.width = 122,
    this.portrait = true,
    this.showProgress = false,
    this.rankNumber,
    this.heroTag,
  });

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _pressed = false;

  String _remainingText(MediaItem item) {
    if (item.resumeDurationSec <= 0) return '';
    final remMin =
        ((item.resumeDurationSec - item.resumePositionSec) / 60).round();
    if (remMin <= 0) return '';
    return 'zbývá $remMin min';
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final item = widget.item;
    final watched = item.id > 0 && appState.isWatched(item.mediaType, item.id);
    final imgUrl = widget.portrait ? item.bestPoster : item.bestBackdrop;
    final isCsfd = item.csfdStation.isNotEmpty;
    final isLive = item.csfdStatus == 'live';
    final aspect = widget.portrait ? (2 / 3) : (16 / 9);
    final hasRank = widget.rankNumber != null;

    Widget imageWidget = imgUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: imgUrl,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 250),
            memCacheWidth: widget.portrait ? 340 : 560,
            placeholder: (_, __) => Container(color: NetflixTheme.bgCard),
            errorWidget: (_, __, ___) => Image.asset(
              'assets/fanart.jpg',
              fit: BoxFit.cover,
            ),
          )
        : Image.asset('assets/fanart.jpg', fit: BoxFit.cover);

    if (widget.heroTag != null) {
      imageWidget = Hero(
        tag: widget.heroTag!,
        child: imageWidget,
      );
    }

    return RepaintBoundary(
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onLongPress!();
              },
        child: AnimatedScale(
          scale: _pressed ? 0.95 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: hasRank ? widget.width + 22 : widget.width,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: hasRank ? 22 : 0,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: AspectRatio(
                    aspectRatio: aspect,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        color: NetflixTheme.bgCard,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            imageWidget,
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
                                        Colors.black.withValues(alpha: 0.88),
                                      ],
                                      stops: const [0.42, 1.0],
                                    ),
                                  ),
                                ),
                              ),
                            if (item.langTags.isNotEmpty)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2.5),
                                  decoration: BoxDecoration(
                                    color: NetflixTheme.badgeBackground(
                                        item.langTags.first),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    item.langTags.first,
                                    style: TextStyle(
                                      color: NetflixTheme.badgeTextColor(
                                          item.langTags.first),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            if (watched && !isCsfd)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: NetflixTheme.matchGreen
                                        .withValues(alpha: 0.94),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    color: Colors.black,
                                    size: 12,
                                  ),
                                ),
                              ),
                            if (widget.showProgress && !isCsfd)
                              Center(
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: Colors.white70, width: 1.4),
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                              ),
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
                                          borderRadius:
                                              BorderRadius.circular(2),
                                          child: Container(
                                            color: Colors.white,
                                            padding: const EdgeInsets.all(1),
                                            child: CachedNetworkImage(
                                              imageUrl: item.csfdStationLogo,
                                              height: 11,
                                              memCacheWidth: 80,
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
                            if (!widget.portrait ||
                                imgUrl.isEmpty ||
                                isCsfd ||
                                widget.showProgress)
                              Positioned(
                                left: 8,
                                right: 8,
                                bottom: 8,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isLive)
                                      Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 3),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: NetflixTheme.netflixRed,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          'PRÁVĚ BĚŽÍ',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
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
                                            ),
                                          ),
                                        ),
                                        if (widget.showProgress &&
                                            _remainingText(item).isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(left: 6),
                                            child: Text(
                                              _remainingText(item),
                                              style: const TextStyle(
                                                color:
                                                    NetflixTheme.textSecondary,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (isLive) ...[
                                      const SizedBox(height: 5),
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: LinearProgressIndicator(
                                          value: (item.csfdPct / 100.0)
                                              .clamp(0.0, 1.0),
                                          minHeight: 3,
                                          backgroundColor: Colors.white24,
                                          valueColor:
                                              const AlwaysStoppedAnimation<
                                                      Color>(
                                                  NetflixTheme.netflixRed),
                                        ),
                                      ),
                                    ] else if (widget.showProgress &&
                                        item.resumeDurationSec > 0 &&
                                        item.resumePositionSec > 0) ...[
                                      const SizedBox(height: 5),
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: LinearProgressIndicator(
                                          value: (item.resumePositionSec /
                                                  item.resumeDurationSec)
                                              .clamp(0.02, 1.0),
                                          minHeight: 3,
                                          backgroundColor: Colors.white24,
                                          valueColor:
                                              const AlwaysStoppedAnimation<
                                                      Color>(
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
                if (hasRank)
                  Positioned(
                    left: -2,
                    bottom: -6,
                    child: IgnorePointer(
                      child: Stack(
                        children: [
                          Text(
                            '${widget.rankNumber}',
                            style: TextStyle(
                              fontSize: 64,
                              height: 0.9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -4,
                              foreground: Paint()
                                ..style = PaintingStyle.stroke
                                ..strokeWidth = 3
                                ..color = Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                          Text(
                            '${widget.rankNumber}',
                            style: const TextStyle(
                              fontSize: 64,
                              height: 0.9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -4,
                              color: Color(0xFF0A0A0C),
                            ),
                          ),
                        ],
                      ),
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