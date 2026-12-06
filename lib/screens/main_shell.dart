import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import 'home_screen.dart';
import 'my_netflix_screen.dart';
import 'news_hot_screen.dart';
import 'search_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppStateScope.of(context).loadHome();
    });
  }

  void _switchTab(int idx) {
    if (_tabIndex == idx) return;
    HapticFeedback.selectionClick();
    setState(() => _tabIndex = idx);
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      extendBody: true,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          HomeScreen(onOpenSearchTab: () => _switchTab(2)),
          const NewsHotScreen(),
          const SearchScreen(),
          const MyNetflixScreen(),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad > 0 ? bottomPad : 12),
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
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutBack,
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
