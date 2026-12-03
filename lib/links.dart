// Opening YouTube and YouTube Music links in Ytunes: links the system hands over
// (Android's Open with and Share, ytunes:// links from Shortcuts), and on iPhone a link
// just copied, offered when the app comes back.

import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api/extra.dart';
import 'api/models.dart';
import 'player.dart';
import 'strings.dart';
import 'theme.dart';
import 'ui/pages.dart';
import 'ui/widgets.dart';

final GlobalKey<NavigatorState> rootNavigator = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> rootMessenger = GlobalKey<ScaffoldMessengerState>();

class Links with WidgetsBindingObserver {
  Links._();
  static final Links instance = Links._();

  static const _share = MethodChannel('ytunes/share');
  static const _clip = MethodChannel('ytunes/clipboard');
  int _lastClip = -1;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final app = AppLinks();
    app.uriLinkStream.listen((u) => open(u.toString()), onError: (_) {});
    if (Platform.isAndroid) {
      _share.setMethodCallHandler((call) async {
        if (call.method == 'shared' && call.arguments is String) open(call.arguments as String);
      });
      try {
        final first = await _share.invokeMethod<String>('initial');
        if (first != null) Future.delayed(const Duration(milliseconds: 1500), () => open(first));
      } catch (_) {}
    }
    if (Platform.isIOS) {
      // What's on the clipboard now isn't news.
      try {
        final r = await _clip.invokeMapMethod<String, dynamic>('probe');
        _lastClip = (r?['count'] as int?) ?? -1;
      } catch (_) {}
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && Platform.isIOS) _probeClipboard();
  }

  /// A YouTube link was copied since last time: offer to open it. Looking doesn't read
  /// the clipboard (no paste prompt); reading waits for the tap.
  Future<void> _probeClipboard() async {
    try {
      final r = await _clip.invokeMapMethod<String, dynamic>('probe');
      final count = (r?['count'] as int?) ?? -1;
      if (count == _lastClip || r?['url'] != true) {
        _lastClip = count;
        return;
      }
      _lastClip = count;
      final m = rootMessenger.currentState;
      m?.hideCurrentSnackBar();
      m?.showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Brand.sheet,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 150),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        duration: const Duration(seconds: 6),
        content: Text(tr('open_copied_link'), style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
        action: SnackBarAction(
          label: tr('open'),
          textColor: Brand.accentText,
          onPressed: () async {
            final d = await Clipboard.getData(Clipboard.kTextPlain);
            if (d?.text != null) open(d!.text!, quiet: false);
          },
        ),
      ));
    } catch (_) {}
  }

  /// Opens what [text]'s link points to: plays a song, opens a page.
  Future<void> open(String text, {bool quiet = true}) async {
    var t = text.trim();
    if (t.startsWith('ytunes://')) {
      final u = Uri.tryParse(t);
      t = u?.queryParameters['u'] ?? u?.queryParameters['url'] ?? t;
    }
    final target = parseLink(t);
    final ctx = rootNavigator.currentContext;
    if (target == null) {
      if (!quiet && ctx != null) toast(ctx, tr('not_a_link'), icon: Icons.link_off_rounded);
      return;
    }
    switch (target) {
      case SongLink(:final videoId, :final playlistId):
        final song = await songFor(videoId).catchError((_) => null);
        final track = song ?? Track(id: videoId, title: '');
        if (playlistId != null && !playlistId.startsWith('RD')) {
          rootNavigator.currentState?.push(MaterialPageRoute(builder: (_) => CollectionPage.playlist(MusicCard(title: '', subtitle: '', kind: CardKind.playlist, id: playlistId))));
        }
        await PlayerController.instance.station(track);
      case PageLink(:final card):
        rootNavigator.currentState?.push(MaterialPageRoute(
          builder: (_) => switch (card.kind) {
            CardKind.album => CollectionPage.album(card),
            CardKind.artist => ArtistScreen(card: card),
            _ => CollectionPage.playlist(card),
          },
        ));
    }
  }
}
