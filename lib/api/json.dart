// Safe navigation through YouTube Music's deeply nested JSON.

/// Follows [path] (map keys and list indexes) into [v]; null as soon as a step is missing.
dynamic at(dynamic v, List<Object> path) {
  dynamic cur = v;
  for (final key in path) {
    if (cur == null) return null;
    if (key is String) {
      if (cur is Map) {
        cur = cur[key];
      } else {
        return null;
      }
    } else if (key is int) {
      if (cur is List && key >= 0 && key < cur.length) {
        cur = cur[key];
      } else {
        return null;
      }
    } else {
      return null;
    }
  }
  return cur;
}

/// The list at [path], or an empty list.
List<dynamic> list(dynamic v, List<Object> path) {
  final r = at(v, path);
  return r is List ? r : const [];
}

/// The string at [path], or null.
String? str(dynamic v, List<Object> path) {
  final r = at(v, path);
  return r is String ? r : null;
}

/// A `{"runs": [{"text": …}, …]}` or `{"simpleText": …}` object as plain text.
String? text(dynamic v) {
  if (v == null) return null;
  final simple = at(v, ['simpleText']);
  if (simple is String && simple.isNotEmpty) return simple;
  final runs = list(v, ['runs']);
  final b = StringBuffer();
  for (final r in runs) {
    final t = at(r, ['text']);
    if (t is String) b.write(t);
  }
  final s = b.toString();
  return s.isEmpty ? null : s;
}

/// The runs of a text object.
List<dynamic> runs(dynamic v) => list(v, ['runs']);

/// The largest thumbnail of a `{"thumbnail": {"thumbnails": [...]}}` object, resized
/// up when the URL allows it so covers stay sharp on phone screens.
String? thumb(dynamic r, {int size = 544}) {
  final thumbs = list(r, ['thumbnail', 'thumbnails']);
  if (thumbs.isEmpty) return null;
  final url = at(thumbs.last, ['url']);
  if (url is! String) return null;
  return bigger(url, size);
}

/// A googleusercontent / ytimg thumbnail URL asked for at [size] px.
String bigger(String url, int size) {
  final re = RegExp(r'=w\d+-h\d+');
  if (url.contains('googleusercontent.com') && re.hasMatch(url)) {
    return url.replaceFirst(re, '=w$size-h$size');
  }
  return url;
}

/// The page type a run or endpoint points to (MUSIC_PAGE_TYPE_ALBUM, …).
String? pageType(dynamic v) {
  final nav = at(v, ['navigationEndpoint']) ?? v;
  return str(nav, ['browseEndpoint', 'browseEndpointContextSupportedConfigs', 'browseEndpointContextMusicConfig', 'pageType']);
}

/// The browse id a run links to.
String? browseId(dynamic run) => str(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']);

final _duration = RegExp(r'^\d{1,2}(:\d{2}){1,2}$');

bool looksLikeDuration(String s) => _duration.hasMatch(s.trim());

/// "3:22" or "1:02:03" in seconds.
int? parseDuration(String s) {
  if (!looksLikeDuration(s)) return null;
  var total = 0;
  for (final p in s.trim().split(':')) {
    total = total * 60 + int.parse(p);
  }
  return total;
}
