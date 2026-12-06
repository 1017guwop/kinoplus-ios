import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../screens/player_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';

Future<void> showStreamPickerSheet(
  BuildContext context,
  PlayContext ctx,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: NetflixTheme.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.74,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => _StreamPickerBody(
        ctx: ctx,
        scrollController: scrollCtrl,
      ),
    ),
  );
}

class _StreamPickerBody extends StatefulWidget {
  final PlayContext ctx;
  final ScrollController scrollController;

  const _StreamPickerBody({
    required this.ctx,
    required this.scrollController,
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
        await _playInsideApp(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _playInsideApp(int idx) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.mediumImpact();
    final appState = AppStateScope.of(context);
    final stream = _streams[idx];
    setState(() => _resolvingIndex = idx);

    try {
      final resolved = await appState.resolveAndVerifyStream(stream);
      if (!mounted) return;
      setState(() => _resolvingIndex = null);

      final nav = Navigator.of(context);
      nav.pop(); // zavřít bottom sheet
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

  Future<void> _launchExternal(int idx, String scheme) async {
    if (_resolvingIndex != null) return;
    HapticFeedback.lightImpact();
    final appState = AppStateScope.of(context);
    final stream = _streams[idx];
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

  Widget _pill(String label, {Color? bg, Color? fg}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg ?? Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Handle bar
        Container(
          width: 40,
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
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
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
        const Divider(height: 16),
        Expanded(
          child: _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: NetflixTheme.netflixRed),
                      SizedBox(height: 14),
                      Text(
                        'Hledám nejlepší streamy...',
                        style: TextStyle(color: NetflixTheme.textSecondary),
                      ),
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
                  : _streams.isEmpty
                      ? const Center(
                          child: Text(
                            'Žádný odpovídající stream nebyl nalezen.',
                            style: TextStyle(color: NetflixTheme.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          controller: widget.scrollController,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                          itemCount: _streams.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final st = _streams[idx];
                            final isResolving = _resolvingIndex == idx;
                            final mbps = st.bitrateMbps;
                            final bitrateTxt = mbps >= 0.1
                                ? ' (${mbps.toStringAsFixed(1)} Mbit/s)'
                                : '';
                            final techTxt =
                                '${st.audioShort} • ${st.codecShort}${st.isDolby ? ' AC3' : ''} • ${st.sourceShort}';

                            return Material(
                              color: st.isKinorip
                                  ? const Color(0xFF280B0E)
                                  : NetflixTheme.bgElevated,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: st.isKinorip
                                      ? NetflixTheme.netflixRed
                                          .withValues(alpha: 0.55)
                                      : NetflixTheme.borderSubtle,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _playInsideApp(idx),
                                child: Padding(
                                  padding: const EdgeInsets.all(13),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (st.isKinorip)
                                            _pill(
                                              '[KINORIP]',
                                              bg: NetflixTheme.badgeBackground(
                                                  'KINORIP'),
                                              fg: NetflixTheme.badgeTextColor(
                                                  'KINORIP'),
                                            ),
                                          _pill(
                                            '[${st.language.toUpperCase()}]',
                                            bg: NetflixTheme.badgeBackground(
                                                st.language),
                                            fg: NetflixTheme.badgeTextColor(
                                                st.language),
                                          ),
                                          _pill(st.resolution),
                                          if (st.hdrLabel.isNotEmpty)
                                            _pill(
                                              st.hdrLabel,
                                              bg: const Color(0x33F59E0B),
                                              fg: const Color(0xFFFBBF24),
                                            ),
                                          _pill(
                                              '${st.sizeFormatted}$bitrateTxt'),
                                          _pill(techTxt),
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
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              onPressed: isResolving
                                                  ? null
                                                  : () => _playInsideApp(idx),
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
                                                      size: 18),
                                              label: Text(isResolving
                                                  ? 'Ověřuji VIP...'
                                                  : 'Přehrát'),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: Colors.black,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 8),
                                                textStyle: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w800),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () => _launchExternal(
                                                    idx, 'outplayer'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white,
                                              side: const BorderSide(
                                                  color: Colors.white24),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                            ),
                                            child: const Text('Outplayer',
                                                style: TextStyle(fontSize: 12)),
                                          ),
                                          const SizedBox(width: 6),
                                          OutlinedButton(
                                            onPressed: isResolving
                                                ? null
                                                : () =>
                                                    _launchExternal(idx, 'vlc'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white,
                                              side: const BorderSide(
                                                  color: Colors.white24),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                            ),
                                            child: const Text('VLC',
                                                style: TextStyle(fontSize: 12)),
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