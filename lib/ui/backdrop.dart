// The app's background, as the desktop Ytunes paints it (src/ui/shell.rs `background`):
// the playing song's cover behind every page, in the way the theme says (its colours
// flowing, the cover blurred and still, a gradient of its colour, or the theme's solid
// colour with a glow of it), at the theme's brightness, darkened toward the bottom so
// text reads, and crossfading to the next song's over the theme's time. Now Playing has
// the same, brighter. With no song, the pages are black (or light).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../palette.dart';
import '../player.dart';
import '../settings.dart';
import '../theme.dart';

/// One clock for every flowing background, so the pages and Now Playing move together.
/// It runs only while music plays.
class BackdropClock extends ChangeNotifier {
  BackdropClock._() {
    _ticker = Ticker((d) {
      _seconds = _base + (d - _since).inMicroseconds / 1e6;
      notifyListeners();
    });
    final p = PlayerController.instance;
    p.addListener(() => _follow(p.isPlaying));
    _follow(p.isPlaying);
  }
  static final BackdropClock instance = BackdropClock._();

  late final Ticker _ticker;
  double _seconds = 0;
  double _base = 0;
  Duration _since = Duration.zero;

  double get seconds => _seconds;

  void _follow(bool playing) {
    if (playing && !_ticker.isActive) {
      _base = _seconds;
      _since = Duration.zero;
      _ticker.start();
    } else if (!playing && _ticker.isActive) {
      _ticker.stop();
    }
  }
}

/// The cover the backgrounds follow: the current song's, restored one included.
String? backdropCover() {
  final t = PlayerController.instance.current;
  return t == null ? null : (t.art(226) ?? t.thumb);
}

String? backdropBigCover() {
  final t = PlayerController.instance.current;
  return t == null ? null : (t.art(544) ?? t.thumb);
}

/// The cover's colours, more saturated by [saturation] (the theme's, 1 = as they are).
List<Color> _saturate(List<Color> colors, double saturation) => [
      for (final c in colors)
        () {
          final h = HSLColor.fromColor(c);
          return h.withSaturation((h.saturation * saturation).clamp(0.0, 1.0).toDouble()).toColor();
        }(),
    ];

/// The cover's colours drifting into each other.
class _Flow extends StatefulWidget {
  final String? cover;
  final double saturation;
  final double speed;
  final double intensity;

  const _Flow({required this.cover, required this.saturation, required this.speed, required this.intensity});

  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  CoverPalette? _palette;

  @override
  void initState() {
    super.initState();
    CoverPalette.of(widget.cover).then((p) {
      if (mounted) setState(() => _palette = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    if (p == null) return const SizedBox.expand();
    final colors = _saturate(p.colors, widget.saturation);
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.mirror),
      child: ListenableBuilder(
        listenable: BackdropClock.instance,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _FlowPainter(colors, BackdropClock.instance.seconds / 40 * widget.speed.clamp(0.3, 3.0), widget.intensity),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  final List<Color> colors;
  final double t;
  final double intensity;

  _FlowPainter(this.colors, this.t, this.intensity);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.first);
    final a = t * 2 * math.pi;
    final big = math.max(size.width, size.height);
    final k = intensity.clamp(0.2, 1.2);
    // Each blob wanders on its own slow figure, at its own pace.
    final blobs = <(Color, double, double, double, double, double)>[
      (colors[1], 0.25, 0.20, 1.0, 0.0, 0.75),
      (colors[2], 0.80, 0.30, 2.0, 1.3, 0.70),
      (colors[3], 0.30, 0.80, 1.0, 2.6, 0.80),
      (colors[4], 0.75, 0.75, 3.0, 4.0, 0.65),
      (colors[2], 0.50, 0.50, 2.0, 5.1, 0.55),
    ];
    for (final (c, x, y, speed, phase, r) in blobs) {
      final cx = size.width * (x + 0.18 * k * math.sin(a * speed + phase));
      final cy = size.height * (y + 0.14 * k * math.cos(a * speed * 0.8 + phase));
      final radius = big * r * (0.85 + 0.15 * math.sin(a * speed * 1.3 + phase));
      final paint = Paint()..shader = ui.Gradient.radial(Offset(cx, cy), radius, [c, c.withAlpha(0)], const [0.0, 1.0]);
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) => old.t != t || old.colors != colors;
}

/// The cover itself, blurred and still, a little larger than the screen.
class _StillCover extends StatelessWidget {
  final String url;
  final double saturation;

  const _StillCover({required this.url, required this.saturation});

  @override
  Widget build(BuildContext context) {
    final s = saturation.clamp(0.0, 3.0).toDouble();
    // A saturation matrix (Rec. 709 weights).
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final m = <double>[
      r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0,
      r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0,
      r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(m),
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 50, sigmaY: 50, tileMode: TileMode.mirror),
        child: Transform.scale(
          scale: 1.2,
          child: Image.network(url, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox()),
        ),
      ),
    );
  }
}

/// The cover's most vivid colour, for gradients and glows.
class _CoverGlow extends StatefulWidget {
  final String? cover;
  final Widget Function(Color c) builder;

  const _CoverGlow({required this.cover, required this.builder});

  @override
  State<_CoverGlow> createState() => _CoverGlowState();
}

class _CoverGlowState extends State<_CoverGlow> {
  Color? _c;

  @override
  void initState() {
    super.initState();
    CoverPalette.of(widget.cover).then((p) {
      Color? best;
      var score = -1.0;
      for (final c in p.colors) {
        final h = HSLColor.fromColor(c);
        final s = h.saturation * (1 - (h.lightness - 0.5).abs());
        if (s > score) {
          score = s;
          best = c;
        }
      }
      if (mounted) setState(() => _c = best);
    });
  }

  @override
  Widget build(BuildContext context) => _c == null ? const SizedBox.expand() : widget.builder(_c!);
}

/// The art layer alone (no shade), for [cover] in [mode].
Widget _art(AppThemeData t, String mode, String? cover, String? bigCover, {required bool pages}) {
  final base = Color(Brand.light ? (t.solidLight ?? 0xFFF6F4F8) : t.pageColor);
  if (cover == null) return ColoredBox(color: Brand.light ? const Color(0xFFF6F4F8) : Colors.black);
  switch (mode) {
    case 'solid':
      // The theme's own colour, with the song's colour glowing softly from the top.
      return Stack(fit: StackFit.expand, children: [
        ColoredBox(color: base),
        _CoverGlow(
          cover: cover,
          builder: (c) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: const Alignment(-0.4, -1.1), radius: 1.3, colors: [c.withAlpha(pages ? 70 : 110), c.withAlpha(0)]),
            ),
          ),
        ),
      ]);
    case 'accent_gradient':
      return Stack(fit: StackFit.expand, children: [
        ColoredBox(color: base),
        _CoverGlow(
          cover: cover,
          builder: (c) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withAlpha(pages ? 90 : 140), c.withAlpha(0)]),
            ),
          ),
        ),
      ]);
    case 'cover_static':
    case 'cover_fullbleed':
      return _StillCover(url: bigCover ?? cover, saturation: t.saturation * 0.9);
    default:
      return _Flow(cover: cover, saturation: (t.saturation * 0.9).clamp(0.6, 2.2).toDouble(), speed: t.speed, intensity: t.intensity);
  }
}

/// The background behind the pages: Home, New, Library, Search and what they open.
class AppBackdrop extends StatelessWidget {
  final Widget child;

  const AppBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PlayerController.instance, Look.instance, Settings.instance]),
      builder: (context, _) {
        final t = Look.instance.theme;
        final cover = backdropCover();
        // The desktop pages' own background where the theme gives one; flowing themes
        // keep flowing behind the pages too.
        final mode = switch (t.pageBg) {
          'static' => 'cover_static',
          'accent' => 'accent_gradient',
          _ => t.background,
        };
        final light = Brand.light;
        final dim = (t.pageDim * Settings.instance.bgBrightness).clamp(0.12, 1.0).toDouble();
        final art = mode != 'solid' && cover != null;
        return Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: light ? Color(t.solidLight ?? 0xFFF6F4F8) : Colors.black)),
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: (t.crossfade.clamp(1.0, 2.5) * 1600).round()),
                  switchInCurve: Curves.easeInOut,
                  switchOutCurve: Curves.easeInOut,
                  layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
                  child: KeyedSubtree(
                    key: ValueKey('$cover|${t.id}|$mode|$light'),
                    child: _art(t, mode, cover, backdropBigCover(), pages: true),
                  ),
                ),
              ),
            ),
            // The theme's brightness for the art behind pages…
            if (art && !light) Positioned.fill(child: ColoredBox(color: Colors.black.withAlpha(((1 - dim) * 255).round()))),
            // …then darker toward the bottom so text reads (light: a white wash instead).
            if (cover != null && !light && mode != 'solid')
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1F000000), Color(0x8C000000)]),
                  ),
                ),
              ),
            if (cover != null && light && mode != 'solid')
              Positioned.fill(child: ColoredBox(color: Colors.white.withAlpha(((1 - 43 / 255 / Settings.instance.bgBrightness).clamp(0.55, 0.95) * 255).round()))),
            Positioned.fill(child: child),
          ],
        );
      },
    );
  }
}

/// Now Playing's background: the same art at the theme's Now Playing brightness, the
/// cover full-bleed for themes that show it so.
class ThemedBackdrop extends StatelessWidget {
  final String? coverUrl;
  final String? bigCoverUrl;
  final bool playing;

  const ThemedBackdrop({super.key, required this.coverUrl, required this.bigCoverUrl, required this.playing});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Look.instance,
      builder: (context, _) {
        final t = Look.instance.theme;
        final mode = t.background;
        final dim = t.npDim.clamp(0.15, 0.9).toDouble();
        Widget art;
        if (mode == 'cover_fullbleed' && bigCoverUrl != null) {
          art = Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Colors.black),
            Align(
              alignment: Alignment.topCenter,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Colors.white, Colors.transparent],
                  stops: [0, 0.45, 0.85],
                ).createShader(r),
                child: Image.network(bigCoverUrl!, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox()),
              ),
            ),
          ]);
        } else {
          art = _art(t, mode, coverUrl, bigCoverUrl, pages: false);
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            RepaintBoundary(
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: (t.crossfade.clamp(1.0, 2.5) * 1600).round()),
                switchInCurve: Curves.easeInOut,
                switchOutCurve: Curves.easeInOut,
                layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
                child: KeyedSubtree(key: ValueKey('$coverUrl|${t.id}'), child: art),
              ),
            ),
            if (mode != 'solid')
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withAlpha((dim * 0.5 * 255).round()), Colors.black.withAlpha((dim * 255).round().clamp(0, 235))],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
