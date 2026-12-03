// Connections, as the desktop Ytunes has them: ListenBrainz (src/listenbrainz.rs), the
// new-version check (src/update.rs) and moving a Spotify playlist (src/transfer).

import 'dart:convert';
import 'dart:io';

import 'api/models.dart';
import 'api/ytmusic.dart';
import 'settings.dart';

Future<dynamic> _json(String method, Uri uri, {Map<String, String> headers = const {}, Object? body}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await http.openUrl(method, uri);
    headers.forEach(req.headers.set);
    req.headers.set(HttpHeaders.userAgentHeader, 'Ytunes Mobile (https://github.com/hoailam-331/ytunes-mobile)');
    if (body != null) {
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(jsonEncode(body)));
    }
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode >= 400) throw HttpException('${resp.statusCode}: ${text.length > 120 ? text.substring(0, 120) : text}');
    return text.isEmpty ? null : jsonDecode(text);
  } finally {
    http.close();
  }
}

// ------------------------------------------------------------------ ListenBrainz

class ListenBrainz {
  static final _root = Uri.parse('https://api.listenbrainz.org/1/');

  /// The user name the token belongs to, or null if it isn't valid.
  static Future<String?> check(String token) async {
    try {
      final v = await _json('GET', _root.resolve('validate-token'), headers: {'Authorization': 'Token $token'});
      return v is Map && v['valid'] == true ? v['user_name'] as String? : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _meta(Track t) => {
        'artist_name': t.artists,
        'track_name': t.title,
        if ((t.album ?? '').isNotEmpty) 'release_name': t.album,
        'additional_info': {
          'media_player': 'Ytunes Mobile',
          'submission_client': 'Ytunes Mobile',
          'music_service': 'music.youtube.com',
          'origin_url': 'https://music.youtube.com/watch?v=${t.id}',
          if (t.seconds != null) 'duration_ms': t.seconds! * 1000,
        },
      };

  static Future<void> _submit(String type, Track t, {int? listenedAt}) async {
    final s = Settings.instance;
    if (!s.listenBrainz || s.listenBrainzToken.isEmpty) return;
    try {
      await _json('POST', _root.resolve('submit-listens'), headers: {'Authorization': 'Token ${s.listenBrainzToken}'}, body: {
        'listen_type': type,
        'payload': [
          {if (listenedAt != null) 'listened_at': listenedAt, 'track_metadata': _meta(t)},
        ],
      });
    } catch (_) {}
  }

  static Future<void> playingNow(Track t) => _submit('playing_now', t);

  /// A listen, once half the song (or four minutes) has played.
  static Future<void> listened(Track t, DateTime started) => _submit('single', t, listenedAt: started.millisecondsSinceEpoch ~/ 1000);
}

// ------------------------------------------------------------------ updates

class Release {
  final String version;
  final String url;
  final String notes;

  Release(this.version, this.url, this.notes);
}

/// The newest release on GitHub, if it's newer than [current].
Future<Release?> newerRelease(String current) async {
  try {
    final v = await _json('GET', Uri.parse('https://api.github.com/repos/hoailam-331/ytunes-mobile/releases/latest'), headers: {'Accept': 'application/vnd.github+json'});
    if (v is! Map) return null;
    final tag = '${v['tag_name'] ?? ''}'.replaceFirst(RegExp('^v'), '');
    if (tag.isEmpty || !_newer(tag, current)) return null;
    return Release(tag, '${v['html_url']}', '${v['body'] ?? ''}');
  } catch (_) {
    return null;
  }
}

/// The notes of the release for [version], if there is one.
Future<String?> releaseNotes(String version) async {
  try {
    final v = await _json('GET', Uri.parse('https://api.github.com/repos/hoailam-331/ytunes-mobile/releases/tags/v$version'), headers: {'Accept': 'application/vnd.github+json'});
    final body = v is Map ? v['body'] : null;
    return body is String && body.trim().isNotEmpty ? body : null;
  } catch (_) {
    return null;
  }
}

bool _newer(String a, String b) {
  List<int> parts(String s) => s.split(RegExp(r'[.+-]')).map((p) => int.tryParse(p) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
    if (p != q) return p > q;
  }
  return false;
}

// ------------------------------------------------------------------ Spotify

class SpotifyTrack {
  final String title;
  final String artists;
  final int? ms;
  Track? match;

  SpotifyTrack(this.title, this.artists, this.ms);
}

class SpotifyPlaylist {
  final String name;
  final List<SpotifyTrack> tracks;

  SpotifyPlaylist(this.name, this.tracks);
}

/// The playlist or album id in a Spotify link ("open.spotify.com/playlist/…").
(String, String)? spotifyId(String link) {
  final m = RegExp(r'(playlist|album)[/:]([A-Za-z0-9]{22})').firstMatch(link);
  return m == null ? null : (m.group(1)!, m.group(2)!);
}

/// A public Spotify playlist's or album's songs, from its embed page.
Future<SpotifyPlaylist> spotifyPlaylist(String link) async {
  final id = spotifyId(link);
  if (id == null) throw const FormatException('Not a Spotify playlist or album link');
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  String html;
  try {
    final req = await http.getUrl(Uri.parse('https://open.spotify.com/embed/${id.$1}/${id.$2}'));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15');
    final resp = await req.close().timeout(const Duration(seconds: 15));
    html = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) throw HttpException('Spotify ${resp.statusCode}');
  } finally {
    http.close();
  }
  final m = RegExp(r'<script id="__NEXT_DATA__" type="application/json">(.+?)</script>', dotAll: true).firstMatch(html);
  if (m == null) throw const FormatException('Spotify changed its page');
  final data = jsonDecode(m.group(1)!);
  final entity = _find(data, 'entity');
  if (entity is! Map) throw const FormatException('No playlist on the page');
  final name = '${entity['name'] ?? entity['title'] ?? 'Spotify'}';
  final out = <SpotifyTrack>[];
  for (final t in (entity['trackList'] as List? ?? const [])) {
    if (t is! Map) continue;
    final title = t['title'];
    if (title is! String) continue;
    out.add(SpotifyTrack(title, '${t['subtitle'] ?? ''}'.replaceAll(' ', ' '), t['duration'] is int ? t['duration'] as int : null));
  }
  return SpotifyPlaylist(name, out);
}

dynamic _find(dynamic v, String key) {
  if (v is Map) {
    if (v.containsKey(key)) return v[key];
    for (final x in v.values) {
      final r = _find(x, key);
      if (r != null) return r;
    }
  } else if (v is List) {
    for (final x in v) {
      final r = _find(x, key);
      if (r != null) return r;
    }
  }
  return null;
}

/// The YouTube Music song for a Spotify one: the first search hit whose length is
/// within 5 seconds, else the first hit.
Future<Track?> matchOnYouTube(SpotifyTrack s) async {
  final hits = await YtMusic.instance.searchSongs('${s.title} ${s.artists.split(',').first}');
  if (hits.isEmpty) return null;
  if (s.ms != null) {
    for (final h in hits.take(5)) {
      if (h.seconds != null && (h.seconds! * 1000 - s.ms!).abs() <= 5000) return h;
    }
  }
  return hits.first;
}
