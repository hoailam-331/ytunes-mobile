// What the app shows: songs, cards that open pages, and shelves of either.

/// The words YouTube Music puts between artist names in each language ("&", "và"…),
/// which aren't artists.
const artistJoiners = {'&', ',', 'x', 'X', '×', 'and', 'và', 'y', 'e', 'et', 'und', 'en', 'i', 'и', 'și', 've', 'dan', 'a', 'og', 'och', 'ja', 'és', 'oraz', 'та', 'і', 'و', '和', 'と', '및', 'และ', 'feat.', 'ft.'};

/// "Osad, và, Hà An Huy" → "Osad, Hà An Huy" (for songs saved before this was fixed).
String cleanArtists(String s) => s.contains(', ') ? s.split(', ').where((a) => !artistJoiners.contains(a.trim())).join(', ') : s;

class Track {
  final String id;
  final String title;
  final String artists;
  final String? album;
  final int? seconds;
  final String? thumb;
  final String? artistId;
  final String? albumId;

  /// Marked explicit (the "E" badge).
  final bool explicit;

  /// This song's place in a playlist, needed to remove or move it there.
  final String? setVideoId;

  /// A podcast episode ([album] is its show, [albumId] the show's page).
  final bool episode;

  const Track({required this.id, required this.title, this.artists = '', this.album, this.seconds, this.thumb, this.artistId, this.albumId, this.explicit = false, this.setVideoId, this.episode = false});

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artists': artists,
        if (album != null) 'album': album,
        if (seconds != null) 'seconds': seconds,
        if (thumb != null) 'thumb': thumb,
        if (artistId != null) 'artistId': artistId,
        if (albumId != null) 'albumId': albumId,
        if (explicit) 'explicit': true,
        if (episode) 'episode': true,
      };

  static Track? fromJson(dynamic j) {
    if (j is! Map) return null;
    final id = j['id'];
    final title = j['title'];
    if (id is! String || title is! String) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return Track(
      id: id,
      title: title,
      artists: cleanArtists(s('artists') ?? ''),
      album: s('album'),
      seconds: j['seconds'] is int ? j['seconds'] as int : null,
      thumb: s('thumb'),
      artistId: s('artistId'),
      albumId: s('albumId'),
      explicit: j['explicit'] == true,
      episode: j['episode'] == true,
    );
  }

  /// The cover at [size] px, for big views like Now playing.
  String? art(int size) {
    final t = thumb;
    if (t == null) return null;
    final re = RegExp(r'=w\d+-h\d+');
    if (re.hasMatch(t)) return t.replaceFirst(re, '=w$size-h$size');
    return t;
  }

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

  /// Podcast shows or episodes, hidden when Settings hides podcasts.
  final bool podcast;

  const Shelf({required this.title, this.songs = const [], this.cards = const [], this.podcast = false});

  bool get isEmpty => songs.isEmpty && cards.isEmpty;
}

/// An album's or playlist's page.
class Collection {
  final String title;
  final String subtitle;
  final String? thumb;
  final List<Track> tracks;

  /// The playlist behind it (an album's is `OLAK5uy…`), to save it to the library.
  final String? playlistId;

  /// The signed-in account's own playlist, which it can edit.
  final bool editable;
  final String description;

  const Collection({required this.title, required this.subtitle, required this.tracks, this.thumb, this.playlistId, this.editable = false, this.description = ''});
}

/// A chip at the top of Home ("Relax", "Workout"), or a mood in Moods & genres.
class Mood {
  final String title;
  final String params;
  final int color;

  const Mood({required this.title, required this.params, this.color = 0});
}

class MoodGroup {
  final String title;
  final List<Mood> moods;

  const MoodGroup({required this.title, required this.moods});
}

/// Home: its chips, shelves and the token for more shelves.
class HomeFeed {
  final List<Mood> chips;
  final List<Shelf> shelves;
  final String? more;

  const HomeFeed({this.chips = const [], this.shelves = const [], this.more});
}

/// An artist's page.
class ArtistPage {
  final String name;
  final String? thumb;
  final List<Track> top;
  final List<Shelf> shelves;
  final String? channelId;
  final bool subscribed;
  final String? subscribers;

  const ArtistPage({required this.name, this.thumb, this.top = const [], this.shelves = const [], this.channelId, this.subscribed = false, this.subscribers});
}

/// A timed piece of a lyric line: a syllable, a word or a few words (ms).
class LyricPart {
  final int start;
  int dur;
  String text;

  /// Background vocals, shown smaller under the line.
  final bool bg;

  LyricPart(this.start, this.dur, this.text, {this.bg = false});

  int get end => start + dur;
}

/// A line of lyrics; [parts] are empty unless each word is timed.
class LyricLine {
  final Duration at;
  int dur;
  final String text;
  final List<LyricPart> parts;

  /// The singer: v1, v2, … (v2 sings on the right), v1000 for everyone.
  final String? agent;

  /// A long gap nobody sings over, shown as three dots.
  final bool instrumental;
  String? translation;
  String? romanization;

  LyricLine(this.at, this.text, {this.dur = 0, this.parts = const [], this.agent, this.instrumental = false, this.translation, this.romanization});

  int get start => at.inMilliseconds;
  int get end => start + dur;
  bool get sung => !instrumental && text.trim().isNotEmpty;
}

/// One source's lyrics.
class Lyrics {
  final List<LyricLine> lines;

  /// Plain text when there's no timing.
  final String? plain;

  /// Where they come from ("Unison", "LRCLib", "NetEase", "YouTube Music").
  final String source;

  /// Every word timed (karaoke), not just each line.
  final bool wordSynced;
  final String? language;
  final List<String> songwriters;

  /// A credit the source asks for ("Lyrics by … on Unison").
  final String? credit;

  const Lyrics({this.lines = const [], this.plain, this.source = '', this.wordSynced = false, this.language, this.songwriters = const [], this.credit});

  bool get synced => lines.isNotEmpty;
  bool get isEmpty => !lines.any((l) => l.sung) && (plain == null || plain!.trim().isEmpty);

  /// How finely timed, for picking the best: by word, by line, plain.
  int get rank => wordSynced ? 2 : (synced ? 1 : 0);

  String get kindLabel => wordSynced ? 'Karaoke' : (synced ? 'Synced' : 'Plain');
}
