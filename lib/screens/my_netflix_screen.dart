import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';
import '../widgets/stream_sheet.dart';
import 'settings_screen.dart';

class MyNetflixScreen extends StatelessWidget {
  const MyNetflixScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final traktUser = appState.traktSession?.username ?? '';

    return ColoredBox(
      color: const Color(0xFF000000),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset('assets/icon.png',
                              width: 30, height: 30, fit: BoxFit.cover),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Můj Netflix',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        if (appState.traktSession != null)
                          IconButton(
                            tooltip: 'Synchronizovat Trakt.tv',
                            icon: const Icon(Icons.sync_rounded,
                                color: Colors.white),
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              try {
                                await appState.syncTrakt();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Trakt.tv synchronizace dokončena')),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(e.toString()),
                                      backgroundColor: NetflixTheme.netflixRed,
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        IconButton(
                          tooltip: 'Nastavení',
                          icon: const Icon(Icons.settings_rounded,
                              color: Colors.white, size: 25),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const SettingsScreen()),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (traktUser.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: NetflixTheme.bgElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: NetflixTheme.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            color: NetflixTheme.matchGreen, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'Trakt.tv propojeno: $traktUser',
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_hist',
                title: 'Rozkoukané (${appState.history.length})',
                items: appState.history,
                emptyText: 'Zatím jste nic nepřehráli.',
                portrait: false,
                showProgress: true,
                trailingAction: appState.history.isNotEmpty
                    ? TextButton(
                        onPressed: () => appState.clearHistory(),
                        child: const Text('Vymazat',
                            style: TextStyle(color: NetflixTheme.textSecondary)),
                      )
                    : null,
                onCardTap: (it, _) =>
                    showStreamPickerSheet(context, PlayContext.fromMediaItem(it)),
              ),
            ),

            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_wl',
                title: 'Chci vidět (${appState.watchlist.length})',
                items: appState.watchlist,
                emptyText:
                    'Seznam Chci vidět je prázdný. Přidejte titul tlačítkem + Můj seznam.',
                onCardTap: (it, heroTag) => showTitleDetailModal(
                    context, it.mediaType, it.id,
                    fallback: it, heroTag: heroTag),
              ),
            ),

            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_fav',
                title: 'Oblíbené (${appState.favorites.length})',
                items: appState.favorites,
                emptyText: 'Seznam oblíbených je prázdný.',
                onCardTap: (it, heroTag) => showTitleDetailModal(
                    context, it.mediaType, it.id,
                    fallback: it, heroTag: heroTag),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 114)),
          ],
        ),
      ),
    );
  }

  Widget _sectionBlock(
    BuildContext context, {
    required String scopeKey,
    required String title,
    required List<MediaItem> items,
    required String emptyText,
    required void Function(MediaItem item, String heroTag) onCardTap,
    bool portrait = true,
    bool showProgress = false,
    Widget? trailingAction,
  }) {
    final cardWidth = portrait ? 114.0 : 216.0;
    final listHeight = portrait ? 171.0 : 122.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                if (trailingAction != null) trailingAction,
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: NetflixTheme.bgElevated.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: NetflixTheme.borderSubtle),
                ),
                child: Text(
                  emptyText,
                  style: const TextStyle(
                    color: NetflixTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: listHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final it = items[idx];
                  final heroTag = '${scopeKey}_${idx}_${it.uniqueKey}';
                  return MediaCard(
                    item: it,
                    width: cardWidth,
                    portrait: portrait,
                    showProgress: showProgress,
                    heroTag: heroTag,
                    onTap: () => onCardTap(it, heroTag),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}