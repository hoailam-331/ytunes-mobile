// Settings pages for the look, the language and the sound: the desktop app's 34
// themes with their covers, the 21 languages, and the equalizer.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../native_audio.dart';
import '../player.dart';
import '../settings.dart';
import '../strings.dart';
import '../theme.dart';
import '../themes_data.dart';

class _Page extends StatelessWidget {
  final String title;
  final Widget child;

  const _Page({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.groupedBackground,
      appBar: AppBar(
        backgroundColor: Brand.groupedBackground,
        foregroundColor: Brand.text,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        centerTitle: true,
      ),
      body: child,
    );
  }
}

/// The 34 themes as cards with their covers; tap one to use it.
class ThemePickerPage extends StatelessWidget {
  const ThemePickerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => _Page(
        title: tr('theme'),
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 40),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.98),
          itemCount: themePresets.length,
          itemBuilder: (context, i) {
            final t = themePresets[i];
            final on = Settings.instance.themeId == t.id;
            final accent = t.accent == null ? Brand.defaultAccent : Color(t.accent!);
            return GestureDetector(
              onTap: () => Settings.instance.update((s) => s.themeId = t.id),
              onLongPress: () => _about(context, t),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  color: Brand.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: on ? Brand.violet : Colors.transparent, width: 2.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: 1.6,
                      child: t.cover != null
                          ? Image.asset('assets/themes/${t.cover}', fit: BoxFit.cover)
                          : DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [accent, Color(t.solid ?? 0xFF0C0A0E)]))),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                      child: Row(children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: t.accentFromCover ? null : accent, gradient: t.accentFromCover ? Brand.gradient : null)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: Brand.text, fontFamily: t.font))),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
                      child: Text(on ? tr('in_use') : '${tr('by')} ${t.creators}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: on ? Brand.accentText : Brand.textDim)),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _about(BuildContext context, AppThemeData t) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Brand.sheet,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.name, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text)),
            const SizedBox(height: 4),
            Text('${tr('by')} ${t.creators}', style: TextStyle(color: Brand.textDim)),
            const SizedBox(height: 12),
            Text(t.blurb, style: TextStyle(color: Brand.text)),
          ]),
        ),
      ),
    );
  }
}

/// Accent colours to pick from, or the theme's.
const accentChoices = [0xFF8B6CFF, 0xFFFA2D48, 0xFFFF3EA5, 0xFFFF8A3D, 0xFFF5C542, 0xFF1DB954, 0xFF22D3EE, 0xFF3D7BFF, 0xFFFFFFFF];

class AccentPicker extends StatelessWidget {
  const AccentPicker({super.key});

  @override
  Widget build(BuildContext context) {
    final cur = Settings.instance.accentOverride;
    Widget dot({int? color, required bool on}) => GestureDetector(
          onTap: () => Settings.instance.update((s) => s.accentOverride = color),
          child: Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color == null ? null : Color(color),
              gradient: color == null ? const SweepGradient(colors: [Color(0xFF8B6CFF), Color(0xFF22D3EE), Color(0xFFFF3EA5), Color(0xFFF5C542), Color(0xFF8B6CFF)]) : null,
              border: Border.all(color: on ? Brand.text : Brand.divider, width: on ? 3 : 1),
            ),
            child: color == null ? Icon(Icons.auto_awesome_rounded, size: 16, color: Colors.white.withAlpha(230)) : null,
          ),
        );
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          dot(color: null, on: cur == null),
          for (final c in accentChoices) dot(color: c, on: cur == c),
        ],
      ),
    );
  }
}

const fontChoices = {'': 'font_theme', 'system': 'font_system', 'Inter': 'Inter', 'DMSans': 'DM Sans', 'Figtree': 'Figtree', 'GoogleSansFlex': 'Google Sans Flex', 'InstrumentSans': 'Instrument Sans'};

class FontPickerPage extends StatelessWidget {
  const FontPickerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => _Page(
        title: tr('font'),
        child: ListView(
          children: [
            for (final e in fontChoices.entries)
              ListTile(
                title: Text(
                  e.value.startsWith('font_') ? tr(e.value) : e.value,
                  style: TextStyle(fontFamily: e.key.isEmpty ? Look.instance.theme.font : (e.key == 'system' ? null : e.key), fontSize: 18, color: Brand.text),
                ),
                trailing: Settings.instance.font == e.key ? Icon(Icons.check_rounded, color: Brand.accentText) : null,
                onTap: () => Settings.instance.update((s) => s.font = e.key),
              ),
          ],
        ),
      ),
    );
  }
}

class LanguagePage extends StatelessWidget {
  const LanguagePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => _Page(
        title: tr('language'),
        child: ListView(
          children: [
            for (final code in ['', ...appLanguages])
              ListTile(
                title: Text(code.isEmpty ? tr('language_phone') : languageNames[code]!, style: TextStyle(color: Brand.text)),
                trailing: Settings.instance.language == code ? Icon(Icons.check_rounded, color: Brand.accentText) : null,
                onTap: () => Settings.instance.update((s) => s.language = code),
              ),
          ],
        ),
      ),
    );
  }
}

/// Preset curves by band frequency (Hz) → dB.
double _preset(String p, int hz) {
  final f = hz.toDouble();
  switch (p) {
    case 'eq_bass':
      return f < 120 ? 6 : (f < 400 ? 3 : 0);
    case 'eq_treble':
      return f > 6000 ? 6 : (f > 2500 ? 3 : 0);
    case 'eq_vocal':
      return f < 150 ? -2 : (f < 600 ? 1 : (f < 4000 ? 4 : 1));
    case 'eq_rock':
      return f < 150 ? 5 : (f < 600 ? 2 : (f < 2500 ? -1 : 4));
    case 'eq_pop':
      return f < 150 ? -1 : (f < 600 ? 2 : (f < 4000 ? 4 : 1));
    case 'eq_electronic':
      return f < 150 ? 6 : (f < 600 ? 1 : (f < 4000 ? -1 : 5));
    case 'eq_acoustic':
      return f < 150 ? 3 : (f < 600 ? 1 : (f < 4000 ? 2 : 3));
    case 'eq_night':
      return f < 150 ? -4 : (f < 4000 ? 2 : -2);
    default:
      return 0;
  }
}

const eqPresets = ['eq_flat', 'eq_bass', 'eq_treble', 'eq_vocal', 'eq_rock', 'eq_pop', 'eq_electronic', 'eq_acoustic', 'eq_night'];

class EqualizerPage extends StatefulWidget {
  const EqualizerPage({super.key});

  @override
  State<EqualizerPage> createState() => _EqualizerPageState();
}

class _EqualizerPageState extends State<EqualizerPage> {
  AndroidEqualizerParameters? _params;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      PlayerController.instance.equalizer.parameters.timeout(const Duration(seconds: 5)).then((p) {
        if (mounted) setState(() => _params = p);
      }, onError: (_) {});
    }
  }

  void _setGains(List<double> g) {
    Settings.instance.update((s) => s.eqGains = g);
    PlayerController.instance.applyEq();
  }

  @override
  Widget build(BuildContext context) {
    if (PlayerController.instance.native != null) return const _NativeEqPage();
    if (!Platform.isAndroid) {
      return _Page(
        title: tr('equalizer'),
        child: Padding(padding: const EdgeInsets.all(24), child: Text(tr('eq_android_only'), style: TextStyle(color: Brand.textDim, fontSize: 15))),
      );
    }
    final p = _params;
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) {
        final s = Settings.instance;
        return _Page(
          title: tr('equalizer'),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('eq_on'), style: TextStyle(color: Brand.text)),
                value: s.eqOn,
                activeTrackColor: Brand.violet,
                onChanged: (v) {
                  s.update((s) => s.eqOn = v);
                  PlayerController.instance.applyEq();
                },
              ),
              if (p == null)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else ...[
                SizedBox(
                  height: 240,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var i = 0; i < p.bands.length; i++)
                        Column(children: [
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: (i < s.eqGains.length ? s.eqGains[i] : 0.0).clamp(p.minDecibels, p.maxDecibels).toDouble(),
                                min: p.minDecibels,
                                max: p.maxDecibels,
                                activeColor: Brand.violet,
                                onChanged: s.eqOn
                                    ? (v) {
                                        final g = List<double>.generate(p.bands.length, (k) => k < s.eqGains.length ? s.eqGains[k] : 0.0);
                                        g[i] = v;
                                        _setGains(g);
                                      }
                                    : null,
                              ),
                            ),
                          ),
                          Text(_hz(p.bands[i].centerFrequency), style: TextStyle(fontSize: 11, color: Brand.textDim)),
                        ]),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                  child: Text(tr('presets').toUpperCase(), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final pr in eqPresets)
                      ActionChip(
                        label: Text(tr(pr)),
                        onPressed: s.eqOn ? () => _setGains([for (final b in p.bands) _preset(pr, b.centerFrequency.round()).clamp(p.minDecibels, p.maxDecibels).toDouble()]) : null,
                      ),
                  ]),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                child: Row(children: [
                  Expanded(child: Text(tr('loudness'), style: TextStyle(fontSize: 16, color: Brand.text))),
                  Text('+${s.loudness.toStringAsFixed(0)} dB', style: TextStyle(color: Brand.textDim)),
                ]),
              ),
              Slider(
                value: s.loudness,
                min: 0,
                max: 12,
                divisions: 12,
                activeColor: Brand.violet,
                onChanged: s.eqOn
                    ? (v) {
                        s.update((s) => s.loudness = v);
                        PlayerController.instance.applyEq();
                      }
                    : null,
              ),
            ],
          ),
        );
      },
    );
  }

  static String _hz(double f) => f >= 1000 ? '${(f / 1000).toStringAsFixed(f >= 10000 ? 0 : 1)}k' : f.round().toString();
}


/// The iPhone player's equalizer: ten bands, ±12 dB.
class _NativeEqPage extends StatelessWidget {
  const _NativeEqPage();

  void _set(List<double> g) {
    Settings.instance.update((s) => s.iosEqGains = g);
    PlayerController.instance.applyEq();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Settings.instance, PlayerController.instance]),
      builder: (context, _) {
        final s = Settings.instance;
        final gains = [for (var i = 0; i < 10; i++) i < s.iosEqGains.length ? s.iosEqGains[i] : 0.0];
        final n = PlayerController.instance.native!;
        return _Page(
          title: tr('equalizer'),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('eq_on'), style: TextStyle(color: Brand.text)),
                value: s.eqOn,
                activeTrackColor: Brand.violet,
                onChanged: (v) {
                  s.update((s) => s.eqOn = v);
                  PlayerController.instance.applyEq();
                },
              ),
              if (s.eqOn && PlayerController.instance.current != null && !n.tapped)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(tr('eq_hls'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                ),
              SizedBox(
                height: 240,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < 10; i++)
                      Expanded(
                        child: Column(children: [
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: gains[i].clamp(-12.0, 12.0).toDouble(),
                                min: -12,
                                max: 12,
                                activeColor: Brand.violet,
                                onChanged: s.eqOn
                                    ? (v) {
                                        final g = List<double>.of(gains);
                                        g[i] = v;
                                        _set(g);
                                      }
                                    : null,
                              ),
                            ),
                          ),
                          Text(nativeEqBands[i] >= 1000 ? '${nativeEqBands[i] ~/ 1000}k' : '${nativeEqBands[i]}', style: TextStyle(fontSize: 10.5, color: Brand.textDim)),
                        ]),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                child: Text(tr('presets').toUpperCase(), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final pr in eqPresets)
                    ActionChip(label: Text(tr(pr)), onPressed: s.eqOn ? () => _set([for (final b in nativeEqBands) _preset(pr, b)]) : null),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                child: Row(children: [
                  Expanded(child: Text(tr('loudness'), style: TextStyle(fontSize: 16, color: Brand.text))),
                  Text('+${s.loudness.toStringAsFixed(0)} dB', style: TextStyle(color: Brand.textDim)),
                ]),
              ),
              Slider(
                value: s.loudness,
                min: 0,
                max: 12,
                divisions: 12,
                activeColor: Brand.violet,
                onChanged: s.eqOn
                    ? (v) {
                        s.update((s) => s.loudness = v);
                        PlayerController.instance.applyEq();
                      }
                    : null,
              ),
            ],
          ),
        );
      },
    );
  }
}
