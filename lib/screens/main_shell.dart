import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/liquid_glass.dart';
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

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin {
  int _tabIndex = 0;

  bool _pipControlsVisible = true;
  bool _pipTop = false;
  bool _pipLeft = false;
  Offset? _pipDragOffset;

  late final AnimationController _tabIndicatorCtrl = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );

  static const SpringDescription _tabSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 26.0,
  );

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
    _tabIndicatorCtrl.dispose();
    PipController.instance.removeListener(_onPipChanged);
    super.dispose();
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  void _switchTab(int idx) {
    if (_tabIndex == idx) return;
    HapticFeedback.selectionClick();
    _tabIndicatorCtrl.animateWith(
      SpringSimulation(_tabSpring, _tabIndicatorCtrl.value, idx.toDouble(), 0.0),
    );
    setState(() => _tabIndex = idx);
  }

  Future<void> _maximizePip() async {
    final session = PipController.instance.detachForMaximize();
    if (session == null || !mounted) return;
    HapticFeedback.mediumImpact();
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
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
    final double minX = mq.padding.left + 14.0;
    final double maxX =
        (mq.size.width - pipW - mq.padding.right - 14.0).clamp(minX, 2000.0);
    final double minY = topPad + 64.0;
    final double maxY =
        (mq.size.height - pipH - bottomPad - 84.0).clamp(minY, 2000.0);

    final double snapX = _pipLeft ? minX : maxX;
    final double snapY = _pipTop ? minY : maxY;
    final double curX = (_pipDragOffset?.dx ?? snapX).clamp(minX, maxX);
    final double curY = (_pipDragOffset?.dy ?? snapY).clamp(minY, maxY);

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: [
              ColoredBox(
                color: NetflixTheme.bgBlack,
                child: HomeScreen(onOpenSearchTab: () => _switchTab(2)),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: NewsHotScreen(),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: SearchScreen(),
              ),
              const ColoredBox(
                color: NetflixTheme.bgBlack,
                child: MyNetflixScreen(),
              ),
            ],
          ),

          if (pipSession != null)
            AnimatedPositioned(
              duration: _pipDragOffset == null
                  ? const Duration(milliseconds: 280)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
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
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.8),
                        blurRadius: 26,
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
                            color: Colors.black.withValues(alpha: 0.42),
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 5,
                                  left: 5,
                                  child: LiquidGlassLensButton(
                                    icon: CupertinoIcons
                                        .arrow_up_left_arrow_down_right,
                                    size: 28,
                                    iconSize: 13,
                                    onTap: _maximizePip,
                                  ),
                                ),
                                Positioned(
                                  top: 5,
                                  right: 5,
                                  child: LiquidGlassLensButton(
                                    icon: CupertinoIcons.xmark,
                                    size: 28,
                                    iconSize: 13,
                                    onTap: () =>
                                        PipController.instance.closePip(),
                                  ),
                                ),
                                Center(
                                  child: LiquidGlassLensButton(
                                    icon: PipController.instance.isPlaying
                                        ? CupertinoIcons.pause_fill
                                        : CupertinoIcons.play_fill,
                                    size: 38,
                                    iconSize: 18,
                                    onTap: () => PipController.instance
                                        .togglePlayPause(),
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
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          (bottomPad > 0.0 ? bottomPad : 12.0).toDouble(),
        ),
        child: LiquidGlassContainer(
          borderRadius: 32,
          blurSigma: 28,
          tintColor: const Color(0x66101016),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
          child: SizedBox(
            height: 64,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tabWidth = constraints.maxWidth / 4.0;
                return Stack(
                  children: [
                    // Tekutá animovaná kapka / indikátor aktivní záložky
                    AnimatedBuilder(
                      animation: _tabIndicatorCtrl,
                      builder: (_, __) {
                        final val = _tabIndicatorCtrl.value;
                        final left = (val * tabWidth) + (tabWidth * 0.12);
                        final width = tabWidth * 0.76;
                        return Positioned(
                          left: left,
                          top: 8,
                          bottom: 8,
                          width: width,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withValues(alpha: 0.22),
                                      Colors.white.withValues(alpha: 0.08),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.32),
                                    width: 1.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.white.withValues(alpha: 0.08),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    Row(
                      children: [
                        _navItem(0, CupertinoIcons.house,
                            CupertinoIcons.house_fill, 'Domů'),
                        _navItem(1, CupertinoIcons.flame,
                            CupertinoIcons.flame_fill, 'Novinky'),
                        _navItem(2, CupertinoIcons.search,
                            CupertinoIcons.search, 'Hledat'),
                        _navItem(
                          3,
                          CupertinoIcons.person_crop_circle,
                          CupertinoIcons.person_crop_circle_fill,
                          'Můj profil',
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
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
              scale: active ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: Icon(
                active ? activeIcon : icon,
                color: active ? Colors.white : NetflixTheme.textMuted,
                size: 21,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? Colors.white : NetflixTheme.textMuted,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}