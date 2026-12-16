import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';
import '../widgets/profile_header_actions.dart';
import '../widgets/stream_sheet.dart';

class MyNetflixScreen extends StatelessWidget {
  const MyNetflixScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final activeProf = appState.activeProfile;
    final traktUser = activeProf.traktSession?.username ?? '';
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // Horní navigační řádek: Nadpis vlevo, Profil + Ozubené kolečko vpravo
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: const [
                    Text(
                      'Můj profil',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: Color(0xFFFFFFFF),
                        decoration: TextDecoration.none,
                      ),
                    ),
                    ProfileHeaderActions(),
                  ],
                ),
              ),
            ),

            // Kompaktní hlavička aktivního profilu (avatar 64 × 64 px, jméno, Trakt odznak)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141418),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0x14FFFFFF),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      ProfileHeaderActions.buildAvatarWidget(
                        profile: activeProf,
                        size: 64,
                        fontSize: 24,
                        borderRadius: 16,
                        showActiveBorder: true,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              activeProf.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFFFFFFF),
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 6),
                            if (traktUser.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0x2630D158),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      CupertinoIcons.checkmark_alt_circle_fill,
                                      color: Color(0xFF30D158),
                                      size: 13,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'Trakt: $traktUser',
                                      style: const TextStyle(
                                        color: Color(0xFF30D158),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              const Text(
                                'Bez propojení s Trakt.tv',
                                style: TextStyle(
                                  color: Color(0xFF8E8E93),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            ProfileHeaderActions.showSwitchProfilesSheet(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C22),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0x14FFFFFF),
                              width: 0.5,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.arrow_2_circlepath,
                                color: Color(0xFF0A84FF),
                                size: 13,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'Změnit',
                                style: TextStyle(
                                  color: Color(0xFF0A84FF),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 1. Rozkoukané (16:9 karty s červeným progress barem)
            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_hist_${activeProf.id}',
                title: 'Rozkoukané (${appState.history.length})',
                items: appState.history,
                emptyText: 'Tento profil zatím nemá žádné rozkoukané tituly.',
                portrait: false,
                showProgress: true,
                trailingAction: appState.history.isNotEmpty
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          appState.clearHistory();
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            'Vymazat',
                            style: TextStyle(
                              color: Color(0xFF8E8E93),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      )
                    : null,
                onCardTap: (it, _) => showStreamPickerSheet(
                    context, PlayContext.fromMediaItem(it)),
              ),
            ),

            // 2. Můj seznam / Chci vidět (2:3 plakáty)
            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_wl_${activeProf.id}',
                title: 'Můj seznam / Chci vidět (${appState.watchlist.length})',
                items: appState.watchlist,
                emptyText:
                    'Seznam Chci vidět je prázdný. Přidejte titul tlačítkem + Můj seznam.',
                onCardTap: (it, heroTag) => showTitleDetailModal(
                    context, it.mediaType, it.id,
                    fallback: it, heroTag: heroTag),
              ),
            ),

            // 3. Oblíbené (2:3 plakáty)
            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_fav_${activeProf.id}',
                title: 'Oblíbené (${appState.favorites.length})',
                items: appState.favorites,
                emptyText: 'Tento profil zatím nemá žádné oblíbené tituly.',
                onCardTap: (it, heroTag) => showTitleDetailModal(
                    context, it.mediaType, it.id,
                    fallback: it, heroTag: heroTag),
              ),
            ),

            SliverToBoxAdapter(
              child: SizedBox(
                height: ((bottomPad > 0.0 ? bottomPad : 12.0) + 88.0).toDouble(),
              ),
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
      padding: const EdgeInsets.only(bottom: 22),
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
                    color: Color(0xFFFFFFFF),
                    decoration: TextDecoration.none,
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
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0x14FFFFFF),
                    width: 0.5,
                  ),
                ),
                child: Text(
                  emptyText,
                  style: const TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 13.5,
                    height: 1.4,
                    decoration: TextDecoration.none,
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