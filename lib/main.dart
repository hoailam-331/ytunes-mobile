import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'api/account.dart';
import 'downloads.dart';
import 'api/ytmusic.dart';
import 'player.dart';
import 'settings.dart';
import 'store.dart';
import 'strings.dart';
import 'theme.dart';
import 'ui/login.dart';
import 'ui/shell.dart';
import 'ui/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Titles, shelves and charts in the phone's language and country.
  final locale = WidgetsBinding.instance.platformDispatcher.locale;
  setLanguage(locale);
  YtMusic.instance.hl = locale.languageCode;
  if ((locale.countryCode ?? '').length == 2) YtMusic.instance.gl = locale.countryCode!;
  await JustAudioBackground.init(
    androidNotificationChannelId: 'io.github.hoailam331.ytunes.playback',
    androidNotificationChannelName: 'Playback',
    androidNotificationOngoing: true,
  );
  await Store.instance.load();
  Settings.instance.translateTo = locale.languageCode;
  await Settings.instance.load();
  await Account.instance.load();
  await Downloads.instance.load();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
  ));
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  PlayerController.instance.applySettings();
  if (Account.instance.signedIn) afterSignIn();
  Future.delayed(const Duration(seconds: 8), Downloads.instance.syncPlaylists);
  runApp(const YtunesApp());
}

class YtunesApp extends StatelessWidget {
  const YtunesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ytunes',
      debugShowCheckedModeBanner: false,
      theme: ytunesTheme(),
      home: const Splash(next: Shell()),
    );
  }
}
