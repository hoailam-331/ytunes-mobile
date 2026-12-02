// YouTube Music's own InnerTube API, as music.youtube.com calls it (the WEB_REMIX
// client), signed out. Ported from the desktop Ytunes (src/ytmapi.rs, src/ytm.rs).

import 'dart:convert';
import 'dart:io';

import 'json.dart';
import 'models.dart';

const _origin = 'https://music.youtube.com';
const _fallbackVersion = '1.20261006.10.00';
const _consent = 'SOCS=CAISAiAD';
const webUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36';

enum SearchFilter { songs, albums, artists, playlists }

extension on SearchFilter {
  String get params => switch (this) {
        SearchFilter.songs => 'EgWKAQIIAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D',
        SearchFilter.albums => 'EgWKAQIYAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D',
        SearchFilter.artists => 'EgWKAQIgAWoQEAMQBBAJEAoQBRAREBAQFQ%3D%3D',
        SearchFilter.playlists => 'EgeKAQQoADgBahIQAxAEEAkQDhAKEAUQERAQEBU%3D',
      };
}

class YtMusic {
  YtMusic._();
  static final YtMusic instance = YtMusic._();

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  String _version = _fallbackVersion;
  String visitorData = '';
  bool _configured = false;

  /// Language and region for titles and charts.
  String hl = 'en';
  String gl = 'US';

  /// Reads the site's current client version and a visitor id, as the web player does.
  Future<void> _configure() async {
    if (_configured) return;
    _configured = true;
    try {
      final req = await _http.getUrl(Uri.parse('$_origin/'));
      req.headers.set(HttpHeaders.userAgentHeader, webUserAgent);
      req.headers.set(HttpHeaders.cookieHeader, _consent);
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final html = await resp.transform(utf8.decoder).join();
      final v = _between(html, '"INNERTUBE_CLIENT_VERSION":"', '"');
      if (v != null && v.isNotEmpty) _version = v;
      final visitor = _between(html, '"VISITOR_DATA":"', '"');
      if (visitor != null && visitor.isNotEmpty) visitorData = visitor;
    } catch (_) {
      // The fallback version still works for a while; the visitor id comes from the first answer.
    }
  }

  static String? _between(String s, String start, String end) {
    final i = s.indexOf(start);
    if (i < 0) return null;
    final from = i + start.length;
    final j = s.indexOf(end, from);
    if (j < 0) return null;
    return s.substring(from, j);
  }

  /// POST [body] to `/youtubei/v1/<endpoint>`.
  Future<Map<String, dynamic>> call(String endpoint, Map<String, dynamic> body) async {
    await _configure();
    final payload = Map<String, dynamic>.from(body);
    payload['context'] = {
      'client': {
        'clientName': 'WEB_REMIX',
        'clientVersion': _version,
        'platform': 'DESKTOP',
        'originalUrl': _origin,
        if (visitorData.isNotEmpty) 'visitorData': visitorData,
        'hl': hl,
        'gl': gl,
      },
      'request': {'useSsl': true},
      'user': {'lockedSafetyMode': false},
    };
    final req = await _http.postUrl(Uri.parse('$_origin/youtubei/v1/$endpoint?prettyPrint=false'));
    req.headers.set(HttpHeaders.userAgentHeader, webUserAgent);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.headers.set('Origin', _origin);
    req.headers.set('X-Origin', _origin);
    req.headers.set('Referer', '$_origin/');
    req.headers.set('X-YouTube-Client-Name', '67');
    req.headers.set('X-YouTube-Client-Version', _version);
    req.headers.set(HttpHeaders.cookieHeader, _consent);
    if (visitorData.isNotEmpty) req.headers.set('X-Goog-Visitor-Id', visitorData);
    req.add(utf8.encode(jsonEncode(payload)));
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) {
      throw HttpException('YouTube Music answered ${resp.statusCode} for $endpoint');
    }
    final json = jsonDecode(text) as Map<String, dynamic>;
    final visitor = str(json, ['responseContext', 'visitorData']);
    if (visitorData.isEmpty && visitor != null) visitorData = visitor;
    return json;
  }

  // ---------------------------------------------------------------- pages

  Future<List<Shelf>> home() async {
    final v = await call('browse', {'browseId': 'FEmusic_home'});
    final sec = at(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer']);
    return parseShelves(list(sec, ['contents']));
  }

  /// New releases, charts and moods, as the Explore tab shows them.
  Future<List<Shelf>> explore() async {
    final v = await call('browse', {'browseId': 'FEmusic_explore'});
    final sec = at(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer']);
    return parseShelves(list(sec, ['contents']));
  }

  /// Words to finish what's being typed in search.
  Future<List<String>> suggestions(String input) async {
    final v = await call('music/get_search_suggestions', {'input': input});
    final out = <String>[];
    for (final section in list(v, ['contents'])) {
      for (final c in list(section, ['searchSuggestionsSectionRenderer', 'contents'])) {
        final s = text(at(c, ['searchSuggestionRenderer', 'suggestion']));
        if (s != null) out.add(s);
      }
    }
    return out;
  }

  Future<List<Track>> searchSongs(String query) async {
    final v = await call('search', {'query': query, 'params': SearchFilter.songs.params});
    return searchRows(v).map((r) => listItem(at(r, ['musicResponsiveListItemRenderer']))).whereType<Track>().toList();
  }

  Future<List<MusicCard>> searchCards(String query, SearchFilter filter) async {
    final v = await call('search', {'query': query, 'params': filter.params});
    return searchRows(v).map((r) => listCard(at(r, ['musicResponsiveListItemRenderer']))).whereType<MusicCard>().toList();
  }

  /// An album's page (`MPREb…`).
  Future<Collection> album(String albumBrowseId) async {
    final v = await call('browse', {'browseId': albumBrowseId});
    final two = at(v, ['contents', 'twoColumnBrowseResultsRenderer']);
    final h = _header(two);
    final title = text(at(h, ['title'])) ?? '';
    final subtitle = [
      text(at(h, ['subtitle'])),
      text(at(h, ['straplineTextOne'])),
    ].whereType<String>().where((s) => s.isNotEmpty).join(' • ');
    final cover = thumb(at(h, ['thumbnail', 'musicThumbnailRenderer']));
    final albumArtists = text(at(h, ['straplineTextOne'])) ?? '';
    String? albumArtistId;
    for (final run in runs(at(h, ['straplineTextOne']))) {
      albumArtistId ??= browseId(run);
    }
    final tracks = <Track>[];
    for (final s in list(two, ['secondaryContents', 'sectionListRenderer', 'contents'])) {
      for (final i in list(s, ['musicShelfRenderer', 'contents'])) {
        final t = listItem(at(i, ['musicResponsiveListItemRenderer']));
        if (t == null) continue;
        tracks.add(Track(
          id: t.id,
          title: t.title,
          artists: t.artists.isEmpty ? albumArtists : t.artists,
          album: title,
          seconds: t.seconds,
          thumb: t.thumb ?? cover,
          artistId: t.artistId ?? albumArtistId,
          albumId: albumBrowseId,
        ));
      }
    }
    return Collection(title: title, subtitle: subtitle, thumb: cover, tracks: tracks);
  }

  /// A playlist's songs, as the player's queue lists them.
  Future<Collection> playlist(String playlistId, {String title = '', String? cover}) async {
    final v = await call('next', {
      'playlistId': playlistId,
      'enablePersistentPlaylistPanel': true,
      'isAudioOnly': true,
    });
    final panel = _panel(v);
    final tracks = _panelTracks(panel);
    final name = title.isNotEmpty ? title : (text(at(panel, ['title'])) ?? str(panel, ['title']) ?? 'Playlist');
    return Collection(title: name, subtitle: '${tracks.length} songs', thumb: cover ?? (tracks.isNotEmpty ? tracks.first.thumb : null), tracks: tracks);
  }

  /// Songs like [videoId], for autoplay after the queue ends.
  Future<List<Track>> radio(String videoId) async {
    final v = await call('next', {
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'params': 'wAEB8gECeAE%3D',
      'enablePersistentPlaylistPanel': true,
      'isAudioOnly': true,
    });
    return _panelTracks(_panel(v));
  }

  Future<ArtistPage> artist(String artistBrowseId) async {
    final v = await call('browse', {'browseId': artistBrowseId});
    dynamic h;
    for (final k in ['musicImmersiveHeaderRenderer', 'musicVisualHeaderRenderer']) {
      h ??= at(v, ['header', k]);
    }
    final name = text(at(h, ['title'])) ?? '';
    final pic = thumb(at(h, ['thumbnail', 'musicThumbnailRenderer']), size: 720);
    final sections = list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents']);
    var top = <Track>[];
    for (final s in sections) {
      final shelf = at(s, ['musicShelfRenderer']);
      if (shelf != null && top.isEmpty) {
        top = list(shelf, ['contents']).map((i) => listItem(at(i, ['musicResponsiveListItemRenderer']))).whereType<Track>().toList();
      }
    }
    return ArtistPage(name: name, thumb: pic, top: top, shelves: parseShelves(sections));
  }

  static dynamic _header(dynamic two) {
    final c = at(two, ['tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents', 0]);
    return at(c, ['musicResponsiveHeaderRenderer']) ?? at(c, ['musicEditablePlaylistDetailHeaderRenderer', 'header', 'musicResponsiveHeaderRenderer']);
  }

  static dynamic _panel(dynamic v) => at(v, [
        'contents', 'singleColumnMusicWatchNextResultsRenderer', 'tabbedRenderer', 'watchNextTabbedResultsRenderer', 'tabs', 0,
        'tabRenderer', 'content', 'musicQueueRenderer', 'content', 'playlistPanelRenderer',
      ]);

  static List<Track> _panelTracks(dynamic panel) {
    final out = <Track>[];
    for (final i in list(panel, ['contents'])) {
      final r = at(i, ['playlistPanelVideoWrapperRenderer', 'primaryRenderer', 'playlistPanelVideoRenderer']) ?? at(i, ['playlistPanelVideoRenderer']);
      final t = panelItem(r);
      if (t != null) out.add(t);
    }
    return out;
  }
}

// ---------------------------------------------------------------- parsers

/// A search's result rows, from its shelves.
List<dynamic> searchRows(dynamic v) {
  final rows = <dynamic>[];
  final sections = list(v, ['contents', 'tabbedSearchResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents']);
  for (final s in sections) {
    rows.addAll(list(s, ['musicShelfRenderer', 'contents']));
  }
  return rows;
}

/// Home's and an artist's carousels.
List<Shelf> parseShelves(List<dynamic> contents) {
  final out = <Shelf>[];
  for (final s in contents) {
    final r = at(s, ['musicCarouselShelfRenderer']);
    if (r == null) continue;
    final title = text(at(r, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title']));
    if (title == null) continue;
    final items = list(r, ['contents']);
    final songs = <Track>[];
    final cards = <MusicCard>[];
    for (final i in items) {
      final row = at(i, ['musicResponsiveListItemRenderer']);
      if (row != null) {
        final t = listItem(row);
        if (t != null) songs.add(t);
        continue;
      }
      final two = at(i, ['musicTwoRowItemRenderer']);
      if (two != null) {
        final c = twoRow(two);
        if (c != null) cards.add(c);
      }
    }
    final shelf = Shelf(title: title, songs: songs, cards: cards);
    if (!shelf.isEmpty) out.add(shelf);
  }
  return out;
}

const _artistPages = {'MUSIC_PAGE_TYPE_ARTIST', 'MUSIC_PAGE_TYPE_USER_CHANNEL'};

/// A song row: in search results, shelves, albums and charts.
Track? listItem(dynamic r) {
  if (r == null) return null;
  final cols = list(r, ['flexColumns']);
  dynamic col(int i) => i < cols.length ? at(cols[i], ['musicResponsiveListItemFlexColumnRenderer', 'text']) : null;
  final title = text(col(0));
  if (title == null) return null;
  var id = str(r, ['playlistItemData', 'videoId']);
  if (id == null) {
    for (final run in runs(col(0))) {
      id = str(run, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
      if (id != null) break;
    }
  }
  if (id == null) return null;
  final artists = <String>[];
  String? album;
  String? artistId;
  String? albumId;
  int? seconds;
  for (var c = 1; c < cols.length; c++) {
    final rs = runs(col(c));
    var inArtists = c == 1;
    for (var i = 0; i < rs.length; i++) {
      final name = (str(rs[i], ['text']) ?? '').trim();
      final kind = pageType(rs[i]);
      if (name == '•') {
        inArtists = false;
        continue;
      }
      if (kind != null && _artistPages.contains(kind)) {
        if (!artists.contains(name)) artists.add(name);
        artistId ??= browseId(rs[i]);
        continue;
      }
      if (kind == 'MUSIC_PAGE_TYPE_ALBUM') {
        album = name;
        albumId = browseId(rs[i]);
        continue;
      }
      if (seconds == null && looksLikeDuration(name)) {
        seconds = parseDuration(name);
        continue;
      }
      // Unlinked artist names, after the row's kind ("Song", "Video").
      final skip = name.isEmpty || name == '&' || name == ',' || (i == 0 && (name == 'Song' || name == 'Video' || name == 'Episode'));
      if (inArtists && !skip && kind == null && !name.endsWith(' plays') && !name.endsWith(' views')) {
        if (!artists.contains(name)) artists.add(name);
      }
    }
  }
  final fixed = str(r, ['fixedColumns', 0, 'musicResponsiveListItemFixedColumnRenderer', 'text', 'runs', 0, 'text']);
  if (fixed != null && parseDuration(fixed) != null) seconds = parseDuration(fixed);
  return Track(
    id: id,
    title: title,
    artists: artists.join(', '),
    album: album,
    seconds: seconds,
    thumb: thumb(at(r, ['thumbnail', 'musicThumbnailRenderer']), size: 226),
    artistId: artistId,
    albumId: albumId,
  );
}

/// A row that opens a page: an album, artist or playlist in search results.
MusicCard? listCard(dynamic r) {
  if (r == null) return null;
  final target = _target(at(r, ['navigationEndpoint']));
  if (target == null) return null;
  final cols = list(r, ['flexColumns']);
  dynamic col(int i) => i < cols.length ? at(cols[i], ['musicResponsiveListItemFlexColumnRenderer', 'text']) : null;
  final title = text(col(0));
  if (title == null) return null;
  final parts = (text(col(1)) ?? '').split(' • ').where((p) => p.trim().isNotEmpty).toList();
  // Search rows lead with the kind ("Album", "Artist"), which the card already shows.
  if (parts.length >= 2) parts.removeAt(0);
  return MusicCard(
    title: title,
    subtitle: parts.join(' • '),
    thumb: thumb(at(r, ['thumbnail', 'musicThumbnailRenderer']), size: 400),
    kind: target.$1,
    id: target.$2,
  );
}

/// A square or round card (album, playlist, artist, or a song shown as a card).
MusicCard? twoRow(dynamic r) {
  final title = text(at(r, ['title']));
  if (title == null) return null;
  final subtitle = text(at(r, ['subtitle'])) ?? '';
  final pic = thumb(at(r, ['thumbnailRenderer', 'musicThumbnailRenderer']), size: 400);
  final nav = at(r, ['navigationEndpoint']);
  final video = str(nav, ['watchEndpoint', 'videoId']);
  if (video != null) {
    return MusicCard(title: title, subtitle: subtitle, thumb: pic, kind: CardKind.song, id: video);
  }
  final playlist = str(nav, ['watchPlaylistEndpoint', 'playlistId']);
  if (playlist != null) {
    return MusicCard(title: title, subtitle: subtitle, thumb: pic, kind: CardKind.playlist, id: playlist);
  }
  final target = _target(nav);
  if (target == null) return null;
  return MusicCard(title: title, subtitle: subtitle, thumb: pic, kind: target.$1, id: target.$2);
}

(CardKind, String)? _target(dynamic nav) {
  final id = str(nav, ['browseEndpoint', 'browseId']);
  if (id == null) return null;
  final type = pageType(nav);
  switch (type) {
    case 'MUSIC_PAGE_TYPE_ALBUM':
    case 'MUSIC_PAGE_TYPE_AUDIOBOOK':
      return (CardKind.album, id);
    case 'MUSIC_PAGE_TYPE_ARTIST':
    case 'MUSIC_PAGE_TYPE_USER_CHANNEL':
      return (CardKind.artist, id);
    case 'MUSIC_PAGE_TYPE_PLAYLIST':
      return (CardKind.playlist, id.startsWith('VL') ? id.substring(2) : id);
    default:
      return null;
  }
}

/// A song in a queue or radio panel.
Track? panelItem(dynamic r) {
  if (r == null) return null;
  final id = str(r, ['videoId']);
  final title = text(at(r, ['title']));
  if (id == null || title == null) return null;
  final byline = at(r, ['longBylineText']);
  final artists = <String>[];
  String? album;
  String? artistId;
  String? albumId;
  for (final run in runs(byline)) {
    final kind = pageType(run);
    final name = (str(run, ['text']) ?? '').trim();
    if (kind != null && _artistPages.contains(kind)) {
      artists.add(name);
      artistId ??= browseId(run);
    }
    if (kind == 'MUSIC_PAGE_TYPE_ALBUM') {
      album = name;
      albumId = browseId(run);
    }
  }
  if (artists.isEmpty) {
    final first = runs(byline).isNotEmpty ? str(runs(byline).first, ['text']) : null;
    if (first != null) artists.add(first);
  }
  final length = text(at(r, ['lengthText']));
  return Track(
    id: id,
    title: title,
    artists: artists.join(', '),
    album: album,
    seconds: length == null ? null : parseDuration(length),
    thumb: thumb(r, size: 544),
    artistId: artistId,
    albumId: albumId,
  );
}
