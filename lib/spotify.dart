// Spotify, the way open.spotify.com's web player reads it, as the desktop Ytunes does
// (src/transfer/spotify.rs, after spot2ytm and SpotAPI): a TOTP-gated access token, a
// client token and persisted GraphQL queries. Anonymously it reads public playlists;
// with the sp_dc cookie of a signed-in browser, the user's library, Liked Songs and
// private playlists, without Premium.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

const _ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36';
const _secretsUrl = 'https://code.thetadev.de/ThetaDev/spotify-secrets/raw/branch/main/secrets/secretDict.json';
const _fallbackSecret = (61, [44, 55, 47, 42, 70, 40, 34, 114, 76, 74, 50, 111, 120, 97, 75, 76, 94, 102, 43, 69, 49, 120, 118, 80, 64, 78]);
const _page = 343;
const _libraryPage = 50;
const _operations = ['fetchPlaylist', 'fetchLibraryTracks', 'libraryV3', 'profileAttributes'];

class SpTrack {
  final String name;
  final List<String> artists;
  final String? art;
  final int? seconds;
  final bool local;

  SpTrack(this.name, this.artists, {this.art, this.seconds, this.local = false});

  String get artistLine => artists.join(', ');

  /// The same song, for telling which are new.
  String get key => '${name.toLowerCase()}|${artists.isEmpty ? '' : artists.first.toLowerCase()}';

  Map<String, dynamic> toJson() => {'n': name, 'a': artists, if (art != null) 'i': art, if (seconds != null) 's': seconds, if (local) 'l': true};
  static SpTrack fromJson(dynamic j) => SpTrack('${j['n']}', [for (final a in (j['a'] as List? ?? const [])) '$a'], art: j['i'] as String?, seconds: j['s'] as int?, local: j['l'] == true);
}

/// A playlist in the user's library, or Liked Songs (id 'liked').
class SpEntry {
  final String id;
  final String name;
  final String owner;
  final int? count;
  final String? art;

  SpEntry(this.id, this.name, {this.owner = '', this.count, this.art});

  bool get liked => id == 'liked';
}

class SpPlaylist {
  final String name;
  final List<SpTrack> tracks;

  SpPlaylist(this.name, this.tracks);
}

class SpotifySignedOut implements Exception {
  @override
  String toString() => 'The Spotify sign-in has expired; sign in again.';
}

class SpotifyClient {
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  late String _access;
  late String _clientToken;
  late String _clientVersion;
  late Map<String, String> _hashes;

  SpotifyClient._();

  static Future<SpotifyClient> connect({String? spDc}) async {
    final c = SpotifyClient._();
    await c._start(spDc);
    return c;
  }

  Future<(HttpClientResponse, String)> _get(String url, {Map<String, String> headers = const {}}) async {
    final req = await _http.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.userAgentHeader, _ua);
    headers.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 20));
    final body = await resp.transform(utf8.decoder).join();
    return (resp, body);
  }

  Future<void> _start(String? spDc) async {
    final (resp, html) = await _get('https://open.spotify.com');
    var deviceId = '';
    for (final c in resp.cookies) {
      if (c.name == 'sp_t') deviceId = c.value;
    }
    final cfg = RegExp(r'<script id="appServerConfig" type="text/plain">([^<]+)</script>').firstMatch(html);
    if (cfg == null) throw StateError('open.spotify.com changed');
    final config = jsonDecode(utf8.decode(base64.decode(cfg.group(1)!.trim())));
    _clientVersion = '${config['clientVersion']}';
    final bundle = RegExp(r'<script[^>]+src="([^"]*web-player/web-player[^"]*\.js)"').firstMatch(html)?.group(1);
    if (bundle == null) throw StateError('open.spotify.com has no web-player bundle');
    final results = await Future.wait([_accessToken(spDc, deviceId), _queryHashes(bundle)]);
    final (token, clientId) = results[0] as (String, String);
    _access = token;
    _hashes = results[1] as Map<String, String>;
    _clientToken = await _getClientToken(clientId, deviceId);
  }

  Future<(int, List<int>)> _secret() async {
    try {
      final (_, body) = await _get(_secretsUrl);
      final m = jsonDecode(body) as Map;
      var best = -1;
      List<int>? bytes;
      m.forEach((k, v) {
        final n = int.tryParse('$k');
        if (n != null && n > best && v is List) {
          best = n;
          bytes = [for (final x in v) (x as num).toInt()];
        }
      });
      if (bytes != null) return (best, bytes!);
    } catch (_) {}
    return (_fallbackSecret.$1, _fallbackSecret.$2);
  }

  static String _totp(List<int> secret, int unix) {
    final key = [for (var i = 0; i < secret.length; i++) '${secret[i] ^ ((i % 33) + 9)}'].join();
    final counter = ByteData(8)..setUint64(0, unix ~/ 30);
    final hash = Hmac(sha1, utf8.encode(key)).convert(counter.buffer.asUint8List()).bytes;
    final offset = hash[19] & 0xf;
    final code = ((hash[offset] & 0x7f) << 24) | (hash[offset + 1] << 16) | (hash[offset + 2] << 8) | hash[offset + 3];
    return (code % 1000000).toString().padLeft(6, '0');
  }

  Future<(String, String)> _accessToken(String? spDc, String deviceId) async {
    final (version, secret) = await _secret();
    final totp = _totp(secret, DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final uri = Uri.https('open.spotify.com', '/api/token', {'reason': 'init', 'productType': 'web-player', 'totp': totp, 'totpServer': totp, 'totpVer': '$version'});
    final (resp, body) = await _get(uri.toString(), headers: {'Cookie': 'sp_t=$deviceId${spDc != null ? '; sp_dc=$spDc' : ''}'});
    if (resp.statusCode != 200) throw StateError('Spotify refused an access token (${resp.statusCode})');
    final j = jsonDecode(body);
    if (spDc != null && j['isAnonymous'] != false) throw SpotifySignedOut();
    return ('${j['accessToken']}', '${j['clientId']}');
  }

  Future<String> _getClientToken(String clientId, String deviceId) async {
    final req = await _http.postUrl(Uri.parse('https://clienttoken.spotify.com/v1/clienttoken'));
    req.headers.set(HttpHeaders.userAgentHeader, _ua);
    req.headers.set('Accept', 'application/json');
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode({
      'client_data': {
        'client_version': _clientVersion,
        'client_id': clientId,
        'js_sdk_data': {'device_brand': 'unknown', 'device_model': 'unknown', 'os': 'windows', 'os_version': 'NT 10.0', 'device_id': deviceId, 'device_type': 'computer'},
      },
    })));
    final resp = await req.close().timeout(const Duration(seconds: 20));
    final j = jsonDecode(await resp.transform(utf8.decoder).join());
    if (j['response_type'] != 'RESPONSE_GRANTED_TOKEN_RESPONSE') throw StateError('Spotify refused a client token');
    return '${j['granted_token']['token']}';
  }

  /// The persisted-query hashes, cached by bundle.
  Future<Map<String, String>> _queryHashes(String bundle) async {
    final cache = File('${(await getApplicationSupportDirectory()).path}/spotify_queries.json');
    try {
      final j = jsonDecode(await cache.readAsString());
      if (j['bundle'] == bundle && (j['ops'] as Map).containsKey('fetchPlaylist')) return {for (final e in (j['ops'] as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {}
    final (_, js) = await _get(bundle);
    final ops = <String, String>{};
    void scan(String text) {
      for (final op in _operations) {
        if (ops.containsKey(op)) continue;
        final m = RegExp('"$op","query","([0-9a-f]{64})"').firstMatch(text);
        if (m != null) ops[op] = m.group(1)!;
      }
    }

    scan(js);
    if (ops.length < _operations.length) {
      // Older builds kept them in lazy chunks: {id:"name"} and {id:"hash"} maps.
      final maps = <Map<String, String>>[];
      for (final m in RegExp(r'\{(\d+:"[^"]+"(?:,\d+:"[^"]+")+)\}').allMatches(js)) {
        final map = <String, String>{};
        for (final e in RegExp(r'(\d+):"([^"]+)"').allMatches(m.group(1)!)) {
          map[e.group(1)!] = e.group(2)!;
        }
        maps.add(map);
      }
      bool isHash(String v) => RegExp(r'^[0-9a-f]{8}$').hasMatch(v);
      final urls = <String>{};
      for (final names in maps.where((m) => m.values.any((v) => !isHash(v)))) {
        for (final hashes in maps.where((m) => m.values.every(isHash))) {
          names.forEach((id, name) {
            final h = hashes[id];
            if (h != null) urls.add('https://open.spotifycdn.com/cdn/build/web-player/$name.$h.js');
          });
        }
      }
      for (final u in urls.take(120)) {
        if (ops.length == _operations.length) break;
        try {
          final (_, chunk) = await _get(u);
          scan(chunk);
        } catch (_) {}
      }
    }
    if (!ops.containsKey('fetchPlaylist')) throw StateError('Couldn\'t find Spotify\'s playlist query');
    try {
      await cache.writeAsString(jsonEncode({'bundle': bundle, 'ops': ops}));
    } catch (_) {}
    return ops;
  }

  Future<dynamic> _query(String op, Map<String, dynamic> variables) async {
    final hash = _hashes[op];
    if (hash == null) throw StateError('Couldn\'t find Spotify\'s $op query');
    final uri = Uri.https('api-partner.spotify.com', '/pathfinder/v1/query', {
      'operationName': op,
      'variables': jsonEncode(variables),
      'extensions': jsonEncode({
        'persistedQuery': {'version': 1, 'sha256Hash': hash},
      }),
    });
    for (var tries = 1;; tries++) {
      try {
        final req = await _http.postUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, _ua);
        req.headers.set('Authorization', 'Bearer $_access');
        req.headers.set('Client-Token', _clientToken);
        req.headers.set('Spotify-App-Version', _clientVersion);
        req.headers.set('Accept-Language', 'en');
        req.contentLength = 0;
        final resp = await req.close().timeout(const Duration(seconds: 20));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode == 200) return jsonDecode(body);
        if (tries < 3 && (resp.statusCode >= 500 || resp.statusCode == 429)) {
          await Future.delayed(Duration(milliseconds: 500 * tries));
          continue;
        }
        throw HttpException('Spotify\'s $op query failed (${resp.statusCode})');
      } on TimeoutException {
        if (tries >= 3) rethrow;
      }
    }
  }

  /// The signed-in user's name and library, Liked Songs first.
  Future<(String, List<SpEntry>)> account() async {
    var name = '';
    try {
      final p = await _query('profileAttributes', {});
      name = '${p['data']?['me']?['profile']?['name'] ?? ''}';
    } catch (_) {}
    final entries = <SpEntry>[];
    final first = await _libraryPageAt(0);
    final total = (first['totalCount'] as num?)?.toInt() ?? 0;
    final items = <dynamic>[...(first['items'] as List? ?? const [])];
    for (var off = _libraryPage; off < total; off += _libraryPage) {
      final p = await _libraryPageAt(off);
      items.addAll(p['items'] as List? ?? const []);
    }
    for (final i in items) {
      final e = _entry(i['item']);
      if (e != null) entries.add(e);
    }
    if (!entries.any((e) => e.liked)) {
      int? count;
      try {
        final b = await _query('fetchLibraryTracks', {'offset': 0, 'limit': 1});
        count = (b['data']['me']['library']['tracks']['totalCount'] as num?)?.toInt();
      } catch (_) {}
      entries.insert(0, SpEntry('liked', 'Liked Songs', count: count));
    }
    return (name, entries);
  }

  Future<Map> _libraryPageAt(int offset) async {
    final body = await _query('libraryV3', {
      'filters': ['Playlists'],
      'order': null,
      'textFilter': null,
      'features': ['LIKED_SONGS'],
      'limit': _libraryPage,
      'offset': offset,
      'flatten': true,
      'folderUri': null,
      'includeFoldersWhenFlattening': true,
    });
    final lib = body['data']?['me']?['libraryV3'];
    if (lib is! Map) throw SpotifySignedOut();
    return lib;
  }

  static String? _art(dynamic sources) {
    if (sources is! List || sources.isEmpty) return null;
    Map? best;
    for (final s in sources) {
      final w = (s['width'] as num?)?.toInt() ?? 0;
      if (w >= 60 && (best == null || w < ((best['width'] as num?)?.toInt() ?? 0))) best = s as Map;
    }
    return '${(best ?? sources.first)['url']}';
  }

  static SpEntry? _entry(dynamic item) {
    if (item is! Map) return null;
    final data = item['data'] is Map ? item['data'] as Map : item;
    switch (data['__typename']) {
      case 'PseudoPlaylist':
        if ('${data['uri']}'.endsWith(':collection') || data['name'] == 'Liked Songs') {
          return SpEntry('liked', 'Liked Songs', count: (data['count'] as num?)?.toInt());
        }
      case 'Playlist':
        final uri = '${data['uri']}';
        if (!uri.startsWith('spotify:playlist:')) return null;
        final images = data['images']?['items'];
        return SpEntry(
          uri.substring('spotify:playlist:'.length),
          '${data['name']}'.trim(),
          owner: '${data['ownerV2']?['data']?['name'] ?? ''}',
          art: images is List && images.isNotEmpty ? _art(images.first['sources']) : null,
        );
    }
    return null;
  }

  static SpTrack? _track(dynamic item) {
    dynamic t = item;
    for (final k in ['itemV2', 'item', 'track']) {
      if (item is Map && item[k] is Map) {
        t = item[k];
        break;
      }
    }
    if (t is Map && t['data'] is Map) t = t['data'];
    if (t is! Map) return null;
    final name = '${t['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    if (t['__typename'] == 'LocalTrack') {
      return SpTrack(name, '${t['artistName'] ?? ''}'.split(RegExp('[,;]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList(), local: true);
    }
    final list = t['artists']?['items'] ?? t['artists'];
    if (list is! List) return null;
    final artists = [
      for (final a in list) '${a['profile']?['name'] ?? a['name'] ?? ''}'.trim(),
    ].where((s) => s.isNotEmpty).toList();
    if (artists.isEmpty) return null;
    final ms = t['trackDuration']?['totalMilliseconds'] ?? t['duration']?['totalMilliseconds'] ?? t['duration_ms'];
    return SpTrack(name, artists, art: _art(t['albumOfTrack']?['coverArt']?['sources']), seconds: ms is num ? ((ms + 500) ~/ 1000) : null);
  }

  Future<Map> _playlistPage(String id, int offset, int limit) async {
    final body = await _query('fetchPlaylist', {'uri': 'spotify:playlist:$id', 'offset': offset, 'limit': limit, 'enableWatchFeedEntrypoint': false});
    final p = body['data']?['playlistV2'];
    if (p is! Map || p['__typename'] == 'NotFound') throw StateError('Spotify couldn\'t find this playlist (it may be private)');
    return p;
  }

  /// A whole playlist.
  Future<SpPlaylist> playlist(String id, {void Function(int done, int total)? progress}) async {
    final first = await _playlistPage(id, 0, _page);
    final name = '${first['name'] ?? 'Spotify'}'.trim();
    final total = (first['content']?['totalCount'] as num?)?.toInt() ?? 0;
    final items = <dynamic>[...(first['content']?['items'] as List? ?? const [])];
    progress?.call(items.length, total);
    for (var off = _page; off < total; off += _page) {
      final p = await _playlistPage(id, off, _page);
      items.addAll(p['content']?['items'] as List? ?? const []);
      progress?.call(items.length, total);
    }
    return SpPlaylist(name, items.map(_track).whereType<SpTrack>().toList());
  }

  /// The user's Liked Songs.
  Future<SpPlaylist> liked({void Function(int done, int total)? progress}) async {
    Future<Map> page(int off) async {
      final b = await _query('fetchLibraryTracks', {'offset': off, 'limit': _libraryPage});
      final t = b['data']?['me']?['library']?['tracks'];
      if (t is! Map) throw SpotifySignedOut();
      return t;
    }

    final first = await page(0);
    final items = <dynamic>[...(first['items'] as List? ?? const [])];
    final total = (first['totalCount'] as num?)?.toInt() ?? items.length;
    progress?.call(items.length, total);
    for (var off = _libraryPage; off < total; off += _libraryPage) {
      final p = await page(off);
      items.addAll(p['items'] as List? ?? const []);
      progress?.call(items.length, total);
    }
    return SpPlaylist('Liked Songs', items.map(_track).whereType<SpTrack>().toList());
  }

  void close() => _http.close(force: true);
}

/// The playlist id in a Spotify link.
String? spotifyPlaylistId(String link) => RegExp(r'playlist[/:]([A-Za-z0-9]{22})').firstMatch(link)?.group(1);
