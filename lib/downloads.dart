// Songs kept on the phone to play offline, as the desktop Ytunes keeps them
// (src/downloads.rs): the AAC audio, the cover and the lyrics, one song at a time.
// Playlists marked to stay offline download the songs added to them later too.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api/lyrics.dart';
import 'api/models.dart';
import 'api/stream.dart';
import 'api/ytmusic.dart';

enum DownloadState { queued, running, done, failed }

class DownloadEntry {
  final Track track;
  DownloadState state;
  double progress;
  String? file;
  String? cover;
  int bytes;
  String? error;

  DownloadEntry(this.track, {this.state = DownloadState.queued, this.progress = 0, this.file, this.cover, this.bytes = 0});

  Map<String, dynamic> toJson() => {'track': track.toJson(), 'file': file, 'cover': cover, 'bytes': bytes};
}

class Downloads extends ChangeNotifier {
  Downloads._();
  static final Downloads instance = Downloads._();

  final Map<String, DownloadEntry> entries = {};

  /// Playlists kept offline: their id and title.
  final Map<String, String> offlinePlaylists = {};

  late Directory _dir;
  bool _running = false;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  List<DownloadEntry> get done => entries.values.where((e) => e.state == DownloadState.done).toList().reversed.toList();
  List<DownloadEntry> get pending => entries.values.where((e) => e.state != DownloadState.done).toList();
  int get totalBytes => entries.values.fold(0, (s, e) => s + e.bytes);

  DownloadEntry? of(String id) => entries[id];
  bool isDownloaded(String id) => entries[id]?.state == DownloadState.done;

  /// The downloaded file for [id], if it's there.
  String? fileFor(String id) {
    final e = entries[id];
    if (e == null || e.state != DownloadState.done || e.file == null) return null;
    return File(e.file!).existsSync() ? e.file : null;
  }

  Future<void> load() async {
    _dir = Directory('${(await getApplicationSupportDirectory()).path}/downloads');
    await _dir.create(recursive: true);
    try {
      final f = File('${_dir.path}/index.json');
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      for (final e in (j['songs'] as List? ?? const [])) {
        final t = Track.fromJson(e['track']);
        if (t == null) continue;
        // By name in today's folder: iOS moves the app's folder when it updates.
        final file = '${_dir.path}/${t.id}.m4a';
        if (!File(file).existsSync()) continue;
        final cover = '${_dir.path}/${t.id}.jpg';
        entries[t.id] = DownloadEntry(t, state: DownloadState.done, progress: 1, file: file, cover: File(cover).existsSync() ? cover : null, bytes: (e['bytes'] as int?) ?? 0);
      }
      final p = j['playlists'];
      if (p is Map) p.forEach((k, v) => offlinePlaylists['$k'] = '$v');
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final songs = entries.values.where((e) => e.state == DownloadState.done).map((e) => e.toJson()).toList();
      await File('${_dir.path}/index.json').writeAsString(jsonEncode({'songs': songs, 'playlists': offlinePlaylists}));
    } catch (_) {}
  }

  void download(Iterable<Track> tracks) {
    for (final t in tracks) {
      final e = entries[t.id];
      if (e != null && e.state != DownloadState.failed) continue;
      entries[t.id] = DownloadEntry(t);
    }
    notifyListeners();
    _pump();
  }

  Future<void> remove(String id) async {
    final e = entries.remove(id);
    notifyListeners();
    if (e == null) return;
    for (final f in [e.file, e.cover, '${_dir.path}/$id.lyrics.json']) {
      if (f == null) continue;
      try {
        await File(f).delete();
      } catch (_) {}
    }
    await _save();
  }

  Future<void> removeAll() async {
    for (final id in entries.keys.toList()) {
      await remove(id);
    }
    offlinePlaylists.clear();
    await _save();
    notifyListeners();
  }

  /// Keeps a playlist offline: downloads its songs now and the ones added later.
  void keepOffline(String playlistId, String title, List<Track> tracks) {
    offlinePlaylists[playlistId] = title;
    _save();
    download(tracks);
  }

  void stopKeeping(String playlistId) {
    offlinePlaylists.remove(playlistId);
    _save();
    notifyListeners();
  }

  /// Downloads songs added to offline playlists since last time.
  Future<void> syncPlaylists() async {
    for (final id in offlinePlaylists.keys.toList()) {
      try {
        final c = await YtMusic.instance.playlist(id);
        download(c.tracks.where((t) => !entries.containsKey(t.id)));
      } catch (_) {}
    }
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final next = entries.values.where((e) => e.state == DownloadState.queued).firstOrNull;
        if (next == null) break;
        await _fetch(next);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _fetch(DownloadEntry e) async {
    e.state = DownloadState.running;
    e.progress = 0;
    notifyListeners();
    final id = e.track.id;
    try {
      final src = await StreamResolver.instance.downloadSource(id);
      final path = '${_dir.path}/$id.m4a';
      final out = File(path).openWrite();
      try {
        if (src.hls) {
          await _hls(src, out, e);
        } else {
          await _ranged(src, out, e);
        }
      } finally {
        await out.close();
      }
      e.file = path;
      e.bytes = await File(path).length();
      e.cover = await _cover(e.track);
      await _lyrics(e.track);
      e.state = DownloadState.done;
      e.progress = 1;
      await _save();
    } catch (err) {
      e.state = DownloadState.failed;
      e.error = '$err';
    }
    notifyListeners();
  }

  /// A single file, in 9 MB ranges, as YouTube serves them at full speed.
  Future<void> _ranged(DownloadSource src, IOSink out, DownloadEntry e) async {
    const chunk = 9 * 1024 * 1024;
    var start = 0;
    var total = src.length;
    while (total == null || start < total) {
      final end = start + chunk - 1;
      final req = await _http.getUrl(src.uri);
      src.headers.forEach(req.headers.set);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 206 && resp.statusCode != 200) throw HttpException('download ${resp.statusCode}');
      final range = resp.headers.value(HttpHeaders.contentRangeHeader);
      if (total == null && range != null && range.contains('/')) total = int.tryParse(range.split('/').last);
      var got = 0;
      await for (final b in resp) {
        out.add(b);
        got += b.length;
        if (total != null && total > 0) {
          e.progress = (start + got) / total;
          notifyListeners();
        }
      }
      if (resp.statusCode == 200 || got == 0) break;
      start += got;
      if (total == null && got < chunk) break;
    }
  }

  /// An HLS playlist: its init section and segments, one after another.
  Future<void> _hls(DownloadSource src, IOSink out, DownloadEntry e) async {
    final playlist = await _text(src.uri, src.headers);
    final uris = <Uri>[];
    for (final l in const LineSplitter().convert(playlist)) {
      if (l.startsWith('#EXT-X-MAP:')) {
        final m = RegExp(r'URI="([^"]+)"').firstMatch(l);
        if (m != null) uris.insert(0, src.uri.resolve(m.group(1)!));
      } else if (l.isNotEmpty && !l.startsWith('#')) {
        uris.add(src.uri.resolve(l.trim()));
      }
    }
    if (uris.isEmpty) throw Exception('empty playlist');
    for (var i = 0; i < uris.length; i++) {
      final req = await _http.getUrl(uris[i]);
      src.headers.forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) throw HttpException('segment ${resp.statusCode}');
      await out.addStream(resp);
      e.progress = (i + 1) / uris.length;
      notifyListeners();
    }
  }

  Future<String> _text(Uri uri, Map<String, String> headers) async {
    final req = await _http.getUrl(uri);
    headers.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 20));
    return resp.transform(utf8.decoder).join();
  }

  Future<String?> _cover(Track t) async {
    final url = t.art(544) ?? t.thumb;
    if (url == null) return null;
    try {
      final req = await _http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      final path = '${_dir.path}/${t.id}.jpg';
      final f = File(path).openWrite();
      await f.addStream(resp);
      await f.close();
      return path;
    } catch (_) {
      return null;
    }
  }

  /// The best lyrics, kept with the song.
  Future<void> _lyrics(Track t) async {
    try {
      final l = await LyricsApi.instance.find(t);
      if (l.isEmpty) return;
      await File('${_dir.path}/${t.id}.lyrics.json').writeAsString(jsonEncode(lyricsToJson(l)));
    } catch (_) {}
  }

  /// The lyrics kept with a downloaded song.
  Future<Lyrics?> savedLyrics(String id) async {
    try {
      final f = File('${_dir.path}/$id.lyrics.json');
      if (!await f.exists()) return null;
      return lyricsFromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return null;
    }
  }
}

Map<String, dynamic> lyricsToJson(Lyrics l) => {
      'source': l.source,
      'word': l.wordSynced,
      'plain': l.plain,
      'language': l.language,
      'writers': l.songwriters,
      'credit': l.credit,
      'lines': [
        for (final x in l.lines)
          {
            's': x.start,
            'd': x.dur,
            't': x.text,
            if (x.agent != null) 'a': x.agent,
            if (x.instrumental) 'i': true,
            if (x.translation != null) 'tr': x.translation,
            if (x.romanization != null) 'ro': x.romanization,
            if (x.parts.isNotEmpty) 'p': [for (final p in x.parts) [p.start, p.dur, p.text, if (p.bg) 1]],
          },
      ],
    };

Lyrics lyricsFromJson(dynamic j) {
  final lines = <LyricLine>[];
  for (final x in (j['lines'] as List? ?? const [])) {
    lines.add(LyricLine(
      Duration(milliseconds: x['s'] as int),
      x['t'] as String,
      dur: x['d'] as int,
      agent: x['a'] as String?,
      instrumental: x['i'] == true,
      translation: x['tr'] as String?,
      romanization: x['ro'] as String?,
      parts: [for (final p in (x['p'] as List? ?? const [])) LyricPart(p[0] as int, p[1] as int, p[2] as String, bg: (p as List).length > 3)],
    ));
  }
  return Lyrics(
    lines: lines,
    plain: j['plain'] as String?,
    source: '${j['source'] ?? ''}',
    wordSynced: j['word'] == true,
    language: j['language'] as String?,
    songwriters: [for (final w in (j['writers'] as List? ?? const [])) '$w'],
    credit: j['credit'] as String?,
  );
}
