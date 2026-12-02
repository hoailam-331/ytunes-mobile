// What's kept on the phone: favorite songs, recently played and recent searches.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api/models.dart';

class Store extends ChangeNotifier {
  Store._();
  static final Store instance = Store._();

  final List<Track> favorites = [];
  final List<Track> recent = [];
  final List<String> searches = [];
  File? _file;

  Future<void> load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}/ytunes.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString());
        if (j is Map) {
          favorites.addAll((j['favorites'] as List? ?? const []).map(Track.fromJson).whereType<Track>());
          recent.addAll((j['recent'] as List? ?? const []).map(Track.fromJson).whereType<Track>());
          searches.addAll((j['searches'] as List? ?? const []).whereType<String>());
        }
      }
    } catch (_) {
      // A missing or broken file starts over empty.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString(jsonEncode({
        'favorites': favorites.map((t) => t.toJson()).toList(),
        'recent': recent.map((t) => t.toJson()).toList(),
        'searches': searches,
      }));
    } catch (_) {}
  }

  bool isFavorite(String id) => favorites.any((t) => t.id == id);

  void toggleFavorite(Track t) {
    if (isFavorite(t.id)) {
      favorites.removeWhere((f) => f.id == t.id);
    } else {
      favorites.insert(0, t);
    }
    notifyListeners();
    _save();
  }

  void played(Track t) {
    recent.removeWhere((r) => r.id == t.id);
    recent.insert(0, t);
    if (recent.length > 100) recent.removeRange(100, recent.length);
    notifyListeners();
    _save();
  }

  void searched(String q) {
    final s = q.trim();
    if (s.isEmpty) return;
    searches.remove(s);
    searches.insert(0, s);
    if (searches.length > 20) searches.removeRange(20, searches.length);
    notifyListeners();
    _save();
  }

  void clearSearches() {
    searches.clear();
    notifyListeners();
    _save();
  }
}
