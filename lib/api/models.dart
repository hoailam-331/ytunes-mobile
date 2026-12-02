// What the app shows: songs, cards that open pages, and shelves of either.

class Track {
  final String id;
  final String title;
  final String artists;
  final String? album;
  final int? seconds;
  final String? thumb;

  const Track({required this.id, required this.title, this.artists = '', this.album, this.seconds, this.thumb});

  String get subtitle => [artists, if (album != null && album!.isNotEmpty) album!].where((s) => s.isNotEmpty).join(' • ');
}

enum CardKind { song, album, playlist, artist }

class MusicCard {
  final String title;
  final String subtitle;
  final String? thumb;
  final CardKind kind;

  /// A video id for a song, a browse id for an album or artist, a playlist id for a playlist.
  final String id;

  const MusicCard({required this.title, required this.subtitle, required this.kind, required this.id, this.thumb});

  bool get round => kind == CardKind.artist;

  Track asTrack() => Track(id: id, title: title, artists: subtitle, thumb: thumb);
}

class Shelf {
  final String title;
  final List<Track> songs;
  final List<MusicCard> cards;

  const Shelf({required this.title, this.songs = const [], this.cards = const []});

  bool get isEmpty => songs.isEmpty && cards.isEmpty;
}

/// An album's or playlist's page.
class Collection {
  final String title;
  final String subtitle;
  final String? thumb;
  final List<Track> tracks;

  const Collection({required this.title, required this.subtitle, required this.tracks, this.thumb});
}

/// An artist's page.
class ArtistPage {
  final String name;
  final String? thumb;
  final List<Track> top;
  final List<Shelf> shelves;

  const ArtistPage({required this.name, this.thumb, this.top = const [], this.shelves = const []});
}

/// A line of synced lyrics.
class LyricLine {
  final Duration at;
  final String text;

  const LyricLine(this.at, this.text);
}

class Lyrics {
  final List<LyricLine> lines;

  /// Plain text when there's no timing.
  final String? plain;

  const Lyrics({this.lines = const [], this.plain});

  bool get synced => lines.isNotEmpty;
  bool get isEmpty => lines.isEmpty && (plain == null || plain!.trim().isEmpty);
}
