import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../screens/player_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'media_card.dart';

Future<void> showStreamPickerSheet(
  BuildContext context,
  PlayContext ctx, {
  bool replaceCurrentPlayer = false,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, __, ___) => _StreamPickerModalRoute(
        ctx: ctx,
        replaceCurrentPlayer: replaceCurrentPlayer,
      ),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.14),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _StreamPickerModalRoute extends StatelessWidget {
  final PlayContext ctx;
  final bool replaceCurrentPlayer;

  const _StreamPickerModalRoute({
    required this.ctx,
    required this.replaceCurrentPlayer,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          onTap: () {},
          child: Container(
            width: isLandscape ? 680 : double.infinity,
            height: mq.size.height * (isLandscape ? 0.90 : 0.82),
            decoration: const BoxDecoration(
              color: NetflixTheme.bgDeep,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: _StreamPickerBody(
                ctx: ctx,
                replaceCurrentPlayer: replaceCurrentPlayer,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreamPickerBody extends StatefulWidget {
  final PlayContext ctx;
  final bool replaceCurrentPlayer;

  const _StreamPickerBody({
    required this.ctx,
    required this.replaceCurrentPlayer,
  });

  @override
  State<_StreamPickerBody> createState() => _StreamPickerBodyState();
}

class _StreamPickerBodyState extends State<_StreamPickerBody> {
  bool _loading = true;
  String? _error;
  List<StreamItem> _streams = [];
  late PlayContext _enrichedCtx;
  int? _resolvingIndex;
  bool _didAutoPlay = false;

  String _quickFilter = 'all';

  @override
  void initState() {
    super.initState();
    _enrichedCtx = widget.ctx;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStreams());
  }

  Future<void> _loadStreams() async {
    final appState = AppStateScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (streams, enriched) = await appState.searchAllStreams(widget.ctx);
      if (!mounted) return;
      setState(() {
        _streams = streams;
        _enrichedCtx = enriched;
        _loading = false;
      });
      if (!widget.replaceCurrentPlayer &&
          appState.settings.autoPlayBest &&
          streams.isNotEmpty &&
          !streams.first.isKinorip &&
          !streams.first.isPreVodSuspect &&
          !_didAutoPlay) {
        _didAutoPlay = true;
        await _playInsideApp(streams.first, 0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  List<StreamItem> get _filteredStreams {
    switch (_quickFilter) {
      case 'cz':
        return _streams
            .where((s) =>
                s.language == 'CZ dabing' ||
                s.language == 'CZ+Tit' ||
                s.language == 'SK')
            .toList();
      case '4k':
        return _streams.where((s) => s.resolution == '4K').toList();
      case '1080p':
        return _streams.where((s) => s.resolution == '1080p').toList();
      default:
        return _streams;
    }
  }

  Future<void> _playInsideApp(StreamItem stream, int idx) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.mediumImpact();
    final appState = AppStateScope.of(context);
    setState(() => _resolvingIndex = idx);

    try {
      final resolved = await appState.resolveAndVerifyStream(stream);
      await PipController.instance.closePip();
      if (!mounted) return;
      setState(() => _resolvingIndex = null);

      final nav = Navigator.of(context);
      nav.pop();
      final route = CupertinoPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PlayerScreen(
          ctx: _enrichedCtx,
          stream: stream,
          resolved: resolved,
        ),
      );
      if (widget.replaceCurrentPlayer) {
        await nav.pushReplacement(route);
      } else {
        await nav.push(route);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorToast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _launchExternal(
      StreamItem stream, int idx, String scheme) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    setState(() => _resolvingIndex = idx);

    try {
      final resolved = await appState.resolveAndVerifyStream(stream);
      await appState.recordWatchProgress(_enrichedCtx);
      if (!mounted) return;
      setState(() => _resolvingIndex = null);

      final uri = Uri.parse('$scheme://${resolved.url}');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _showErrorToast(
            'Aplikace ${scheme.toUpperCase()} není v iPhonu nainstalována.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorToast(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _showErrorToast(String msg) {
    NetflixTheme.showIosToast(context, msg, isError: true);
  }

  Widget _filterChip(String id, String label) {
    final active = _quickFilter == id;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _quickFilter = id);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? Colors.white : NetflixTheme.borderSubtle,
            width: 0.7,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _techPill(String label, {Color? bg, Color? fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg ?? Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _langPillLabel(String lang) {
    if (lang == 'CZ dabing') return 'CZ DABING';
    if (lang == 'CZ+Tit') return 'CZ+TIT';
    if (lang == 'EN+Tit') return 'TITULKY';
    return lang.toUpperCase();
  }

  Widget _buildVodWarningBanner(VodInfo vod) {
    final expectedPart = vod.vodDate.isNotEmpty
        ? ' (očekáváno ${vod.formattedDateFull})'
        : '';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: NetflixTheme.iosAmber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: NetflixTheme.iosAmber.withValues(alpha: 0.35),
          width: 0.7,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              color: NetflixTheme.iosAmber,
              size: 17,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'Tento titul ještě nevyšel na VOD$expectedPart. Nalezené soubory mohou být nekvalitní nebo falešné.',
              style: const TextStyle(
                color: Color(0xFFFEF08A),
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredStreams;
    final vod = _enrichedCtx.vodInfo;
    final showPreVodWarning =
        _enrichedCtx.mediaType == 'movie' && vod != null && !vod.isOnVod;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Column(
      children: [
        Container(
          width: 38,
          height: 4,
          margin: const EdgeInsets.only(top: 10, bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white24,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Výběr streamu',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.ctx.displayTitle +
                          (widget.ctx.year.isNotEmpty
                              ? ' (${widget.ctx.year})'
                              : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: NetflixTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(context).pop();
                },
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.xmark,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!_loading && _error == null && _streams.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 33,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              children: [
                _filterChip('all', 'Vše (${_streams.length})'),
                const SizedBox(width: 8),
                _filterChip('cz', 'CZ Dabing'),
                const SizedBox(width: 8),
                _filterChip('4k', '4K'),
                const SizedBox(width: 8),
                _filterChip('1080p', '1080p'),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 10),
        if (!_loading && showPreVodWarning) _buildVodWarningBanner(vod),
        Expanded(
          child: _loading
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  child: Column(
                    children: const [
                      ShimmerSkeleton(aspectRatio: 16 / 4.2),
                      SizedBox(height: 10),
                      ShimmerSkeleton(aspectRatio: 16 / 4.2),
                      SizedBox(height: 10),
                      ShimmerSkeleton(aspectRatio: 16 / 4.2),
                    ],
                  ),
                )
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 16),
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.of(context).pop();
                                Navigator.of(context).push(
                                  CupertinoPageRoute<void>(
                                      builder: (_) => const SettingsScreen()),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 11),
                                decoration: BoxDecoration(
                                  color: NetflixTheme.netflixRed,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: const Text(
                                  'Otevřít Nastavení',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : visible.isEmpty
                      ? const Center(
                          child: Text(
                            'Pro tento filtr nebyl nalezen žádný stream.',
                            style: TextStyle(
                                color: NetflixTheme.textSecondary,
                                fontSize: 14),
                          ),
                        )
                      : ListView.separated(
                          physics: const BouncingScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            16,
                            2,
                            16,
                            (bottomPad > 0 ? bottomPad : 16) + 16,
                          ),
                          itemCount: visible.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final st = visible[idx];
                            final isResolving = _resolvingIndex == idx;
                            final mbps = st.bitrateMbps;
                            final bitrateTxt = mbps >= 0.1
                                ? '${mbps.toStringAsFixed(1)} Mbit/s'
                                : '';
                            final isWarn = st.isKinorip || st.isPreVodSuspect;

                            return _StreamOptionCard(
                              stream: st,
                              isWarn: isWarn,
                              isResolving: isResolving,
                              langLabel: _langPillLabel(st.language),
                              bitrateTxt: bitrateTxt,
                              techPillBuilder: _techPill,
                              onPlay: () => _playInsideApp(st, idx),
                              onOutplayer: () =>
                                  _launchExternal(st, idx, 'outplayer'),
                              onVlc: () => _launchExternal(st, idx, 'vlc'),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

class _StreamOptionCard extends StatefulWidget {
  final StreamItem stream;
  final bool isWarn;
  final bool isResolving;
  final String langLabel;
  final String bitrateTxt;
  final Widget Function(String label, {Color? bg, Color? fg}) techPillBuilder;
  final VoidCallback onPlay;
  final VoidCallback onOutplayer;
  final VoidCallback onVlc;

  const _StreamOptionCard({
    required this.stream,
    required this.isWarn,
    required this.isResolving,
    required this.langLabel,
    required this.bitrateTxt,
    required this.techPillBuilder,
    required this.onPlay,
    required this.onOutplayer,
    required this.onVlc,
  });

  @override
  State<_StreamOptionCard> createState() => _StreamOptionCardState();
}

class _StreamOptionCardState extends State<_StreamOptionCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final st = widget.stream;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.isResolving ? null : widget.onPlay,
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: widget.isWarn
                ? const Color(0xFF1A0C0F)
                : NetflixTheme.bgElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isWarn
                  ? NetflixTheme.netflixRed.withValues(alpha: 0.45)
                  : NetflixTheme.borderSubtle,
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: st.resolution == '4K'
                          ? const Color(0x33F59E0B)
                          : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      st.resolution,
                      style: TextStyle(
                        color: st.resolution == '4K'
                            ? const Color(0xFFFBBF24)
                            : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  widget.techPillBuilder(
                    widget.langLabel,
                    bg: NetflixTheme.badgeBackground(st.language),
                    fg: NetflixTheme.badgeTextColor(st.language),
                  ),
                  if (st.isKinorip) ...[
                    const SizedBox(width: 6),
                    widget.techPillBuilder(
                      'CAM / KINORIP',
                      bg: NetflixTheme.badgeBackground('KINORIP'),
                      fg: NetflixTheme.badgeTextColor('KINORIP'),
                    ),
                  ],
                  if (st.isPreVodSuspect) ...[
                    const SizedBox(width: 6),
                    widget.techPillBuilder(
                      'Před VOD / Možné fake',
                      bg: NetflixTheme.badgeBackground('PRE_VOD'),
                      fg: NetflixTheme.badgeTextColor('PRE_VOD'),
                    ),
                  ] else if (st.isPostVodVerified && !st.isKinorip) ...[
                    const SizedBox(width: 6),
                    widget.techPillBuilder(
                      'VOD ✓',
                      bg: NetflixTheme.badgeBackground('VOD'),
                      fg: NetflixTheme.badgeTextColor('VOD'),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    st.sizeFormatted,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (st.hdrLabel.isNotEmpty)
                    widget.techPillBuilder(
                      st.hdrLabel,
                      bg: const Color(0x2EF59E0B),
                      fg: const Color(0xFFFBBF24),
                    ),
                  widget.techPillBuilder(st.codecShort),
                  if (st.isDolby) widget.techPillBuilder('AC3/DTS'),
                  widget.techPillBuilder(st.sourceShort),
                  if (widget.bitrateTxt.isNotEmpty)
                    widget.techPillBuilder(widget.bitrateTxt),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                st.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.isWarn
                      ? const Color(0xFFFCA5A5)
                      : NetflixTheme.textSecondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: widget.isResolving ? null : widget.onPlay,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9.5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (widget.isResolving)
                              const CupertinoActivityIndicator(
                                color: Colors.black,
                                radius: 8,
                              )
                            else
                              const Icon(
                                CupertinoIcons.play_fill,
                                size: 15,
                                color: Colors.black,
                              ),
                            const SizedBox(width: 6),
                            Text(
                              widget.isResolving ? 'Ověřuji VIP...' : 'Přehrát',
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ExternalPlayerBtn(
                    label: 'Outplayer',
                    onTap: widget.isResolving ? null : widget.onOutplayer,
                  ),
                  const SizedBox(width: 6),
                  _ExternalPlayerBtn(
                    label: 'VLC',
                    onTap: widget.isResolving ? null : widget.onVlc,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExternalPlayerBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _ExternalPlayerBtn({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 0.7,
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}