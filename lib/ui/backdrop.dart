// Now playing's background: the cover's colours flowing into each other, slowly
// drifting and breathing with the music, the way Apple Music's player looks.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

import '../palette.dart';

class FlowingBackdrop extends StatefulWidget {
  final String? coverUrl;

  /// Moves while music plays; holds still when paused.
  final bool playing;

  /// How dark the scrim over it is, 0 to 1.
  final double dim;

  const FlowingBackdrop({super.key, required this.coverUrl, required this.playing, this.dim = 0.55});

  @override
  State<FlowingBackdrop> createState() => _FlowingBackdropState();
}

class _FlowingBackdropState extends State<FlowingBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(seconds: 40));
  CoverPalette _palette = CoverPalette.fallback;
  String? _for;

  @override
  void initState() {
    super.initState();
    _load();
    _sync();
  }

  @override
  void didUpdateWidget(FlowingBackdrop old) {
    super.didUpdateWidget(old);
    if (old.coverUrl != widget.coverUrl) _load();
    _sync();
  }

  void _sync() {
    if (widget.playing && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!widget.playing && _clock.isAnimating) {
      _clock.stop();
    }
  }

  Future<void> _load() async {
    final url = widget.coverUrl;
    _for = url;
    final p = await CoverPalette.of(url);
    if (!mounted || _for != url) return;
    setState(() => _palette = p);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 1200),
          child: RepaintBoundary(
            key: ValueKey(_palette),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.mirror),
              child: AnimatedBuilder(
                animation: _clock,
                builder: (context, _) => CustomPaint(painter: _FlowPainter(_palette.colors, _clock.value)),
              ),
            ),
          ),
        ),
        // Keeps white text readable over bright covers; the theme says how dark.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withAlpha((widget.dim * 0.35 * 255).round()),
                Colors.black.withAlpha((widget.dim * 0.6 * 255).round()),
                Colors.black.withAlpha((widget.dim * 255).round().clamp(0, 230)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FlowPainter extends CustomPainter {
  final List<Color> colors;
  final double t;

  _FlowPainter(this.colors, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.first);
    final a = t * 2 * math.pi;
    final big = math.max(size.width, size.height);
    // Each blob wanders on its own slow figure, at its own pace.
    final blobs = <(Color, double, double, double, double, double)>[
      (colors[1], 0.25, 0.20, 1.0, 0.0, 0.75),
      (colors[2], 0.80, 0.30, 2.0, 1.3, 0.70),
      (colors[3], 0.30, 0.80, 1.0, 2.6, 0.80),
      (colors[4], 0.75, 0.75, 3.0, 4.0, 0.65),
      (colors[2], 0.50, 0.50, 2.0, 5.1, 0.55),
    ];
    for (final (c, x, y, speed, phase, r) in blobs) {
      final cx = size.width * (x + 0.18 * math.sin(a * speed + phase));
      final cy = size.height * (y + 0.14 * math.cos(a * speed * 0.8 + phase));
      final radius = big * r * (0.85 + 0.15 * math.sin(a * speed * 1.3 + phase));
      final paint = Paint()
        ..shader = ui.Gradient.radial(Offset(cx, cy), radius, [c, c.withAlpha(0)], const [0.0, 1.0]);
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) => old.t != t || old.colors != colors;
}


/// Now Playing's background as the theme has it: the cover's colours flowing
/// (kawarp), the cover blurred still, the cover full-bleed, a solid colour, or the accent.
class ThemedBackdrop extends StatelessWidget {
  final String? coverUrl;
  final String? bigCoverUrl;
  final bool playing;

  const ThemedBackdrop({super.key, required this.coverUrl, required this.bigCoverUrl, required this.playing});

  @override
  Widget build(BuildContext context) {
    final t = Look.instance.theme;
    final dim = t.npDim.clamp(0.15, 0.9).toDouble();
    Widget scrim(double a) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black.withAlpha((a * 0.5 * 255).round()), Colors.black.withAlpha((a * 255).round().clamp(0, 235))],
            ),
          ),
        );
    switch (t.background) {
      case 'cover_static':
        return Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Colors.black),
          if (bigCoverUrl != null)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.mirror),
              child: Image.network(bigCoverUrl!, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox()),
            ),
          scrim(dim),
        ]);
      case 'cover_fullbleed':
        return Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Colors.black),
          if (bigCoverUrl != null)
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
          scrim(dim),
        ]);
      case 'solid':
        return ColoredBox(color: Color(t.solid ?? 0xFF000000));
      case 'accent_gradient':
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(Brand.violet, Colors.black, 0.35)!, Color(t.solid ?? 0xFF0C0A0E)],
            ),
          ),
        );
      default:
        return FlowingBackdrop(coverUrl: coverUrl, playing: playing, dim: dim);
    }
  }
}
