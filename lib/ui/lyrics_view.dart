// Lyrics as the desktop Ytunes sings them, laid out like Apple Music: big bold lines on
// the left (a second singer's on the right), the line being sung lit word by word
// (each word filling and lifting as it's sung) or swept left to right when only lines
// are timed, background vocals smaller underneath, romanization and translation under
// each line, the other lines dimmed and blurred by distance, three dots breathing
// through the breaks. Tap a line to jump there; the sliders button picks the source,
// translation, romanization and timing.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../player.dart';
import '../theme.dart';
import '../settings.dart';
import '../strings.dart';
import 'cover_flow.dart';

class LyricsView extends StatefulWidget {
  final Lyrics lyrics;
  final bool loading;

  const LyricsView({super.key, required this.lyrics, required this.loading});

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  int _active = -2;
  DateTime _userScrolled = DateTime.fromMillisecondsSinceEpoch(0);
  /// The sung moment (ms), on the shared 30-a-second clock: only the lines being sung
  /// rebuild with it; the list rebuilds when the lines being sung change.
  final ValueNotifier<int> _pos = ValueNotifier(0);
  String _activeKey = '';
  int _current = -1;

  @override
  void initState() {
    super.initState();
    BackdropClock.instance.addListener(_tick);
    PlayerController.instance.addListener(_tick);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
  }

  void _tick() {
    final l = widget.lyrics;
    if (!l.synced || l.lines.isEmpty || !mounted) return;
    final p = PlayerController.instance;
    final pos = p.lyricMs() + p.lyricsOffset;
    _pos.value = pos;
    final current = _lineAt(l, pos);
    final active = StringBuffer('$current');
    for (var i = 0; i < l.lines.length; i++) {
      final line = l.lines[i];
      if (i != current && line.parts.isNotEmpty && pos >= line.start && pos < line.end) active.write(',$i');
    }
    final key = active.toString();
    if (key != _activeKey) {
      _activeKey = key;
      _current = current;
      setState(() {});
    }
    // Scroll a moment ahead of the voice, as Apple Music does, so the next line is
    // already in place when it starts.
    _follow(_lineAt(l, pos + 260), l.lines.length);
  }

  static int _lineAt(Lyrics l, int pos) {
    var current = -1;
    for (var i = 0; i < l.lines.length; i++) {
      if (l.lines[i].start <= pos) current = i;
    }
    return current;
  }

  @override
  void didUpdateWidget(LyricsView old) {
    super.didUpdateWidget(old);
    if (!identical(old.lyrics, widget.lyrics)) {
      _active = -2;
      _first = true;
      _activeKey = '';
      _keys.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
    }
  }

  @override
  void dispose() {
    BackdropClock.instance.removeListener(_tick);
    PlayerController.instance.removeListener(_tick);
    _pos.dispose();
    _resume?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  bool _first = true;
  Timer? _resume;

  /// Keeps line [i] in view. Lines far away aren't built yet, so it first jumps toward
  /// them a screen at a time (a frame each) until the line exists, then glides to it.
  void _follow(int i, int count) {
    if (i == _active || !_scroll.hasClients) return;
    if (DateTime.now().difference(_userScrolled) < const Duration(seconds: 3)) return;
    final target = i < 0 ? 0 : i;
    final ctx = _keys[target]?.currentContext;
    if (ctx == null) {
      final pos = _scroll.position;
      int? nearest;
      for (final e in _keys.entries) {
        if (e.value.currentContext == null) continue;
        if (nearest == null || (e.key - target).abs() < (nearest - target).abs()) nearest = e.key;
      }
      final to = nearest == null
          ? pos.maxScrollExtent * target / (count == 0 ? 1 : count)
          : pos.pixels + (target > nearest ? 1 : -1) * pos.viewportDimension * 0.9;
      _scroll.jumpTo(to.clamp(0.0, pos.maxScrollExtent).toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow(i, count);
      });
      return;
    }
    _active = i;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.26,
      duration: _first ? Duration.zero : const Duration(milliseconds: 700),
      curve: Curves.easeOutQuart,
    );
    _first = false;
  }

  /// After the listener scrolls by hand, follow the song again three seconds later.
  void _userScroll() {
    _userScrolled = DateTime.now();
    _resume?.cancel();
    _resume = Timer(const Duration(milliseconds: 3100), () {
      if (!mounted) return;
      _active = -3;
      _tick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(child: _body(p)),
          if (p.lyricSources.isNotEmpty)
            Positioned(
              right: 14,
              top: 4,
              child: _ToolButton(icon: Icons.tune_rounded, onTap: () => showLyricsOptions(context)),
            ),
        ],
      ),
    );
  }

  Widget _body(PlayerController p) {
    final l = widget.lyrics;
    if (l.isEmpty) {
      return Center(
        child: widget.loading
            ? const CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5)
            : Padding(
                padding: const EdgeInsets.all(32),
                child: Text(tr('no_lyrics'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 17, fontWeight: FontWeight.w600)),
              ),
      );
    }
    if (!l.synced) return _plain(l, p);
    final player = p;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollUpdateNotification && n.dragDetails != null) _userScroll();
        return false;
      },
      child: Builder(
        builder: (context) {
          final current = _current;
          final activeSet = {for (final x in _activeKey.split(',')) int.tryParse(x) ?? -9};
          return ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.09, 0.84, 1],
            ).createShader(r),
            blendMode: BlendMode.dstIn,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(24, 80, 24, 320),
              itemCount: l.lines.length + 1,
              itemBuilder: (context, i) {
                if (i == l.lines.length) return _Credits(lyrics: l);
                final line = l.lines[i];
                final key = _keys.putIfAbsent(i, () => GlobalKey());
                final active = activeSet.contains(i);
                Widget child;
                if (line.instrumental) {
                  child = AnimatedSize(
                    duration: const Duration(milliseconds: 300),
                    alignment: Alignment.topLeft,
                    child: active
                        ? ValueListenableBuilder<int>(
                            valueListenable: _pos,
                            builder: (context, pos, _) => _Dots(progress: line.dur > 0 ? ((pos - line.start) / line.dur).clamp(0.0, 1.0).toDouble() : 0),
                          )
                        : const SizedBox(width: double.infinity, height: 0),
                  );
                } else {
                  final tr = i < p.lyricTranslations.length ? p.lyricTranslations[i] : null;
                  final ro = i < p.lyricRomanizations.length ? p.lyricRomanizations[i] : null;
                  child = RepaintBoundary(
                    child: _Line(
                      line: line,
                      active: active,
                      past: i < current && !active,
                      clock: _pos,
                      nextStart: i + 1 < l.lines.length ? l.lines[i + 1].start : line.start + 5000,
                      translation: Settings.instance.translateLyrics ? (tr ?? line.translation) : null,
                      romanization: Settings.instance.romanizeLyrics ? (line.romanization ?? ro) : null,
                    ),
                  );
                }
                return GestureDetector(
                  key: key,
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    player.seek(Duration(milliseconds: (line.start - p.lyricsOffset).clamp(0, 1 << 30).toInt()));
                    _userScrolled = DateTime.fromMillisecondsSinceEpoch(0);
                  },
                  child: child,
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _plain(Lyrics l, PlayerController p) {
    final lines = (l.plain ?? '').split('\n');
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 56, 24, 120),
      children: [
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lines[i], style: const TextStyle(fontSize: 26, height: 1.25, fontWeight: FontWeight.w800, color: Colors.white)),
                if (Settings.instance.romanizeLyrics && i < p.lyricRomanizations.length && p.lyricRomanizations[i] != null)
                  Text(p.lyricRomanizations[i]!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white.withAlpha(170))),
                if (Settings.instance.translateLyrics && i < p.lyricTranslations.length && p.lyricTranslations[i] != null)
                  Text(p.lyricTranslations[i]!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: Colors.white.withAlpha(140))),
              ],
            ),
          ),
        _Credits(lyrics: l),
      ],
    );
  }
}

// The theme sets the font, its weight and size.
TextStyle get _lineStyle {
  final t = Look.instance.theme;
  return TextStyle(
    fontFamily: Look.instance.fontFamily,
    fontSize: 31 * t.lyricScale,
    height: 1.22,
    fontWeight: t.bold ? FontWeight.w800 : FontWeight.w600,
    letterSpacing: -0.4,
    color: Colors.white,
  );
}

TextStyle get _bgStyle => _lineStyle.copyWith(fontSize: 21 * Look.instance.theme.lyricScale, fontWeight: FontWeight.w700);

/// One sung line: words lit as sung (or a sweep), background vocals, romanization and
/// translation; a second singer's on the right.
class _Line extends StatelessWidget {
  final LyricLine line;
  final bool active;
  final bool past;
  final ValueListenable<int> clock;
  final int nextStart;
  final String? translation;
  final String? romanization;

  const _Line({required this.line, required this.active, required this.past, required this.clock, required this.nextStart, this.translation, this.romanization});

  /// Words lit at the clock's moment while sung; fully lit once sung, unlit before.
  Widget _lit(List<LyricPart> parts, TextStyle style, bool right) {
    if (!active) return _Words(parts: parts, pos: past ? 1 << 40 : -1, style: style, right: right);
    return ValueListenableBuilder<int>(valueListenable: clock, builder: (context, pos, _) => _Words(parts: parts, pos: pos, style: style, right: right));
  }

  @override
  Widget build(BuildContext context) {
    final right = line.agent == 'v2' && Look.instance.theme.duet;
    final align = right ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final main = line.parts.where((p) => !p.bg).toList();
    final back = line.parts.where((p) => p.bg).toList();
    // Only the line is timed: spread its time over its words by their length, so it
    // still lights word by word, row after row.
    final timed = main.isNotEmpty ? main : _spread(line, nextStart);
    final Widget words = _lit(timed, _lineStyle, right);
    // The theme's dimming of lines not being sung (Apple Music's is deep).
    final d = Look.instance.theme.dimAlpha;
    final rest = (d >= 1 ? 0.55 : (0.18 + d * 0.65)).clamp(0.2, 0.6).toDouble();
    final dim = active ? 1.0 : (past ? rest * 0.8 : rest * Look.instance.theme.upcomingAlpha.clamp(0.7, 1.0).toDouble());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: AnimatedScale(
        scale: active ? 1.0 : 0.965,
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: dim,
          duration: const Duration(milliseconds: 350),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: align,
              children: [
                words,
                if (back.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Opacity(opacity: 0.8, child: _lit(back, _bgStyle, right)),
                  ),
                if (romanization != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(romanization!, textAlign: right ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white.withAlpha(185))),
                  ),
                if (translation != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(translation!, textAlign: right ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: Colors.white.withAlpha(150))),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line-timed line's words, each given a share of the line's time by its length.
List<LyricPart> _spread(LyricLine line, int nextStart) {
  final words = RegExp(r'\S+\s*').allMatches(line.text).map((m) => m.group(0)!).toList();
  if (words.isEmpty) return const [];
  // A timed line is sung over its whole time; otherwise over the gap to the next line,
  // less the breath before it, and no slower than about 0.6 s a syllable (so a long
  // break after the line doesn't stretch it out).
  final syllables = words.length;
  final span = line.dur > 0
      ? line.dur
      : math.min(((nextStart - line.start) * 0.9).round(), syllables * 600 + 400);
  final total = words.fold<int>(0, (s, w) => s + w.trim().length + 1);
  final out = <LyricPart>[];
  var at = line.start;
  for (final w in words) {
    final d = total == 0 ? 0 : (span * (w.trim().length + 1) / total).round();
    out.add(LyricPart(at, d, w));
    at += d;
  }
  return out;
}

/// Words made of timed parts, each filling from left to right and lifting a little as
/// it's sung; long held words glow.
class _Words extends StatelessWidget {
  final List<LyricPart> parts;
  final int pos;
  final TextStyle style;
  final bool right;

  const _Words({required this.parts, required this.pos, required this.style, required this.right});

  @override
  Widget build(BuildContext context) {
    // Parts into words, so a line only wraps between words.
    final words = <List<LyricPart>>[];
    var cur = <LyricPart>[];
    for (final p in parts) {
      cur.add(p);
      if (p.text.endsWith(' ') || p.text.endsWith('　')) {
        words.add(cur);
        cur = [];
      }
    }
    if (cur.isNotEmpty) words.add(cur);
    return Wrap(
      alignment: right ? WrapAlignment.end : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final w in words)
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (final p in w) _part(p)],
          ),
      ],
    );
  }

  Widget _part(LyricPart p) {
    final f = pos <= p.start ? 0.0 : (p.dur <= 0 || pos >= p.end ? 1.0 : (pos - p.start) / p.dur);
    final glow = p.dur > 1000 && f > 0 && f < 1;
    Widget t = Text(p.text, style: style);
    if (f <= 0) {
      t = Opacity(opacity: 0.42, child: t);
    } else if (f < 1) {
      t = ShaderMask(
        blendMode: BlendMode.modulate,
        shaderCallback: (r) => LinearGradient(
          colors: const [Colors.white, Colors.white, Color(0x6BFFFFFF), Color(0x6BFFFFFF)],
          stops: [0, f, (f + 0.12).clamp(0.0, 1.0).toDouble(), 1],
        ).createShader(r),
        child: t,
      );
    }
    if (glow) {
      t = DecoratedBox(
        decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.white.withAlpha((110 * Look.instance.theme.glow.clamp(0.15, 1.0) * (1 - (f - 0.5).abs() * 2)).round().clamp(0, 255)), blurRadius: 22)]),
        child: t,
      );
    }
    final r = Look.instance.theme.rise;
    final lift = f <= 0 ? 0.0 : (f >= 1 ? -r : -r * f);
    return Transform.translate(offset: Offset(0, lift), child: t);
  }
}

/// Where the lyrics come from and who wrote them, at the end.
class _Credits extends StatelessWidget {
  final Lyrics lyrics;

  const _Credits({required this.lyrics});

  @override
  Widget build(BuildContext context) {
    final lines = [
      if (lyrics.songwriters.isNotEmpty) '${tr('written_by')}: ${lyrics.songwriters.join(', ')}',
      '${tr('lyrics_from')} ${lyrics.credit ?? lyrics.source}',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) Text(l, style: TextStyle(color: Colors.white.withAlpha(120), fontSize: 13, fontWeight: FontWeight.w600))],
      ),
    );
  }
}

/// Three dots that fill one by one through a break, breathing a little.
class _Dots extends StatelessWidget {
  final double progress;

  const _Dots({required this.progress});

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0).toDouble();
    final breathe = 1 + 0.12 * (1 - ((p * 6) % 1 - 0.5).abs() * 2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Transform.scale(
        scale: p > 0.92 ? 1 - (p - 0.92) * 6 : breathe,
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withAlpha(((p * 3 - i).clamp(0.0, 1.0).toDouble() * 200 + 55).round()),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ToolButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withAlpha(36),
      shape: const CircleBorder(),
      child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 20, color: Colors.white))),
    );
  }
}

/// Languages lyrics can be translated into.
const lyricLanguages = {
  'vi': 'Tiếng Việt',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
  'zh-CN': '中文 (简体)',
  'zh-TW': '中文 (繁體)',
  'th': 'ไทย',
  'id': 'Bahasa Indonesia',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'pt': 'Português',
  'ru': 'Русский',
  'it': 'Italiano',
  'hi': 'हिन्दी',
};

/// The lyrics' options: source, translation, romanization, timing.
void showLyricsOptions(BuildContext context) {
  final p = PlayerController.instance;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => ListenableBuilder(
      listenable: Listenable.merge([p, Settings.instance]),
      builder: (context, _) {
        final s = Settings.instance;
        final off = p.lyricsOffset;
        Widget nudge(String label, int ms) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24), padding: const EdgeInsets.symmetric(vertical: 10)),
                  onPressed: () => p.nudgeLyrics(ms),
                  child: Text(label),
                ),
              ),
            );
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (context, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                child: Text(tr('lyrics'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Text(tr('lyrics_source').toUpperCase(), style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ),
              for (final l in p.lyricSources)
                ListTile(
                  dense: true,
                  title: Text(l.source, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  subtitle: Text(l.kindLabel, style: const TextStyle(color: Colors.white54)),
                  trailing: identical(l, p.lyrics) ? const Icon(Icons.check_rounded, color: Color(0xFFB39DFF)) : null,
                  onTap: () => p.chooseLyrics(l),
                ),
              const Divider(color: Colors.white12),
              SwitchListTile.adaptive(
                title: Text(tr('translate_lyrics')),
                value: s.translateLyrics,
                activeTrackColor: const Color(0xFF8B6CFF),
                onChanged: (v) {
                  s.update((s) => s.translateLyrics = v);
                  p.refreshLyricExtras();
                },
              ),
              if (s.translateLyrics)
                ListTile(
                  title: Text(tr('translate_to')),
                  trailing: DropdownButton<String>(
                    value: lyricLanguages.containsKey(s.translateTo) ? s.translateTo : null,
                    hint: Text(s.translateTo),
                    dropdownColor: Brand.sheet,
                    underline: const SizedBox(),
                    items: [for (final e in lyricLanguages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                    onChanged: (v) {
                      if (v == null) return;
                      s.update((s) => s.translateTo = v);
                      p.refreshLyricExtras();
                    },
                  ),
                ),
              SwitchListTile.adaptive(
                title: Text(tr('romanize_lyrics')),
                subtitle: Text(tr('romanize_desc'), style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
                value: s.romanizeLyrics,
                activeTrackColor: const Color(0xFF8B6CFF),
                onChanged: (v) {
                  s.update((s) => s.romanizeLyrics = v);
                  p.refreshLyricExtras();
                },
              ),
              const Divider(color: Colors.white12),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Row(children: [
                  Text(tr('lyrics_timing'), style: const TextStyle(fontSize: 16)),
                  const Spacer(),
                  Text('${off >= 0 ? '+' : ''}${(off / 1000).toStringAsFixed(1)} s', style: const TextStyle(color: Colors.white70)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 17),
                child: Row(children: [
                  nudge('−0.5', -500),
                  nudge('−0.1', -100),
                  nudge('0', 0),
                  nudge('+0.1', 100),
                  nudge('+0.5', 500),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(tr('lyrics_timing_desc'), style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
              ),
            ],
          ),
        );
      },
    ),
  );
}
