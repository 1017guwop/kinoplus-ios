import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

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
  int _tab = 0; // 0 = known, 1 = movies, 2 = tv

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
                      Text(_error!, style: const TextStyle(color: Colors.white70)),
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
                      expandedHeight: 240,
                      pinned: true,
                      backgroundColor: NetflixTheme.bgBlack,
                      flexibleSpace: FlexibleSpaceBar(
                        title: Text(
                          p!.name.isNotEmpty ? p.name : widget.initialName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        background: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (p.fanart.isNotEmpty)
                              CachedNetworkImage(
                                imageUrl: p.fanart,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Image.asset(
                                    'assets/fanart.jpg',
                                    fit: BoxFit.cover),
                              )
                            else
                              Image.asset('assets/fanart.jpg',
                                  fit: BoxFit.cover),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black26,
                                    Colors.black87,
                                    Colors.black,
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              left: 16,
                              bottom: 52,
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: p.profile.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: p.profile,
                                            width: 74,
                                            height: 98,
                                            fit: BoxFit.cover,
                                          )
                                        : Container(
                                            width: 74,
                                            height: 98,
                                            color: NetflixTheme.bgElevated,
                                            child: const Icon(Icons.person,
                                                size: 38),
                                          ),
                                  ),
                                  const SizedBox(width: 14),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (p.department.isNotEmpty)
                                        Text(
                                          p.department,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      if (p.birthday.isNotEmpty)
                                        Text(
                                          'Narození: ${p.birthday}',
                                          style: const TextStyle(
                                            color: NetflixTheme.textSecondary,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      if (p.placeOfBirth.isNotEmpty)
                                        SizedBox(
                                          width: 210,
                                          child: Text(
                                            p.placeOfBirth,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: NetflixTheme.textMuted,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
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
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.biography.isNotEmpty) ...[
                              Text(
                                p.biography,
                                style: const TextStyle(
                                  color: NetflixTheme.textSecondary,
                                  fontSize: 13.5,
                                  height: 1.45,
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
                            const SizedBox(height: 14),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: 0.65,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, idx) {
                            final it = items[idx];
                            return MediaCard(
                              item: it,
                              portrait: true,
                              onTap: () => showTitleDetailModal(
                                  context, it.mediaType, it.id,
                                  fallback: it),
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
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => setState(() => _tab = idx),
      selectedColor: NetflixTheme.netflixRed,
      backgroundColor: NetflixTheme.bgElevated,
      labelStyle: TextStyle(
        color: active ? Colors.white : NetflixTheme.textSecondary,
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
      side: BorderSide.none,
    );
  }
}
