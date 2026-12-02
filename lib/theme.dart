import 'dart:ui';

import 'package:flutter/material.dart';

import 'settings.dart';

/// Ytunes' colours, the same as the desktop app's.
class Brand {
  static const violet = Color(0xFF8B6CFF);
  static const teal = Color(0xFF22D3EE);
  static const pink = Color(0xFFFF3EA5);
  static const background = Color(0xFF0D0B16);
  static const surface = Color(0xFF17142A);
  static const textDim = Color(0xFFB6AFC9);
  static const accentText = Color(0xFFB39DFF);
  static const fill = Color(0x1FFFFFFF);
  static const divider = Color(0x1AFFFFFF);

  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [violet, teal],
  );
}

ThemeData ytunesTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.violet,
    brightness: Brightness.dark,
  ).copyWith(primary: Brand.violet, secondary: Brand.teal, surface: Brand.background);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.background,
    sliderTheme: const SliderThemeData(
      activeTrackColor: Brand.violet,
      inactiveTrackColor: Color(0x33FFFFFF),
      thumbColor: Colors.white,
      trackHeight: 3,
    ),
  );
}

/// A frosted glass panel: blurred backdrop, faint white fill and a bright rim.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius radius;
  final double blur;
  final double opacity;
  final EdgeInsetsGeometry? padding;

  const Glass({super.key, required this.child, this.radius = const BorderRadius.all(Radius.circular(22)), this.blur = 24, this.opacity = 0.10, this.padding});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: Settings.instance, builder: (context, _) => _glass());
  }

  Widget _glass() {
    // Settings › Appearance › Transparency: 0.5 is the designed look; clearer has less
    // white and less blur, more frosted has more of both and a dark backing.
    final t = Settings.instance.transparency;
    final tint = opacity * 2 * (1 - t);
    final blur = this.blur * (0.2 + 1.6 * (1 - t));
    final dark = t < 0.5 ? ((0.5 - t) * 1.1 * 255).round() : 0;
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          color: Colors.black.withAlpha(dark),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withAlpha((tint * 1.6 * 255).round().clamp(0, 255)),
                  Colors.white.withAlpha((tint * 0.6 * 255).round().clamp(0, 255)),
                ],
              ),
              border: Border.all(color: Colors.white.withAlpha((46 * (1.3 - t * 0.6)).round()), width: 1),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A soft violet and teal glow behind a screen.
class Aurora extends StatelessWidget {
  final Widget child;
  final Color? tint;

  const Aurora({super.key, required this.child, this.tint});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: Brand.background)),
        Positioned(
          left: -120,
          top: -140,
          child: _blob(tint ?? Brand.violet, 360, 0.35),
        ),
        Positioned(
          right: -140,
          bottom: -120,
          child: _blob(Brand.teal, 340, 0.22),
        ),
        Positioned.fill(child: child),
      ],
    );
  }

  static Widget _blob(Color c, double size, double alpha) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [c.withAlpha((alpha * 255).round()), c.withAlpha(0)]),
        ),
      ),
    );
  }
}
