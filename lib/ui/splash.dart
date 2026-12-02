import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The opening, as on the desktop app: the logo lands on a liquid-glass drop with a
/// spring, catches a sweep of light, then lifts away and hands over to [next].
class Splash extends StatefulWidget {
  final Widget next;

  const Splash({super.key, required this.next});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900));
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _spring(double t) {
    t = t.clamp(0.0, 1.0).toDouble();
    return 1 - math.exp(-6 * t) * math.cos(9 * t);
  }

  static double _easeIn(double t) {
    t = t.clamp(0.0, 1.0).toDouble();
    return t * t * t;
  }

  static double _easeOut(double t) {
    t = t.clamp(0.0, 1.0).toDouble();
    return 1 - math.pow(1 - t, 3).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.next),
        if (!_done)
          Positioned.fill(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value * 1.9;
              final out = ((t - 1.25) / 0.65).clamp(0.0, 1.0).toDouble();
              final veil = 1 - _easeOut(out);
              final size = math.min(MediaQuery.of(context).size.width * 0.36, 168.0);
              final lift = 1 + 0.18 * _easeIn(out);
              final drop = size * 0.92 * (0.55 + 0.45 * _spring(t / 0.9)) * lift;
              final dropAlpha = (t / 0.25).clamp(0.0, 1.0).toDouble() * veil;
              final s = _spring((t - 0.08) / 0.85) * lift;
              final iconAlpha = ((t - 0.05) / 0.3).clamp(0.0, 1.0).toDouble() * veil;
              final ripple = ((t - 0.15) / 0.9).clamp(0.0, 1.0).toDouble();
              final nameAlpha = ((t - 0.45) / 0.35).clamp(0.0, 1.0).toDouble() * veil;
              final sweep = (t - 0.45) / 0.6;
              return IgnorePointer(
                ignoring: veil < 0.05,
                child: ColoredBox(
                  color: Brand.background.withAlpha((veil * 255).round()),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Coloured light behind the glass.
                      Transform.translate(
                        offset: Offset(-size * 0.35, -size * 0.2),
                        child: _glow(Brand.violet, size * 2.4, 0.30 * _easeOut(t / 0.8) * veil),
                      ),
                      Transform.translate(
                        offset: Offset(size * 0.45, size * 0.3),
                        child: _glow(Brand.teal, size * 2.1, 0.20 * _easeOut(t / 0.8) * veil),
                      ),
                      // The ripple of the glass's edge as it lands.
                      if (ripple > 0 && ripple < 1)
                        Container(
                          width: drop * 2 * (1 + 0.9 * _easeOut(ripple)),
                          height: drop * 2 * (1 + 0.9 * _easeOut(ripple)),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withAlpha((0.35 * (1 - ripple) * veil * 255).round()), width: 1.5),
                          ),
                        ),
                      // The glass drop.
                      Opacity(
                        opacity: dropAlpha,
                        child: ClipOval(
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                            child: Container(
                              width: drop * 2,
                              height: drop * 2,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Colors.white.withAlpha(46), Colors.white.withAlpha(10), Colors.white.withAlpha(30)],
                                ),
                                border: Border.all(color: Colors.white.withAlpha(115), width: 1.2),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // The logo, with a sweep of light across it.
                      if (s > 0.01 && iconAlpha > 0)
                        Opacity(
                          opacity: iconAlpha,
                          child: Transform.translate(
                            offset: Offset(0, -6 * _easeIn(out) * size / 100),
                            child: SizedBox(
                              width: size * s,
                              height: size * s,
                              child: ShaderMask(
                                blendMode: BlendMode.srcATop,
                                shaderCallback: (r) {
                                  final x = sweep.clamp(-0.5, 1.5).toDouble();
                                  final peak = (sweep >= 0 && sweep <= 1) ? 0.35 * (1 - (2 * sweep - 1).abs()) : 0.0;
                                  return LinearGradient(
                                    begin: Alignment(-1 + 2 * x - 0.6, -1),
                                    end: Alignment(-1 + 2 * x + 0.6, 1),
                                    colors: [Colors.transparent, Colors.white.withAlpha((peak * 255).round()), Colors.transparent],
                                  ).createShader(r);
                                },
                                child: Image.asset('assets/logo.png', fit: BoxFit.contain),
                              ),
                            ),
                          ),
                        ),
                      // The name under it.
                      Transform.translate(
                        offset: Offset(0, size * 0.5 + 40 + 8 * (1 - _easeOut(nameAlpha))),
                        child: Opacity(
                          opacity: nameAlpha,
                          child: const Text('Ytunes', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static Widget _glow(Color c, double size, double alpha) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [c.withAlpha((alpha.clamp(0.0, 1.0) * 255).round()), c.withAlpha(0)]),
      ),
    );
  }
}
