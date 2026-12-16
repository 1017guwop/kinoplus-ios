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

  static const List<List<Color>> _avatarGradients = [
    [Color(0xFFE50914), Color(0xFF8B0000)],
    [Color(0xFF0A84FF), Color(0xFF0040A8)],
    [Color(0xFF30D158), Color(0xFF106B26)],
    [Color(0xFFFF9F0A), Color(0xFF9C4B00)],
    [Color(0xFFBF5AF2), Color(0xFF5A1880)],
    [Color(0xFFFF375F), Color(0xFF8F0D2D)],
  ];

  static List<Color> gradientForIndex(int idx) =>
      _avatarGradients[idx.abs() % _avatarGradients.length];

  Future<void> _showAddProfileDialog(
      BuildContext context, AppState appState) async {
    HapticFeedback.lightImpact();
    final ctrl = TextEditingController();
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Nový profil'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Jméno profilu (např. Jana, Děti)',
            placeholderStyle: const TextStyle(color: NetflixTheme.textMuted),
            style: const TextStyle(color: Colors.white),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: false,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zrušit'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final name = ctrl.text.trim();
              Navigator.of(ctx).pop();
              if (name.isNotEmpty) {
                await appState.addProfile(name);
                if (context.mounted) {
                  NetflixTheme.showIosToast(context, 'Profil "$name" vytvořen');
                }
              }
            },
            child: const Text('Vytvořit'),
          ),
        ],
      ),
    );
  }

  Future<void> _showRenameProfileDialog(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) async {
    final ctrl = TextEditingController(text: profile.name);
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Přejmenovat profil'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: 'Nové jméno profilu',
            placeholderStyle: const TextStyle(color: NetflixTheme.textMuted),
            style: const TextStyle(color: Colors.white),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Zrušit'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final name = ctrl.text.trim();
              Navigator.of(ctx).pop();
              if (name.isNotEmpty) {
                await appState.renameProfile(profile.id, name);
              }
            },
            child: const Text('Uložit'),
          ),
        ],
      ),
    );
  }

  void _showManageProfilesSheet(BuildContext context, AppState appState) {
    HapticFeedback.lightImpact();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Spravovat profily'),
        message: const Text(
            'Vyberte profil pro přejmenování nebo smazání. Každý profil má vlastní Trakt.tv, historii a seznamy.'),
        actions: appState.profiles.map((p) {
          final isActive = p.id == appState.activeProfile.id;
          return CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showProfileOptionsSheet(context, appState, p);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  p.name,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (isActive) ...[
                  const SizedBox(width: 6),
                  const Icon(CupertinoIcons.checkmark_alt,
                      color: NetflixTheme.iosGreen, size: 17),
                ],
              ],
            ),
          );
        }).toList(),
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Hotovo'),
        ),
      ),
    );
  }

  void _showProfileOptionsSheet(
    BuildContext context,
    AppState appState,
    UserProfile profile,
  ) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(profile.name),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showRenameProfileDialog(context, appState, profile);
            },
            child: const Text('Přejmenovat profil'),
          ),
          if (appState.profiles.length > 1)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () async {
                Navigator.of(ctx).pop();
                await appState.deleteProfile(profile.id);
                if (context.mounted) {
                  NetflixTheme.showIosToast(
                      context, 'Profil "${profile.name}" byl odstraněn');
                }
              },
              child: const Text('Smazat profil'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Zrušit'),
        ),
      ),
    );
  }

  Widget _buildProfileTile(
    BuildContext context,
    AppState appState,
    UserProfile profile,
    bool isActive,
  ) {
    final colors = gradientForIndex(profile.colorIndex);
    final initial =
        profile.name.isNotEmpty ? profile.name[0].toUpperCase() : '?';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        appState.switchProfile(profile.id);
      },
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _showProfileOptionsSheet(context, appState, profile);
      },
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 66,
              height: 66,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isActive ? Colors.white : Colors.transparent,
                  width: 2.0,
                ),
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              profile.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isActive ? Colors.white : NetflixTheme.textSecondary,
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddProfileTile(BuildContext context, AppState appState) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showAddProfileDialog(context, appState),
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            Container(
              width: 66,
              height: 66,
              padding: const EdgeInsets.all(2.5),
              child: Container(
                decoration: BoxDecoration(
                  color: NetflixTheme.bgElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  CupertinoIcons.plus,
                  color: Colors.white70,
                  size: 26,
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Přidat profil',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: NetflixTheme.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingsTile({
    required IconData icon,
    required Color iconBg,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    bool showDivider = true,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: iconBg.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: iconBg, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: NetflixTheme.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Icon(
                  CupertinoIcons.chevron_right,
                  color: NetflixTheme.textMuted,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(
            height: 0.5,
            indent: 60,
            color: Colors.white.withValues(alpha: 0.08),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final activeProf = appState.activeProfile;
    final traktUser = activeProf.traktSession?.username ?? '';
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return ColoredBox(
      color: NetflixTheme.bgBlack,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // Hlavička + Spravovat profily
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Můj profil',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: Colors.white,
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _showManageProfilesSheet(context, appState),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: NetflixTheme.bgElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: NetflixTheme.borderSubtle,
                            width: 0.7,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.pencil,
                                color: Colors.white70, size: 14),
                            SizedBox(width: 5),
                            Text(
                              'Spravovat profily',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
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

            // Horizontální výběr uživatelských profilů
            SliverToBoxAdapter(
              child: SizedBox(
                height: 98,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: appState.profiles.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (ctx, idx) {
                    if (idx == appState.profiles.length) {
                      return _buildAddProfileTile(context, appState);
                    }
                    final prof = appState.profiles[idx];
                    return _buildProfileTile(
                      context,
                      appState,
                      prof,
                      prof.id == activeProf.id,
                    );
                  },
                ),
              ),
            ),

            // Trakt status pro vybraný profil (pokud je připojen)
            if (traktUser.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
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
                        Expanded(
                          child: Text(
                            'Trakt.tv (${activeProf.name}): $traktUser',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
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
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              CupertinoIcons.arrow_2_circlepath,
                              color: Colors.white70,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Čistá sekce Nastavení (3 dlaždice)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 2, bottom: 8),
                      child: Text(
                        'Nastavení',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: NetflixTheme.bgElevated,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: NetflixTheme.borderSubtle,
                          width: 0.7,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          _settingsTile(
                            icon: CupertinoIcons.person_crop_circle,
                            iconBg: NetflixTheme.iosBlue,
                            title: 'Nastavení účtu',
                            subtitle:
                                'Trakt.tv (${activeProf.name}), TMDB, Webshare, Přehraj.to, Titulky.com',
                            onTap: () => Navigator.of(context).push(
                              CupertinoPageRoute<void>(
                                  builder: (_) => const AccountSettingsScreen()),
                            ),
                          ),
                          _settingsTile(
                            icon: CupertinoIcons.gear_solid,
                            iconBg: const Color(0xFF8E8E93),
                            title: 'Nastavení aplikace',
                            subtitle:
                                'Jazyk audia, kvalita videa, titulky a chování přehrávače',
                            onTap: () => Navigator.of(context).push(
                              CupertinoPageRoute<void>(
                                  builder: (_) => const AppSettingsScreen()),
                            ),
                          ),
                          _settingsTile(
                            icon: CupertinoIcons.trash,
                            iconBg: NetflixTheme.netflixRed,
                            title: 'Vymazat mezipaměť (Cache)',
                            subtitle:
                                'Uvolní dočasné soubory a obnoví metadata',
                            showDivider: false,
                            onTap: () async {
                              await appState.clearAllCaches();
                              if (context.mounted) {
                                NetflixTheme.showIosToast(
                                  context,
                                  'Mezipaměť (Cache) byla úspěšně vymazána',
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_hist_${activeProf.id}',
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

            SliverToBoxAdapter(
              child: _sectionBlock(
                context,
                scopeKey: 'mn_fav_${activeProf.id}',
                title: 'Oblíbené (${appState.favorites.length})',
                items: appState.favorites,
                emptyText: 'Seznam oblíbených je prázdný.',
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