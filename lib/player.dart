// The queue and playback: one song at a time through just_audio, with the lock screen
// and notification controls from just_audio_background.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'api/lyrics.dart';
import 'api/models.dart';
import 'api/stream.dart';
import 'api/ytmusic.dart';
import 'settings.dart';
import 'store.dart';

class PlayerController extends ChangeNotifier {
  PlayerController._() {
    _sub = player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        if (sleepAfterSong) {
          sleepAfterSong = false;
          player.pause();
          player.seek(Duration.zero);
        } else {
          next();
        }
      }
      _wake(s.playing);
      notifyListeners();
    });
    Settings.instance.addListener(applySettings);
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
    try {
      await player.setSpeed(s.speed);
    } catch (_) {}
    try {
      await player.setPitch(s.vinyl ? s.speed * shift : shift);
    } catch (_) {}
    try {
      await player.setSkipSilenceEnabled(s.skipSilence);
    } catch (_) {}
    _wake(player.playing);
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
        player.pause();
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

  final AudioPlayer player = AudioPlayer();
  late final StreamSubscription<PlayerState> _sub;

  final List<Track> queue = [];
  int index = -1;
  bool loading = false;
  String? error;
  Lyrics lyrics = const Lyrics();
  bool lyricsLoading = false;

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
      await player.pause();
      await player.seek(Duration.zero);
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
    if (player.position > const Duration(seconds: 3) || index <= 0) {
      await player.seek(Duration.zero);
    } else {
      await _playAt(index - 1);
    }
  }

  Future<void> toggle() async {
    if (player.playing) {
      await player.pause();
    } else {
      await player.play();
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

  void removeAt(int i) {
    if (i == index || i < 0 || i >= queue.length) return;
    queue.removeAt(i);
    if (i < index) index--;
    notifyListeners();
  }

  Future<void> _playAt(int i) async {
    if (i < 0 || i >= queue.length) return;
    final load = ++_load;
    index = i;
    loading = true;
    error = null;
    lyrics = const Lyrics();
    notifyListeners();
    final t = queue[i];
    Store.instance.played(t);
    if (Settings.instance.history) YtMusic.instance.reportPlay(t.id);
    _fetchLyrics(t, load);
    try {
      await player.stop();
      final s = await StreamResolver.instance.resolve(t.id);
      if (load != _load) return;
      final item = MediaItem(
        id: t.id,
        title: t.title,
        artist: t.artists,
        album: t.album,
        duration: s.duration ?? (t.seconds == null ? null : Duration(seconds: t.seconds!)),
        artUri: t.thumb == null ? null : Uri.tryParse(t.thumb!),
      );
      await player.setAudioSource(AudioSource.uri(s.uri, headers: s.headers.isEmpty ? null : s.headers, tag: item));
      if (load != _load) return;
      loading = false;
      notifyListeners();
      await player.play();
    } catch (e) {
      if (load != _load) return;
      loading = false;
      error = '$e';
      notifyListeners();
    }
  }

  Future<void> _fetchLyrics(Track t, int load) async {
    lyricsLoading = true;
    final l = await LyricsApi.instance.find(t);
    if (load != _load) return;
    lyrics = l;
    lyricsLoading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    _sleep?.cancel();
    player.dispose();
    super.dispose();
  }
}
