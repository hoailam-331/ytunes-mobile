import 'dart:ui';

import 'package:flutter/material.dart';

import 'palette.dart';
import 'settings.dart';
import 'themes_data.dart';

/// Ytunes' colours: the chosen theme's accent and background, dark or light.
class Brand {
  static const teal = Color(0xFF22D3EE);
  static const pink = Color(0xFFFF3EA5);
  static const defaultAccent = Color(0xFF8B6CFF);

  static bool get light => Look.instance.light;

  /// The theme's accent (or the cover's, for themes that take it from there).
  static Color get violet => Look.instance.accent;

  /// The accent as text and icons: lighter on dark, darker on light.
  static Color get accentText {
    final a = violet;
    final hsl = HSLColor.fromColor(a);
    if (light) return hsl.withLightness((hsl.lightness).clamp(0.25, 0.45).toDouble()).toColor();
    return hsl.withLightness((hsl.lightness + 0.12).clamp(0.62, 0.86).toDouble()).toColor();
  }

  /// Text and icons on the accent.
  static Color get onAccent => violet.computeLuminance() > 0.55 ? Colors.black : Colors.white;

  static Color get background => light ? Color(Look.instance.theme.solidLight ?? 0xFFF6F4F8) : Color(Look.instance.theme.pageColor);
  static Color get surface => light ? const Color(0xFFFFFFFF) : const Color(0xFF1A1726);
  static Color get groupedBackground => light ? const Color(0xFFF0EEF3) : const Color(0xFF0B0913);
  static Color get sheet => light ? const Color(0xFFF8F7FA) : const Color(0xFF1C1830);
  static Color get text => light ? const Color(0xFF16141A) : const Color(0xFFF2F0F5);
  static Color get textDim => light ? const Color(0xFF6A6572) : const Color(0xFFB6AFC9);
  static Color get fill => light ? const Color(0x14000000) : const Color(0x1FFFFFFF);
  static Color get divider => light ? const Color(0x1F000000) : const Color(0x1AFFFFFF);

  static LinearGradient get gradient => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [violet, teal]);
}

/// The look in use: the theme, its accent, light or dark, and the text size.
class Look extends ChangeNotifier {
  Look._();
  static final Look instance = Look._();

  AppThemeData theme = themePresets.first;
  bool light = false;
  Color? _coverAccent;

  Color get accent {
    final o = Settings.instance.accentOverride;
    if (o != null) return Color(o);
    if (theme.accentFromCover || theme.accent == null) return _coverAccent ?? Brand.defaultAccent;
    return Color(theme.accent!);
  }

  String? get fontFamily => Settings.instance.font.isNotEmpty ? (Settings.instance.font == 'system' ? null : Settings.instance.font) : theme.font;

  /// Picks up Settings' theme, appearance and accent.
  void refresh() {
    theme = themePresets.firstWhere((t) => t.id == Settings.instance.themeId, orElse: () => themePresets.first);
    final mode = Settings.instance.appearance;
    light = mode == 'light' || (mode == 'system' && WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light);
    notifyListeners();
  }

  /// For themes that take their accent from the cover: the song's most vivid colour.
  Future<void> coverChanged(String? url) async {
    if (!theme.accentFromCover && theme.accent != null) return;
    final p = await CoverPalette.of(url);
    Color? best;
    var score = -1.0;
    for (final c in p.colors) {
      final h = HSLColor.fromColor(c);
      final s = h.saturation * (1 - (h.lightness - 0.55).abs());
      if (s > score) {
        score = s;
        best = c;
      }
    }
    if (best == null || best == _coverAccent) return;
    _coverAccent = best;
    notifyListeners();
  }
}

/// One of the desktop app's themes, as much of it as a phone shows: the accent, the
/// Now Playing background, how lyrics look, the cover's corners and the font.
class AppThemeData {
  final String id;
  final String name;
  final String blurb;
  final String creators;
  final int? accent;
  final bool accentFromCover;

  /// kawarp (flowing cover colours), cover_static, cover_fullbleed, solid, accent_gradient.
  final String background;

  /// What the desktop app shows behind its pages: same as Now Playing, static, accent, solid.
  final String pageBg;

  /// How bright the art is behind the pages (the desktop's page_dim, 0–1).
  final double pageDim;

  /// How fast and how much the flowing colours move.
  final double speed;
  final double intensity;

  /// Seconds the colours take to change to the next song's.
  final double crossfade;
  final int? solid;
  final int? solidLight;
  final double npDim;
  final double saturation;
  final double dimAlpha;
  final double blurStep;
  final double upcomingAlpha;
  final double glow;
  final double rise;
  final bool bold;
  final double lyricScale;
  final bool duet;
  final double coverRadius;
  final String? font;
  final String? cover;

  const AppThemeData({
    required this.id,
    required this.name,
    required this.blurb,
    required this.creators,
    required this.accent,
    required this.accentFromCover,
    required this.background,
    required this.pageBg,
    required this.pageDim,
    required this.speed,
    required this.intensity,
    required this.crossfade,
    required this.solid,
    required this.solidLight,
    required this.npDim,
    required this.saturation,
    required this.dimAlpha,
    required this.blurStep,
    required this.upcomingAlpha,
    required this.glow,
    required this.rise,
    required this.bold,
    required this.lyricScale,
    required this.duet,
    required this.coverRadius,
    required this.font,
    required this.cover,
  });

  /// The pages' background in dark mode.
  int get pageColor => solid ?? 0xFF030303;
}

ThemeData ytunesTheme() {
  final light = Brand.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.violet,
    brightness: light ? Brightness.light : Brightness.dark,
  ).copyWith(primary: Brand.violet, onPrimary: Brand.onAccent, secondary: Brand.teal, surface: Brand.background, onSurface: Brand.text);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: Look.instance.fontFamily,
    scaffoldBackgroundColor: Brand.background,
    sliderTheme: SliderThemeData(
      activeTrackColor: Brand.violet,
      inactiveTrackColor: Brand.fill,
      thumbColor: light ? Brand.violet : Colors.white,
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
        Positioned.fill(child: ColoredBox(color: Brand.background)),
        Positioned(
          left: -120,
          top: -140,
          child: _blob(tint ?? Brand.violet, 360, Brand.light ? 0.18 : 0.35),
        ),
        Positioned(
          right: -140,
          bottom: -120,
          child: _blob(Look.instance.theme.accentFromCover ? Brand.violet : Brand.teal, 340, Brand.light ? 0.10 : 0.22),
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
