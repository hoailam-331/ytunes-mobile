// "Sign in with Google": Google's own sign-in page in a web view; once it lands on
// music.youtube.com, its cookies (HttpOnly ones included) sign the app in, as the
// desktop Ytunes does (src/login.rs).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../api/account.dart';
import '../api/ytmusic.dart';
import '../strings.dart';
import '../theme.dart';

const _start = 'https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F';

String get _userAgent => Platform.isIOS
    ? 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1'
    : 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36';

/// Opens Google's sign-in; true once signed in.
Future<bool> openLogin(BuildContext context) async {
  final ok = await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LoginPage()));
  if (ok == true) await afterSignIn();
  return ok == true;
}

/// Reads the account's name, photo and liked songs once signed in.
Future<void> afterSignIn() async {
  try {
    final (name, photo) = await YtMusic.instance.accountInfo();
    Account.instance.setProfile(name, photo);
  } catch (_) {}
  try {
    await YtMusic.instance.likedSongs();
  } catch (_) {}
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _ready = false;
  bool _done = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    // A fresh session: no other account's cookies left over.
    CookieManager.instance().deleteAllCookies().whenComplete(() {
      if (mounted) setState(() => _ready = true);
    });
  }

  Future<void> _check(WebUri? url) async {
    if (_done || url == null || url.host != 'music.youtube.com') return;
    final cookies = await CookieManager.instance().getCookies(url: WebUri('https://music.youtube.com/'));
    final header = cookies.where((c) => '${c.value}'.isNotEmpty).map((c) => '${c.name}=${c.value}').join('; ');
    if (!header.contains('SAPISID=')) return;
    if (Account.instance.signIn(header)) {
      _done = true;
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.background,
      appBar: AppBar(
        backgroundColor: Brand.background,
        title: Text(tr('sign_in'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop(false)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _progress > 0 && _progress < 1 ? LinearProgressIndicator(value: _progress, minHeight: 2, color: Brand.violet) : const SizedBox(height: 2),
        ),
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator(color: Brand.violet))
          : InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_start)),
              initialSettings: InAppWebViewSettings(
                userAgent: _userAgent,
                thirdPartyCookiesEnabled: true,
                sharedCookiesEnabled: true,
                javaScriptEnabled: true,
                domStorageEnabled: true,
              ),
              onProgressChanged: (_, p) => setState(() => _progress = p / 100),
              onLoadStop: (_, url) => _check(url),
              onUpdateVisitedHistory: (_, url, __) => _check(url),
            ),
    );
  }
}

/// Paste a Cookie header instead, as a fallback.
Future<bool> openCookieSignIn(BuildContext context) async {
  final input = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: const Color(0xFF1C1830),
      title: Text(tr('sign_in_cookie')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('sign_in_cookie_desc'), style: const TextStyle(color: Brand.textDim, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(controller: input, maxLines: 4, minLines: 2, decoration: const InputDecoration(hintText: 'SAPISID=…; SID=…; …', border: OutlineInputBorder())),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr('cancel'))),
        FilledButton(onPressed: () => Navigator.of(d).pop(Account.instance.signIn(input.text)), child: Text(tr('save'))),
      ],
    ),
  );
  if (ok == true) {
    await afterSignIn();
  } else if (ok == false && input.text.trim().isNotEmpty && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('sign_in_failed'))));
  }
  return ok == true;
}
