// The Dart side of Ytunes' own iPhone player (tool/ios_audio.swift): AVPlayer with an
// equalizer, a loudness boost and a spectrum on the sound itself, true crossfades, and the
// lock screen. Used on iOS unless Settings asks for the classic player.

import 'package:flutter/services.dart';

class NativeAudio {
  static const _m = MethodChannel('ytunes/audio');
  static const _events = EventChannel('ytunes/audio/events');
  static const fft = EventChannel('ytunes/audio/fft');

  bool playing = false;
  bool buffering = false;
  double _pos = 0;
  DateTime _posAt = DateTime.now();
  double _dur = 0;
  double rate = 1;

  /// Whether the equalizer could reach the sound of the song playing (not for HLS).
  bool tapped = false;

  void Function()? onChanged;
  void Function()? onCompleted;
  void Function()? onAdvanced;
  void Function(String error)? onError;
  void Function(String name, double? value)? onCommand;

  NativeAudio() {
    _events.receiveBroadcastStream().listen(_event, onError: (_) {});
  }

  void _event(dynamic e) {
    if (e is! Map) return;
    switch (e['type']) {
      case 'state':
      case 'position':
        final was = playing;
        playing = e['playing'] == true;
        if (e['buffering'] is bool) buffering = e['buffering'] as bool;
        if (e['position'] is num) {
          _pos = (e['position'] as num).toDouble();
          _posAt = DateTime.now();
        }
        if (e['duration'] is num && (e['duration'] as num) > 0) _dur = (e['duration'] as num).toDouble();
        if (e['type'] == 'state' || was != playing) onChanged?.call();
      case 'completed':
        playing = false;
        onCompleted?.call();
      case 'advanced':
        _pos = 0;
        _posAt = DateTime.now();
        _dur = 0;
        tapped = false;
        onAdvanced?.call();
      case 'tap':
        tapped = e['on'] == true;
        onChanged?.call();
      case 'error':
        onError?.call('${e['message']}');
      case 'command':
        onCommand?.call('${e['name']}', (e['value'] as num?)?.toDouble());
    }
  }

  Duration get position {
    var t = _pos;
    if (playing && !buffering) t += DateTime.now().difference(_posAt).inMilliseconds / 1000 * rate;
    return Duration(milliseconds: (t * 1000).round());
  }

  Duration? get duration => _dur > 0 ? Duration(milliseconds: (_dur * 1000).round()) : null;

  Future<void> load(String url, Map<String, String> headers, {Duration start = Duration.zero, bool autoplay = true, required String title, required String artist, String? album, String? art}) async {
    _pos = start.inMilliseconds / 1000;
    _posAt = DateTime.now();
    _dur = 0;
    tapped = false;
    playing = autoplay;
    await _m.invokeMethod('load', {
      'url': url,
      'headers': headers,
      'start': start.inMilliseconds / 1000,
      'autoplay': autoplay,
      'title': title,
      'artist': artist,
      if (album != null) 'album': album,
      if (art != null) 'art': art,
    });
  }

  Future<void> prepareNext(String url, Map<String, String> headers, {required String title, required String artist, String? album, String? art}) =>
      _m.invokeMethod('prepareNext', {'url': url, 'headers': headers, 'title': title, 'artist': artist, if (album != null) 'album': album, if (art != null) 'art': art});

  Future<void> cancelNext() => _m.invokeMethod('cancelNext');

  Future<void> play() {
    playing = true;
    _posAt = DateTime.now();
    return _m.invokeMethod('play');
  }

  Future<void> pause() {
    _pos = position.inMilliseconds / 1000;
    _posAt = DateTime.now();
    playing = false;
    return _m.invokeMethod('pause');
  }

  Future<void> stop() {
    playing = false;
    return _m.invokeMethod('stop');
  }

  Future<void> seek(Duration d) {
    _pos = d.inMilliseconds / 1000;
    _posAt = DateTime.now();
    return _m.invokeMethod('seek', {'position': d.inMilliseconds / 1000});
  }

  Future<void> setVolume(double v) => _m.invokeMethod('volume', {'volume': v});

  Future<void> setRate(double r, {required bool varispeed}) {
    _pos = position.inMilliseconds / 1000;
    _posAt = DateTime.now();
    rate = r;
    return _m.invokeMethod('rate', {'rate': r, 'varispeed': varispeed});
  }

  Future<void> setEq({required bool enabled, required List<double> gains, required double loudness}) =>
      _m.invokeMethod('eq', {'enabled': enabled, 'gains': gains, 'loudness': loudness});

  /// The lock screen's animated cover (iOS 26): a looping square video and its first
  /// frame, for the song titled [title]; without [video], none.
  Future<void> animatedArtwork({required String title, String? id, String? video, String? preview}) =>
      _m.invokeMethod('animatedArtwork', {'title': title, if (id != null) 'id': id, if (video != null) 'video': video, if (preview != null) 'preview': preview}).catchError((_) {});

  Future<void> setCrossfade(double seconds) => _m.invokeMethod('crossfade', {'seconds': seconds});
}

/// The iPhone equalizer's ten bands (Hz).
const nativeEqBands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
