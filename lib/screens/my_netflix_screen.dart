import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_shader/liquid_glass_shader.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_card.dart';
import '../widgets/profile_header_actions.dart';
import '../widgets/stream_sheet.dart';

class MyNetflixScreen extends StatefulWidget {
  const MyNetflixScreen({super.key});

  @override
  State<MyNetflixScreen> createState() => _MyNetflixScreenState();
}

class _MyNetflixScreenState extends State<MyNetflixScreen> {
  int _segment = 0; // 0 = Rozkoukané, 1 = Chci vidět, 2 = Zhlédnuté

  /// Seskupí rozkoukané seriály podle `tmdbId` (1 seriál = 1 karta s nejnovější epizodou dle `playedAt`).
  List<MediaItem> _groupHistoryBySeries(List<MediaItem> raw) {
    final grouped = <String, MediaItem>{};
    for (final item in raw) {
      final key = (item.mediaType == 'tv' && item.id > 0)
          ? 'tv:${item.id}'
          : (item.historyKey.isNotEmpty
              ? item.historyKey
              : '${item.mediaType}:${item.id}:${item.title}');
      final existing = grouped[key];
      if (existing == null || item.playedAt > existing.playedAt) {
        grouped[key] = item;
      }
    }
    final list = grouped.values.toList()
      ..sort((a, b) => b.playedAt.compareTo(a.playedAt));
    return list;
  }

  Future<void> _openSelectiveDeleteSheet(
    BuildContext context, {
    required String title,
    required List<MediaItem> items,
    required bool isHistory,
    required Future<void> Function(Set<String> keys) onConfirmDelete,
  }) async {
    if (items.isEmpty) return;
    AppHaptics.light();

    final appState = AppStateScope.of(context);
    String keyOf(MediaItem it) => isHistory ? it.historyKey : it.uniqueKey;
    final selected = <String>{};

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0A0A0C),
      barrierColor: Colors.black.withValues(alpha: 0.65),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final allKeys = items.map(keyOf).toSet();
          final allSelected =
              allKeys.isNotEmpty && selected.length == allKeys.length;
          final bottomPad = MediaQuery.of(ctx).padding.bottom;

          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Vymazat z: $title',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: NetflixTheme.displayFont,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  letterSpacing: -0.4,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                selected.isEmpty
                                    ? 'Vyberte položky ke smazání'
                                    : 'Vybráno: ${selected.length} z ${items.length}',
                                style: const TextStyle(
                                  color: Color(0xFF8E8E93),
                                  fontSize: 12.5,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                        LiquidGlassIconButton(
                          icon: CupertinoIcons.xmark,
                          size: 32,
                          iconSize: 15,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            AppHaptics.selection();
                            setModalState(() {
                              if (allSelected) {
                                selected.clear();
                              } else {
                                selected
                                  ..clear()
                                  ..addAll(allKeys);
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141418),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  allSelected
                                      ? CupertinoIcons.checkmark_circle_fill
                                      : CupertinoIcons.circle,
                                  size: 16,
                                  color: allSelected
                                      ? Colors.white
                                      : Colors.white70,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  allSelected ? 'Zrušit výběr' : 'Vybrat vše',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0x14FFFFFF)),
                  Expanded(
                    child: ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final it = items[idx];
                        final key = keyOf(it);
                        final isSelected = selected.contains(key);
                        final thumbUrl =
                            isHistory ? it.bestBackdrop : it.bestPoster;
                        final subInfo = <String>[
                          if (it.mediaType == 'tv' &&
                              it.season != null &&
                              it.episode != null)
                            'S${it.season.toString().padLeft(2, '0')}E${it.episode.toString().padLeft(2, '0')}',
                          if (it.year.isNotEmpty) it.year,
                          if (isHistory && it.resumeDurationSec > 0)
                            '${((it.resumePositionSec / it.resumeDurationSec) * 100).clamp(0, 100).round()} % zhlédnuto',
                        ].join(' • ');

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            AppHaptics.selection();
                            setModalState(() {
                              if (isSelected) {
                                selected.remove(key);
                              } else {
                                selected.add(key);
                              }
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF22222A)
                                  : const Color(0xFF141418),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? CupertinoIcons.checkmark_circle_fill
                                      : CupertinoIcons.circle,
                                  color: isSelected
                                      ? Colors.white
                                      : const Color(0xFF6B6B7D),
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: isHistory ? 78 : 44,
                                    height: isHistory ? 44 : 62,
                                    child: thumbUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: thumbUrl,
                                            fit: BoxFit.cover,
                                            memCacheWidth: 200,
                                            filterQuality: FilterQuality.low,
                                            errorWidget: (_, __, ___) =>
                                                Image.asset(
                                              'assets/fanart.jpg',
                                              fit: BoxFit.cover,
                                              cacheWidth: 200,
                                            ),
                                          )
                                        : Image.asset(
                                            'assets/fanart.jpg',
                                            fit: BoxFit.cover,
                                            cacheWidth: 200,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        it.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                      if (subInfo.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          subInfo,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF8E8E93),
                                            fontSize: 12,
                                            decoration: TextDecoration.none,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      bottomPad > 0 ? 10 : 16,
                    ),
                    color: const Color(0xFF0E0E12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        borderRadius: BorderRadius.circular(14),
                        color: selected.isEmpty
                            ? const Color(0xFF1E1E26)
                            : const Color(0xFFFF453A),
                        onPressed: selected.isEmpty
                            ? null
                            : () async {
                                AppHaptics.medium();
                                var toDelete = Set<String>.from(selected);
                                if (isHistory) {
                                  // Smažeme všechny epizody patřící vybranému seskupenému seriálu
                                  final tvIdsToRemove = items
                                      .where((it) =>
                                          selected.contains(keyOf(it)) &&
                                          it.mediaType == 'tv' &&
                                          it.id > 0)
                                      .map((it) => it.id)
                                      .toSet();
                                  if (tvIdsToRemove.isNotEmpty) {
                                    for (final h in appState.history) {
                                      if (h.mediaType == 'tv' &&
                                          tvIdsToRemove.contains(h.id)) {
                                        toDelete.add(h.historyKey);
                                      }
                                    }
                                  }
                                }
                                final deletedCount = selected.length;
                                Navigator.of(ctx).pop();
                                await onConfirmDelete(toDelete);
                                if (context.mounted) {
                                  NetflixTheme.showIosToast(
                                    context,
                                    'Smazáno $deletedCount položek',
                                  );
                                }
                              },
                        child: Text(
                          selected.isEmpty
                              ? 'Vyberte položky'
                              : 'Smazat vybrané (${selected.length})',
                          style: TextStyle(
                            color: selected.isEmpty
                                ? Colors.white38
                                : Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _segItem(int idx, String label, AppState appState) {
    final active = _segment == idx;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.selection();
        setState(() => _segment = idx);
        if (idx == 2) {
          unawaited(appState.hydrateWatchedItemsIfNeeded());
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: active ? const Color(0xFF0A0A0C) : Colors.white,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            fontSize: 13,
            letterSpacing: -0.2,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }

  Widget _buildWideHistoryCard(MediaItem it) {
    final bgUrl = it.bestBackdrop;
    final remMin = it.resumeDurationSec > 0
        ? ((it.resumeDurationSec - it.resumePositionSec) / 60).round()
        : 0;
    final remText = remMin > 0 ? 'zbývá $remMin min' : '';
    final double progressRatio = it.resumeDurationSec > 0
        ? (it.resumePositionSec / it.resumeDurationSec).clamp(0.03, 1.0)
        : 0.05;
    final epSubtitle = (it.mediaType == 'tv' &&
            it.season != null &&
            it.episode != null)
        ? 'S${it.season.toString().padLeft(2, '0')}E${it.episode.toString().padLeft(2, '0')}${it.episodeTitle.isNotEmpty ? ' • ${it.episodeTitle}' : ''}'
        : '';

    return RepaintBoundary(
      child: LiquidGlassPressable(
        pressedScale: 0.98,
        onTap: () {
          AppHaptics.light();
          showStreamPickerSheet(context, PlayContext.fromMediaItem(it));
        },
        haptic: false,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: const Color(0xFF141418),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bgUrl.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: bgUrl,
                      fit: BoxFit.cover,
                      memCacheWidth: 720,
                      maxWidthDiskCache: 800,
                      filterQuality: FilterQuality.low,
                      fadeInDuration: const Duration(milliseconds: 140),
                      errorWidget: (_, __, ___) => Image.asset(
                        'assets/fanart.jpg',
                        fit: BoxFit.cover,
                        cacheWidth: 720,
                        filterQuality: FilterQuality.low,
                      ),
                    )
                  else
                    Image.asset(
                      'assets/fanart.jpg',
                      fit: BoxFit.cover,
                      cacheWidth: 720,
                      filterQuality: FilterQuality.low,
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x14000000),
                          Color(0x00000000),
                          Color(0xCC0A0A0C),
                        ],
                        stops: [0.0, 0.42, 1.0],
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.play_fill,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 12,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    it.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: NetflixTheme.displayFont,
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                  if (epSubtitle.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      epSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFB5B5BD),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (remText.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: Text(
                                  remText,
                                  style: const TextStyle(
                                    color: Color(0xFFD1D1D6),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progressRatio,
                            minHeight: 3.5,
                            backgroundColor: Colors.white24,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final topPad = mq.padding.top;
    final bottomPad = mq.padding.bottom;
    final headerHeight = topPad + 114.0;
    final gridBottomPad =
        ((bottomPad > 0.0 ? bottomPad : 12.0) + 92.0).toDouble();
    final cols = isLandscape ? 5 : 3;

    final groupedHistory = _groupHistoryBySeries(appState.history);
    final watchedItems = appState.watchedCatalogItems;
    final watchedTotalCount = appState.allWatchedUniqueKeys.length;

    final activeList = _segment == 0
        ? groupedHistory
        : (_segment == 1 ? appState.watchlist : watchedItems);
    final hasItems = activeList.isNotEmpty;
    final canClearActive = _segment != 2 && hasItems;

    return CupertinoPageScaffold(
      backgroundColor: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: NetflixTheme.mainTabBackgroundGradient,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: !hasItems
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          28,
                          headerHeight,
                          28,
                          gridBottomPad,
                        ),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141418),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            _segment == 0
                                ? 'Tento profil zatím nemá žádné rozkoukané tituly.'
                                : (_segment == 1
                                    ? 'Seznam Chci vidět je prázdný. Přidejte titul tlačítkem + Můj seznam.'
                                    : 'Zatím nemáte žádné zhlédnuté filmy ani seriály.'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF8E8E93),
                              fontSize: 14,
                              height: 1.45,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    )
                  : _segment == 0
                      ? ListView.separated(
                          key: ValueKey(
                            'mn_hist_list_${appState.activeProfile.id}',
                          ),
                          cacheExtent: 450,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: EdgeInsets.fromLTRB(
                            16,
                            headerHeight + 10,
                            16,
                            gridBottomPad,
                          ),
                          itemCount: groupedHistory.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 14),
                          itemBuilder: (_, idx) =>
                              _buildWideHistoryCard(groupedHistory[idx]),
                        )
                      : GridView.builder(
                          key: ValueKey(
                            'mn_grid_${_segment}_${appState.activeProfile.id}',
                          ),
                          cacheExtent: 450,
                          addRepaintBoundaries: true,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: EdgeInsets.fromLTRB(
                            16,
                            headerHeight + 10,
                            16,
                            gridBottomPad,
                          ),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            childAspectRatio: 2.0 / 3.0,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 12,
                          ),
                          itemCount: activeList.length,
                          itemBuilder: (_, idx) {
                            final it = activeList[idx];
                            final tag =
                                'mn_${_segment}_${idx}_${it.uniqueKey}';
                            return MediaCard(
                              item: it,
                              portrait: true,
                              forceWatchedBadge: _segment == 2,
                              heroTag: tag,
                              memCacheWidth: 360,
                              onTap: () => showTitleDetailModal(
                                context,
                                it.mediaType,
                                it.id,
                                fallback: it,
                                heroTag: tag,
                              ),
                            );
                          },
                        ),
            ),

            // Pevný horní fade pod hlavičkou
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  height: headerHeight + 18.0,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFF18191E),
                        Color(0xEE18191E),
                        Color(0x9918191E),
                        Color(0x0018191E),
                      ],
                      stops: [0.0, 0.54, 0.82, 1.0],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, topPad + 10.0, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Můj profil',
                          style: TextStyle(
                            fontFamily: NetflixTheme.displayFont,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: Color(0xFFFFFFFF),
                            decoration: TextDecoration.none,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canClearActive) ...[
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _openSelectiveDeleteSheet(
                                  context,
                                  title: _segment == 0
                                      ? 'Rozkoukané'
                                      : 'Chci vidět',
                                  items: activeList,
                                  isHistory: _segment == 0,
                                  onConfirmDelete: _segment == 0
                                      ? appState.removeHistoryKeys
                                      : appState.removeWatchlistKeys,
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    'Vymazat',
                                    style: TextStyle(
                                      color: Color(0xFFB5B5BD),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            const ProfileHeaderActions(),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Horizontálně posuvný pás přepínacích pilulek na Liquid Glass podkladu
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: GlassSurface(
                        borderRadius: BorderRadius.circular(999),
                        padding: EdgeInsets.zero,
                        style: GlassStyle.clear,
                        shareBackdrop: true,
                        rim: false,
                        edge: false,
                        shadows: const [
                          BoxShadow(
                            color: Color(0x28000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.24),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.all(3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _segItem(
                                  0,
                                  'Rozkoukané (${groupedHistory.length})',
                                  appState,
                                ),
                                const SizedBox(width: 4),
                                _segItem(
                                  1,
                                  'Chci vidět (${appState.watchlist.length})',
                                  appState,
                                ),
                                const SizedBox(width: 4),
                                _segItem(
                                  2,
                                  'Zhlédnuté ($watchedTotalCount)',
                                  appState,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}