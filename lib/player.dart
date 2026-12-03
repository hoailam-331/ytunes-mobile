// The queue and playback: one song at a time through just_audio, with the lock screen
// and notification controls from just_audio_background.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'api/account.dart';
import 'api/extra.dart';
import 'api/lyrics.dart';
import 'api/models.dart';
import 'api/stream.dart';
import 'api/ytmusic.dart';
import 'cast.dart';
import 'downloads.dart';
import 'native_audio.dart';
import 'palette.dart';
import 'services.dart';
import 'api/apple_motion.dart';
import 'settings.dart';
import 'store.dart';
import 'theme.dart';

class PlayerController extends ChangeNotifier {
  PlayerController._() {
    _sub = player.playerStateStream.listen((s) {
      if (cast != null) return;
      if (s.processingState == ProcessingState.completed) _completed();
      _wake(s.playing);
      if (!s.playing) _saveResume();
      notifyListeners();
    });
    _tick = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (isPlaying) _onPosition(position);
    });
    Settings.instance.addListener(applySettings);
  }

  late final Timer _tick;

  /// A song ended: stop for the sleep timer, play it again, or go on.
  void _completed() {
    if (sleepAfterSong) {
      sleepAfterSong = false;
      pause();
      seek(Duration.zero);
    } else if (repeatOne) {
      seek(Duration.zero);
      play();
    } else {
      next();
    }
  }

  /// Repeat the song playing.
  bool repeatOne = false;

  void toggleRepeat() {
    repeatOne = !repeatOne;
    notifyListeners();
  }

  // ---------------------------------------------------------------- where it plays

  /// The Cast device it plays on, if any; otherwise this phone.
  CastSession? cast;

  /// Ytunes' own iPhone player (EQ, visualizer, crossfade), unless Settings asks for
  /// the classic one. Null elsewhere.
  NativeAudio? native;

  void useNative() {
    final n = NativeAudio();
    native = n;
    n.onChanged = () {
      if (cast != null) return;
      _wake(n.playing);
      if (!n.playing) _saveResume();
      notifyListeners();
    };
    n.onCompleted = () {
      if (cast == null) _completed();
    };
    n.onAdvanced = _advanced;
    n.onError = (e) {
      error = e;
      loading = false;
      notifyListeners();
    };
    n.onCommand = (name, v) {
      switch (name) {
        case 'play':
          if (_restored) {
            toggle();
          } else {
            play();
          }
        case 'pause':
          pause();
        case 'toggle':
          toggle();
        case 'next':
          next();
        case 'previous':
          previous();
        case 'seek':
          if (v != null) seek(Duration(milliseconds: (v * 1000).round()));
      }
    };
  }

  Duration get position => cast?.position ?? native?.position ?? player.position;
  Duration? get duration {
    final c = cast;
    if (c == null) return native != null ? (native!.duration ?? (current?.seconds == null ? null : Duration(seconds: current!.seconds!))) : player.duration;
    final d = c.duration;
    return d == null ? (current?.seconds == null ? null : Duration(seconds: current!.seconds!)) : Duration(milliseconds: (d * 1000).round());
  }

  bool get isPlaying => cast?.playing ?? native?.playing ?? player.playing;

  Future<void> seek(Duration d) async {
    final c = cast;
    if (c != null) {
      c.seek(d);
      notifyListeners();
    } else if (native != null) {
      await native!.seek(d);
      notifyListeners();
    } else {
      await player.seek(d);
    }
  }

  Future<void> pause() async {
    final c = cast;
    if (c != null) {
      c.pause();
      notifyListeners();
    } else if (native != null) {
      await native!.pause();
      notifyListeners();
    } else {
      await player.pause();
    }
  }

  Future<void> play() async {
    final c = cast;
    if (c != null) {
      c.play();
      notifyListeners();
    } else if (native != null) {
      await native!.play();
      notifyListeners();
    } else {
      await player.play();
    }
  }

  /// The position, [period] apart, wherever it plays.
  Stream<Duration> positions(Duration period) => Stream.periodic(period, (_) => position);

  /// The position for the lyrics, in ms: the player's reported time runs in small
  /// steps that can jitter back and forth by tens of ms (and a few hundred while it
  /// buffers), so this runs on its own steady clock, never stepping back, and eases
  /// toward the player's time; a real jump (a seek, a stall) snaps to it.
  int lyricMs() {
    final raw = position.inMilliseconds;
    final now = DateTime.now();
    if (!isPlaying) {
      _smooth = raw;
      _smoothAt = now;
      return raw;
    }
    final rate = native?.rate ?? player.speed;
    final predicted = _smooth + (now.difference(_smoothAt).inMicroseconds / 1000 * rate).round();
    final err = raw - predicted;
    int v;
    if (err.abs() > 350) {
      v = raw;
    } else {
      v = predicted + (err * 0.12).round();
      if (v < _smooth) v = _smooth;
    }
    _smooth = v;
    _smoothAt = now;
    return v;
  }

  int _smooth = 0;
  DateTime _smoothAt = DateTime.now();

  /// Plays on [d] from where the phone was.
  Future<void> startCast(CastDevice d) async {
    await stopCast(resumeHere: false);
    final s = CastSession(d);
    await s.connect();
    s.onStatus = notifyListeners;
    s.onFinished = _completed;
    s.onClosed = () {
      if (cast != s) return;
      final at = s.position;
      cast = null;
      _castEnded(at);
    };
    final at = _restored ? _resumeAt : position;
    if (player.playing) await player.pause();
    if (native?.playing ?? false) await native!.pause();
    cast = s;
    notifyListeners();
    if (current != null) await _playAt(index, startAt: at);
  }

  Future<void> stopCast({bool resumeHere = true}) async {
    final s = cast;
    if (s == null) return;
    final at = s.position;
    cast = null;
    await s.close();
    if (resumeHere) _castEnded(at);
  }

  void _castEnded(Duration at) {
    notifyListeners();
    if (current != null) _playAt(index, startAt: at, autoplay: false);
  }

  // ---------------------------------------------------------------- per-tick rules

  /// The volume the listener chose; fades scale it.
  double userVolume = 1.0;
  double _fade = 1.0;

  void setUserVolume(double v) {
    userVolume = v.clamp(0.0, 1.0).toDouble();
    final c = cast;
    if (c != null) {
      c.setVolume(userVolume);
      notifyListeners();
      return;
    }
    if (native != null) {
      native!.setVolume(userVolume);
    } else {
      player.setVolume(userVolume * _fade);
    }
    notifyListeners();
  }

  /// A-B repeat: loops between the two points once both are set.
  Duration? loopA;
  Duration? loopB;

  void setLoopA() {
    loopA = position;
    if (loopB != null && loopB! <= loopA!) loopB = null;
    notifyListeners();
  }

  void setLoopB() {
    final b = position;
    if (loopA == null || b <= loopA!) return;
    loopB = b;
    notifyListeners();
  }

  void clearLoop() {
    loopA = null;
    loopB = null;
    notifyListeners();
  }

  /// SponsorBlock segments (ms) of the song playing that aren't music.
  List<(int, int)> _skips = const [];
  int skipped = 0;

  DateTime _startedAt = DateTime.now();
  bool _scrobbled = false;

  void _onPosition(Duration pos) {
    final ms = pos.inMilliseconds;
    // iPhone crossfade: ready the next song a little before it's needed.
    final fadeSecs = Settings.instance.crossfade;
    if (native != null && fadeSecs > 0 && cast == null) {
      final total = duration?.inMilliseconds ?? 0;
      if (total > 0 && total - ms < (fadeSecs + 15) * 1000) _prepareNext();
    }
    if (isPlaying && DateTime.now().difference(_savedAt) > const Duration(seconds: 10)) _saveResume();
    // ListenBrainz: a listen once half the song, or four minutes, has played.
    final t = current;
    if (!_scrobbled && t != null && isPlaying) {
      final total = duration?.inMilliseconds ?? (t.seconds ?? 0) * 1000;
      if (total > 30000 && (ms >= total ~/ 2 || ms >= 240000)) {
        _scrobbled = true;
        ListenBrainz.listened(t, _startedAt);
      }
    }
    // A-B repeat.
    if (loopA != null && loopB != null && pos >= loopB!) {
      seek(loopA!);
      return;
    }
    // SponsorBlock: jump over parts that aren't music.
    if (Settings.instance.sponsorBlock) {
      for (final (a, b) in _skips) {
        if (ms >= a && ms < b - 500) {
          seek(Duration(milliseconds: b));
          skipped++;
          notifyListeners();
          return;
        }
      }
    }
    // Fades in at the start of a song and out at its end.
    final fadeMs = Settings.instance.crossfade * 1000;
    var f = 1.0;
    if (fadeMs > 0 && isPlaying) {
      final total = duration?.inMilliseconds ?? 0;
      if (ms < fadeMs) f = ms / fadeMs;
      if (total > fadeMs * 2 && total - ms < fadeMs) f = (total - ms) / fadeMs;
      f = f.clamp(0.0, 1.0).toDouble();
    }
    if (cast == null && native == null && ((f - _fade).abs() > 0.01 || (f == 1.0 && _fade != 1.0))) {
      _fade = f;
      player.setVolume(userVolume * _fade);
    }
  }

  Future<void> _fetchSkips(String id, int load) async {
    _skips = const [];
    if (!Settings.instance.sponsorBlock) return;
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await c.getUrl(Uri.https('sponsor.ajay.app', '/api/skipSegments', {'videoID': id, 'categories': '["music_offtopic"]'}));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await resp.transform(utf8.decoder).join();
      c.close();
      if (resp.statusCode != 200 || load != _load) return;
      final out = <(int, int)>[];
      for (final seg in jsonDecode(body) as List) {
        final s = seg['segment'];
        if (s is List && s.length == 2) out.add((((s[0] as num) * 1000).round(), ((s[1] as num) * 1000).round()));
      }
      _skips = out;
    } catch (_) {}
  }

  // ---------------------------------------------------------------- song / video

  /// Whether the song playing is a music video, and its other version, once known.
  bool currentIsVideo = false;
  Track? counterpart;
  String? _counterpartFor;

  Future<void> _findCounterpart(Track t, int load) async {
    counterpart = null;
    currentIsVideo = false;
    _counterpartFor = t.id;
    try {
      final r = await YtMusic.instance.counterpart(t.id);
      if (load != _load) return;
      currentIsVideo = r.isVideo;
      counterpart = r.other;
      notifyListeners();
      // Video mode: a song with a music video plays the video.
      if (Settings.instance.videoMode && !currentIsVideo && counterpart != null && !t.episode) {
        await switchVersion();
        return;
      }
    } catch (_) {}
    if (load == _load) _findMotion(t, load);
  }

  /// Apple Music's animated cover of the song playing, once found (and on the lock
  /// screen, with Ytunes' own iPhone player).
  MotionCover? motion;

  Future<void> _findMotion(Track t, int load) async {
    motion = null;
    native?.animatedArtwork(title: t.title);
    if (!Settings.instance.animatedCovers || t.episode) return;
    final song = currentIsVideo ? (counterpart ?? t) : t;
    final m = await AppleMotion.instance.forTrack(song);
    if (load != _load || m == null) return;
    motion = m;
    notifyListeners();
    final n = native;
    final art = song.art(544) ?? t.art(544);
    if (n != null && m.file != null && art != null) {
      final preview = await AppleMotion.instance.preview(m.id, art);
      if (load != _load || preview == null) return;
      n.animatedArtwork(title: t.title, id: m.id, video: m.file, preview: preview);
    }
  }

  /// Switches between the song and its music video, at the same point.
  Future<void> switchVersion() async {
    final other = counterpart;
    final t = current;
    if (other == null || t == null || _counterpartFor != t.id) return;
    final at = position;
    final total = duration ?? Duration(seconds: t.seconds ?? 0);
    final swapped = Track(
      id: other.id,
      title: other.title.isEmpty ? t.title : other.title,
      artists: other.artists.isEmpty ? t.artists : other.artists,
      album: t.album,
      seconds: other.seconds ?? t.seconds,
      thumb: currentIsVideo ? (t.thumb ?? other.thumb) : (other.thumb ?? t.thumb),
      artistId: t.artistId ?? other.artistId,
      albumId: t.albumId,
      explicit: t.explicit,
    );
    queue[index] = swapped;
    await _playAt(index);
    // Same point in the other version, by proportion (videos often have an intro).
    final newTotal = duration;
    if (newTotal != null && total.inMilliseconds > 0) {
      await seek(Duration(milliseconds: (at.inMilliseconds / total.inMilliseconds * newTotal.inMilliseconds).round()));
    }
  }

  // ---------------------------------------------------------------- smart shuffle

  /// Songs Smart Shuffle added, marked in Playing Next.
  final Set<String> suggested = {};

  /// Shuffles what's next and slips in a song like them after every three.
  Future<void> smartShuffle() async {
    shuffleUpNext();
    final seed = current;
    if (seed == null) return;
    try {
      final have = queue.map((t) => t.id).toSet();
      final more = _allowed(await YtMusic.instance.radio(seed.id)).where((t) => !have.contains(t.id)).toList()..shuffle();
      var at = index + 4;
      for (final t in more) {
        if (at > queue.length) break;
        queue.insert(at, t);
        suggested.add(t.id);
        at += 4;
      }
      notifyListeners();
    } catch (_) {}
  }

  bool _awake = false;

  void _wake(bool playing) {
    final want = playing && Settings.instance.keepScreenOn;
    if (want == _awake) return;
    _awake = want;
    try {
      want ? WakelockPlus.enable() : WakelockPlus.disable();
    } catch (_) {}
  }

  /// Applies speed, transpose and skip silence from Settings.
  Future<void> applySettings() async {
    final s = Settings.instance;
    autoplay = s.autoplay;
    final semis = s.semitones / 12.0;
    final shift = semis == 0 ? 1.0 : _pow2(semis);
    final n = native;
    if (n != null) {
      // AVPlayer changes speed with or without the pitch; transposing alone needs the record mode.
      try {
        await n.setRate(s.vinyl ? s.speed * shift : s.speed, varispeed: s.vinyl);
        await n.setCrossfade(s.crossfade.toDouble());
      } catch (_) {}
      await applyEq();
      _wake(isPlaying);
      notifyListeners();
      return;
    }
    try {
      await player.setSpeed(s.speed);
    } catch (_) {}
    try {
      await player.setPitch(s.vinyl ? s.speed * shift : shift);
    } catch (_) {}
    try {
      await player.setSkipSilenceEnabled(s.skipSilence);
    } catch (_) {}
    await applyEq();
    _wake(isPlaying);
    notifyListeners();
  }

  static double _pow2(double x) {
    // 2^x for small x, without dart:math in the hot path.
    var r = 1.0, term = 1.0;
    const ln2 = 0.6931471805599453;
    for (var n = 1; n < 12; n++) {
      term *= x * ln2 / n;
      r += term;
    }
    return r;
  }

  // ---------------------------------------------------------------- sleep timer

  /// When the sleep timer stops the music, if it's set.
  DateTime? sleepAt;

  /// Stop at the end of the song playing.
  bool sleepAfterSong = false;
  Timer? _sleep;

  void setSleepTimer(Duration? after) {
    _sleep?.cancel();
    sleepAfterSong = false;
    sleepAt = null;
    if (after != null) {
      sleepAt = DateTime.now().add(after);
      _sleep = Timer(after, () {
        sleepAt = null;
        pause();
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void setSleepAfterSong() {
    _sleep?.cancel();
    sleepAt = null;
    sleepAfterSong = true;
    notifyListeners();
  }

  List<Track> _allowed(List<Track> tracks) => Settings.instance.hideExplicit ? tracks.where((t) => !t.explicit).toList() : tracks;
  static final PlayerController instance = PlayerController._();

  /// Android's equalizer and loudness boost, in the player's audio pipeline.
  final AndroidEqualizer equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer loudness = AndroidLoudnessEnhancer();
  late final AudioPlayer player = AudioPlayer(
    audioPipeline: AudioPipeline(androidAudioEffects: Platform.isAndroid ? [equalizer, loudness] : const []),
  );

  /// The equalizer's bands (Android), once the player has made them.
  AndroidEqualizerParameters? eqParams;

  Future<void> applyEq() async {
    final n = native;
    if (n != null) {
      final s = Settings.instance;
      try {
        await n.setEq(enabled: s.eqOn, gains: [for (var i = 0; i < 10; i++) i < s.iosEqGains.length ? s.iosEqGains[i] : 0.0], loudness: s.loudness);
      } catch (_) {}
      return;
    }
    if (!Platform.isAndroid) return;
    final s = Settings.instance;
    try {
      await equalizer.setEnabled(s.eqOn);
      await loudness.setEnabled(s.eqOn && s.loudness > 0);
      await loudness.setTargetGain(s.loudness);
      eqParams ??= await equalizer.parameters.timeout(const Duration(seconds: 4));
      final p = eqParams!;
      for (var i = 0; i < p.bands.length; i++) {
        final g = i < s.eqGains.length ? s.eqGains[i] : 0.0;
        await p.bands[i].setGain(g.clamp(p.minDecibels, p.maxDecibels).toDouble());
      }
      notifyListeners();
    } catch (_) {}
  }
  late final StreamSubscription<PlayerState> _sub;

  final List<Track> queue = [];
  int index = -1;
  bool loading = false;
  String? error;
  Lyrics lyrics = const Lyrics();
  bool lyricsLoading = false;

  /// Every source's lyrics for the song playing; [lyrics] is one of them.
  List<Lyrics> lyricSources = const [];

  /// Machine translations and romanizations of [lyrics]' lines (or plain lines).
  List<String?> lyricTranslations = const [];
  List<String?> lyricRomanizations = const [];

  /// This song's lyric timing offset, in ms.
  int get lyricsOffset => current == null ? 0 : (Settings.instance.lyricOffsets[current!.id] ?? 0);

  void nudgeLyrics(int ms) {
    final t = current;
    if (t == null) return;
    Settings.instance.update((s) {
      final v = (s.lyricOffsets[t.id] ?? 0) + ms;
      if (v == 0 || ms == 0) {
        s.lyricOffsets.remove(t.id);
      } else {
        s.lyricOffsets[t.id] = v;
      }
    });
    notifyListeners();
  }

  /// Shows [l]'s lyrics and keeps that choice for this song.
  void chooseLyrics(Lyrics l) {
    final t = current;
    if (t == null) return;
    Settings.instance.update((s) => s.lyricPins[t.id] = '${l.source}/${l.kindLabel}');
    _showLyrics(l, _load);
  }

  void _showLyrics(Lyrics l, int load) {
    lyrics = l;
    lyricTranslations = const [];
    lyricRomanizations = const [];
    notifyListeners();
    _lyricExtras(l, load);
  }

  /// Translations and romanizations of the lines, when Settings asks for them.
  Future<void> _lyricExtras(Lyrics l, int load) async {
    final s = Settings.instance;
    final t = current;
    if (t == null || l.isEmpty || (!s.translateLyrics && !s.romanizeLyrics)) return;
    final lines = l.synced ? l.lines.map((x) => x.text).toList() : (l.plain ?? '').split('\n');
    final key = '${t.id}/${l.source}/${l.kindLabel}';
    final idx = <int>[];
    final texts = <String>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim().isNotEmpty) {
        idx.add(i);
        texts.add(lines[i]);
      }
    }
    final (tr, ro) = await LyricsTranslator.instance.extras(key, texts, l.language, s.translateTo, translate: s.translateLyrics, romanize: s.romanizeLyrics);
    if (load != _load || !identical(lyrics, l)) return;
    final outT = List<String?>.filled(lines.length, null);
    final outR = List<String?>.filled(lines.length, null);
    for (var k = 0; k < idx.length; k++) {
      outT[idx[k]] = tr[k];
      outR[idx[k]] = ro[k];
    }
    lyricTranslations = outT;
    lyricRomanizations = outR;
    notifyListeners();
  }

  /// Settings for lyrics changed: ask again.
  void refreshLyricExtras() {
    if (!lyrics.isEmpty) _showLyrics(lyrics, _load);
  }

  /// Keep playing songs like the last one when the queue runs out.
  bool autoplay = true;

  int _load = 0;

  Track? get current => index >= 0 && index < queue.length ? queue[index] : null;
  bool get hasNext => index + 1 < queue.length || autoplay;
  bool get hasPrevious => index > 0;

  /// Play [tracks] from [start], replacing the queue.
  Future<void> playAll(List<Track> all, [int start = 0]) async {
    if (all.isEmpty) return;
    var tracks = all;
    if (Settings.instance.hideExplicit) {
      final first = all[start.clamp(0, all.length - 1).toInt()];
      tracks = _allowed(all);
      if (tracks.isEmpty) tracks = [first];
      start = tracks.indexOf(first);
      if (start < 0) start = 0;
    }
    queue
      ..clear()
      ..addAll(tracks);
    await _playAt(start < 0 ? 0 : (start >= tracks.length ? tracks.length - 1 : start));
  }

  /// Play one song, then songs like it.
  Future<void> playOne(Track t) => playAll([t]);

  void addNext(Track t) {
    queue.insert(index < 0 ? 0 : index + 1, t);
    notifyListeners();
  }

  void addToQueue(Track t) {
    queue.add(t);
    notifyListeners();
  }

  Future<void> jumpTo(int i) => _playAt(i);

  Future<void> next() async {
    if (index + 1 < queue.length) {
      await _playAt(index + 1);
      return;
    }
    final last = current;
    if (!autoplay || last == null) {
      await pause();
      await seek(Duration.zero);
      return;
    }
    try {
      final more = await YtMusic.instance.radio(last.id);
      final known = queue.map((t) => t.id).toSet();
      queue.addAll(_allowed(more).where((t) => !known.contains(t.id)));
    } catch (_) {}
    if (index + 1 < queue.length) await _playAt(index + 1);
  }

  Future<void> previous() async {
    if (position > const Duration(seconds: 3) || index <= 0) {
      await seek(Duration.zero);
    } else {
      await _playAt(index - 1);
    }
  }

  // ---------------------------------------------------------------- resume

  /// Where the last session stopped: its queue, song and point, shown (paused) at launch.
  Duration _resumeAt = Duration.zero;
  bool _restored = false;
  DateTime _savedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<File> _resumeFile() async => File('${(await getApplicationSupportDirectory()).path}/resume.json');

  Future<void> restore() async {
    try {
      final f = await _resumeFile();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      final q = [for (final t in (j['queue'] as List? ?? const [])) Track.fromJson(t)].whereType<Track>().toList();
      final i = j['index'] is int ? j['index'] as int : -1;
      if (q.isEmpty || i < 0 || i >= q.length) return;
      queue
        ..clear()
        ..addAll(q);
      index = i;
      _resumeAt = Duration(milliseconds: j['position'] is int ? j['position'] as int : 0);
      _restored = true;
      final t = queue[i];
      Look.instance.coverChanged(t.art(226) ?? t.thumb);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveResume() async {
    final t = current;
    if (t == null) return;
    _noteLong();
    _savedAt = DateTime.now();
    try {
      // The songs around this one, up to 200.
      final from = (index - 50).clamp(0, queue.length).toInt();
      final to = (index + 150).clamp(0, queue.length).toInt();
      await (await _resumeFile()).writeAsString(jsonEncode({
        'queue': [for (final x in queue.sublist(from, to)) x.toJson()],
        'index': index - from,
        'position': _restored ? _resumeAt.inMilliseconds : position.inMilliseconds,
      }));
    } catch (_) {}
  }

  /// Long tracks (podcast episodes, long mixes) pick up where they were left.
  final Map<String, int> _longAt = {};
  bool _longLoaded = false;

  Future<File> _longFile() async => File('${(await getApplicationSupportDirectory()).path}/positions.json');

  Future<void> _loadLong() async {
    if (_longLoaded) return;
    _longLoaded = true;
    try {
      final j = jsonDecode(await (await _longFile()).readAsString()) as Map;
      j.forEach((k, v) => v is int ? _longAt['$k'] = v : null);
    } catch (_) {}
  }

  bool _isLong(Track t) => t.episode || (t.seconds ?? 0) >= 600 || (duration?.inSeconds ?? 0) >= 600;

  void _noteLong() {
    final t = current;
    if (t == null || !_isLong(t)) return;
    final pos = position.inMilliseconds;
    final total = duration?.inMilliseconds ?? (t.seconds ?? 0) * 1000;
    if (total > 0 && total - pos < 30000) {
      _longAt.remove(t.id);
    } else if (pos > 30000) {
      _longAt[t.id] = pos;
    }
    // The newest 200.
    while (_longAt.length > 200) {
      _longAt.remove(_longAt.keys.first);
    }
    _longFile().then((f) => f.writeAsString(jsonEncode(_longAt))).catchError((_) => File(''));
  }

  /// The position shown for a restored song that hasn't been loaded yet.
  Duration? get restoredPosition => _restored ? _resumeAt : null;

  Future<void> toggle() async {
    if (_restored) {
      _restored = false;
      await _playAt(index, startAt: _resumeAt);
      return;
    }
    if (isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// Shuffles the songs after the one playing.
  void shuffleUpNext() {
    if (index + 1 >= queue.length) return;
    final rest = queue.sublist(index + 1)..shuffle();
    queue
      ..removeRange(index + 1, queue.length)
      ..addAll(rest);
    notifyListeners();
  }

  /// Moves a song in the queue, as dragging it in Playing Next does.
  void move(int from, int to) {
    if (from == to || from < 0 || from >= queue.length || to < 0 || to > queue.length) return;
    final t = queue.removeAt(from);
    final dest = to > from ? to - 1 : to;
    queue.insert(dest, t);
    if (index == from) {
      index = dest;
    } else {
      if (from < index && dest >= index) index--;
      if (from > index && dest <= index) index++;
    }
    notifyListeners();
  }

  /// Starts a station: the song, then songs like it.
  Future<void> station(Track t) async {
    await playAll([t]);
    try {
      final more = await YtMusic.instance.radio(t.id);
      queue.addAll(_allowed(more).where((m) => m.id != t.id));
      notifyListeners();
    } catch (_) {}
  }

  void setAutoplay(bool on) => Settings.instance.update((s) => s.autoplay = on);

  Track? removeAt(int i) {
    if (i == index || i < 0 || i >= queue.length) return null;
    final t = queue.removeAt(i);
    if (i < index) index--;
    notifyListeners();
    return t;
  }

  /// Puts a removed song back where it was (Undo).
  void insertAt(int i, Track t) {
    final at = i.clamp(0, queue.length).toInt();
    queue.insert(at, t);
    if (at <= index) index++;
    notifyListeners();
  }

  /// What every new song starts: history, colours, lyrics, skips, its other version.
  void _began(Track t, int load) {
    Store.instance.played(t);
    // The heart as YouTube Music has it, for songs outside Liked Songs too.
    if (Account.instance.signedIn) {
      likedOnYouTube(t.id).then((v) {
        if (v != null && v != Account.instance.liked.contains(t.id)) Account.instance.markLiked(t.id, v);
      }).catchError((_) {});
    }
    Look.instance.coverChanged(t.art(226) ?? t.thumb);
    CoverPalette.of(t.art(226) ?? t.thumb);
    _startedAt = DateTime.now();
    _scrobbled = false;
    ListenBrainz.playingNow(t);
    if (Settings.instance.history) YtMusic.instance.reportPlay(t.id);
    _fetchLyrics(t, load);
    _fetchSkips(t.id, load);
    _findCounterpart(t, load);
    loopA = null;
    loopB = null;
  }

  /// The song readied in the iPhone player's other half, for the crossfade.
  String? _preparedId;
  bool _preparing = false;

  /// Readies the next song in the iPhone player so it can fade in over this one's end.
  Future<void> _prepareNext() async {
    final n = native;
    if (n == null || _preparing || index + 1 >= queue.length || cast != null) return;
    final t = queue[index + 1];
    if (_preparedId == t.id) return;
    _preparing = true;
    try {
      final (url, headers) = await _nativeSource(t);
      await n.prepareNext(url, headers, title: t.title, artist: t.artists, album: t.album, art: Downloads.instance.of(t.id)?.cover ?? t.art(544));
      _preparedId = t.id;
    } catch (_) {
    } finally {
      _preparing = false;
    }
  }

  /// The iPhone player faded into the readied song.
  void _advanced() {
    final id = _preparedId;
    _preparedId = null;
    var i = index + 1;
    if (id != null && (i >= queue.length || queue[i].id != id)) {
      final found = queue.indexWhere((t) => t.id == id, index + 1);
      if (found >= 0) i = found;
    }
    if (i >= queue.length) return;
    index = i;
    final load = ++_load;
    lyrics = const Lyrics();
    lyricSources = const [];
    lyricTranslations = const [];
    lyricRomanizations = const [];
    error = null;
    _began(queue[i], load);
    _saveResume();
    notifyListeners();
  }

  /// Where the iPhone player gets [t]: the downloaded file, else YouTube's AAC file (the
  /// equalizer can reach it), else the HLS playlist.
  Future<(String, Map<String, String>)> _nativeSource(Track t) async {
    final local = Downloads.instance.fileFor(t.id);
    if (local != null) return (local, const <String, String>{});
    final src = await StreamResolver.instance.downloadSource(t.id);
    return (src.uri.toString(), src.headers);
  }

  Future<void> _playAt(int i, {Duration? startAt, bool autoplay = true}) async {
    if (i < 0 || i >= queue.length) return;
    if (current != null && isPlaying) _noteLong();
    await _loadLong();
    if (startAt == null && i < queue.length) {
      final saved = _longAt[queue[i].id];
      if (saved != null) startAt = Duration(milliseconds: saved);
    }
    _restored = false;
    final load = ++_load;
    index = i;
    loading = true;
    error = null;
    lyrics = const Lyrics();
    lyricSources = const [];
    lyricTranslations = const [];
    lyricRomanizations = const [];
    notifyListeners();
    final t = queue[i];
    _began(t, load);
    _preparedId = null;
    try {
      final c = cast;
      if (c != null) {
        final (url, type) = await castSource(t);
        if (load != _load) return;
        await c.load(url, type, t, start: startAt ?? Duration.zero);
        if (load != _load) return;
        loading = false;
        _saveResume();
        notifyListeners();
        return;
      }
      final n = native;
      if (n != null) {
        final (url, headers) = await _nativeSource(t);
        if (load != _load) return;
        await n.load(url, headers,
            start: startAt != null && startAt > const Duration(seconds: 2) ? startAt : Duration.zero,
            autoplay: autoplay,
            title: t.title,
            artist: t.artists,
            album: t.album,
            art: Downloads.instance.of(t.id)?.cover ?? t.art(544));
        if (load != _load) return;
        loading = false;
        _saveResume();
        notifyListeners();
        return;
      }
      await player.stop();
      final local = Downloads.instance.fileFor(t.id);
      final cover = Downloads.instance.of(t.id)?.cover;
      MediaItem item(Duration? d) => MediaItem(
            id: t.id,
            title: t.title,
            artist: t.artists,
            album: t.album,
            duration: d ?? (t.seconds == null ? null : Duration(seconds: t.seconds!)),
            artUri: local != null && cover != null ? Uri.file(cover) : (t.thumb == null ? null : Uri.tryParse(t.thumb!)),
          );
      if (local != null) {
        await player.setAudioSource(AudioSource.file(local, tag: item(null)));
      } else {
        final s = await StreamResolver.instance.resolve(t.id);
        if (load != _load) return;
        await player.setAudioSource(AudioSource.uri(s.uri, headers: s.headers.isEmpty ? null : s.headers, tag: item(s.duration)));
      }
      if (load != _load) return;
      loading = false;
      notifyListeners();
      if (Platform.isAndroid && Settings.instance.eqOn) applyEq();
      if (startAt != null && startAt > const Duration(seconds: 2)) await player.seek(startAt);
      _saveResume();
      if (autoplay) await player.play();
    } catch (e) {
      if (load != _load) return;
      loading = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> _fetchLyrics(Track t, int load) async {
    lyricsLoading = true;
    LyricsApi.instance.netease = Settings.instance.neteaseLyrics;
    var all = await LyricsApi.instance.findAll(t);
    if (all.isEmpty) {
      final saved = await Downloads.instance.savedLyrics(t.id);
      if (saved != null) all = [saved];
    }
    if (load != _load) return;
    lyricSources = all;
    lyricsLoading = false;
    final pin = Settings.instance.lyricPins[t.id];
    final picked = all.where((l) => '${l.source}/${l.kindLabel}' == pin).firstOrNull ?? (all.isEmpty ? const Lyrics() : all.first);
    _showLyrics(picked, load);
  }

  @override
  void dispose() {
    _sub.cancel();
    _tick.cancel();
    cast?.close();
    _sleep?.cancel();
    player.dispose();
    super.dispose();
  }
}
