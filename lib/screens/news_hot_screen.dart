import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';

class NewsHotScreen extends StatefulWidget {
  const NewsHotScreen({super.key});

  @override
  State<NewsHotScreen> createState() => _NewsHotScreenState();
}

class _NewsHotScreenState extends State<NewsHotScreen> {
  int _segment = 0; // 0 = Trendy, 1 = Novinky, 2 = ČSFD TV tipy dne

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final List<MediaItem> items = _segment == 0
        ? appState.trending
        : (_segment == 1 ? appState.newReleases : appState.csfdTips);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Novinky a oblíbené',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: Colors.white,
                  ),
                ),
                if (_segment == 2)
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    onPressed: () => appState.refreshCsfd(),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _segChip(0, '🔥 Trendy'),
                const SizedBox(width: 8),
                _segChip(1, '🎬 Novinky'),
                const SizedBox(width: 8),
                _segChip(2, '📺 ČSFD TV tipy dne'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      _segment == 2
                          ? 'Žádné TV tipy zatím nejsou načteny.'
                          : 'Zadejte TMDB API klíč v Nastavení.',
                      style: const TextStyle(color: NetflixTheme.textSecondary),
                    ),
                  )
                : RefreshIndicator(
                    color: NetflixTheme.netflixRed,
                    onRefresh: () => _segment == 2
                        ? appState.refreshCsfd()
                        : appState.loadHome(forceRefresh: true),
                    child: GridView.builder(
                      physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics()),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _segment == 2 ? 2 : 3,
                        childAspectRatio: _segment == 2 ? 1.55 : 0.65,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, idx) {
                        final it = items[idx];
                        return MediaCard(
                          item: it,
                          portrait: _segment != 2,
                          onTap: () => showTitleDetailModal(
                            context,
                            it.mediaType,
                            it.id,
                            fallback: it,
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _segChip(int idx, String label) {
    final active = _segment == idx;
    return GestureDetector(
      onTap: () => setState(() => _segment = idx),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.white : NetflixTheme.bgElevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }
}
