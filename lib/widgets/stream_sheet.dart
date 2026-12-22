import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../screens/player_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'liquid_glass.dart';
import 'media_card.dart';

Future<void> showStreamPickerSheet(
  BuildContext context,
  PlayContext ctx, {
  bool replaceCurrentPlayer = false,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 250),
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
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: FadeTransition(
                opacity: curved,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.42),
                ),
              ),
            ),
            SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1.0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          ],
        );
      },
    ),
  );
}

class _StreamPickerModalRoute extends StatefulWidget {
  final PlayContext ctx;
  final bool replaceCurrentPlayer;

  const _StreamPickerModalRoute({
    required this.ctx,
    required this.replaceCurrentPlayer,
  });

  @override
  State<_StreamPickerModalRoute> createState() =>
      _StreamPickerModalRouteState();
}

class _StreamPickerModalRouteState extends State<_StreamPickerModalRoute> {
  double _dragOffsetY = 0.0;
  bool _isDragging = false;
  bool _dismissing = false;

  void _dismissOnce({bool haptic = true}) {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    if (haptic) AppHaptics.light();
    Navigator.of(context).maybePop();
  }

  void _resetDrag() {
    if (_dismissing || !mounted) return;
    if (_dragOffsetY != 0.0 || _isDragging) {
      setState(() {
        _dragOffsetY = 0.0;
        _isDragging = false;
      });
    }
  }

  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (_dismissing) return;
    final dy = details.primaryDelta ?? 0.0;
    if (dy == 0.0) return;
    if (dy > 0 || _dragOffsetY > 0) {
      setState(() {
        _isDragging = true;
        _dragOffsetY = (_dragOffsetY + dy).clamp(0.0, 500.0);
      });
    }
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (_dismissing) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragOffsetY > 110.0 || velocity > 600.0) {
      _dismissOnce();
    } else {
      _resetDrag();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    const sheetRadius = BorderRadius.vertical(top: Radius.circular(32));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _dismissOnce(haptic: false),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {},
          child: AnimatedContainer(
            duration:
                _isDragging ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0.0, _dragOffsetY, 0.0),
            width: isLandscape ? 680 : double.infinity,
            height: mq.size.height * (isLandscape ? 0.90 : 0.78),
            child: ClipRRect(
              borderRadius: sheetRadius,
              child: GlassSurface(
                borderRadius: sheetRadius,
                padding: EdgeInsets.zero,
                style: GlassStyle.clear,
                shareBackdrop: false,
                rim: false,
                edge: false,
                shadows: const [
                  BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 30,
                    offset: Offset(0, -6),
                  ),
                ],
                child: ColoredBox(
                  color: const Color(0xB80E0E14),
                  child: Material(
                    type: MaterialType.transparency,
                    child: _StreamPickerBody(
                      ctx: widget.ctx,
                      replaceCurrentPlayer: widget.replaceCurrentPlayer,
                      onHeaderDragUpdate: _onHeaderDragUpdate,
                      onHeaderDragEnd: _onHeaderDragEnd,
                      onHeaderDragCancel: _resetDrag,
                      onCloseTap: () => _dismissOnce(),
                    ),
                  ),
                ),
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
  final GestureDragUpdateCallback onHeaderDragUpdate;
  final GestureDragEndCallback onHeaderDragEnd;
  final VoidCallback onHeaderDragCancel;
  final VoidCallback onCloseTap;

  const _StreamPickerBody({
    required this.ctx,
    required this.replaceCurrentPlayer,
    required this.onHeaderDragUpdate,
    required this.onHeaderDragEnd,
    required this.onHeaderDragCancel,
    required this.onCloseTap,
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
    AppHaptics.medium();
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
    StreamItem stream,
    int idx,
    String scheme,
  ) async {
    if (_resolvingIndex != null) return;
    AppHaptics.light();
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
          'Aplikace ${scheme.toUpperCase()} není v iPhonu nainstalována.',
        );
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

  String _langPillLabel(String lang) {
    if (lang == 'CZ dabing') return 'CZ DABING';
    if (lang == 'CZ+Tit') return 'CZ+TIT';
    if (lang == 'EN+Tit') return 'TITULKY';
    return lang.toUpperCase();
  }

  Widget _badgePill(String label, {required Color bg, required Color fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _filterPill(String id, String label) {
    final active = _quickFilter == id;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.selection();
          setState(() => _quickFilter = id);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? const Color(0xFF0A0A0C) : Colors.white,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVodWarningBanner(VodInfo vod) {
    final expectedPart = vod.vodDate.isNotEmpty
        ? ' (očekáváno ${vod.formattedDateFull})'
        : '';
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x24FFD60A),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              CupertinoIcons.exclamationmark_triangle_fill,
              color: Color(0xFFFFD60A),
              size: 16,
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
                decoration: TextDecoration.none,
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
        // Horní grabber + hlavička (táhnutím dolů zavře sheet)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: widget.onHeaderDragUpdate,
          onVerticalDragEnd: widget.onHeaderDragEnd,
          onVerticalDragCancel: widget.onHeaderDragCancel,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4.5,
                margin: const EdgeInsets.only(top: 11, bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.30),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Výběr streamu',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: Colors.white,
                              decoration: TextDecoration.none,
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
                              fontSize: 13.5,
                              color: Color(0xFFB5B5BD),
                              fontWeight: FontWeight.w500,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    LiquidGlassIconButton(
                      icon: CupertinoIcons.xmark,
                      size: 36,
                      iconSize: 16,
                      onTap: widget.onCloseTap,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Pilulkové filtry (aktivní = čistě bílá pilulka s tmavým textem)
        if (!_loading && _error == null && _streams.isNotEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0x99050508),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  _filterPill('all', 'Vše (${_streams.length})'),
                  _filterPill('cz', 'CZ dabing'),
                  _filterPill('4k', '4K'),
                  _filterPill('1080p', '1080p'),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 14),
        if (!_loading && showPreVodWarning) _buildVodWarningBanner(vod),

        // Seznam kompaktních skleněných karet streamů (bez viditelného posuvníku)
        Expanded(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.fromLTRB(18, 2, 18, 20),
                  child: Column(
                    children: [
                      ShimmerSkeleton(aspectRatio: 16 / 4.8, borderRadius: 20),
                      SizedBox(height: 12),
                      ShimmerSkeleton(aspectRatio: 16 / 4.8, borderRadius: 20),
                      SizedBox(height: 12),
                      ShimmerSkeleton(aspectRatio: 16 / 4.8, borderRadius: 20),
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
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 16),
                            LiquidGlassPressable(
                              onTap: () {
                                AppHaptics.light();
                                Navigator.of(context).pop();
                                Navigator.of(context).push(
                                  CupertinoPageRoute<void>(
                                    builder: (_) => const SettingsScreen(),
                                  ),
                                );
                              },
                              haptic: false,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Otevřít Nastavení',
                                  style: TextStyle(
                                    color: Color(0xFF0A0A0C),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                    decoration: TextDecoration.none,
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
                              color: Color(0xFF8E8E93),
                              fontSize: 14,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        )
                      : ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            scrollbars: false,
                          ),
                          child: ListView.separated(
                            physics: const BouncingScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              18,
                              2,
                              18,
                              (bottomPad > 0.0 ? bottomPad : 16.0) + 18.0,
                            ),
                            itemCount: visible.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, idx) {
                              final st = visible[idx];
                              final isResolving = _resolvingIndex == idx;
                              final mbps = st.bitrateMbps;
                              final bitrateTxt = mbps >= 0.1
                                  ? '${mbps.toStringAsFixed(1).replaceAll('.', ',')} Mbit/s'
                                  : '';
                              final sizeCz =
                                  st.sizeFormatted.replaceAll('.', ',');
                              final metaLine = [
                                if (st.hdrLabel.isNotEmpty) st.hdrLabel,
                                st.codecShort,
                                if (st.isDolby) 'AC3/DTS',
                                st.sourceShort,
                                if (bitrateTxt.isNotEmpty) bitrateTxt,
                              ].join(' · ');
                              final isWarn = st.isKinorip || st.isPreVodSuspect;

                              return _StreamOptionCard(
                                stream: st,
                                isWarn: isWarn,
                                isResolving: isResolving,
                                langLabel: _langPillLabel(st.language),
                                sizeLabel: sizeCz,
                                metaLine: metaLine,
                                badgeBuilder: _badgePill,
                                onPlay: () => _playInsideApp(st, idx),
                                onOutplayer: () =>
                                    _launchExternal(st, idx, 'outplayer'),
                                onVlc: () => _launchExternal(st, idx, 'vlc'),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }
}

class _StreamOptionCard extends StatelessWidget {
  final StreamItem stream;
  final bool isWarn;
  final bool isResolving;
  final String langLabel;
  final String sizeLabel;
  final String metaLine;
  final Widget Function(String label, {required Color bg, required Color fg})
      badgeBuilder;
  final VoidCallback onPlay;
  final VoidCallback onOutplayer;
  final VoidCallback onVlc;

  const _StreamOptionCard({
    required this.stream,
    required this.isWarn,
    required this.isResolving,
    required this.langLabel,
    required this.sizeLabel,
    required this.metaLine,
    required this.badgeBuilder,
    required this.onPlay,
    required this.onOutplayer,
    required this.onVlc,
  });

  @override
  Widget build(BuildContext context) {
    final st = stream;

    return LiquidGlassPressable(
      onTap: isResolving ? null : onPlay,
      pressedScale: 0.98,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0x8C1E1E26),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. řádek: tučné rozlišení + zelený odznáček vlevo, velikost vpravo
            Row(
              children: [
                Text(
                  st.resolution,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(width: 8),
                badgeBuilder(
                  langLabel,
                  bg: NetflixTheme.badgeBackground(st.language),
                  fg: NetflixTheme.badgeTextColor(st.language),
                ),
                if (st.isKinorip) ...[
                  const SizedBox(width: 6),
                  badgeBuilder(
                    'CAM',
                    bg: NetflixTheme.badgeBackground('KINORIP'),
                    fg: NetflixTheme.badgeTextColor('KINORIP'),
                  ),
                ] else if (st.isPreVodSuspect) ...[
                  const SizedBox(width: 6),
                  badgeBuilder(
                    'Před VOD',
                    bg: NetflixTheme.badgeBackground('PRE_VOD'),
                    fg: NetflixTheme.badgeTextColor('PRE_VOD'),
                  ),
                ] else if (st.isPostVodVerified) ...[
                  const SizedBox(width: 6),
                  badgeBuilder(
                    'VOD',
                    bg: NetflixTheme.badgeBackground('VOD'),
                    fg: NetflixTheme.badgeTextColor('VOD'),
                  ),
                ],
                const Spacer(),
                Text(
                  sizeLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // 2. řádek: sjednocený textový řádek metadat oddělený tečkami
            Text(
              metaLine,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFD1D1D8),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 5),

            // 3. řádek: název souboru
            Text(
              st.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isWarn
                    ? const Color(0xFFFCA5A5)
                    : const Color(0xFF9A9AA4),
                fontSize: 12,
                height: 1.32,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 13),

            // 4. řádek: čistě bílé tlačítko ▶ Přehrát + skleněné pilulky Outplayer a VLC
            Row(
              children: [
                Expanded(
                  child: LiquidGlassPressable(
                    onTap: isResolving ? null : onPlay,
                    pressedScale: 0.95,
                    haptic: false,
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (isResolving)
                            const CupertinoActivityIndicator(
                              color: Color(0xFF0A0A0C),
                              radius: 8,
                            )
                          else
                            const Icon(
                              CupertinoIcons.play_fill,
                              size: 14,
                              color: Color(0xFF0A0A0C),
                            ),
                          const SizedBox(width: 6),
                          Text(
                            isResolving ? 'Ověřuji...' : 'Přehrát',
                            style: const TextStyle(
                              color: Color(0xFF0A0A0C),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ExtGlassPill(
                  label: 'Outplayer',
                  onTap: isResolving ? null : onOutplayer,
                ),
                const SizedBox(width: 8),
                _ExtGlassPill(
                  label: 'VLC',
                  onTap: isResolving ? null : onVlc,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExtGlassPill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _ExtGlassPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return LiquidGlassPressable(
      onTap: onTap,
      pressedScale: 0.94,
      haptic: false,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0x38FFFFFF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}