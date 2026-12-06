import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/netflix_theme.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/media_card.dart';

class PersonScreen extends StatefulWidget {
  final int personId;
  final String initialName;

  const PersonScreen({
    super.key,
    required this.personId,
    this.initialName = '',
  });

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  PersonProfile? _profile;
  bool _loading = true;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final appState = AppStateScope.of(context);
    try {
      final p = await appState.tmdb.getPersonProfileAndCredits(
        appState.settings,
        widget.personId,
      );
      if (!mounted) return;
      setState(() {
        _profile = p;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final mq = MediaQuery.of(context);
    final isLandscape = mq.size.width > mq.size.height;
    final cols = isLandscape ? 5 : 3;
    final items = p == null
        ? const <MediaItem>[]
        : (_tab == 0 ? p.known : (_tab == 1 ? p.movies : p.tv));

    return Scaffold(
      backgroundColor: NetflixTheme.bgBlack,
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: NetflixTheme.netflixRed))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!,
                          style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Zpět'),
                      ),
                    ],
                  ),
                )
              : CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    SliverAppBar(
                      expandedHeight: 245,
                      pinned: true,
                      backgroundColor: NetflixTheme.bgBlack,
                      leading: IconButton(
                        icon: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.arrow_back_ios_new_rounded,
                              size: 18, color: Colors.white),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      flexibleSpace: FlexibleSpaceBar(
                        background: Stack(
                          fit: StackFit.expand,
                          children: [
                            ShaderMask(
                              shaderCallback: (rect) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.white, Colors.transparent],
                                stops: [0.35, 1.0],
                              ).createShader(rect),
                              blendMode: BlendMode.dstIn,
                              child: p!.fanart.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: p.fanart,
                                      memCacheWidth: 900,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => Image.asset(
                                          'assets/fanart.jpg',
                                          fit: BoxFit.cover),
                                    )
                                  : Image.asset('assets/fanart.jpg',
                                      fit: BoxFit.cover),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 14,
                              child: Row(
                                children: [
                                  Container(
                                    width: 84,
                                    height: 84,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white24, width: 2),
                                    ),
                                    child: ClipOval(
                                      child: p.profile.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: p.profile,
                                              memCacheWidth: 260,
                                              fit: BoxFit.cover,
                                            )
                                          : Container(
                                              color: NetflixTheme.bgElevated,
                                              child: const Icon(Icons.person,
                                                  size: 38),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          p.name.isNotEmpty
                                              ? p.name
                                              : widget.initialName,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.4,
                                          ),
                                        ),
                                        if (p.department.isNotEmpty)
                                          Text(
                                            p.department,
                                            style: const TextStyle(
                                              color: NetflixTheme.textSecondary,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                        if (p.birthday.isNotEmpty)
                                          Text(
                                            'Narození: ${p.birthday}',
                                            style: const TextStyle(
                                              color: NetflixTheme.textMuted,
                                              fontSize: 12,
                                            ),
                                          ),
                                        if (p.placeOfBirth.isNotEmpty)
                                          Text(
                                            p.placeOfBirth,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: NetflixTheme.textMuted,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.biography.isNotEmpty) ...[
                              Text(
                                p.biography,
                                style: const TextStyle(
                                  color: NetflixTheme.textSecondary,
                                  fontSize: 13.5,
                                  height: 1.48,
                                ),
                              ),
                              const SizedBox(height: 18),
                            ],
                            Wrap(
                              spacing: 8,
                              children: [
                                _tabChip(0, 'Nejznámější (${p.known.length})'),
                                _tabChip(1, 'Filmy (${p.movies.length})'),
                                _tabChip(2, 'Seriály (${p.tv.length})'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 44),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          childAspectRatio: 0.66,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 12,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, idx) {
                            final it = items[idx];
                            final heroTag =
                                'person_${widget.personId}_${_tab}_${idx}_${it.uniqueKey}';
                            return MediaCard(
                              item: it,
                              portrait: true,
                              heroTag: heroTag,
                              onTap: () => showTitleDetailModal(
                                context,
                                it.mediaType,
                                it.id,
                                fallback: it,
                                heroTag: heroTag,
                              ),
                            );
                          },
                          childCount: items.length,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _tabChip(int idx, String label) {
    final active = _tab == idx;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _tab = idx);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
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
