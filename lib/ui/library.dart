import 'package:flutter/material.dart';

import '../api/account.dart';
import '../api/extra.dart';
import '../api/models.dart';
import '../api/ytmusic.dart';
import '../downloads.dart';
import '../settings.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'pages.dart';
import 'transfer.dart';
import 'settings_screen.dart';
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
        listenable: Listenable.merge([Store.instance, Account.instance]),
        builder: (context, _) {
          final s = Store.instance;
          final signedIn = Account.instance.signedIn;
          void go(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
          final recent = s.recent;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(top: pad.top + 10),
                sliver: SliverToBoxAdapter(child: LargeTitle(tr('library'), trailing: const AccountButton())),
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    if (signedIn) ...[
                      _Row(
                        icon: Icons.queue_music_rounded,
                        label: tr('playlists'),
                        onTap: () => go(CardGridPage(
                          title: tr('playlists'),
                          load: YtMusic.instance.libraryPlaylists,
                          header: Builder(
                            builder: (context) => ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                              leading: Icon(Icons.add_rounded, color: Brand.accentText),
                              title: Text(tr('new_playlist'), style: TextStyle(color: Brand.accentText, fontWeight: FontWeight.w600)),
                              onTap: () async {
                                final name = await askText(context, tr('new_playlist'), action: 'create');
                                if (name != null && context.mounted) await attempt(context, () => YtMusic.instance.createPlaylist(name), done: name);
                              },
                            ),
                          ),
                        )),
                      ),
                      _Row(icon: Icons.mic_external_on_rounded, label: tr('artists'), onTap: () => go(CardGridPage(title: tr('artists'), load: YtMusic.instance.libraryArtists))),
                      _Row(icon: Icons.album_rounded, label: tr('albums'), onTap: () => go(CardGridPage(title: tr('albums'), load: YtMusic.instance.libraryAlbums))),
                      _Row(icon: Icons.favorite_rounded, label: tr('liked_songs'), onTap: () => go(LoadingSongsPage(title: tr('liked_songs'), load: YtMusic.instance.likedSongs))),
                      if (Settings.instance.showPodcasts)
                        _Row(icon: Icons.podcasts_rounded, label: tr('podcasts'), onTap: () => go(CardGridPage(title: tr('podcasts'), load: libraryPodcasts))),
                      _Row(icon: Icons.history_rounded, label: tr('history'), onTap: () => go(LoadingSongsPage(title: tr('history'), load: YtMusic.instance.history))),
                      _Row(icon: Icons.cloud_upload_rounded, label: tr('uploads'), onTap: () => go(LoadingSongsPage(title: tr('uploads'), load: YtMusic.instance.uploads))),
                      SectionHeader(tr('on_this_phone')),
                    ] else
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                        leading: Icon(Icons.account_circle_rounded, color: Brand.accentText, size: 30),
                        title: Text(tr('sign_in'), style: TextStyle(color: Brand.accentText, fontWeight: FontWeight.w600)),
                        subtitle: Text(tr('sign_in_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                        onTap: () => openSettings(context),
                      ),
                    ListenableBuilder(
                      listenable: Downloads.instance,
                      builder: (context, _) => _Row(
                        icon: Icons.arrow_circle_down_rounded,
                        label: tr('downloads'),
                        count: Downloads.instance.done.length,
                        onTap: () => go(const DownloadsPage()),
                      ),
                    ),
                    _Row(icon: Icons.swap_horiz_rounded, label: tr('from_spotify'), onTap: () => go(const SpotifyImportPage())),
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
              if (!signedIn && recent.isEmpty && s.favorites.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(40, 80, 40, 0),
                    child: Column(
                      children: [
                        Icon(Icons.library_music_rounded, size: 54, color: Brand.textDim),
                        const SizedBox(height: 14),
                        Text(tr('empty_library'), textAlign: TextAlign.center, style: TextStyle(color: Brand.textDim, fontSize: 15)),
                      ],
                    ),
                  ),
                )
              else if (recent.isNotEmpty) ...[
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

  const _Row({required this.icon, required this.label, this.count = 0, required this.onTap});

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
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Brand.divider, width: 0.5))),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w500))),
                    if (count > 0) Text('$count', style: TextStyle(color: Brand.textDim, fontSize: 15)),
                    Padding(padding: EdgeInsets.only(left: 4, right: 12), child: Icon(Icons.chevron_right_rounded, color: Brand.textDim)),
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
