import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../services/log_service.dart';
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

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  final GlobalKey _navBarBoundaryKey = GlobalKey(
    debugLabel: 'kino_bottom_nav_boundary',
  );

  int _tabIndex = 0;
  int? _pendingTabIndex;

  bool _pipControlsVisible = true;
  bool _pipTop = false;
  bool _pipLeft = false;
  Offset? _pipDragOffset;

  bool? _lastIsLandscape;
  double? _lastWidth;
  DateTime? _pausedAt;
  bool _isInBackground = false;
  Timer? _startupTraktTimer;

  static const List<IconData> _idleIcons = [
    CupertinoIcons.house,
    CupertinoIcons.flame,
    CupertinoIcons.search,
    CupertinoIcons.person,
  ];

  static const List<IconData> _activeIcons = [
    CupertinoIcons.house_fill,
    CupertinoIcons.flame_fill,
    CupertinoIcons.search,
    CupertinoIcons.person_fill,
  ];

  static const List<String> _tabLabels = [
    'Domů',
    'Novinky',
    'Hledat',
    'Můj profil',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PipController.instance.addListener(_onPipChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final appState = AppStateScope.of(context);
      LogService.instance.setScreen(_tabLabels[_tabIndex]);
      await appState.loadHome();
      if (!mounted || appState.traktSession == null) return;
      // Odložení Trakt/syncAll o 2,5 s po načtení TMDB/loadHome proti souběžnému startu
      _startupTraktTimer?.cancel();
      _startupTraktTimer = Timer(const Duration(milliseconds: 2500), () {
        if (!mounted || _isInBackground) return;
        appState.syncTrakt(silent: true);
      });
    });
  }

  @override
  void dispose() {
    _startupTraktTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PipController.instance.removeListener(_onPipChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _isInBackground = true;
      _pausedAt ??= DateTime.now();
      LogService.instance.log('LIFECYCLE', 'Aplikace přešla do pozadí (paused)');
      if (!PipController.instance.isAnyPipActive) {
        _startupTraktTimer?.cancel();
        LogService.instance.pauseForBackground();
      }
    } else if (state == AppLifecycleState.resumed) {
      _isInBackground = false;
      final pausedAt = _pausedAt;
      _pausedAt = null;
      final awayDuration =
          pausedAt != null ? DateTime.now().difference(pausedAt) : Duration.zero;

      LogService.instance.resumeFromBackground();

      // Do 30 minut se aplikace neznovunačítá – uživatel zůstává přesně tam, kde skončil
      if (awayDuration >= const Duration(minutes: 30)) {
        LiquidGlassRefresh.scheduleRefresh(
          delay: const Duration(milliseconds: 350),
        );
        if (mounted) {
          AppStateScope.of(context).checkDailyAutoRefresh();
        }
        LogService.instance.captureDeviceSnapshot(reason: 'lifecycle_resumed');
      }
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final view = views.first;
    final logicalSize = view.physicalSize / view.devicePixelRatio;
    final isLandscape = logicalSize.width > logicalSize.height;
    final prevLand = _lastIsLandscape;
    final prevWidth = _lastWidth;
    _lastIsLandscape = isLandscape;
    _lastWidth = logicalSize.width;
    if (prevLand != null &&
        (prevLand != isLandscape ||
            (prevWidth != null && (prevWidth - logicalSize.width).abs() > 2))) {
      LiquidGlassRefresh.scheduleRefresh(
        delay: const Duration(milliseconds: 480),
      );
    }
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  void _switchTab(int idx) {
    if (_tabIndex == idx || _pendingTabIndex == idx) return;
    _pendingTabIndex = idx;
    AppHaptics.light();
    // Bezpečný post-frame callback zabraňující pádu uvnitř _LiquidTabBarState._release
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingTabIndex = null;
      if (!mounted || _tabIndex == idx) return;
      LogService.instance.setScreen(_tabLabels[idx]);
      setState(() => _tabIndex = idx);
    });
  }

  Future<void> _maximizePip() async {
    final session = PipController.instance.detachForMaximize();
    if (session == null || !mounted) return;
    AppHaptics.medium();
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
    if (mounted) {
      LiquidGlassRefresh.scheduleRefresh(
        delay: const Duration(milliseconds: 480),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomPad = mq.padding.bottom;
    final topPad = mq.padding.top;
    final pipSession = PipController.instance.session;

    _lastIsLandscape ??= mq.size.width > mq.size.height;
    _lastWidth ??= mq.size.width;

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
      backgroundColor: Colors.transparent,
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: NetflixTheme.mainTabBackgroundGradient,
        ),
        child: Stack(
          children: [
            RepaintBoundary(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  HomeScreen(onOpenSearchTab: () => _switchTab(2)),
                  const NewsHotScreen(),
                  const SearchScreen(),
                  const MyNetflixScreen(),
                ],
              ),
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
                  onTap: () => setState(
                    () => _pipControlsVisible = !_pipControlsVisible,
                  ),
                  onPanStart: (_) {
                    setState(() => _pipDragOffset = Offset(curX, curY));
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
                    AppHaptics.selection();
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
                        if (pipSession.ctx.landscape.isNotEmpty ||
                            pipSession.ctx.poster.isNotEmpty)
                          Image.network(
                            pipSession.ctx.landscape.isNotEmpty
                                ? pipSession.ctx.landscape
                                : pipSession.ctx.poster,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const ColoredBox(color: Colors.black),
                          )
                        else
                          Center(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                pipSession.ctx.displayTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: NetflixTheme.bodyFont,
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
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
                                    child: LiquidGlassIconButton(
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
                                    child: LiquidGlassIconButton(
                                      icon: CupertinoIcons.xmark,
                                      size: 28,
                                      iconSize: 13,
                                      onTap: () =>
                                          PipController.instance.closePip(),
                                    ),
                                  ),
                                  Center(
                                    child: LiquidGlassIconButton(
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

            // Pouze 24 px u spodního okraje pod kapslí, aby plakáty procházely přímo pod celou lištou
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LiquidGlassBottomFade(height: 24),
            ),

            Positioned(
              left: 16,
              right: 16,
              bottom: (bottomPad > 0.0 ? bottomPad : 12.0).toDouble(),
              child: RepaintBoundary(
                key: _navBarBoundaryKey,
                child: ValueListenableBuilder<int>(
                  valueListenable: LiquidGlassRefresh.epoch,
                  builder: (context, epoch, _) {
                    return GlassScope(
                      key: ValueKey('tab_glass_scope_$epoch'),
                      tinting: 0.08,
                      theme: GlassThemeData.dark(),
                      child: LiquidTabBar(
                        key: ValueKey('liquid_tab_bar_$epoch'),
                        tabCount: 4,
                        selectedIndex: _tabIndex,
                        onSelected: _switchTab,
                        shareBackdrop: false,
                        rim: true,
                        edge: true,
                        shadows: const [
                          BoxShadow(
                            color: Color(0x4D000000),
                            blurRadius: 24,
                            offset: Offset(0, 8),
                          ),
                        ],
                        metrics: LiquidTabBarMetrics.stacked.copyWith(
                          thickness: 62,
                          tabExtent: double.infinity,
                        ),
                        lens: const LiquidTabBarLens(
                          tint: Color(0x14FFFFFF),
                          specular: 1.0,
                          dispersion: 0.72,
                          magnification: 1.28,
                          liftedExtent: 1.32,
                          liftedThickness: 1.35,
                        ),
                        motion: LiquidTabBarMotion.standard.copyWith(
                          maxStretch: 0.42,
                          rubberBand: 0.24,
                          pressedScale: 1.04,
                        ),
                        onTick: LiquidTabBar.selectionClick,
                        tabBuilder: (context, index, active) {
                          final color = active
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.85);
                          const textShadows = [
                            Shadow(
                              color: Colors.black87,
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ];
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                active
                                    ? _activeIcons[index]
                                    : _idleIcons[index],
                                color: color,
                                size: 22,
                                shadows: textShadows,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _tabLabels[index],
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontFamily: NetflixTheme.bodyFont,
                                  color: color,
                                  fontSize: 10.5,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  letterSpacing: -0.2,
                                  decoration: TextDecoration.none,
                                  shadows: textShadows,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}