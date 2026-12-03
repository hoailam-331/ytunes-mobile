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

  /// Look: theme id, 'dark' / 'light' / 'system', an accent of one's own, the font
  /// ('' the theme's, 'system' the phone's) and the text size.
  String themeId = 'ytunes';
  String appearance = 'dark';
  int? accentOverride;
  String font = '';
  double textScale = 1.0;

  /// The app's language: '' follows the phone.
  String language = '';

  /// Equalizer (Android): on, the gain of each band in dB, and loudness boost in dB.
  bool eqOn = false;
  List<double> eqGains = const [];

  /// The iPhone player's ten bands (dB).
  List<double> iosEqGains = const [];

  /// iPhone: Ytunes' own player (EQ, visualizer, crossfade) or the classic one.
  bool iosNativePlayer = true;
  double loudness = 0;

  /// ListenBrainz: send what's played, with this user token.
  bool listenBrainz = false;
  String listenBrainzToken = '';
  String listenBrainzUser = '';

  /// Check GitHub for a new version when the app opens.
  bool checkUpdates = true;

  /// Android: bars moving with the music under Now Playing's cover.
  bool visualizer = false;

  /// How bright the song's colours are behind the pages (the desktop's background
  /// brightness): 1 is the theme's own.
  double bgBrightness = 1.0;

  /// How fast the song's colours move behind the pages and Now Playing: 1 is the
  /// theme's own pace, 0 holds them still.
  double bgSpeed = 1.0;

  /// Now Playing shows the song (its cover, animated where Apple Music has one) or the
  /// music video; and the video's quality ('auto', '360', '480', '720', '1080').
  bool videoMode = false;
  String videoQuality = 'auto';

  /// Apple Music's animated album covers, where an album has one.
  bool animatedCovers = true;

  /// Podcasts on Home, in search and in the library.
  bool showPodcasts = true;

  /// Now Playing's Comments tab; and writing, replying and liking there (signed in).
  bool showComments = true;
  bool writeComments = false;

  /// The last version opened, for "What's new".
  String lastVersion = '';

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
      showPodcasts = j['showPodcasts'] != false;
      showComments = j['showComments'] != false;
      writeComments = j['writeComments'] == true;
      lastVersion = j['lastVersion'] is String ? j['lastVersion'] as String : '';
      listenBrainz = j['listenBrainz'] == true;
      listenBrainzToken = j['listenBrainzToken'] is String ? j['listenBrainzToken'] as String : '';
      listenBrainzUser = j['listenBrainzUser'] is String ? j['listenBrainzUser'] as String : '';
      checkUpdates = j['checkUpdates'] != false;
      visualizer = j['visualizer'] == true;
      if (j['themeId'] is String) themeId = j['themeId'] as String;
      if (j['appearance'] is String) appearance = j['appearance'] as String;
      accentOverride = j['accentOverride'] is int ? j['accentOverride'] as int : null;
      if (j['font'] is String) font = j['font'] as String;
      textScale = (j['textScale'] is num ? (j['textScale'] as num).toDouble() : 1.0).clamp(0.8, 1.4).toDouble();
      if (j['language'] is String) language = j['language'] as String;
      eqOn = j['eqOn'] == true;
      eqGains = [for (final g in (j['eqGains'] as List? ?? const [])) (g as num).toDouble()];
      iosEqGains = [for (final g in (j['iosEqGains'] as List? ?? const [])) (g as num).toDouble()];
      iosNativePlayer = j['iosNativePlayer'] != false;
      loudness = (j['loudness'] is num ? (j['loudness'] as num).toDouble() : 0.0).clamp(0.0, 12.0).toDouble();
      crossfade = (j['crossfade'] is int ? j['crossfade'] as int : 0).clamp(0, 12).toInt();
      bgBrightness = (j['bgBrightness'] is num ? (j['bgBrightness'] as num).toDouble() : 1.0).clamp(0.4, 1.8).toDouble();
      bgSpeed = (j['bgSpeed'] is num ? (j['bgSpeed'] as num).toDouble() : 1.0).clamp(0.0, 3.0).toDouble();
      videoMode = j['videoMode'] == true;
      if (j['videoQuality'] is String) videoQuality = j['videoQuality'] as String;
      animatedCovers = j['animatedCovers'] != false;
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
        'bgBrightness': bgBrightness,
        'bgSpeed': bgSpeed,
        'videoMode': videoMode,
        'videoQuality': videoQuality,
        'animatedCovers': animatedCovers,
        'sponsorBlock': sponsorBlock,
        'showPodcasts': showPodcasts,
        'showComments': showComments,
        'writeComments': writeComments,
        'lastVersion': lastVersion,
        'listenBrainz': listenBrainz,
        'listenBrainzToken': listenBrainzToken,
        'listenBrainzUser': listenBrainzUser,
        'checkUpdates': checkUpdates,
        'visualizer': visualizer,
        'themeId': themeId,
        'appearance': appearance,
        'accentOverride': accentOverride,
        'font': font,
        'textScale': textScale,
        'language': language,
        'eqOn': eqOn,
        'eqGains': eqGains,
        'iosEqGains': iosEqGains,
        'iosNativePlayer': iosNativePlayer,
        'loudness': loudness,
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
