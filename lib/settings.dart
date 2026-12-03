// The app's settings, kept on the phone: playback, sound and content choices, as the
// desktop Ytunes has them in Settings › Playback and Settings › Content.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class Settings extends ChangeNotifier {
  Settings._();
  static final Settings instance = Settings._();

  /// Leave explicit songs out of lists, search, the queue and autoplay.
  bool hideExplicit = false;

  /// Playback speed, 0.5 to 2.
  double speed = 1.0;

  /// Transpose, in semitones (-6 to +6).
  int semitones = 0;

  /// Let the pitch follow the speed, like a record, instead of keeping it.
  bool vinyl = false;

  /// Skip silence (Android).
  bool skipSilence = false;

  /// Keep the screen on while music plays.
  bool keepScreenOn = false;

  /// Keep playing songs like the last one when the queue ends.
  bool autoplay = true;

  /// Add songs played here to the account's YouTube Music history.
  bool history = true;

  /// The language of titles and charts: empty follows the phone.
  String contentLanguage = '';

  /// Skip parts of music videos that aren't music (SponsorBlock).
  bool sponsorBlock = true;

  /// Seconds to fade songs in and out (0: off).
  int crossfade = 0;

  /// How see-through the glass is (tab bar, mini player, buttons): 0 frosted, 1 clear.
  double transparency = 0.5;

  /// Lyrics: show a translation under each line, into [translateTo].
  bool translateLyrics = false;
  String translateTo = 'vi';

  /// Lyrics: show how lines in other scripts are read, in Latin letters.
  bool romanizeLyrics = true;

  /// Lyrics: ask NetEase too.
  bool neteaseLyrics = true;

  /// Lyrics: each song's timing offset (ms, + shows lines later) and picked source.
  final Map<String, int> lyricOffsets = {};
  final Map<String, String> lyricPins = {};

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/settings.json');

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      hideExplicit = j['hideExplicit'] == true;
      speed = (j['speed'] is num ? (j['speed'] as num).toDouble() : 1.0).clamp(0.5, 2.0).toDouble();
      semitones = (j['semitones'] is int ? j['semitones'] as int : 0).clamp(-6, 6).toInt();
      vinyl = j['vinyl'] == true;
      skipSilence = j['skipSilence'] == true;
      keepScreenOn = j['keepScreenOn'] == true;
      autoplay = j['autoplay'] != false;
      history = j['history'] != false;
      contentLanguage = j['contentLanguage'] is String ? j['contentLanguage'] as String : '';
      sponsorBlock = j['sponsorBlock'] != false;
      crossfade = (j['crossfade'] is int ? j['crossfade'] as int : 0).clamp(0, 12).toInt();
      transparency = (j['transparency'] is num ? (j['transparency'] as num).toDouble() : 0.5).clamp(0.0, 1.0).toDouble();
      translateLyrics = j['translateLyrics'] == true;
      if (j['translateTo'] is String) translateTo = j['translateTo'] as String;
      romanizeLyrics = j['romanizeLyrics'] != false;
      neteaseLyrics = j['neteaseLyrics'] != false;
      final o = j['lyricOffsets'];
      if (o is Map) o.forEach((k, v) => v is int ? lyricOffsets['$k'] = v : null);
      final p = j['lyricPins'];
      if (p is Map) p.forEach((k, v) => v is String ? lyricPins['$k'] = v : null);
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'hideExplicit': hideExplicit,
        'speed': speed,
        'semitones': semitones,
        'vinyl': vinyl,
        'skipSilence': skipSilence,
        'keepScreenOn': keepScreenOn,
        'autoplay': autoplay,
        'history': history,
        'contentLanguage': contentLanguage,
        'transparency': transparency,
        'sponsorBlock': sponsorBlock,
        'crossfade': crossfade,
        'translateLyrics': translateLyrics,
        'translateTo': translateTo,
        'romanizeLyrics': romanizeLyrics,
        'neteaseLyrics': neteaseLyrics,
        'lyricOffsets': lyricOffsets,
        'lyricPins': lyricPins,
      }));
    } catch (_) {}
  }

  /// Changes settings with [f], then saves and tells everyone.
  void update(void Function(Settings s) f) {
    f(this);
    _save();
    notifyListeners();
  }
}
