// YouTube Music's own InnerTube API, as music.youtube.com calls it (the WEB_REMIX
// client), signed out. Ported from the desktop Ytunes (src/ytmapi.rs, src/ytm.rs).

import 'dart:convert';
import 'dart:io';

import 'account.dart';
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

  /// POST [body] to `/youtubei/v1/<endpoint>`, as the signed-in account when there is
  /// one and [auth] allows.
  Future<Map<String, dynamic>> call(String endpoint, Map<String, dynamic> body, {bool auth = true}) async {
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
    final account = auth ? Account.instance.headers(_origin) : const <String, String>{};
    if (account.isEmpty) {
      req.headers.set(HttpHeaders.cookieHeader, _consent);
    } else {
      account.forEach(req.headers.set);
    }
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

  Future<List<Shelf>> home() async => (await homeFeed()).shelves;

  /// Home with its chips ("Relax", "Workout"), filtered by [params] when a chip is on.
  Future<HomeFeed> homeFeed({String? params}) async {
    final v = await call('browse', {'browseId': 'FEmusic_home', if (params != null) 'params': params});
    final sec = at(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer']);
    final chips = <Mood>[];
    for (final c in list(sec, ['header', 'chipCloudRenderer', 'chips'])) {
      final r = at(c, ['chipCloudChipRenderer']);
      final title = text(at(r, ['text']));
      final p = str(r, ['navigationEndpoint', 'browseEndpoint', 'params']);
      if (title != null && p != null) chips.add(Mood(title: title, params: p));
    }
    return HomeFeed(chips: chips, shelves: parseShelves(list(sec, ['contents'])), more: _nextToken(sec));
  }

  /// More of Home's shelves, from [token].
  Future<HomeFeed> homeMore(String token) async {
    final v = await call('browse', {'continuation': token});
    final sec = at(v, ['continuationContents', 'sectionListContinuation']);
    return HomeFeed(shelves: parseShelves(list(sec, ['contents'])), more: _nextToken(sec));
  }

  static String? _nextToken(dynamic sec) => str(sec, ['continuations', 0, 'nextContinuationData', 'continuation']);

  /// Moods & genres, in their groups.
  Future<List<MoodGroup>> moods() async {
    final v = await call('browse', {'browseId': 'FEmusic_moods_and_genres'});
    final out = <MoodGroup>[];
    for (final g in list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents'])) {
      final grid = at(g, ['gridRenderer']);
      final title = text(at(grid, ['header', 'gridHeaderRenderer', 'title']));
      if (title == null) continue;
      final moods = <Mood>[];
      for (final i in list(grid, ['items'])) {
        final b = at(i, ['musicNavigationButtonRenderer']);
        final name = text(at(b, ['buttonText']));
        final p = str(b, ['clickCommand', 'browseEndpoint', 'params']);
        final color = at(b, ['solid', 'leftStripeColor']);
        if (name != null && p != null) moods.add(Mood(title: name, params: p, color: color is int ? color : 0));
      }
      if (moods.isNotEmpty) out.add(MoodGroup(title: title, moods: moods));
    }
    return out;
  }

  /// A mood's or genre's page: its playlists and songs.
  Future<List<Shelf>> mood(String params) async {
    final v = await call('browse', {'browseId': 'FEmusic_moods_and_genres_category', 'params': params});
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
  /// What the search box suggests while typing: searches to finish the words, and the
  /// songs, artists and albums they point to (YouTube Music's own list).
  Future<(List<String>, List<Track>, List<MusicCard>)> suggestionsRich(String input) async {
    final v = await call('music/get_search_suggestions', {'input': input});
    final words = <String>[];
    final songs = <Track>[];
    final cards = <MusicCard>[];
    for (final section in list(v, ['contents'])) {
      for (final c in list(section, ['searchSuggestionsSectionRenderer', 'contents'])) {
        final s = text(at(c, ['searchSuggestionRenderer', 'suggestion']));
        if (s != null) {
          words.add(s);
          continue;
        }
        final r = at(c, ['musicResponsiveListItemRenderer']);
        if (r == null) continue;
        final t = str(r, ['navigationEndpoint', 'watchEndpoint', 'videoId']) != null || str(r, ['playlistItemData', 'videoId']) != null ? listItem(r) : null;
        if (t != null) {
          songs.add(t);
        } else {
          final card = listCard(r);
          if (card != null) cards.add(card);
        }
      }
    }
    return (words, songs, cards);
  }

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
          explicit: t.explicit,
        ));
      }
    }
    final listId = findKey(v, 'audioPlaylistId') ?? _findOlak(v);
    return Collection(title: title, subtitle: subtitle, thumb: cover, tracks: tracks, playlistId: listId is String ? listId : null);
  }

  /// A playlist's page, every song of it, as music.youtube.com opens it; mixes, which
  /// have no page, as the player's queue lists them.
  Future<Collection> playlist(String playlistId, {String title = '', String? cover}) async {
    if (!playlistId.startsWith('RD')) {
      try {
        final c = await _playlistPage(playlistId);
        if (c.tracks.isNotEmpty || c.editable) return c;
      } catch (_) {}
    }
    return _playlistPanel(playlistId, title: title, cover: cover);
  }

  Future<Collection> _playlistPage(String playlistId) async {
    final v = await call('browse', {'browseId': playlistId.startsWith('MPSP') ? playlistId : 'VL$playlistId'});
    final two = at(v, ['contents', 'twoColumnBrowseResultsRenderer']);
    final first = at(two, ['tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents', 0]);
    final editable = at(first, ['musicEditablePlaylistDetailHeaderRenderer']) != null;
    final h = _header(two);
    final title = text(at(h, ['title'])) ?? '';
    final subtitle = [text(at(h, ['straplineTextOne'])), text(at(h, ['subtitle'])), text(at(h, ['secondSubtitle']))]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(' • ');
    final description = text(at(h, ['description', 'musicDescriptionShelfRenderer', 'description'])) ?? '';
    final cover = thumb(at(h, ['thumbnail', 'musicThumbnailRenderer']), size: 544);
    final sec0 = at(two, ['secondaryContents', 'sectionListRenderer', 'contents', 0]);
    final shelf = at(sec0, ['musicPlaylistShelfRenderer']) ?? at(sec0, ['musicShelfRenderer']);
    final tracks = <Track>[];
    var items = list(shelf, ['contents']);
    for (var page = 0; page < 60; page++) {
      String? token;
      for (final i in items) {
        final t = listItem(at(i, ['musicResponsiveListItemRenderer'])) ?? episode(at(i, ['musicMultiRowListItemRenderer']));
        if (t != null) tracks.add(t);
        token ??= str(i, ['continuationItemRenderer', 'continuationEndpoint', 'continuationCommand', 'token']);
      }
      token ??= str(shelf, ['continuations', 0, 'nextContinuationData', 'continuation']);
      if (token == null) break;
      final more = await call('browse', {'continuation': token});
      items = list(more, ['onResponseReceivedActions', 0, 'appendContinuationItemsAction', 'continuationItems']);
      if (items.isEmpty) items = list(more, ['continuationContents', 'musicPlaylistShelfContinuation', 'contents']);
      if (items.isEmpty) items = list(more, ['continuationContents', 'musicShelfContinuation', 'contents']);
      if (items.isEmpty) break;
    }
    return Collection(
      title: title,
      subtitle: subtitle,
      thumb: cover ?? (tracks.isNotEmpty ? tracks.first.thumb : null),
      tracks: tracks,
      playlistId: playlistId.startsWith('MPSP') ? playlistId.substring(4) : playlistId,
      editable: editable,
      description: description,
    );
  }

  Future<Collection> _playlistPanel(String playlistId, {String title = '', String? cover}) async {
    final v = await call('next', {
      'playlistId': playlistId,
      'enablePersistentPlaylistPanel': true,
      'isAudioOnly': true,
    });
    final panel = _panel(v);
    final tracks = _panelTracks(panel);
    final name = title.isNotEmpty ? title : (text(at(panel, ['title'])) ?? str(panel, ['title']) ?? 'Playlist');
    return Collection(title: name, subtitle: '', thumb: cover ?? (tracks.isNotEmpty ? tracks.first.thumb : null), tracks: tracks, playlistId: playlistId);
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

  /// A song's other version: its music video for a song, the song for a video. Null when
  /// it has none; `isVideo` says what [videoId] itself is.
  Future<({Track? other, bool isVideo})> counterpart(String videoId) async {
    final v = await call('next', {'videoId': videoId, 'isAudioOnly': false}, auth: false);
    final first = list(_panel(v), ['contents']).firstOrNull;
    final wrap = at(first, ['playlistPanelVideoWrapperRenderer']);
    final primary = wrap != null ? at(wrap, ['primaryRenderer', 'playlistPanelVideoRenderer']) : at(first, ['playlistPanelVideoRenderer']);
    final type = str(primary, ['navigationEndpoint', 'watchEndpoint', 'watchEndpointMusicSupportedConfigs', 'watchEndpointMusicConfig', 'musicVideoType']) ?? '';
    final isVideo = type.isNotEmpty && type != 'MUSIC_VIDEO_TYPE_ATV';
    final other = wrap == null ? null : panelItem(at(wrap, ['counterpart', 0, 'counterpartRenderer', 'playlistPanelVideoRenderer']));
    return (other: other, isVideo: isVideo);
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
    final sub = at(h, ['subscriptionButton', 'subscribeButtonRenderer']);
    return ArtistPage(
      name: name,
      thumb: pic,
      top: top,
      shelves: parseShelves(sections),
      channelId: str(sub, ['channelId']),
      subscribed: at(sub, ['subscribed']) == true,
      subscribers: text(at(sub, ['subscriberCountText'])),
    );
  }

  /// YouTube Music's own (plain) lyrics for a song, from its Lyrics tab.
  Future<String?> lyrics(String videoId) async {
    final watch = await call('next', {'videoId': videoId}, auth: false);
    String? id;
    for (final t in list(watch, ['contents', 'singleColumnMusicWatchNextResultsRenderer', 'tabbedRenderer', 'watchNextTabbedResultsRenderer', 'tabs'])) {
      final b = str(t, ['tabRenderer', 'endpoint', 'browseEndpoint', 'browseId']);
      if (b != null && b.startsWith('MPLY')) id = b;
    }
    if (id == null) return null;
    final page = await call('browse', {'browseId': id}, auth: false);
    final b = StringBuffer();
    for (final sct in list(page, ['contents', 'sectionListRenderer', 'contents'])) {
      for (final r in list(sct, ['musicDescriptionShelfRenderer', 'description', 'runs'])) {
        final t = str(r, ['text']);
        if (t != null) b.write(t);
      }
    }
    final text = b.toString();
    return text.trim().isEmpty ? null : text;
  }

  // ---------------------------------------------------------------- account

  /// The signed-in account's name and photo.
  Future<(String?, String?)> accountInfo() async {
    final v = await call('account/account_menu', {});
    final h = findKey(v, 'activeAccountHeaderRenderer');
    final name = text(at(h, ['accountName']));
    final photos = list(h, ['accountPhoto', 'thumbnails']);
    final photo = photos.isEmpty ? null : str(photos.last, ['url']);
    return (name, photo);
  }

  /// Saved playlists, albums: a library page opened with its fixed token, then every page.
  Future<List<MusicCard>> _saved(String token) async {
    var v = await call('browse', {'continuation': token});
    final out = <MusicCard>[];
    var sections = list(v, ['continuationContents', 'sectionListContinuation', 'contents']);
    dynamic grid;
    for (final sct in sections) {
      grid ??= at(sct, ['gridRenderer']);
    }
    var items = list(grid, ['items']);
    String? next = str(grid, ['continuations', 0, 'nextContinuationData', 'continuation']);
    for (var page = 0; page < 40; page++) {
      for (final i in items) {
        final c = twoRow(at(i, ['musicTwoRowItemRenderer']));
        if (c != null) out.add(c);
        next ??= str(i, ['continuationItemRenderer', 'continuationEndpoint', 'continuationCommand', 'token']);
      }
      if (next == null) break;
      v = await call('browse', {'continuation': next});
      next = null;
      final g = at(v, ['continuationContents', 'gridContinuation']);
      items = list(g, ['items']);
      next = str(g, ['continuations', 0, 'nextContinuationData', 'continuation']);
      if (items.isEmpty) {
        items = list(v, ['onResponseReceivedActions', 0, 'appendContinuationItemsAction', 'continuationItems']);
      }
      if (items.isEmpty) break;
    }
    return out;
  }

  /// The library's playlists; the first is "New playlist", which isn't one.
  Future<List<MusicCard>> libraryPlaylists() async =>
      (await _saved('4qmFsgIrEhdGRW11c2ljX2xpa2VkX3BsYXlsaXN0cxoQZ2dNR0tnUUlBQkFCb0FZQg%3D%3D')).where((c) => c.kind == CardKind.playlist).toList();

  Future<List<MusicCard>> libraryAlbums() => _saved('4qmFsgIoEhRGRW11c2ljX2xpa2VkX2FsYnVtcxoQZ2dNR0tnUUlBQkFCb0FZQg%3D%3D');

  Future<List<MusicCard>> libraryArtists() async {
    final v = await call('browse', {'browseId': 'FEmusic_library_corpus_artists'});
    final out = <MusicCard>[];
    for (final sct in list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents'])) {
      for (final i in list(sct, ['musicShelfRenderer', 'contents'])) {
        final c = listCard(at(i, ['musicResponsiveListItemRenderer']), keepFirst: true);
        if (c != null) out.add(c);
      }
    }
    return out;
  }

  Future<List<Track>> likedSongs() async {
    final c = await _playlistPage('LM');
    Account.instance.setLiked(c.tracks.map((t) => t.id));
    return c.tracks;
  }

  Future<List<Track>> history() async {
    final v = await call('browse', {'browseId': 'FEmusic_history', 'params': 'oggECgIIAQ%3D%3D'});
    final out = <Track>[];
    for (final sct in list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents'])) {
      for (final i in list(sct, ['musicShelfRenderer', 'contents'])) {
        final t = listItem(at(i, ['musicResponsiveListItemRenderer']));
        if (t != null) out.add(t);
      }
    }
    return out;
  }

  Future<List<Track>> uploads() async {
    final v = await call('browse', {'browseId': 'FEmusic_library_privately_owned_tracks'});
    final out = <Track>[];
    for (final sct in list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents'])) {
      for (final i in list(sct, ['musicShelfRenderer', 'contents'])) {
        final t = listItem(at(i, ['musicResponsiveListItemRenderer']));
        if (t != null) out.add(t);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- changes

  Future<void> _write(String endpoint, Map<String, dynamic> body) async {
    if (!Account.instance.signedIn) throw StateError('sign in first');
    await call(endpoint, body);
  }

  Future<void> like(String videoId, bool on) async {
    await _write(on ? 'like/like' : 'like/removelike', {'target': {'videoId': videoId}});
    Account.instance.markLiked(videoId, on);
  }

  Future<void> dislike(String videoId) async {
    await _write('like/dislike', {'target': {'videoId': videoId}});
    Account.instance.markLiked(videoId, false);
  }

  /// Saves an album or playlist to the library, or takes it out.
  Future<void> saveToLibrary(String playlistId, bool on) =>
      _write(on ? 'like/like' : 'like/removelike', {'target': {'playlistId': playlistId}});

  Future<void> subscribe(String channelId, bool on) =>
      _write(on ? 'subscription/subscribe' : 'subscription/unsubscribe', {'channelIds': [channelId]});

  /// A new private playlist, with [videoIds] in it; its id.
  Future<String> createPlaylist(String title, {List<String> videoIds = const [], String privacy = 'PRIVATE'}) async {
    if (!Account.instance.signedIn) throw StateError('sign in first');
    final v = await call('playlist/create', {'title': title, 'description': '', 'privacyStatus': privacy, if (videoIds.isNotEmpty) 'videoIds': videoIds});
    final id = str(v, ['playlistId']);
    if (id == null) throw StateError('YouTube Music did not create the playlist');
    return id;
  }

  Future<void> addToPlaylist(String playlistId, List<String> videoIds) async {
    if (!Account.instance.signedIn) throw StateError('sign in first');
    final v = await call('browse/edit_playlist', {
      'playlistId': playlistId,
      'actions': [for (final id in videoIds) {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': id, 'dedupeOption': 'DEDUPE_OPTION_SKIP'}],
    });
    final status = str(v, ['status']);
    if (status != null && !status.contains('SUCCEEDED')) throw StateError('YouTube Music rejected the change');
  }

  Future<void> removeFromPlaylist(String playlistId, Track t) => _write('browse/edit_playlist', {
        'playlistId': playlistId,
        'actions': [
          {'action': 'ACTION_REMOVE_VIDEO', 'removedVideoId': t.id, if (t.setVideoId != null) 'setVideoId': t.setVideoId},
        ],
      });

  /// Moves [t] to just before [before] (null: to the end).
  Future<void> moveInPlaylist(String playlistId, Track t, Track? before) => _write('browse/edit_playlist', {
        'playlistId': playlistId,
        'actions': [
          {'action': 'ACTION_MOVE_VIDEO_BEFORE', 'setVideoId': t.setVideoId, if (before?.setVideoId != null) 'movedSetVideoIdSuccessor': before!.setVideoId},
        ],
      });

  Future<void> editPlaylist(String playlistId, {String? title, String? description, String? privacy}) => _write('browse/edit_playlist', {
        'playlistId': playlistId,
        'actions': [
          if (title != null) {'action': 'ACTION_SET_PLAYLIST_NAME', 'playlistName': title},
          if (description != null) {'action': 'ACTION_SET_PLAYLIST_DESCRIPTION', 'playlistDescription': description},
          if (privacy != null) {'action': 'ACTION_SET_PLAYLIST_PRIVACY', 'playlistPrivacy': privacy},
        ],
      });

  Future<void> deletePlaylist(String playlistId) => _write('playlist/delete', {'playlistId': playlistId});

  /// Tells YouTube the song was played, so it shows in the account's history.
  Future<void> reportPlay(String videoId) async {
    if (!Account.instance.signedIn) return;
    try {
      final v = await call('player', {'videoId': videoId});
      final url = str(v, ['playbackTracking', 'videostatsPlaybackUrl', 'baseUrl']);
      if (url == null) return;
      const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
      final now = DateTime.now().microsecondsSinceEpoch;
      final cpn = List.generate(16, (i) => chars[(now >> (i * 3)) % 64]).join();
      final u = Uri.parse(url);
      final q = Map<String, String>.from(u.queryParameters)
        ..['ver'] = '2'
        ..['c'] = 'WEB_REMIX'
        ..['cpn'] = cpn;
      final req = await _http.getUrl(u.replace(queryParameters: q));
      req.headers.set(HttpHeaders.userAgentHeader, webUserAgent);
      Account.instance.headers(_origin).forEach(req.headers.set);
      await (await req.close()).drain<void>();
    } catch (_) {}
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
    final grid = at(s, ['gridRenderer']);
    if (grid != null) {
      final title = text(at(grid, ['header', 'gridHeaderRenderer', 'title'])) ?? '';
      final cards = list(grid, ['items']).map((i) => twoRow(at(i, ['musicTwoRowItemRenderer']))).whereType<MusicCard>().toList();
      if (cards.isNotEmpty) out.add(Shelf(title: title, cards: cards));
      continue;
    }
    final r = at(s, ['musicCarouselShelfRenderer']);
    if (r == null) continue;
    final title = text(at(r, ['header', 'musicCarouselShelfBasicHeaderRenderer', 'title']));
    if (title == null) continue;
    final items = list(r, ['contents']);
    final songs = <Track>[];
    final cards = <MusicCard>[];
    var podcast = false;
    for (final i in items) {
      final row = at(i, ['musicResponsiveListItemRenderer']);
      if (row != null) {
        final t = listItem(row);
        if (t != null) songs.add(t);
        continue;
      }
      final ep = at(i, ['musicMultiRowListItemRenderer']);
      if (ep != null) {
        final t = episode(ep);
        if (t != null) songs.add(t);
        podcast = true;
        continue;
      }
      final two = at(i, ['musicTwoRowItemRenderer']);
      if (two != null) {
        final c = twoRow(two);
        if (c != null) cards.add(c);
      }
    }
    podcast = podcast || (cards.isNotEmpty && cards.every((c) => c.id.startsWith('MPSP')));
    final shelf = Shelf(title: title, songs: songs, cards: cards, podcast: podcast);
    if (!shelf.isEmpty) out.add(shelf);
  }
  return out;
}

const _artistPages = {'MUSIC_PAGE_TYPE_ARTIST', 'MUSIC_PAGE_TYPE_USER_CHANNEL'};

/// A song row: in search results, shelves, albums and charts.
/// The row's kind, first in its second column ("Song", "Bài hát"…).
const _kindLabels = {'Song', 'Video', 'Episode', 'Bài hát', 'Tập', 'Canción', 'Chanson', 'Titre', 'Lied', 'Song ', 'Música', 'Brano', 'Utwór', 'Песня', 'Пісня', 'Şarkı', 'Lagu', 'เพลง', '曲', '歌曲', '노래', 'Nummer', 'Låt', 'Sang'};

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
  id ??= str(r, ['navigationEndpoint', 'watchEndpoint', 'videoId']);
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
      final skip = name.isEmpty || artistJoiners.contains(name) || (i == 0 && _kindLabels.contains(name));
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
    explicit: _explicit(at(r, ['badges'])),
    setVideoId: str(r, ['playlistItemData', 'playlistSetVideoId']),
  );
}

bool _explicit(dynamic badges) {
  for (final b in badges is List ? badges : const []) {
    if (str(b, ['musicInlineBadgeRenderer', 'icon', 'iconType']) == 'MUSIC_EXPLICIT_BADGE') return true;
  }
  return false;
}

/// The first value under [key] anywhere in [v].
dynamic findKey(dynamic v, String key) {
  if (v is Map) {
    if (v.containsKey(key)) return v[key];
    for (final x in v.values) {
      final r = findKey(x, key);
      if (r != null) return r;
    }
  } else if (v is List) {
    for (final x in v) {
      final r = findKey(x, key);
      if (r != null) return r;
    }
  }
  return null;
}

String? _findOlak(dynamic v) {
  final m = RegExp(r'"(OLAK5uy_[A-Za-z0-9_-]+)"').firstMatch(jsonEncode(v));
  return m?.group(1);
}

/// A row that opens a page: an album, artist or playlist in search results.
MusicCard? listCard(dynamic r, {bool keepFirst = false}) {
  if (r == null) return null;
  final target = _target(at(r, ['navigationEndpoint']));
  if (target == null) return null;
  final cols = list(r, ['flexColumns']);
  dynamic col(int i) => i < cols.length ? at(cols[i], ['musicResponsiveListItemFlexColumnRenderer', 'text']) : null;
  final title = text(col(0));
  if (title == null) return null;
  final parts = (text(col(1)) ?? '').split(' • ').where((p) => p.trim().isNotEmpty).toList();
  // Search rows lead with the kind ("Album", "Artist"), which the card already shows.
  if (parts.length >= 2 && !keepFirst) parts.removeAt(0);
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
    case 'MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE':
      // A podcast show: its page is "MPSP" and its playlist id, kept whole.
      return (CardKind.playlist, id);
    default:
      return null;
  }
}

/// A podcast episode (a show's page, Home's podcast shelves).
Track? episode(dynamic r) {
  if (r == null) return null;
  final id = str(r, ['onTap', 'watchEndpoint', 'videoId']);
  final title = text(at(r, ['title']));
  if (id == null || title == null) return null;
  final show = text(at(r, ['secondTitle'])) ?? '';
  String? showId;
  for (final run in runs(at(r, ['secondTitle']))) {
    showId ??= browseId(run);
  }
  final dur = text(at(r, ['playbackProgress', 'musicPlaybackProgressRenderer', 'durationText']));
  return Track(
    id: id,
    title: title,
    artists: show,
    seconds: dur == null ? null : spokenDuration(dur),
    thumb: thumb(at(r, ['thumbnail', 'musicThumbnailRenderer']), size: 544),
    albumId: showId,
    album: show.isEmpty ? null : show,
    episode: true,
  );
}

/// "3 hr 36 min", "49 min", "45 sec" (and other languages' short units) → seconds.
int? spokenDuration(String s) {
  final w = s.split(RegExp(r'\s+'));
  var total = 0;
  var any = false;
  for (var i = 0; i + 1 < w.length; i += 2) {
    final n = int.tryParse(w[i]);
    if (n == null) continue;
    final u = w[i + 1].replaceAll('.', '');
    final mul = const {'hr': 3600, 'hrs': 3600, 'hour': 3600, 'hours': 3600, 'h': 3600, 'Std': 3600, '時間': 3600, '시간': 3600, 'ч': 3600, 'giờ': 3600,
      'min': 60, 'mins': 60, 'Min': 60, '分': 60, '분': 60, 'мин': 60, 'phút': 60,
      'sec': 1, 'secs': 1, 's': 1, 'Sek': 1, '秒': 1, '초': 1, 'сек': 1, 'giây': 1}[u];
    if (mul == null) continue;
    total += n * mul;
    any = true;
  }
  return any ? total : null;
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
    explicit: _explicit(at(r, ['badges'])),
  );
}
