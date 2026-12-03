import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'api/account.dart';
import 'downloads.dart';
import 'links.dart';
import 'transfer_job.dart';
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
  Settings.instance.translateTo = locale.languageCode;
  await Settings.instance.load();
  // On iPhone, Ytunes' own player runs the lock screen; elsewhere, just_audio_background.
  final nativeIos = Platform.isIOS && Settings.instance.iosNativePlayer;
  if (nativeIos) {
    PlayerController.instance.useNative();
  } else {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'io.github.hoailam331.ytunes.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
    );
  }
  await Store.instance.load();
  await Account.instance.load();
  await Downloads.instance.load();
  await TransferJob.instance.load();
  await SpotifySync.instance.load();
  await Lang.instance.use(Lang.resolve(Settings.instance.language, locale));
  if (Settings.instance.language.isNotEmpty) YtMusic.instance.hl = Lang.instance.short;
  Look.instance.refresh();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // Upright, as Apple Music on iPhone; only a full-screen video turns sideways.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  PlayerController.instance.applySettings();
  await PlayerController.instance.restore();
  if (Account.instance.signedIn) afterSignIn();
  Future.delayed(const Duration(seconds: 8), Downloads.instance.syncPlaylists);
  Future.delayed(const Duration(seconds: 15), SpotifySync.instance.run);
  runApp(const YtunesApp());
  Links.instance.start();
}

class YtunesApp extends StatefulWidget {
  const YtunesApp({super.key});

  @override
  State<YtunesApp> createState() => _YtunesAppState();
}

/// Follows the theme, light or dark, the language and the text size: a change repaints
/// every screen in place, without losing where you are.
class _YtunesAppState extends State<YtunesApp> with WidgetsBindingObserver {
  String _look = '';
  String _lang = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _look = _lookKey();
    _lang = Settings.instance.language;
    Settings.instance.addListener(_settings);
    Look.instance.addListener(_repaint);
    Lang.instance.addListener(_repaint);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Settings.instance.removeListener(_settings);
    Look.instance.removeListener(_repaint);
    Lang.instance.removeListener(_repaint);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => Look.instance.refresh();

  String _lookKey() {
    final s = Settings.instance;
    return '${s.themeId}|${s.appearance}|${s.accentOverride}|${s.font}|${s.textScale}';
  }

  void _settings() {
    final k = _lookKey();
    if (k != _look) {
      _look = k;
      Look.instance.refresh();
    }
    final l = Settings.instance.language;
    if (l != _lang) {
      _lang = l;
      final code = Lang.resolve(l, WidgetsBinding.instance.platformDispatcher.locale);
      Lang.instance.use(code);
      YtMusic.instance.hl = Lang.instance.short;
    }
  }

  void _repaint() {
    if (!mounted) return;
    setState(() {});
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    final light = Brand.light;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
      statusBarBrightness: light ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
    ));
    return MaterialApp(
      title: 'Ytunes',
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavigator,
      scaffoldMessengerKey: rootMessenger,
      theme: ytunesTheme(),
      builder: (context, child) => Directionality(
        textDirection: Lang.instance.rtl ? TextDirection.rtl : TextDirection.ltr,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(Settings.instance.textScale)),
          child: child ?? const SizedBox(),
        ),
      ),
      home: const Splash(next: Shell()),
    );
  }
}
