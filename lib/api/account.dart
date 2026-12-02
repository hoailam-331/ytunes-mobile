// The signed-in Google account: its youtube.com cookies, kept on the phone, and the
// SAPISIDHASH header music.youtube.com sends with them. Ported from the desktop
// Ytunes (src/login.rs, src/ytmapi.rs).

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class Account extends ChangeNotifier {
  Account._();
  static final Account instance = Account._();

  String? _cookie;
  String? name;
  String? photo;

  /// Songs the account has liked, by id, for the like buttons.
  final Set<String> liked = {};

  bool get signedIn => _cookie != null;

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/account.json');

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map && j['cookie'] is String && _sapisid(j['cookie'] as String) != null) {
          _cookie = j['cookie'] as String;
          name = j['name'] as String?;
          photo = j['photo'] as String?;
          liked.addAll((j['liked'] as List? ?? const []).whereType<String>());
        }
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      if (_cookie == null) {
        if (await f.exists()) await f.delete();
        return;
      }
      await f.writeAsString(jsonEncode({'cookie': _cookie, 'name': name, 'photo': photo, 'liked': liked.toList()}));
    } catch (_) {}
  }

  /// Signs in with a youtube.com `Cookie` header; false if it has no session in it.
  bool signIn(String cookie) {
    final c = cookie.trim().replaceFirst(RegExp(r'^cookie:\s*', caseSensitive: false), '');
    if (_sapisid(c) == null) return false;
    _cookie = c;
    liked.clear();
    _save();
    notifyListeners();
    return true;
  }

  void setProfile(String? n, String? p) {
    name = n;
    photo = p;
    _save();
    notifyListeners();
  }

  void signOut() {
    _cookie = null;
    name = null;
    photo = null;
    liked.clear();
    _save();
    notifyListeners();
  }

  void setLiked(Iterable<String> ids) {
    liked
      ..clear()
      ..addAll(ids);
    _save();
    notifyListeners();
  }

  void markLiked(String id, bool on) {
    on ? liked.add(id) : liked.remove(id);
    _save();
    notifyListeners();
  }

  static String? _sapisid(String cookie) {
    String? fallback;
    for (final part in cookie.split(';')) {
      final i = part.indexOf('=');
      if (i < 0) continue;
      final k = part.substring(0, i).trim();
      final v = part.substring(i + 1).trim();
      if (v.isEmpty) continue;
      if (k == 'SAPISID') return v;
      if (k == '__Secure-3PAPISID') fallback = v;
    }
    return fallback;
  }

  /// The headers that make a request the account's: its cookies and SAPISIDHASH.
  Map<String, String> headers(String origin) {
    final c = _cookie;
    if (c == null) return const {};
    final sapisid = _sapisid(c)!;
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final hash = sha1.convert(utf8.encode('$ts $sapisid $origin')).toString();
    return {
      'Cookie': c.contains('SOCS=') ? c : '$c; SOCS=CAISAiAD',
      'Authorization': 'SAPISIDHASH ${ts}_$hash',
      'X-Goog-AuthUser': '0',
    };
  }
}
