// Where a song's audio is: an HLS AAC playlist from the visionOS player, which needs no
// PO token or cipher, with iOS Producer's direct AAC file as the fallback. Ported from
// the desktop Ytunes (src/innertube.rs).

import 'dart:convert';
import 'dart:io';

import 'json.dart';
import 'ytmusic.dart';

class _Client {
  final String name;
  final String id;
  final String version;
  final String ua;
  final String model;
  final String os;
  final String osVersion;

  const _Client(this.name, this.id, this.version, this.ua, this.model, this.os, this.osVersion);
}

const safariUserAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';
const _producerUa = 'com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

const _visionOs = _Client('VISIONOS', '101', '1.02', safariUserAgent, 'RealityDevice17,1', 'visionOS', '26.5.23O471');
const _iosProducer = _Client('IOS_PRODUCER', '92', '0.147.945', _producerUa, 'iPhone16,2', 'iPhone', '18.3.2.22D82');

/// What to play for a song.
class AudioStream {
  final Uri uri;
  final Map<String, String> headers;
  final Duration? duration;

  const AudioStream(this.uri, this.headers, this.duration);
}

class StreamResolver {
  StreamResolver._();
  static final StreamResolver instance = StreamResolver._();

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  Future<AudioStream> resolve(String videoId) async {
    Object? first;
    try {
      return await _hls(videoId);
    } catch (e) {
      first = e;
    }
    try {
      return await _direct(videoId);
    } catch (_) {
      throw Exception('Could not play this song: $first');
    }
  }

  Future<Map<String, dynamic>> _player(String videoId, _Client c) async {
    final body = {
      'context': {
        'client': {
          'clientName': c.name,
          'clientVersion': c.version,
          'deviceMake': 'Apple',
          'deviceModel': c.model,
          'userAgent': c.ua,
          'osName': c.os,
          'osVersion': c.osVersion,
          'hl': 'en',
          'gl': 'US',
          if (YtMusic.instance.visitorData.isNotEmpty) 'visitorData': YtMusic.instance.visitorData,
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
    final req = await _http.postUrl(Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'));
    req.headers.set(HttpHeaders.userAgentHeader, c.ua);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.headers.set('X-YouTube-Client-Name', c.id);
    req.headers.set('X-YouTube-Client-Version', c.version);
    req.headers.set('Origin', 'https://www.youtube.com');
    if (YtMusic.instance.visitorData.isNotEmpty) req.headers.set('X-Goog-Visitor-Id', YtMusic.instance.visitorData);
    req.add(utf8.encode(jsonEncode(body)));
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) throw HttpException('player ${resp.statusCode}');
    final json = jsonDecode(text) as Map<String, dynamic>;
    final status = str(json, ['playabilityStatus', 'status']);
    if (status != 'OK') {
      throw Exception(str(json, ['playabilityStatus', 'reason']) ?? status ?? 'unplayable');
    }
    return json;
  }

  static Duration? _length(Map<String, dynamic> resp) {
    final s = str(resp, ['videoDetails', 'lengthSeconds']);
    final n = s == null ? null : int.tryParse(s);
    return n == null ? null : Duration(seconds: n);
  }

  Future<AudioStream> _hls(String videoId) async {
    final resp = await _player(videoId, _visionOs);
    final master = str(resp, ['streamingData', 'hlsManifestUrl']);
    if (master == null) throw Exception('no HLS manifest');
    final req = await _http.getUrl(Uri.parse(master));
    req.headers.set(HttpHeaders.userAgentHeader, safariUserAgent);
    final r = await req.close().timeout(const Duration(seconds: 10));
    final body = await r.transform(utf8.decoder).join();
    final audio = hlsAudioPlaylist(body, '234') ?? hlsAudioPlaylist(body, '233');
    if (audio == null) throw Exception('no AAC audio in the HLS manifest');
    // No headers: on iOS, headers make just_audio route through a local proxy that
    // doesn't follow HLS playlists.
    return AudioStream(Uri.parse(audio), const {}, _length(resp));
  }

  Future<AudioStream> _direct(String videoId) async {
    final resp = await _player(videoId, _iosProducer);
    final formats = list(resp, ['streamingData', 'adaptiveFormats']);
    for (final itag in [140, 139]) {
      for (final f in formats) {
        if (at(f, ['itag']) == itag) {
          final url = str(f, ['url']);
          if (url != null) return AudioStream(Uri.parse(url), const {'User-Agent': _producerUa}, _length(resp));
        }
      }
    }
    throw Exception('no AAC stream');
  }
}

extension VideoStream on StreamResolver {
  /// The HLS playlist of a music video, picture and sound, for the video view.
  Future<Uri> videoHls(String videoId) async {
    final resp = await _player(videoId, _visionOs);
    final master = str(resp, ['streamingData', 'hlsManifestUrl']);
    if (master == null) throw Exception('no video');
    return Uri.parse(master);
  }

  /// The video's picture-only playlists by height (smallest first), to pick a quality.
  Future<List<(int, Uri)>> videoVariants(String videoId) async {
    final hit = _variants[videoId];
    if (hit != null) return hit;
    final master = await videoHls(videoId);
    final req = await _http.getUrl(master);
    req.headers.set(HttpHeaders.userAgentHeader, safariUserAgent);
    final r = await req.close().timeout(const Duration(seconds: 10));
    final body = await r.transform(utf8.decoder).join();
    final lines = body.split('\n');
    final byHeight = <int, (int, Uri)>{};
    for (var i = 0; i < lines.length - 1; i++) {
      final l = lines[i];
      if (!l.startsWith('#EXT-X-STREAM-INF')) continue;
      final h = int.tryParse(RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(l)?.group(1) ?? '');
      final bw = int.tryParse(RegExp(r'[^-]BANDWIDTH=(\d+)').firstMatch(l)?.group(1) ?? '') ?? 0;
      final codecs = RegExp(r'CODECS="([^"]+)"').firstMatch(l)?.group(1) ?? '';
      if (h == null || (codecs.isNotEmpty && !codecs.contains('avc1'))) continue;
      final u = lines[i + 1].trim();
      if (u.isEmpty || u.startsWith('#')) continue;
      final prev = byHeight[h];
      if (prev == null || bw < prev.$1) byHeight[h] = (bw, master.resolve(u));
    }
    final out = [for (final e in (byHeight.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) (e.key, e.value.$2)];
    if (out.isEmpty) out.add((0, master));
    _variants[videoId] = out;
    return out;
  }
}

final Map<String, List<(int, Uri)>> _variants = {};

/// Where to download a song from: a single AAC file (fetched in ranges), or an HLS
/// playlist whose segments are joined.
class DownloadSource {
  final Uri uri;
  final Map<String, String> headers;
  final int? length;
  final bool hls;

  const DownloadSource(this.uri, this.headers, {this.length, this.hls = false});
}

extension Downloadable on StreamResolver {
  Future<DownloadSource> downloadSource(String videoId) async {
    try {
      final resp = await _player(videoId, _iosProducer);
      final formats = list(resp, ['streamingData', 'adaptiveFormats']);
      for (final itag in [140, 139]) {
        for (final f in formats) {
          if (at(f, ['itag']) != itag) continue;
          final url = str(f, ['url']);
          if (url == null) continue;
          return DownloadSource(Uri.parse(url), const {'User-Agent': _producerUa}, length: int.tryParse(str(f, ['contentLength']) ?? ''));
        }
      }
    } catch (_) {}
    final s = await _hls(videoId);
    return DownloadSource(s.uri, const {'User-Agent': safariUserAgent}, hls: true);
  }
}

/// The URI of an HLS master playlist's audio rendition in [group].
String? hlsAudioPlaylist(String master, String group) {
  final g = 'GROUP-ID="$group"';
  for (final l in const LineSplitter().convert(master)) {
    if (l.startsWith('#EXT-X-MEDIA:') && l.contains('TYPE=AUDIO') && l.contains(g)) {
      final i = l.indexOf('URI="');
      if (i < 0) continue;
      final rest = l.substring(i + 5);
      final j = rest.indexOf('"');
      if (j > 0) return rest.substring(0, j);
    }
  }
  return null;
}
