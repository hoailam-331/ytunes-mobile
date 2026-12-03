// Moving a Spotify playlist, or Liked Songs, to YouTube Music, as the desktop Ytunes'
// transfer does (src/transfer/mod.rs): read the songs, find each on YouTube Music, look
// again for the doubtful ones, let the listener review what's still doubtful, then make
// a private playlist or like the songs. Progress is saved as it goes, so leaving the app
// or losing the connection never repeats work. Playlists can also stay in sync: songs
// added on Spotify are added on YouTube Music each time the app opens.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api/account.dart';
import 'api/models.dart';
import 'api/ytmusic.dart';
import 'spotify.dart';

enum Stage { reading, matching, review, adding, done, failed }

class Match {
  Track? track;
  bool doubtful;
  bool skip;
  List<Track> options;

  Match(this.track, {this.doubtful = false, this.skip = false, this.options = const []});
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\s*[(\[].*?[)\]]'), '')
    .replaceAll(RegExp(r'\s+-\s+.*$'), '')
    .replaceAll(RegExp(r'\b(feat|ft|with)\b.*$'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// How sure a hit is: title, artist and length.
int _score(SpTrack s, Track t) {
  var score = 0;
  final a = _norm(s.name), b = _norm(t.title);
  if (a == b) {
    score += 3;
  } else if (a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a))) {
    score += 2;
  }
  final hit = t.artists.toLowerCase();
  if (s.artists.any((x) => x.isNotEmpty && hit.contains(x.toLowerCase()))) score += 2;
  if (s.seconds != null && t.seconds != null) {
    final d = (s.seconds! - t.seconds!).abs();
    if (d <= 3) {
      score += 2;
    } else if (d <= 8) {
      score += 1;
    } else if (d > 30) {
      score -= 1;
    }
  }
  return score;
}

/// The best hit and how sure, after a second, wider search when the first was doubtful.
Future<Match> matchTrack(SpTrack s) async {
  var hits = await YtMusic.instance.searchSongs('${s.name} ${s.artists.isEmpty ? '' : s.artists.first}');
  Track? best;
  var bestScore = -99;
  void rank(List<Track> list) {
    for (final h in list.take(6)) {
      final sc = _score(s, h);
      if (sc > bestScore) {
        best = h;
        bestScore = sc;
      }
    }
  }

  rank(hits);
  if (bestScore < 5) {
    final more = await YtMusic.instance.searchSongs('${s.name} ${s.artists.join(' ')}');
    rank(more);
    hits = [...hits, ...more.where((m) => !hits.any((h) => h.id == m.id))];
  }
  return Match(best, doubtful: bestScore < 5, options: hits.take(6).toList());
}

class TransferJob extends ChangeNotifier {
  TransferJob._();
  static final TransferJob instance = TransferJob._();

  String? sourceId;
  String name = '';
  List<SpTrack> tracks = [];
  List<Match> matches = [];
  Stage stage = Stage.done;
  int progress = 0;
  int total = 0;
  String? error;
  String? createdPlaylist;
  int added = 0;
  bool running = false;
  bool get active => sourceId != null && stage != Stage.done;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/transfer.json');

  Future<void> load() async {
    try {
      final j = jsonDecode(await (await _file()).readAsString());
      sourceId = j['source'] as String?;
      name = '${j['name'] ?? ''}';
      tracks = [for (final t in (j['tracks'] as List? ?? const [])) SpTrack.fromJson(t)];
      final ms = j['matches'] as List? ?? const [];
      matches = [
        for (final m in ms)
          Match(m['t'] == null ? null : Track.fromJson(m['t']), doubtful: m['d'] == true, skip: m['s'] == true),
      ];
      stage = Stage.values.firstWhere((s) => s.name == j['stage'], orElse: () => Stage.done);
      createdPlaylist = j['created'] as String?;
      added = (j['added'] as int?) ?? 0;
      if (stage == Stage.reading) stage = Stage.failed;
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await (await _file()).writeAsString(jsonEncode({
        'source': sourceId,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'matches': [
          for (final m in matches) {if (m.track != null) 't': m.track!.toJson(), if (m.doubtful) 'd': true, if (m.skip) 's': true},
        ],
        'stage': stage.name,
        'created': createdPlaylist,
        'added': added,
      }));
    } catch (_) {}
  }

  void clear() {
    sourceId = null;
    tracks = [];
    matches = [];
    stage = Stage.done;
    createdPlaylist = null;
    added = 0;
    error = null;
    _save();
    notifyListeners();
  }

  /// Reads [entry] (or a public playlist link's id) and finds every song.
  Future<void> start(SpotifyClient client, String id, String title) async {
    if (running) return;
    running = true;
    sourceId = id;
    name = title;
    tracks = [];
    matches = [];
    createdPlaylist = null;
    added = 0;
    error = null;
    stage = Stage.reading;
    progress = 0;
    total = 0;
    notifyListeners();
    try {
      void p(int d, int t) {
        progress = d;
        total = t;
        notifyListeners();
      }

      final list = id == 'liked' ? await client.liked(progress: p) : await client.playlist(id, progress: p);
      name = id == 'liked' ? title : list.name;
      tracks = list.tracks.where((t) => !t.local).toList();
      stage = Stage.matching;
      await _save();
      running = false;
      await resume();
    } catch (e) {
      error = '$e';
      stage = Stage.failed;
      running = false;
      notifyListeners();
    }
  }

  /// Carries on where it stopped: finding songs, or adding them.
  Future<void> resume() async {
    if (running || sourceId == null) return;
    running = true;
    error = null;
    try {
      if (stage == Stage.matching || stage == Stage.failed && matches.length < tracks.length) {
        stage = Stage.matching;
        total = tracks.length;
        // Four at a time; saved every ten.
        var next = matches.length;
        final results = List<Match?>.filled(tracks.length, null);
        for (var i = 0; i < matches.length; i++) {
          results[i] = matches[i];
        }
        Future<void> worker() async {
          while (true) {
            final i = next++;
            if (i >= tracks.length) return;
            Match m;
            try {
              m = await matchTrack(tracks[i]);
            } catch (_) {
              m = Match(null, doubtful: true);
            }
            results[i] = m;
            final done = results.takeWhile((r) => r != null).length;
            if (done > matches.length) {
              matches = results.take(done).cast<Match>().toList();
              progress = done;
              if (done % 10 == 0) _save();
              notifyListeners();
            }
          }
        }

        await Future.wait(List.generate(4, (_) => worker()));
        matches = results.cast<Match>().toList();
        stage = matches.any((m) => m.doubtful) ? Stage.review : Stage.adding;
        await _save();
        notifyListeners();
      }
    } catch (e) {
      error = '$e';
      stage = Stage.failed;
    }
    running = false;
    notifyListeners();
  }

  void reviewed() {
    stage = Stage.adding;
    _save();
    notifyListeners();
  }

  void changed() {
    _save();
    notifyListeners();
  }

  List<Track> get chosen => [for (final m in matches) if (!m.skip && m.track != null) m.track!];

  /// Makes the playlist (or likes the songs for Liked Songs).
  Future<String?> finish({required bool likeThem}) async {
    if (running) return null;
    running = true;
    error = null;
    stage = Stage.adding;
    notifyListeners();
    final ids = chosen.map((t) => t.id).toList();
    try {
      if (likeThem) {
        total = ids.length;
        for (var i = added; i < ids.length; i++) {
          if (!Account.instance.liked.contains(ids[i])) await YtMusic.instance.like(ids[i], true);
          added = i + 1;
          progress = added;
          if (added % 10 == 0) _save();
          notifyListeners();
        }
      } else {
        createdPlaylist ??= await YtMusic.instance.createPlaylist(name);
        await _save();
        total = ids.length;
        for (var i = added; i < ids.length; i += 100) {
          final part = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
          await YtMusic.instance.addToPlaylist(createdPlaylist!, part);
          added = i + part.length;
          progress = added;
          await _save();
          notifyListeners();
        }
      }
      stage = Stage.done;
      await _save();
    } catch (e) {
      error = '$e';
    }
    running = false;
    notifyListeners();
    return createdPlaylist;
  }
}

/// Spotify playlists kept in step with YouTube Music ones.
class SpotifySync {
  SpotifySync._();
  static final SpotifySync instance = SpotifySync._();

  /// Spotify id → (YouTube Music playlist id or 'liked', title, the songs already moved).
  final Map<String, ({String target, String title, Set<String> keys})> links = {};
  String? spDc;
  String spotifyUser = '';

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/spotify.json');

  Future<void> load() async {
    try {
      final j = jsonDecode(await (await _file()).readAsString());
      spDc = j['spDc'] as String?;
      spotifyUser = '${j['user'] ?? ''}';
      (j['sync'] as Map? ?? const {}).forEach((k, v) {
        links['$k'] = (target: '${v['target']}', title: '${v['title']}', keys: {for (final x in (v['keys'] as List? ?? const [])) '$x'});
      });
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      await (await _file()).writeAsString(jsonEncode({
        'spDc': spDc,
        'user': spotifyUser,
        'sync': {
          for (final e in links.entries) e.key: {'target': e.value.target, 'title': e.value.title, 'keys': e.value.keys.toList()},
        },
      }));
    } catch (_) {}
  }

  void keep(String spotifyId, String target, String title, Iterable<SpTrack> moved) {
    links[spotifyId] = (target: target, title: title, keys: moved.map((t) => t.key).toSet());
    save();
  }

  void stop(String spotifyId) {
    links.remove(spotifyId);
    save();
  }

  bool _running = false;

  /// Moves songs added on Spotify since last time. Run when the app opens.
  Future<int> run() async {
    if (_running || links.isEmpty || !Account.instance.signedIn) return 0;
    _running = true;
    var moved = 0;
    SpotifyClient? client;
    try {
      client = await SpotifyClient.connect(spDc: spDc);
      for (final e in links.entries.toList()) {
        final list = e.key == 'liked' ? await client.liked() : await client.playlist(e.key);
        final fresh = list.tracks.where((t) => !t.local && !e.value.keys.contains(t.key)).toList();
        final ids = <String>[];
        for (final t in fresh) {
          try {
            final m = await matchTrack(t);
            if (m.track != null && !m.doubtful) ids.add(m.track!.id);
          } catch (_) {}
        }
        if (ids.isNotEmpty) {
          if (e.value.target == 'liked') {
            for (final id in ids) {
              if (!Account.instance.liked.contains(id)) await YtMusic.instance.like(id, true);
            }
          } else {
            await YtMusic.instance.addToPlaylist(e.value.target, ids);
          }
          moved += ids.length;
        }
        e.value.keys.addAll(fresh.map((t) => t.key));
      }
      await save();
    } catch (_) {
    } finally {
      client?.close();
      _running = false;
    }
    return moved;
  }
}
