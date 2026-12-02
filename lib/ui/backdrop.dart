// Now playing's background: the cover's colours flowing into each other, slowly
// drifting and breathing with the music, the way Apple Music's player looks.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../palette.dart';

class FlowingBackdrop extends StatefulWidget {
  final String? coverUrl;

  /// Moves while music plays; holds still when paused.
  final bool playing;

  const FlowingBackdrop({super.key, required this.coverUrl, required this.playing});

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
        // Keeps white text readable over bright covers.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x22000000), Color(0x44000000), Color(0x88000000)],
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
