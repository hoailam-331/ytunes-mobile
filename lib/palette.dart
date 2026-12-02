// The colours of a cover, for Now playing's moving background, as Apple Music does it.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// A few vivid colours from a cover, darkest first, ready for a gradient.
class CoverPalette {
  final List<Color> colors;

  const CoverPalette(this.colors);

  static const fallback = CoverPalette([Color(0xFF2A1F55), Color(0xFF8B6CFF), Color(0xFF22D3EE), Color(0xFF1B1433), Color(0xFFFF3EA5)]);

  static final Map<String, CoverPalette> _cache = {};
  static final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);

  /// The palette of the cover at [url]; the fallback when it can't be read.
  static Future<CoverPalette> of(String? url) async {
    if (url == null) return fallback;
    final hit = _cache[url];
    if (hit != null) return hit;
    try {
      final req = await _http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final bytes = <int>[];
      await for (final chunk in resp) {
        bytes.addAll(chunk);
      }
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes), targetWidth: 24, targetHeight: 24);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (data == null) return fallback;
      final p = _extract(data);
      _cache[url] = p;
      return p;
    } catch (_) {
      return fallback;
    }
  }

  /// Buckets the pixels by hue and lightness, then takes the fullest buckets, nudged
  /// vivid and kept dark enough for white text on top.
  static CoverPalette _extract(ByteData data) {
    final buckets = <int, List<double>>{};
    final n = data.lengthInBytes ~/ 4;
    for (var i = 0; i < n; i++) {
      final r = data.getUint8(i * 4), g = data.getUint8(i * 4 + 1), b = data.getUint8(i * 4 + 2);
      final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
      final int key = (hsl.hue ~/ 30) * 10 + (hsl.lightness * 4).floor().clamp(0, 3).toInt() + (hsl.saturation < 0.15 ? 100 : 0);
      final acc = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
      acc[0] += r;
      acc[1] += g;
      acc[2] += b;
      acc[3] += 1;
    }
    final ranked = buckets.values.toList()..sort((a, b) => b[3].compareTo(a[3]));
    final colors = <Color>[];
    for (final acc in ranked.take(5)) {
      final c = Color.fromARGB(255, (acc[0] / acc[3]).round(), (acc[1] / acc[3]).round(), (acc[2] / acc[3]).round());
      final hsl = HSLColor.fromColor(c);
      final tuned = hsl
          .withSaturation(math.min(1.0, hsl.saturation * 1.35 + 0.08))
          .withLightness(hsl.lightness.clamp(0.16, 0.52).toDouble());
      colors.add(tuned.toColor());
    }
    if (colors.isEmpty) return fallback;
    final first = colors.first;
    while (colors.length < 5) {
      colors.add(HSLColor.fromColor(first).withLightness(0.14 + 0.06 * colors.length).toColor());
    }
    colors.sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
    return CoverPalette(colors);
  }
}
