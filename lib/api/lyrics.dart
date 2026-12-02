// Lyrics from the sources the desktop Ytunes reads (src/lyrics.rs): Unison (Better
// Lyrics' own, often word by word), NetEase (word by word, with translations and
// romanization), LRCLib, and YouTube Music's own plain lyrics. Every source is asked at
// once; the best timed one shows, and the others can be picked in the lyrics view.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

import 'models.dart';
import 'ytmusic.dart';

const _ua = 'Ytunes Mobile (https://github.com/hoailam-331/ytunes-mobile)';

/// Gaps over this long between sung lines become instrumental lines.
const _gapMs = 5000;

class LyricsApi {
  LyricsApi._();
  static final LyricsApi instance = LyricsApi._();

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final Map<String, List<Lyrics>> _cache = {};

  /// Turn NetEase off when it can't be reached or isn't wanted.
  bool netease = true;

  /// Every source's lyrics for [t], best first.
  Future<List<Lyrics>> findAll(Track t) async {
    final cached = _cache[t.id];
    if (cached != null) return cached;
    final q = _Query(t);
    Future<List<Lyrics>> safe(Future<List<Lyrics>> Function() f, int seconds) async {
      try {
        return await f().timeout(Duration(seconds: seconds));
      } catch (_) {
        return const [];
      }
    }

    final results = await Future.wait([
      safe(() => _unison(q), 10),
      if (netease) safe(() => _netease(q), 8),
      safe(() => _lrclib(q), 10),
      safe(() => _youtube(q), 10),
    ]);
    final all = results.expand((r) => r).where((l) => !l.isEmpty).toList();
    // Best timing first; among equals, the order asked (Unison, NetEase, LRCLib, YouTube).
    final order = {for (var i = 0; i < all.length; i++) all[i]: i};
    all.sort((a, b) => b.rank != a.rank ? b.rank.compareTo(a.rank) : order[a]!.compareTo(order[b]!));
    if (all.isNotEmpty) _cache[t.id] = all;
    return all;
  }

  /// The best one, or none.
  Future<Lyrics> find(Track t) async {
    final all = await findAll(t);
    return all.isEmpty ? const Lyrics() : all.first;
  }

  Future<String?> _get(Uri uri, {Map<String, String> headers = const {}}) async {
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, _ua);
    headers.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final body = await resp.transform(utf8.decoder).join();
    return resp.statusCode == 200 ? body : null;
  }

  // ---------------------------------------------------------------- Unison

  Future<List<Lyrics>> _unison(_Query q) async {
    final body = await _get(Uri.https('unison.betterlyrics.org', '/lyrics', {
      'v': q.id,
      'song': q.title,
      'artist': q.artist,
      'duration': '${q.seconds}',
      if (q.album != null) 'album': q.album!,
    }));
    if (body == null) return const [];
    final data = (jsonDecode(body) as Map?)?['data'];
    if (data is! Map) return const [];
    final format = data['format'];
    final text = data['lyrics'];
    if (format is! String || text is! String) return const [];
    final sub = data['submitter'];
    final who = sub is Map ? sub['displayName'] : null;
    final credit = who is String && who.trim().isNotEmpty ? 'Unison · $who' : 'Unison';
    final lang = data['language'] is String ? data['language'] as String : null;
    switch (format) {
      case 'ttml':
        final t = parseTtml(text, q.ms);
        if (t == null) return const [];
        return [Lyrics(lines: t.lines, source: 'Unison', wordSynced: t.wordSynced, language: t.language ?? lang, songwriters: t.songwriters, credit: credit)];
      case 'lrc':
        final lines = parseLrc(text, q.ms);
        return [Lyrics(lines: lines, source: 'Unison', wordSynced: lines.any((l) => l.parts.isNotEmpty), language: lang, credit: credit)];
      case 'plain':
        return [Lyrics(plain: text, source: 'Unison', credit: credit)];
    }
    return const [];
  }

  // ---------------------------------------------------------------- NetEase

  Future<List<Lyrics>> _netease(_Query q) async {
    if (q.seconds == 0 || q.mainArtist.isEmpty) return const [];
    const headers = {'Referer': 'https://music.163.com', 'User-Agent': 'Mozilla/5.0'};
    final search = await _get(
      Uri.https('music.163.com', '/api/cloudsearch/pc', {'s': '${_baseTitle(q.bare) ?? q.bare} ${q.mainArtist}', 'type': '1', 'limit': '10'}),
      headers: headers,
    );
    if (search == null) return const [];
    final songs = ((jsonDecode(search) as Map?)?['result'] as Map?)?['songs'];
    if (songs is! List) return const [];
    final titles = {_norm(q.bare), if (_baseTitle(q.bare) != null) _norm(_baseTitle(q.bare)!)}..remove('');
    final artist = _norm(q.mainArtist);
    int? best;
    var bestDelta = 1 << 30;
    for (final s in songs) {
      if (s is! Map) continue;
      final id = s['id'];
      final length = s['dt'] ?? s['duration'];
      if (id is! int || length is! int) continue;
      final delta = (length - q.ms).abs();
      if (delta > 4000) continue;
      final names = _names(s);
      if (!names.any(titles.contains)) continue;
      final artists = (s['ar'] ?? s['artists']) as List? ?? const [];
      final byArtist = artists.any((a) => a is Map && _names(a).contains(artist));
      if (!byArtist && delta > 1000) continue;
      if (delta < bestDelta) {
        best = id;
        bestDelta = delta;
      }
    }
    if (best == null) return const [];
    final body = await _get(Uri.https('music.163.com', '/api/song/lyric/v1', {'id': '$best', 'lv': '-1', 'tv': '-1', 'rv': '-1', 'yv': '-1'}), headers: headers);
    if (body == null) return const [];
    final v = jsonDecode(body);
    if (v is! Map) return const [];
    String text(String k) => (v[k] is Map && v[k]['lyric'] is String) ? v[k]['lyric'] as String : '';
    String lrcOnly(String t) => t.split('\n').where((l) => !l.trimLeft().startsWith('{')).join('\n');
    List<LyricLine> extra(String k) => parseLrc(lrcOnly(text(k)), q.ms).where((l) => l.sung).toList();
    final out = <Lyrics>[];
    final lines = parseLrc(lrcOnly(text('lrc')), q.ms).where((l) => !_neteaseNotice(l.text)).toList();
    _attach(lines, extra('tlyric'), roman: false);
    _attach(lines, extra('romalrc'), roman: true);
    final words = parseYrc(text('yrc'), q.ms);
    if (words.any((l) => l.sung)) {
      _attach(words, extra('ytlrc'), roman: false);
      _attach(words, extra('yromalrc'), roman: true);
      // Otherwise the translation of the `lrc` line with the same words.
      for (final w in words.where((l) => l.sung)) {
        LyricLine? from;
        var gap = 1001;
        for (final l in lines) {
          final d = (l.start - w.start).abs();
          if (d < gap && _norm(l.text) == _norm(w.text)) {
            from = l;
            gap = d;
          }
        }
        if (from != null) {
          w.translation ??= from.translation;
          w.romanization ??= from.romanization;
        }
      }
      out.add(Lyrics(lines: words, source: 'NetEase', wordSynced: true));
    }
    final starts = lines.where((l) => l.sung).map((l) => l.start).toSet();
    if (starts.length > 1) {
      out.add(Lyrics(lines: _instrumentals(lines, q.ms), source: 'NetEase'));
    } else if (lines.isNotEmpty) {
      out.add(Lyrics(plain: lines.map((l) => l.text).join('\n'), source: 'NetEase'));
    }
    return out;
  }

  /// Puts each line of a translation (or romanization) on the sung line starting within 80 ms.
  static void _attach(List<LyricLine> lines, List<LyricLine> extras, {required bool roman}) {
    for (final e in extras) {
      LyricLine? near;
      var gap = 81;
      for (final l in lines) {
        if (!l.sung) continue;
        final d = (l.start - e.start).abs();
        if (d < gap) {
          near = l;
          gap = d;
        }
      }
      if (near == null || near.text == e.text) continue;
      if (roman) {
        near.romanization ??= e.text;
      } else {
        near.translation ??= e.text;
      }
    }
  }

  static bool _neteaseNotice(String t) => t.contains('纯音乐，请欣赏') || RegExp(r'^\s*[^:：]*版权[^:：]*[:：]').hasMatch(t);

  static Set<String> _names(Map v) {
    final out = <String>{};
    final n = v['name'];
    if (n is String) out.add(_norm(n));
    for (final k in ['alia', 'alias', 'tns', 'transNames']) {
      final l = v[k];
      if (l is List) out.addAll(l.whereType<String>().map(_norm));
    }
    return out..remove('');
  }

  // ---------------------------------------------------------------- LRCLib

  Future<List<Lyrics>> _lrclib(_Query q) async {
    if (q.bare.isEmpty || q.mainArtist.isEmpty) return const [];
    final body = await _get(Uri.https('lrclib.net', '/api/search', {'track_name': q.bare, 'artist_name': q.mainArtist}));
    if (body == null) return const [];
    final hits = jsonDecode(body);
    if (hits is! List) return const [];
    Map? synced, plain;
    var syncedDelta = 1 << 30, plainDelta = 1 << 30;
    for (final h in hits) {
      if (h is! Map) continue;
      final d = h['duration'];
      final delta = d is num && q.seconds > 0 ? ((d * 1000).round() - q.ms).abs() : 0;
      if (q.seconds > 0 && delta > 3000) continue;
      final s = h['syncedLyrics'];
      if (s is String && s.trim().isNotEmpty && delta < syncedDelta) {
        synced = h;
        syncedDelta = delta;
      }
      final p = h['plainLyrics'];
      if (p is String && p.trim().isNotEmpty && delta < plainDelta) {
        plain = h;
        plainDelta = delta;
      }
    }
    final out = <Lyrics>[];
    if (synced != null) {
      final lines = parseLrc(synced['syncedLyrics'] as String, q.ms);
      out.add(Lyrics(lines: lines, source: 'LRCLib', wordSynced: lines.any((l) => l.parts.isNotEmpty)));
    }
    if (plain != null) out.add(Lyrics(plain: plain['plainLyrics'] as String, source: 'LRCLib'));
    return out;
  }

  // ---------------------------------------------------------------- YouTube Music

  Future<List<Lyrics>> _youtube(_Query q) async {
    final text = await YtMusic.instance.lyrics(q.id);
    if (text == null) return const [];
    return [Lyrics(plain: text, source: 'YouTube Music')];
  }
}

/// What the sources are asked with: the title without "(feat. …)" or "[Official Video]",
/// and the first artist.
class _Query {
  final String id;
  final String title;
  final String artist;
  final String mainArtist;
  final String bare;
  final String? album;
  final int seconds;

  _Query(Track t)
      : id = t.id,
        title = t.title,
        artist = t.artists.split(', ').join(', '),
        mainArtist = t.artists.split(RegExp(r',|&| x | feat\.? ', caseSensitive: false)).first.trim(),
        bare = _bare(t.title),
        album = (t.album ?? '').isEmpty ? null : t.album,
        seconds = t.seconds ?? 0;

  int get ms => seconds * 1000;

  static String _bare(String title) {
    var s = title.replaceAll(RegExp(r'\s*[(\[]\s*(feat|ft|with|official|video|audio|lyric|lyrics|visuali[sz]er|mv|m/v|remaster)[^)\]]*[)\]]', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s+(feat\.?|ft\.?)\s.*$', caseSensitive: false), '');
    return s.trim();
  }
}

/// Letters and digits only, lower case, for comparing names.
String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// The title before its translation: "晴天" for "晴天 (Sunny Day)".
String? _baseTitle(String title) {
  final t = title.trim();
  final m = RegExp(r'^(.*?)\s*(?:[(\[].*[)\]]|\s[-–—]\s[A-Za-z0-9 ,.!?\x27]+)$').firstMatch(t);
  if (m == null) return null;
  final base = m.group(1)!.trim();
  if (base.isEmpty || !RegExp(r'[^\x00-\x7F]').hasMatch(base)) return null;
  return base;
}

// ------------------------------------------------------------------ credit lines

final _writerTag = RegExp(r'^\s*(词|詞|作词|作詞|曲|作曲|词曲|詞曲|编曲|編曲|制作人|製作人|混音|和声|和聲|录音|錄音|written by|lyrics by|composed by|lyricist|composer|produced by|arranged by|mixing|mastering|producer|arranger)\s*[:：]', caseSensitive: false);

bool _creditLine(String t) => _writerTag.hasMatch(t);

/// Instrumental lines for long gaps before, between and after the sung lines; a line
/// with no length runs to the next one.
List<LyricLine> _instrumentals(List<LyricLine> lines, int songMs) {
  if (lines.isEmpty) return lines;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].dur <= 0) {
      final until = i + 1 < lines.length ? lines[i + 1].start : (songMs > 0 ? songMs : lines[i].start + 4000);
      lines[i].dur = (until - lines[i].start).clamp(0, 1 << 30).toInt();
    }
  }
  LyricLine gap(int start, int dur) => LyricLine(Duration(milliseconds: start), '', dur: dur, instrumental: true);
  final out = <LyricLine>[];
  if (lines.first.start > _gapMs) out.add(gap(0, lines.first.start));
  var lastEnd = 0;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    out.add(l);
    if (l.end > lastEnd) lastEnd = l.end;
    if (i + 1 < lines.length) {
      final f = lines[i + 1].start - l.end;
      if (f > _gapMs) out.add(gap(l.end, f));
    }
  }
  if (songMs - lastEnd > _gapMs) out.add(gap(lastEnd, songMs - lastEnd));
  return out;
}

// ------------------------------------------------------------------ LRC

final _lineStamp = RegExp(r'\[(\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?)\]');
final _wordStamp = RegExp(r'<(\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?)>');

int _lrcTime(String t) {
  final p = t.split(':');
  if (p.length == 3) {
    return int.parse(p[0]) * 60000 + int.parse(p[1]) * 1000 + (int.parse(p[2].padRight(3, '0').substring(0, 3)));
  }
  final secs = double.tryParse(p[1]) ?? 0;
  return int.parse(p[0]) * 60000 + (secs * 1000).round();
}

/// LRC, with enhanced word stamps (`<01:02.34>word`) and `[bg: …]` background vocals.
List<LyricLine> parseLrc(String text, int songMs) {
  final lines = <LyricLine>[];
  var offset = 0;
  for (final raw in text.split('\n')) {
    final a = raw.trim();
    final meta = RegExp(r'^\[(offset):\s*([+-]?\d+)\]$').firstMatch(a);
    if (meta != null) {
      offset = int.tryParse(meta.group(2)!) ?? 0;
      continue;
    }
    final stamps = _lineStamp.allMatches(a).toList();
    if (stamps.isEmpty) continue;
    final times = stamps.map((m) => _lrcTime(m.group(1)!)).toList();
    final rest = a.replaceAll(_lineStamp, '').trim();
    String main = rest;
    String? bg;
    final bgAt = rest.lastIndexOf('[bg:');
    if (bgAt >= 0 && rest.endsWith(']')) {
      main = rest.substring(0, bgAt);
      bg = rest.substring(bgAt + 4, rest.length - 1);
    }
    final plain = main.replaceAll(_wordStamp, '').trim();
    if (_creditLine(plain)) continue;
    final parts = <LyricPart>[];
    void walk(String w, bool isBg) {
      var pos = 0;
      LyricPart? cur;
      for (final m in _wordStamp.allMatches(w)) {
        final before = w.substring(pos, m.start);
        if (cur != null) {
          cur.text += before;
        } else if (before.trim().isNotEmpty && times.isNotEmpty) {
          parts.add(LyricPart(times.first, 0, before, bg: isBg));
        }
        cur = LyricPart(_lrcTime(m.group(1)!), 0, '', bg: isBg);
        parts.add(cur);
        pos = m.end;
      }
      if (cur != null) cur.text += w.substring(pos);
    }

    walk(main, false);
    if (bg != null) walk(bg, true);
    parts.removeWhere((p) => p.text.isEmpty);
    final hasWords = parts.isNotEmpty;
    if (repeatsOnEveryStamp(times, hasWords)) {
      for (final t in times) {
        lines.add(LyricLine(Duration(milliseconds: t), plain));
      }
    } else {
      final start = times.reduce((x, y) => x < y ? x : y);
      final end = times.reduce((x, y) => x > y ? x : y);
      lines.add(LyricLine(Duration(milliseconds: start), plain, dur: end - start, parts: parts));
    }
  }
  lines.sort((a, b) => a.start.compareTo(b.start));
  // Word lengths: up to the next word, the last up to the next line.
  for (var i = 0; i < lines.length; i++) {
    final next = i + 1 < lines.length ? lines[i + 1].start : (songMs > 0 ? songMs : lines[i].start + 5000);
    final ps = lines[i].parts;
    final main = ps.where((p) => !p.bg).toList();
    final back = ps.where((p) => p.bg).toList();
    for (final group in [main, back]) {
      for (var k = 0; k < group.length; k++) {
        group[k].dur = ((k + 1 < group.length ? group[k + 1].start : next) - group[k].start).clamp(0, 1 << 30).toInt();
      }
    }
    if (ps.isNotEmpty) {
      final end = ps.map((p) => p.end).reduce((x, y) => x > y ? x : y);
      lines[i].dur = (end - lines[i].start).clamp(0, 1 << 30).toInt();
    }
  }
  final shifted = offset == 0
      ? lines
      : [
          for (final l in lines)
            LyricLine(Duration(milliseconds: l.start - offset), l.text, dur: l.dur, parts: [for (final p in l.parts) LyricPart(p.start - offset, p.dur, p.text, bg: p.bg)]),
        ];
  return _instrumentals(shifted, songMs);
}

/// A plain LRC line with several stamps is sung at each; a word-timed one has its start
/// and end stamped.
bool repeatsOnEveryStamp(List<int> times, bool hasWords) => times.length > 1 && !hasWords;

// ------------------------------------------------------------------ NetEase yrc

/// `[start,dur](start,dur,0)word(start,dur,0)word…`, in ms.
List<LyricLine> parseYrc(String text, int songMs) {
  final lines = <LyricLine>[];
  final head = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  final word = RegExp(r'\((\d+),(\d+),-?\d+\)');
  for (final raw in text.split('\n')) {
    final m = head.firstMatch(raw.trim());
    if (m == null) continue;
    final start = int.parse(m.group(1)!);
    final dur = int.parse(m.group(2)!);
    final rest = m.group(3)!;
    final parts = <LyricPart>[];
    var pos = 0;
    LyricPart? cur;
    for (final w in word.allMatches(rest)) {
      if (cur != null) cur.text += rest.substring(pos, w.start);
      cur = LyricPart(int.parse(w.group(1)!), int.parse(w.group(2)!), '');
      parts.add(cur);
      pos = w.end;
    }
    if (cur != null) cur.text += rest.substring(pos);
    final t = parts.map((p) => p.text).join().trim();
    if (t.isEmpty || _creditLine(t) || LyricsApi._neteaseNotice(t)) continue;
    lines.add(LyricLine(Duration(milliseconds: start), t, dur: dur, parts: parts));
  }
  return _instrumentals(lines, songMs);
}

// ------------------------------------------------------------------ TTML

class Ttml {
  final List<LyricLine> lines;
  final bool wordSynced;
  final String? language;
  final List<String> songwriters;

  Ttml(this.lines, this.wordSynced, this.language, this.songwriters);
}

int ttmlTime(String t) {
  t = t.trim();
  if (t.isEmpty) return 0;
  for (final (suffix, mul) in [('ms', 1.0), ('h', 3600000.0), ('m', 60000.0), ('s', 1000.0)]) {
    if (t.endsWith(suffix)) {
      final n = double.tryParse(t.substring(0, t.length - suffix.length));
      if (n != null) return (n * mul).round();
    }
  }
  final s = t.split(':').map((p) => double.tryParse(p.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0).toList();
  final ms = switch (s.length) {
    1 => s[0] * 1000,
    2 => s[0].truncate() * 60000 + s[1] * 1000,
    3 => s[0].truncate() * 3600000 + s[1].truncate() * 60000 + s[2] * 1000,
    _ => 0.0,
  };
  return ms.round();
}

String? _attr(XmlElement e, String name) {
  for (final a in e.attributes) {
    if (a.name.local == name) return a.value;
  }
  return null;
}

Iterable<XmlElement> _kids(XmlElement e, String name) => e.childElements.where((c) => c.name.local == name);

String _spanText(XmlNode n) {
  final b = StringBuffer();
  for (final c in n.children) {
    if (c is XmlText) {
      b.write(c.value);
    } else if (c is XmlElement && c.name.local == 'span') {
      b.write(_spanText(c));
    }
  }
  return b.toString();
}

/// A paragraph's children as timed parts and its text; whether any part is timed.
(List<LyricPart>, String, bool) _ttmlParts(XmlElement node, int lineStart) {
  final parts = <LyricPart>[];
  final text = StringBuffer();
  var timed = false;
  for (final u in node.children) {
    final bg = u is XmlElement && _attr(u, 'role') == 'x-bg';
    final group = bg ? (u).children.toList() : [u];
    for (final m in group) {
      if (m is XmlText) {
        final t = m.value;
        if (t.isEmpty) continue;
        if (!bg) text.write(t);
        final start = parts.isEmpty ? lineStart : parts.last.end;
        parts.add(LyricPart(start, 0, t, bg: bg));
      } else if (m is XmlElement && m.name.local == 'span') {
        final p = _spanText(m);
        if (p.isEmpty) continue;
        final b = ttmlTime(_attr(m, 'begin') ?? '');
        final e = ttmlTime(_attr(m, 'end') ?? '');
        parts.add(LyricPart(b, e - b, p, bg: bg));
        if (!bg) text.write(p);
        timed = true;
      }
    }
  }
  if (!timed) parts.clear();
  return (parts, text.toString(), timed);
}

/// Apple-style TTML: agents, background vocals, and the translations and
/// transliterations in its iTunes metadata.
Ttml? parseTtml(String text, int songMs) {
  XmlDocument doc;
  try {
    doc = XmlDocument.parse(text.replaceAll(r'\"', '"'));
  } catch (_) {
    return null;
  }
  final tt = doc.rootElement;
  if (tt.name.local != 'tt') return null;
  final body = _kids(tt, 'body').firstOrNull;
  final language = _attr(tt, 'lang') ?? (body == null ? null : _attr(body, 'lang'));
  if (body == null) return Ttml(const [], false, language, const []);
  final head = _kids(tt, 'head').firstOrNull;
  final agents = <String, String>{};
  var k = 0;
  for (final a in head?.descendants.whereType<XmlElement>().where((e) => e.name.local == 'agent') ?? const <XmlElement>[]) {
    final id = _attr(a, 'id');
    if (id == null) continue;
    final type = _attr(a, 'type') ?? '';
    agents[id] = (type == 'person' || type == 'character') ? 'v${++k}' : 'v1000';
  }
  final lines = <LyricLine>[];
  final keys = <String, List<int>>{};
  var wordSynced = false;
  for (final p in body.descendants.whereType<XmlElement>().where((e) => e.name.local == 'p')) {
    final begin = _attr(p, 'begin');
    if (begin == null) continue;
    final start = ttmlTime(begin);
    final end = ttmlTime(_attr(p, 'end') ?? '');
    final (parts, t, timed) = _ttmlParts(p, start);
    wordSynced |= timed;
    final ag = _attr(p, 'agent');
    final key = _attr(p, 'key');
    if (key != null) keys.putIfAbsent(key, () => []).add(lines.length);
    if (_creditLine(t)) continue;
    lines.add(LyricLine(Duration(milliseconds: start), t.trim(), dur: end - start, parts: parts, agent: ag == null ? null : (agents[ag] ?? ag)));
  }
  if (head != null) {
    for (final tr in head.descendants.whereType<XmlElement>().where((e) => e.name.local == 'translation')) {
      for (final item in tr.childElements) {
        final key = _attr(item, 'for') ?? _attr(tr, 'for');
        final txt = _spanText(item).trim();
        if (key == null || txt.isEmpty) continue;
        for (final i in keys[key] ?? const <int>[]) {
          if (i < lines.length) lines[i].translation ??= txt;
        }
      }
    }
    for (final tr in head.descendants.whereType<XmlElement>().where((e) => e.name.local == 'transliteration')) {
      for (final item in tr.childElements) {
        final key = _attr(item, 'for');
        final txt = _spanText(item).trim();
        if (key == null || txt.isEmpty) continue;
        for (final i in keys[key] ?? const <int>[]) {
          if (i < lines.length) lines[i].romanization ??= txt;
        }
      }
    }
  }
  final writers = <String>[];
  for (final w in head?.descendants.whereType<XmlElement>().where((e) => e.name.local == 'songwriter') ?? const <XmlElement>[]) {
    final n = _spanText(w).trim();
    if (n.isNotEmpty && !writers.contains(n)) writers.add(n);
  }
  final dur = _attr(body, 'dur');
  return Ttml(_instrumentals(lines, dur != null ? ttmlTime(dur) : songMs), wordSynced, language, writers);
}

// ------------------------------------------------------------------ translation

/// Translations and romanization of lyric lines: Unison first (both in one request),
/// Google Translate after, as the desktop app does (src/translate.rs).
class LyricsTranslator {
  LyricsTranslator._();
  static final LyricsTranslator instance = LyricsTranslator._();

  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final Map<String, (List<String?>, List<String?>)> _cache = {};

  static const romanized = {'ja', 'ko', 'zh', 'ru', 'hi', 'ar', 'th', 'el', 'he', 'bn', 'ta', 'te', 'ml', 'kn', 'gu', 'pa', 'si', 'my', 'ka', 'km', 'lo', 'uk', 'bg', 'sr', 'fa', 'ur'};

  /// Translations into [target] and romanizations of [lines], one each (null: none).
  Future<(List<String?>, List<String?>)> extras(String key, List<String> lines, String? lang, String target, {required bool translate, required bool romanize}) async {
    final ck = '$key|$target|$translate|$romanize';
    final cached = _cache[ck];
    if (cached != null) return cached;
    var tr = List<String?>.filled(lines.length, null);
    var ro = List<String?>.filled(lines.length, null);
    if (lines.isEmpty) return (tr, ro);
    final needsRoman = romanize && lines.any(nonLatin);
    try {
      final v = await _post(Uri.https('unison.betterlyrics.org', '/translate'), jsonEncode({'lines': lines, 'to': target, if (lang != null) 'from': lang}));
      final rows = (jsonDecode(v) as Map)['lines'];
      if (rows is List && rows.length == lines.length) {
        for (var i = 0; i < rows.length; i++) {
          final r = rows[i];
          if (r is! Map) continue;
          final t = r['translation'];
          if (translate && t is String && t.trim().isNotEmpty && r['needsTranslation'] != false) tr[i] = t.trim();
          final o = r['romanization'];
          if (needsRoman && o is String && o.trim().isNotEmpty && nonLatin(lines[i])) ro[i] = o.trim();
        }
      }
    } catch (_) {}
    if (translate && tr.every((t) => t == null)) {
      try {
        tr = await _google(lines, target);
      } catch (_) {}
    }
    if (needsRoman && ro.every((t) => t == null)) {
      try {
        final l = _romanLang(lang, lines);
        if (l != null) ro = await _googleRoman(lines, l);
      } catch (_) {}
    }
    // A translation that is the line itself isn't one.
    for (var i = 0; i < lines.length; i++) {
      if (tr[i] != null && tr[i]!.toLowerCase() == lines[i].toLowerCase()) tr[i] = null;
    }
    final out = (tr, ro);
    _cache[ck] = out;
    return out;
  }

  Future<String> _post(Uri uri, String json) async {
    final req = await _http.postUrl(uri);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.headers.set(HttpHeaders.userAgentHeader, _ua);
    req.add(utf8.encode(json));
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) throw HttpException('${resp.statusCode}');
    return body;
  }

  Future<dynamic> _gtx(Map<String, dynamic> query, String text) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {'client': 'gtx', ...query});
    final req = await _http.postUrl(uri);
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/x-www-form-urlencoded;charset=utf-8');
    req.add(utf8.encode('q=${Uri.encodeQueryComponent(text)}'));
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) throw HttpException('${resp.statusCode}');
    return jsonDecode(body);
  }

  static const _sep = '\n';

  Future<List<String?>> _google(List<String> lines, String target) async {
    final v = await _gtx({'sl': 'auto', 'tl': target, 'dt': 't'}, lines.join(_sep));
    final b = StringBuffer();
    for (final part in (v is List && v.isNotEmpty && v[0] is List) ? v[0] as List : const []) {
      if (part is List && part.isNotEmpty && part[0] is String) b.write(part[0]);
    }
    final out = b.toString().split('\n');
    return List.generate(lines.length, (i) => i < out.length && out[i].trim().isNotEmpty ? out[i].trim() : null);
  }

  Future<List<String?>> _googleRoman(List<String> lines, String lang) async {
    var sep = '0000';
    while (lines.any((l) => l.contains(sep))) {
      sep += '0';
    }
    final v = await _gtx({'sl': lang, 'tl': '$lang-Latn', 'dt': ['t', 'rm']}, lines.join(' $sep '));
    final b = StringBuffer();
    for (final part in (v is List && v.isNotEmpty && v[0] is List) ? v[0] as List : const []) {
      if (part is List) {
        final r = part.length > 3 && part[3] is String ? part[3] : (part.length > 2 && part[2] is String ? part[2] : null);
        if (r != null) b.write(r);
      }
    }
    final out = b.toString().split(sep);
    if (out.length != lines.length) return List.filled(lines.length, null);
    return [for (var i = 0; i < lines.length; i++) nonLatin(lines[i]) && out[i].trim().isNotEmpty ? out[i].trim() : null];
  }

  static String? _romanLang(String? lang, List<String> lines) {
    if (lang != null && romanized.contains(lang.split(RegExp('[-_]')).first.toLowerCase())) return lang;
    final tally = <String, int>{};
    for (final l in lines) {
      final s = scriptLanguage(l);
      if (s != null) tally[s] = (tally[s] ?? 0) + 1;
    }
    if (tally.isEmpty) return null;
    return (tally.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }
}

/// Letters outside the Latin script (kana, hangul, Cyrillic, …).
bool nonLatin(String s) {
  for (final r in s.runes) {
    final isLetter = RegExp(r'\p{L}', unicode: true).hasMatch(String.fromCharCode(r));
    if (!isLetter) continue;
    final latin = r <= 0x024F || (r >= 0x1E00 && r <= 0x1EFF) || (r >= 0x2C60 && r <= 0x2C7F) || (r >= 0xA720 && r <= 0xA7FF) || (r >= 0xFF21 && r <= 0xFF5A);
    if (!latin) return true;
  }
  return false;
}

/// The language a line's script points to.
String? scriptLanguage(String s) {
  bool has(List<(int, int)> ranges) => s.runes.any((c) => ranges.any((r) => c >= r.$1 && c <= r.$2));
  const table = <(List<(int, int)>, String)>[
    ([(0x3040, 0x309F), (0x30A0, 0x30FF), (0x31F0, 0x31FF), (0xFF66, 0xFF9F)], 'ja'),
    ([(0xAC00, 0xD7AF), (0x1100, 0x11FF), (0x3130, 0x318F)], 'ko'),
    ([(0x4E00, 0x9FFF), (0x3400, 0x4DBF), (0xF900, 0xFAFF)], 'zh'),
    ([(0x0400, 0x04FF), (0x0500, 0x052F)], 'ru'),
    ([(0x0900, 0x097F)], 'hi'),
    ([(0x0600, 0x06FF), (0x0750, 0x077F)], 'ar'),
    ([(0x0E00, 0x0E7F)], 'th'),
    ([(0x0370, 0x03FF)], 'el'),
    ([(0x0590, 0x05FF)], 'he'),
  ];
  for (final (ranges, lang) in table) {
    if (has(ranges)) return lang;
  }
  return null;
}
