// Album, playlist, artist and song-list pages, laid out as Apple Music lays them out.

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../player.dart';
import '../strings.dart';
import '../theme.dart';
import 'widgets.dart';

/// A page with a round glass back button floating over its content.
class DetailScaffold extends StatelessWidget {
  final Widget child;
  final Color? tint;

  const DetailScaffold({super.key, required this.child, this.tint});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Brand.background,
      body: Aurora(
        tint: tint,
        child: Stack(
          children: [
            Positioned.fill(child: child),
            if (Navigator.of(context).canPop())
              Positioned(
                left: 12,
                top: top + 6,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Glass(
                    radius: BorderRadius.circular(22),
                    opacity: 0.16,
                    blur: 20,
                    child: const SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left_rounded, size: 30)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

double _bottomPad(BuildContext context) => MediaQuery.paddingOf(context).bottom + 28;

/// An album's or playlist's songs: the cover centred, its title, the artist in the accent
/// colour, Play and Shuffle, the songs numbered, and how many and how long at the end.
class CollectionPage extends StatefulWidget {
  final MusicCard card;
  final bool isAlbum;

  const CollectionPage.album(this.card, {super.key}) : isAlbum = true;
  const CollectionPage.playlist(this.card, {super.key}) : isAlbum = false;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late Future<Collection> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final c = widget.card;
    _future = widget.isAlbum ? YtMusic.instance.album(c.id) : YtMusic.instance.playlist(c.id, title: c.title, cover: c.thumb);
  }

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      child: FutureBuilder<Collection>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return Loading(error: snap.error, retry: () => setState(_load));
          }
          final c = snap.data!;
          final minutes = c.tracks.fold<int>(0, (s, t) => s + (t.seconds ?? 0)) ~/ 60;
          final parts = c.subtitle.split(' • ');
          final artist = widget.isAlbum && parts.isNotEmpty ? parts.first : widget.card.subtitle;
          final rest = widget.isAlbum && parts.length > 1 ? parts.sublist(1).join(' • ') : '';
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 60, bottom: _bottomPad(context)),
            children: [
              Center(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 36, offset: Offset(0, 16))],
                  ),
                  child: Artwork(url: c.thumb ?? widget.card.thumb, size: 250, radius: 12),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(c.title.isEmpty ? widget.card.title : c.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(artist, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.accentText, fontSize: 20, fontWeight: FontWeight.w500)),
              ),
              if (rest.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(rest, textAlign: TextAlign.center, style: const TextStyle(color: Brand.textDim, fontSize: 13, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 18),
              PlayShuffle(tracks: c.tracks),
              const SizedBox(height: 14),
              for (var i = 0; i < c.tracks.length; i++)
                SizedBox(
                  height: widget.isAlbum ? 54 : 66,
                  child: TrackTile(track: c.tracks[i], tracks: c.tracks, index: i, showArt: !widget.isAlbum),
                ),
              if (c.tracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    '${c.tracks.length} ${tr('songs_count')}${minutes > 0 ? ', $minutes ${tr('minutes')}' : ''}',
                    style: const TextStyle(color: Brand.textDim, fontSize: 14),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// An artist: a full-width picture with the name over it and a play button, then top
/// songs and the artist's albums, singles and videos.
class ArtistScreen extends StatefulWidget {
  final MusicCard card;

  const ArtistScreen({super.key, required this.card});

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  late Future<ArtistPage> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = YtMusic.instance.artist(widget.card.id);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return DetailScaffold(
      child: FutureBuilder<ArtistPage>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return Loading(error: snap.error, retry: () => setState(_load));
          }
          final a = snap.data!;
          final name = a.name.isEmpty ? widget.card.title : a.name;
          final pic = a.thumb ?? widget.card.thumb;
          final top = a.top.take(20).toList();
          return ListView(
            padding: EdgeInsets.only(bottom: _bottomPad(context)),
            children: [
              SizedBox(
                height: width * 0.95,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (pic != null) Image.network(pic, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.25, 0.65, 1],
                          colors: [Color(0x66000000), Color(0x00000000), Color(0x33000000), Brand.background],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 16,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.05)),
                          ),
                          if (a.top.isNotEmpty)
                            Material(
                              color: Brand.violet,
                              shape: const CircleBorder(),
                              elevation: 6,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => PlayerController.instance.playAll(a.top),
                                child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.play_arrow_rounded, size: 30, color: Colors.white)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (top.isNotEmpty) ShelfView(shelf: Shelf(title: tr('top_songs'), songs: top, cards: const [])),
              for (final s in a.shelves) ShelfView(shelf: s),
            ],
          );
        },
      ),
    );
  }
}

/// Every song in a shelf or list, with Play and Shuffle.
class SongListPage extends StatelessWidget {
  final String title;
  final List<Track> tracks;

  const SongListPage({super.key, required this.title, required this.tracks});

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: _bottomPad(context)),
        children: [
          LargeTitle(title),
          const SizedBox(height: 10),
          PlayShuffle(tracks: tracks),
          const SizedBox(height: 10),
          for (var i = 0; i < tracks.length; i++) SizedBox(height: 66, child: TrackTile(track: tracks[i], tracks: tracks, index: i)),
        ],
      ),
    );
  }
}
