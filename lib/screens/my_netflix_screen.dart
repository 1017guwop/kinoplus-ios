import 'package:flutter/cupertino.dart';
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

  String _profileDisplayName(AppState appState) {
    final trakt = (appState.traktSession?.username ?? '').trim();
    if (trakt.isNotEmpty) return trakt;
    final ws = appState.settings.webshareUsername.trim();
    if (ws.isNotEmpty) return ws.split('@').first;
    return '';
  }

  Widget _buildProfileAvatar(String displayName) {
    final initial =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : '';
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE50914), Color(0xFF8B0000)],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: initial.isNotEmpty
          ? Text(
              initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            )
          : const Icon(
              CupertinoIcons.person_fill,
              color: Colors.white,
              size: 18,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final traktUser = appState.traktSession?.username ?? '';
    final profileName = _profileDisplayName(appState);
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        _buildProfileAvatar(profileName),
                        const SizedBox(width: 11),
                        const Text(
                          'Můj profil',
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
                          GestureDetector(
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              try {
                                await appState.syncTrakt();
                                if (context.mounted) {
                                  NetflixTheme.showIosToast(
                                    context,
                                    'Trakt.tv synchronizace dokončena',
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  NetflixTheme.showIosToast(
                                    context,
                                    e.toString().replaceFirst('Exception: ', ''),
                                    isError: true,
                                  );
                                }
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                CupertinoIcons.arrow_2_circlepath,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(context).push(
                              CupertinoPageRoute<void>(
                                  builder: (_) => const SettingsScreen()),
                            );
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(
                              CupertinoIcons.gear_solid,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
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
                        const Icon(
                          CupertinoIcons.checkmark_alt_circle_fill,
                          color: NetflixTheme.iosGreen,
                          size: 19,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          'Trakt.tv propojeno: $traktUser',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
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
                    ? GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          appState.clearHistory();
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Vymazat',
                            style: TextStyle(
                              color: NetflixTheme.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : null,
                onCardTap: (it, _) => showStreamPickerSheet(
                    context, PlayContext.fromMediaItem(it)),
              ),
            ),
            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_wl',
                title: 'Sleduji / Chci vidět (${appState.watchlist.length})',
                items: appState.watchlist,
                emptyText:
                    'Seznam Sleduji je prázdný. Přidejte titul tlačítkem + Můj seznam.',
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
            SliverToBoxAdapter(
              child: SizedBox(height: (bottomPad > 0 ? bottomPad : 12) + 88),
            ),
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
                  color: NetflixTheme.bgElevated.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: NetflixTheme.borderSubtle),
                ),
                child: Text(
                  emptyText,
                  style: const TextStyle(
                    color: NetflixTheme.textSecondary,
                    fontSize: 14.5,
                    height: 1.4,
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