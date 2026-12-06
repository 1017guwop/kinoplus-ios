import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'home_screen.dart';
import 'my_netflix_screen.dart';
import 'news_hot_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  // Stav plovoucího PiP okna (přesun do všech 4 rohů)
  bool _pipControlsVisible = true;
  bool _pipTop = false;
  bool _pipLeft = false;
  Offset? _pipDragOffset;

  @override
  void initState() {
    super.initState();
    PipController.instance.addListener(_onPipChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppStateScope.of(context).loadHome();
    });
  }

  @override
  void dispose() {
    PipController.instance.removeListener(_onPipChanged);
    super.dispose();
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  void _switchTab(int idx) {
    if (_tabIndex == idx) return;
    HapticFeedback.selectionClick();
    setState(() => _tabIndex = idx);
  }

  Future<void> _maximizePip() async {
    final session = PipController.instance.detachForMaximize();
    if (session == null || !mounted) return;
    HapticFeedback.mediumImpact();
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlayerScreen(
          ctx: session.ctx,
          stream: session.stream,
          resolved: session.resolved,
          existingPip: session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomPad = mq.padding.bottom;
    final topPad = mq.padding.top;
    final pipSession = PipController.instance.session;

    const double pipW = 204.0;
    const double pipH = 115.0;
    final double minX = mq.padding.left + 14;
    final double maxX =
        (mq.size.width - pipW - mq.padding.right - 14).clamp(minX, 2000.0);
    final double minY = topPad + 64;
    final double maxY =
        (mq.size.height - pipH - bottomPad - 84).clamp(minY, 2000.0);

    final double snapX = _pipLeft ? minX : maxX;
    final double snapY = _pipTop ? minY : maxY;
    final double curX =
        (_pipDragOffset?.dx ?? snapX).clamp(minX, maxX);
    final double curY =
        (_pipDragOffset?.dy ?? snapY).clamp(minY, maxY);

    final tabs = [
      HomeScreen(onOpenSearchTab: () => _switchTab(2)),
      const NewsHotScreen(),
      const SearchScreen(),
      const MyNetflixScreen(),
    ];

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      extendBody: true,
      body: Stack(
        children: [
          // 120Hz plynulý Fade + jemný Slide/Scale přechod mezi záložkami se zachováním scroll pozic
          ...List.generate(tabs.length, (i) {
            final active = i == _tabIndex;
            return IgnorePointer(
              ignoring: !active,
              child: TickerMode(
                enabled: active,
                child: AnimatedOpacity(
                  opacity: active ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutQuart,
                  child: AnimatedSlide(
                    offset: active ? Offset.zero : const Offset(0.0, 0.015),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutQuart,
                    child: AnimatedScale(
                      scale: active ? 1.0 : 0.985,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutQuart,
                      child: tabs[i],
                    ),
                  ),
                ),
              ),
            );
          }),

          // Plovoucí přesouvatelné 16:9 mini-okno Obraz v obraze (PiP)
          if (pipSession != null)
            AnimatedPositioned(
              duration: _pipDragOffset == null
                  ? const Duration(milliseconds: 280)
                  : Duration.zero,
              curve: Curves.easeOutQuart,
              left: curX,
              top: curY,
              width: pipW,
              height: pipH,
              child: GestureDetector(
                onTap: () =>
                    setState(() => _pipControlsVisible = !_pipControlsVisible),
                onPanStart: (_) {
                  setState(() {
                    _pipDragOffset = Offset(curX, curY);
                  });
                },
                onPanUpdate: (details) {
                  final prev = _pipDragOffset ?? Offset(curX, curY);
                  setState(() {
                    _pipDragOffset = Offset(
                      (prev.dx + details.delta.dx).clamp(minX, maxX),
                      (prev.dy + details.delta.dy).clamp(minY, maxY),
                    );
                  });
                },
                onPanEnd: (_) {
                  final pos = _pipDragOffset ?? Offset(curX, curY);
                  final centerX = pos.dx + pipW / 2;
                  final centerY = pos.dy + pipH / 2;
                  HapticFeedback.selectionClick();
                  setState(() {
                    _pipLeft = centerX < mq.size.width / 2;
                    _pipTop = centerY < mq.size.height / 2;
                    _pipDragOffset = null;
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.75),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Video(
                        controller: pipSession.controller,
                        fit: BoxFit.cover,
                        controls: NoVideoControls,
                      ),
                      AnimatedOpacity(
                        opacity: _pipControlsVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 160),
                        child: IgnorePointer(
                          ignoring: !_pipControlsVisible,
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.36),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 4,
                                  left: 4,
                                  child: _pipBtn(
                                    Icons.open_in_full_rounded,
                                    _maximizePip,
                                  ),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: _pipBtn(
                                    Icons.close_rounded,
                                    () => PipController.instance.closePip(),
                                  ),
                                ),
                                Center(
                                  child: _pipBtn(
                                    PipController.instance.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    () => PipController.instance
                                        .togglePlayPause(),
                                    size: 28,
                                    pad: 8,
                                  ),
                                ),
                              ],
                            ),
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
      bottomNavigationBar: Padding(
        padding:
            EdgeInsets.fromLTRB(16, 0, 16, bottomPad > 0 ? bottomPad : 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xCC121216),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  _navItem(0, Icons.home_outlined, Icons.home_rounded, 'Domů'),
                  _navItem(1, Icons.local_fire_department_outlined,
                      Icons.local_fire_department_rounded, 'Novinky'),
                  _navItem(
                      2, Icons.search_rounded, Icons.search_rounded, 'Hledat'),
                  _navItem(3, Icons.person_outline_rounded,
                      Icons.person_rounded, 'Můj Netflix'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pipBtn(
    IconData icon,
    VoidCallback onTap, {
    double size = 18,
    double pad = 6,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.65),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: size),
      ),
    );
  }

  Widget _navItem(
    int idx,
    IconData icon,
    IconData activeIcon,
    String label,
  ) {
    final active = _tabIndex == idx;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _switchTab(idx),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: active ? 1.12 : 1.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutQuart,
              child: Icon(
                active ? activeIcon : icon,
                color: active ? Colors.white : NetflixTheme.textMuted,
                size: 22,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? Colors.white : NetflixTheme.textMuted,
                fontSize: 10,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
