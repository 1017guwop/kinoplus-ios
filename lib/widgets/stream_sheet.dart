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
  PlayContext ctx,
) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => _StreamPickerModalRoute(ctx: ctx),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.fastOutSlowIn,
          reverseCurve: Curves.easeInQuad,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.12),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

class _StreamPickerModalRoute extends StatelessWidget {
  final PlayContext ctx;
  const _StreamPickerModalRoute({required this.ctx});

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
            height: mq.size.height * (isLandscape ? 0.90 : 0.80),
            decoration: const BoxDecoration(
              color: NetflixTheme.bgDeep,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: _StreamPickerBody(ctx: ctx),
            ),
          ),
        ),
      ),
    );
  }
}

class _StreamPickerBody extends StatefulWidget {
  final PlayContext ctx;
  const _StreamPickerBody({required this.ctx});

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
      if (appState.settings.autoPlayBest &&
          streams.isNotEmpty &&
          !streams.first.isKinorip &&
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
      await nav.push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PlayerScreen(
            ctx: _enrichedCtx,
            stream: stream,
            resolved: resolved,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorSnack(e.toString().replaceFirst('Exception: ', ''));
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
        _showErrorSnack(
            'Aplikace ${scheme.toUpperCase()} není v iPhonu nainstalována.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _resolvingIndex = null);
      _showErrorSnack(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _showErrorSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: NetflixTheme.netflixRed,
      ),
    );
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
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white,
            fontSize: 12,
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

  @override
  Widget build(BuildContext context) {
    final visible = _filteredStreams;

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
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        if (!_loading && _error == null && _streams.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 32,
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
        const Divider(height: 18),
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
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const SettingsScreen()),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: NetflixTheme.netflixRed,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Otevřít Nastavení'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : visible.isEmpty
                      ? const Center(
                          child: Text(
                            'Pro tento filtr nebyl nalezen žádný stream.',
                            style: TextStyle(color: NetflixTheme.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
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

                            return Material(
                              color: st.isKinorip
                                  ? const Color(0xFF1A0C0F)
                                  : NetflixTheme.bgSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: st.isKinorip
                                      ? NetflixTheme.netflixRed
                                          .withValues(alpha: 0.45)
                                      : NetflixTheme.borderSubtle,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _playInsideApp(st, idx),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: st.resolution == '4K'
                                                  ? const Color(0x33F59E0B)
                                                  : Colors.white.withValues(
                                                      alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(7),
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
                                          _techPill(
                                            _langPillLabel(st.language),
                                            bg: NetflixTheme.badgeBackground(
                                                st.language),
                                            fg: NetflixTheme.badgeTextColor(
                                                st.language),
                                          ),
                                          if (st.isKinorip) ...[
                                            const SizedBox(width: 6),
                                            _techPill(
                                              'KINORIP',
                                              bg: NetflixTheme.badgeBackground(
                                                  'KINORIP'),
                                              fg: NetflixTheme.badgeTextColor(
                                                  'KINORIP'),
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
                                            _techPill(
                                              st.hdrLabel,
                                              bg: const Color(0x2EF59E0B),
                                              fg: const Color(0xFFFBBF24),
                                            ),
                                          _techPill(st.codecShort),
                                          if (st.isDolby) _techPill('AC3/DTS'),
                                          _techPill(st.sourceShort),
                                          if (bitrateTxt.isNotEmpty)
                                            _techPill(bitrateTxt),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        st.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: st.isKinorip
                                              ? const Color(0xFFFCA5A5)
                                              : NetflixTheme.textSecondary,
                                          fontSize: 11.5,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              onPressed: isResolving
                                                  ? null
                                                  : () =>
                                                      _playInsideApp(st, idx),
                                              icon: isResolving
                                                  ? const SizedBox(
                                                      width: 14,
                                                      height: 14,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.black,
                                                      ),
                                                    )
                                                  : const Icon(
                                                      Icons.play_arrow_rounded,
                                                      size: 19),
                                              label: Text(isResolving
                                                  ? 'Ověřuji VIP...'
                                                  : 'Přehrát'),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: Colors.black,
                                                elevation: 0,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 9),
                                                textStyle: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () => _launchExternal(
                                                    st, idx, 'outplayer'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white70,
                                              side: const BorderSide(
                                                  color: Colors.white12),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                              ),
                                            ),
                                            child: const Text('Outplayer',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                          ),
                                          const SizedBox(width: 6),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () => _launchExternal(
                                                    st, idx, 'vlc'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white70,
                                              side: const BorderSide(
                                                  color: Colors.white12),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                              ),
                                            ),
                                            child: const Text('VLC',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
