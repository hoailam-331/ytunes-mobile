// Apple Music's animated album covers ("motion artwork"), fetched as music.apple.com
// fetches them: the web player's own token, the song found in Apple's catalogue by its
// name, artist and length, then its album's editorial video. Apple only has them for
// albums and EPs whose label delivered one; everything else keeps its still cover.
//
// The chosen stream (about 720 pixels) is saved as one MP4 file, so it loops without the
// network and iOS can show it on the lock screen too. Nothing here is an official API:
// if Apple changes its web player, covers simply stay still until this is updated.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models.dart';

class MotionCover {
  /// The saved square video, or the stream when it couldn't be saved.
  final String? file;
  final Uri? stream;

  /// Same for every song of the album, so the lock screen keeps it between songs.
  final String id;

  const MotionCover({required this.id, this.file, this.stream});
}

class AppleMotion {
  AppleMotion._();
  static final AppleMotion instance = AppleMotion._();

  static const _ua = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = _ua;

  String? _token;
  DateTime _tokenUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// Song id → album id with a cover ('' none), kept between launches.
  Map<String, String>? _known;
  final Map<String, Future<MotionCover?>> _pending = {};

  Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/motion');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Map<String, String>> _index() async {
    if (_known != null) return _known!;
    try {
      final f = File('${(await _dir()).path}/index.json');
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) return _known = {for (final e in j.entries) '${e.key}': '${e.value}'};
      }
    } catch (_) {}
    return _known = {};
  }

  Future<void> _remember(String song, String album) async {
    final k = await _index();
    k[song] = album;
    try {
      await File('${(await _dir()).path}/index.json').writeAsString(jsonEncode(k));
    } catch (_) {}
  }

  /// The animated cover for [t], or null when its album has none.
  Future<MotionCover?> forTrack(Track t) => _pending[t.id] ??= _find(t).whenComplete(() => _pending.remove(t.id));

  Future<MotionCover?> _find(Track t) async {
    try {
      final known = await _index();
      final dir = await _dir();
      var album = known[t.id];
      if (album == '') return null;
      if (album != null) {
        final f = File('${dir.path}/$album.mp4');
        if (await f.exists() && await f.length() > 10000) return MotionCover(id: 'am-$album', file: f.path);
      }
      final token = await _getToken();
      if (token == null) return null;
      Map<String, dynamic>? attrs;
      for (final sf in _storefronts()) {
        album ??= await _albumFor(t, sf, token);
        if (album == null) continue;
        attrs = await _albumAttributes(album, sf, token);
        if (attrs != null) break;
      }
      if (album == null) {
        await _remember(t.id, '');
        return null;
      }
      final master = _squareVideo(attrs);
      if (master == null) {
        await _remember(t.id, '');
        return null;
      }
      await _remember(t.id, album);
      final saved = await _save(master, File('${dir.path}/$album.mp4'));
      return MotionCover(id: 'am-$album', file: saved, stream: saved == null ? master : null);
    } catch (_) {
      return null;
    }
  }

  /// The song's cover saved beside its animated cover, for the lock screen's preview.
  Future<String?> preview(String id, String url) async {
    try {
      final f = File('${(await _dir()).path}/$id.jpg');
      if (await f.exists() && await f.length() > 0) return f.path;
      final req = await _http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode >= 400) return null;
      final sink = f.openWrite();
      await sink.addStream(resp);
      await sink.close();
      return f.path;
    } catch (_) {
      return null;
    }
  }

  List<String> _storefronts() {
    final region = Platform.localeName.split(RegExp('[_-]')).skip(1).firstWhere((p) => p.length == 2, orElse: () => '').toLowerCase();
    return {if (region.isNotEmpty) region, 'us'}.toList();
  }

  Future<String> _get(Uri u, {Map<String, String> headers = const {}}) async {
    final req = await _http.getUrl(u);
    headers.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode >= 400) throw HttpException('${resp.statusCode}', uri: u);
    return body;
  }

  /// The web player's token, found in its scripts; cached until it expires.
  Future<String?> _getToken() async {
    if (_token != null && DateTime.now().isBefore(_tokenUntil)) return _token;
    try {
      final f = File('${(await _dir()).path}/token');
      if (await f.exists()) {
        final saved = (await f.readAsString()).trim();
        final until = _expiry(saved);
        if (until != null && DateTime.now().isBefore(until)) {
          _token = saved;
          _tokenUntil = until;
          return saved;
        }
      }
    } catch (_) {}
    try {
      final html = await _get(Uri.parse('https://music.apple.com/us/browse'));
      final scripts = RegExp(r'''src="(/assets/[^"]+\.js)"''').allMatches(html).map((m) => m.group(1)!).toList();
      scripts.sort((a, b) => (b.contains('index') ? 1 : 0) - (a.contains('index') ? 1 : 0));
      final jwt = RegExp(r'eyJhbGciOiJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+');
      for (final s in scripts.take(6)) {
        final js = await _get(Uri.parse('https://music.apple.com$s'));
        final m = jwt.firstMatch(js);
        if (m == null) continue;
        final token = m.group(0)!;
        _token = token;
        _tokenUntil = _expiry(token) ?? DateTime.now().add(const Duration(hours: 12));
        try {
          await File('${(await _dir()).path}/token').writeAsString(token);
        } catch (_) {}
        return token;
      }
    } catch (_) {}
    return null;
  }

  DateTime? _expiry(String jwt) {
    try {
      final parts = jwt.split('.');
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final exp = payload['exp'];
      if (exp is int) return DateTime.fromMillisecondsSinceEpoch(exp * 1000).subtract(const Duration(hours: 1));
    } catch (_) {}
    return null;
  }

  Map<String, String> _api(String token) => {
        'Authorization': 'Bearer $token',
        'Origin': 'https://music.apple.com',
        'Referer': 'https://music.apple.com/',
        'Accept': 'application/json',
      };

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ')
      .replaceAll(RegExp(r'\b(feat|ft|official|video|mv|lyrics?|audio|remaster(ed)?)\b\.?'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// Apple's album holding the song: same title, a shared artist, about as long.
  Future<String?> _albumFor(Track t, String sf, String token) async {
    final artist = t.artists.split(RegExp(r',| và | & | x | ft\.? | feat\.? ', caseSensitive: false)).first.trim();
    final term = '${t.title} $artist'.trim();
    final u = Uri.https('amp-api.music.apple.com', '/v1/catalog/$sf/search', {'term': term, 'types': 'songs', 'limit': '10'});
    final j = jsonDecode(await _get(u, headers: _api(token)));
    final songs = (((j['results'] ?? const {})['songs'] ?? const {})['data'] as List?) ?? const [];
    final title = _norm(t.title);
    final artists = _norm(t.artists).split(' ').where((w) => w.length > 1).toSet();
    String? best;
    var bestScore = 0.0;
    for (final s in songs) {
      final a = s['attributes'] as Map? ?? const {};
      final name = _norm('${a['name'] ?? ''}');
      final by = _norm('${a['artistName'] ?? ''}');
      var score = 0.0;
      if (name == title) {
        score += 3;
      } else if (name.startsWith(title) || title.startsWith(name)) {
        score += 1.5;
      } else {
        continue;
      }
      final shared = by.split(' ').where(artists.contains).length;
      if (shared == 0) continue;
      score += shared.clamp(0, 3).toDouble();
      final ms = a['durationInMillis'];
      if (t.seconds != null && ms is int) {
        final diff = (ms / 1000 - t.seconds!).abs();
        if (diff > 12) continue;
        score += diff < 3 ? 2 : 1;
      }
      final url = '${a['url'] ?? ''}';
      final m = RegExp(r'/album/[^/]+/(\d+)').firstMatch(url) ?? RegExp(r'/album/(\d+)').firstMatch(url);
      if (m == null) continue;
      if (score > bestScore) {
        bestScore = score;
        best = m.group(1);
      }
    }
    return best;
  }

  Future<Map<String, dynamic>?> _albumAttributes(String album, String sf, String token) async {
    try {
      final u = Uri.https('amp-api.music.apple.com', '/v1/catalog/$sf/albums/$album', {'extend': 'editorialVideo'});
      final j = jsonDecode(await _get(u, headers: _api(token)));
      final data = j['data'] as List?;
      if (data == null || data.isEmpty) return null;
      return (data.first['attributes'] as Map?)?.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// The square motion video's stream, from the album's editorial videos.
  Uri? _squareVideo(Map<String, dynamic>? attrs) {
    final ev = attrs?['editorialVideo'];
    if (ev is! Map) return null;
    for (final key in ['motionDetailSquare', 'motionSquareVideo1x1', 'motionDetailSquareVideo1x1']) {
      final v = ev[key];
      if (v is Map && v['video'] is String) return Uri.parse(v['video'] as String);
    }
    for (final e in ev.entries) {
      if ('${e.key}'.toLowerCase().contains('square') && e.value is Map && (e.value as Map)['video'] is String) {
        return Uri.parse((e.value as Map)['video'] as String);
      }
    }
    return null;
  }

  /// Saves the stream's ~720p variant as one MP4 (its init and fragments joined).
  Future<String?> _save(Uri master, File out) async {
    try {
      final text = await _get(master);
      var media = master;
      if (text.contains('#EXT-X-STREAM-INF')) {
        final lines = text.split('\n');
        Uri? pick;
        var pickH = 0;
        Uri? smallest;
        var smallestH = 1 << 30;
        for (var i = 0; i < lines.length - 1; i++) {
          final l = lines[i];
          if (!l.startsWith('#EXT-X-STREAM-INF')) continue;
          final h = int.tryParse(RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(l)?.group(1) ?? '') ?? 0;
          final codecs = RegExp(r'CODECS="([^"]+)"').firstMatch(l)?.group(1) ?? '';
          var j = i + 1;
          while (j < lines.length && (lines[j].trim().isEmpty || lines[j].startsWith('#'))) {
            j++;
          }
          if (j >= lines.length) break;
          final u = master.resolve(lines[j].trim());
          // AVPlayer and ExoPlayer both play H.264 and HEVC; skip anything else.
          if (codecs.isNotEmpty && !RegExp(r'avc1|hvc1|hev1').hasMatch(codecs)) continue;
          if (h <= 760 && h > pickH) {
            pick = u;
            pickH = h;
          }
          if (h < smallestH) {
            smallest = u;
            smallestH = h;
          }
        }
        media = pick ?? smallest ?? master;
      }
      final playlist = media == master ? text : await _get(media);
      final init = RegExp(r'#EXT-X-MAP:URI="([^"]+)"').firstMatch(playlist)?.group(1);
      // Only fragmented MP4 can be joined into a file; otherwise stream it.
      if (init == null) return null;
      final parts = [
        media.resolve(init),
        for (final l in playlist.split('\n'))
          if (l.trim().isNotEmpty && !l.startsWith('#')) media.resolve(l.trim()),
      ];
      final tmp = File('${out.path}.part');
      final sink = tmp.openWrite();
      try {
        for (final u in parts) {
          final req = await _http.getUrl(u);
          final resp = await req.close().timeout(const Duration(seconds: 20));
          if (resp.statusCode >= 400) throw HttpException('${resp.statusCode}', uri: u);
          await sink.addStream(resp);
        }
      } finally {
        await sink.close();
      }
      await tmp.rename(out.path);
      return out.path;
    } catch (_) {
      return null;
    }
  }
}
