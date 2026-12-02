import 'package:flutter/material.dart';

import '../api/models.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'pages.dart';
import 'widgets.dart';

/// Library: Favorite Songs and Recently Played as rows, then recent covers in a grid.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: Store.instance,
        builder: (context, _) {
          final s = Store.instance;
          final recent = s.recent;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(top: pad.top + 10),
                sliver: SliverToBoxAdapter(child: LargeTitle(tr('library'))),
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    _Row(
                      icon: Icons.star_rounded,
                      label: tr('favorites'),
                      count: s.favorites.length,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SongListPage(title: tr('favorites'), tracks: List.of(s.favorites)))),
                    ),
                    _Row(
                      icon: Icons.history_rounded,
                      label: tr('recent'),
                      count: recent.length,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SongListPage(title: tr('recent'), tracks: List.of(recent)))),
                    ),
                  ],
                ),
              ),
              if (recent.isEmpty && s.favorites.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(40, 80, 40, 0),
                    child: Column(
                      children: [
                        const Icon(Icons.library_music_rounded, size: 54, color: Colors.white24),
                        const SizedBox(height: 14),
                        Text(tr('empty_library'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.textDim, fontSize: 15)),
                      ],
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(child: SectionHeader(tr('recently_added'))),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, pad.bottom + 28),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 18, crossAxisSpacing: 16, childAspectRatio: 0.78),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final t = recent[i];
                        return LayoutBuilder(
                          builder: (context, c) => CardTile(
                            width: c.maxWidth,
                            card: MusicCard(title: t.title, subtitle: t.artists, thumb: t.art(400) ?? t.thumb, kind: CardKind.song, id: t.id),
                          ),
                        );
                      },
                      childCount: recent.length,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;

  const _Row({required this.icon, required this.label, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 18),
        child: Row(
          children: [
            Icon(icon, color: Brand.accentText, size: 26),
            const SizedBox(width: 16),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 15),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Brand.divider, width: 0.5))),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w500))),
                    if (count > 0) Text('$count', style: const TextStyle(color: Brand.textDim, fontSize: 15)),
                    const Padding(padding: EdgeInsets.only(left: 4, right: 12), child: Icon(Icons.chevron_right_rounded, color: Colors.white38)),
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
