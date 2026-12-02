import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../player.dart';
import '../theme.dart';
import 'mini_player.dart';
import 'widgets.dart';

/// An album's or playlist's songs.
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
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
      bottomNavigationBar: const MiniPlayer(),
      body: Aurora(
        child: FutureBuilder<Collection>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData) {
              return Loading(error: snap.error, retry: () => setState(_load));
            }
            final c = snap.data!;
            return ListView(
              padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 56, bottom: 24),
              children: [
                Center(child: Artwork(url: c.thumb ?? widget.card.thumb, size: 220, radius: 20)),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(c.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(c.subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Brand.textDim)),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: c.tracks.isEmpty ? null : () => PlayerController.instance.playAll(c.tracks),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: c.tracks.isEmpty ? null : () => PlayerController.instance.playAll(List.of(c.tracks)..shuffle()),
                      icon: const Icon(Icons.shuffle_rounded),
                      label: const Text('Shuffle'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < c.tracks.length; i++) TrackTile(track: c.tracks[i], tracks: c.tracks, index: i, showArt: !widget.isAlbum),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// An artist's top songs and releases.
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
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
      bottomNavigationBar: const MiniPlayer(),
      body: Aurora(
        child: FutureBuilder<ArtistPage>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData) {
              return Loading(error: snap.error, retry: () => setState(_load));
            }
            final a = snap.data!;
            return ListView(
              padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 56, bottom: 24),
              children: [
                Center(child: Artwork(url: a.thumb ?? widget.card.thumb, size: 180, round: true)),
                const SizedBox(height: 16),
                Text(a.name.isEmpty ? widget.card.title : a.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                if (a.top.isNotEmpty)
                  Center(
                    child: FilledButton.icon(
                      onPressed: () => PlayerController.instance.playAll(a.top),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play'),
                    ),
                  ),
                if (a.top.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 6),
                    child: Text('Top songs', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  ),
                for (var i = 0; i < a.top.length; i++) TrackTile(track: a.top[i], tracks: a.top, index: i),
                for (final s in a.shelves) ShelfView(shelf: s),
              ],
            );
          },
        ),
      ),
    );
  }
}
