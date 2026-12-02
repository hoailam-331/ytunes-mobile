import 'package:flutter/material.dart';

import '../api/models.dart';
import '../player.dart';
import '../theme.dart';
import 'pages.dart';

/// Cover art with rounded corners and a placeholder while it loads.
class Artwork extends StatelessWidget {
  final String? url;
  final double size;
  final double radius;
  final bool round;

  const Artwork({super.key, required this.url, this.size = 52, this.radius = 8, this.round = false});

  @override
  Widget build(BuildContext context) {
    final r = round ? size / 2 : radius;
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: LinearGradient(colors: [Brand.violet.withAlpha(90), Brand.teal.withAlpha(70)]),
      ),
      child: Icon(Icons.music_note_rounded, color: Colors.white54, size: size * 0.4),
    );
    if (url == null) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
        loadingBuilder: (_, child, progress) => progress == null ? child : placeholder,
      ),
    );
  }
}

String formatDuration(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  if (m >= 60) {
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// A song in a list: tap plays the list from it; the menu adds it to the queue.
class TrackTile extends StatelessWidget {
  final Track track;
  final List<Track> tracks;
  final int index;
  final bool showArt;
  final int? number;

  const TrackTile({super.key, required this.track, required this.tracks, required this.index, this.showArt = true, this.number});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final playing = p.current?.id == track.id;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          leading: showArt
              ? Artwork(url: track.thumb, size: 50, radius: 8)
              : SizedBox(
                  width: 28,
                  child: Center(
                    child: Text('${number ?? index + 1}', style: const TextStyle(color: Brand.textDim, fontWeight: FontWeight.w600)),
                  ),
                ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, color: playing ? Brand.violet : Colors.white),
          ),
          subtitle: Text(
            [track.subtitle, if (track.seconds != null) formatDuration(Duration(seconds: track.seconds!))].where((s) => s.isNotEmpty).join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Brand.textDim),
          ),
          trailing: PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: Brand.textDim),
            onSelected: (v) {
              if (v == 'next') p.addNext(track);
              if (v == 'queue') p.addToQueue(track);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(v == 'next' ? 'Plays next' : 'Added to queue'), duration: const Duration(seconds: 1)));
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'next', child: Text('Play next')),
              PopupMenuItem(value: 'queue', child: Text('Add to queue')),
            ],
          ),
          onTap: () => p.playAll(tracks, index),
        );
      },
    );
  }
}

/// Opens what a card stands for: plays a song, or opens an album, playlist or artist.
void openCard(BuildContext context, MusicCard c) {
  switch (c.kind) {
    case CardKind.song:
      PlayerController.instance.playOne(c.asTrack());
    case CardKind.album:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionPage.album(c)));
    case CardKind.playlist:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionPage.playlist(c)));
    case CardKind.artist:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArtistScreen(card: c)));
  }
}

/// A square (or round, for an artist) card in a carousel.
class CardTile extends StatelessWidget {
  final MusicCard card;
  final double width;

  const CardTile({super.key, required this.card, this.width = 150});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => openCard(context, card),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: card.round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Artwork(url: card.thumb, size: width, radius: 14, round: card.round),
            const SizedBox(height: 8),
            Text(card.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: card.round ? TextAlign.center : TextAlign.start, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.textDim, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// A row of a list of cards, as in search results.
class CardRow extends StatelessWidget {
  final MusicCard card;

  const CardRow({super.key, required this.card});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Artwork(url: card.thumb, size: 52, radius: 8, round: card.round),
      title: Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.textDim)),
      trailing: const Icon(Icons.chevron_right_rounded, color: Brand.textDim),
      onTap: () => openCard(context, card),
    );
  }
}

/// A shelf: a title over a carousel of cards, or a few songs.
class ShelfView extends StatelessWidget {
  final Shelf shelf;

  const ShelfView({super.key, required this.shelf});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: Text(shelf.title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
        ),
        if (shelf.cards.isNotEmpty)
          SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shelf.cards.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (_, i) => CardTile(card: shelf.cards[i]),
            ),
          ),
        for (var i = 0; i < shelf.songs.length && i < 8; i++) TrackTile(track: shelf.songs[i], tracks: shelf.songs, index: i),
      ],
    );
  }
}

/// A spinner, or what went wrong with a retry button.
class Loading extends StatelessWidget {
  final Object? error;
  final VoidCallback? retry;

  const Loading({super.key, this.error, this.retry});

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: Brand.violet)));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, color: Brand.textDim, size: 40),
            const SizedBox(height: 12),
            Text('Couldn\'t load this page', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('$error', textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.textDim, fontSize: 12)),
            if (retry != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: retry, child: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}
