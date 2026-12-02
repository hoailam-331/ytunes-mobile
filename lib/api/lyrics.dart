// Synced lyrics from LRCLib (lrclib.net), one of the sources Better Lyrics uses.

import 'dart:convert';
import 'dart:io';

import 'models.dart';

class LyricsApi {
  LyricsApi._();
  static final LyricsApi instance = LyricsApi._();

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final Map<String, Lyrics> _cache = {};

  Future<Lyrics> find(Track t) async {
    final cached = _cache[t.id];
    if (cached != null) return cached;
    final artist = t.artists.split(',').first.trim();
    final params = {
      'track_name': t.title,
      'artist_name': artist,
      if (t.album != null && t.album!.isNotEmpty) 'album_name': t.album!,
      if (t.seconds != null) 'duration': '${t.seconds}',
    };
    Lyrics found = const Lyrics();
    try {
      final got = await _get(Uri.https('lrclib.net', '/api/get', params));
      if (got != null) found = _parse(got);
      if (found.isEmpty) {
        final hits = await _search(Uri.https('lrclib.net', '/api/search', {'track_name': t.title, 'artist_name': artist}));
        for (final h in hits) {
          final l = _parse(h);
          if (l.synced) {
            found = l;
            break;
          }
          if (found.isEmpty && !l.isEmpty) found = l;
        }
      }
    } catch (_) {}
    _cache[t.id] = found;
    return found;
  }

  Future<Map<String, dynamic>?> _get(Uri uri) async {
    final body = await _fetch(uri);
    if (body == null) return null;
    final v = jsonDecode(body);
    return v is Map<String, dynamic> ? v : null;
  }

  Future<List<Map<String, dynamic>>> _search(Uri uri) async {
    final body = await _fetch(uri);
    if (body == null) return const [];
    final v = jsonDecode(body);
    return v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];
  }

  Future<String?> _fetch(Uri uri) async {
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, 'Ytunes Mobile (https://github.com/hoailam-331/ytunes)');
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await resp.transform(utf8.decoder).join();
    return resp.statusCode == 200 ? body : null;
  }

  static Lyrics _parse(Map<String, dynamic> v) {
    final synced = v['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      final lines = parseLrc(synced);
      if (lines.isNotEmpty) return Lyrics(lines: lines);
    }
    final plain = v['plainLyrics'];
    return Lyrics(plain: plain is String ? plain : null);
  }
}

final _tag = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');

/// LRC lines ("[01:23.45] words") in time order.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final raw in const LineSplitter().convert(lrc)) {
    final tags = _tag.allMatches(raw).toList();
    if (tags.isEmpty) continue;
    final words = raw.substring(tags.last.end).trim();
    for (final m in tags) {
      final ms = (int.parse(m.group(1)!) * 60000 + double.parse(m.group(2)!) * 1000).round();
      out.add(LyricLine(Duration(milliseconds: ms), words));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}
