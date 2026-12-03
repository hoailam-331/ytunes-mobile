// "Recognize song": Shazam's audio signature from 16 kHz mono samples, and its match
// endpoint. Ported from the desktop Ytunes (src/recognize/signature.rs, shazam.rs),
// which ports SongRec 0.8.2 (src/core/fingerprinting/algorithm.rs, signature_format.rs,
// communication.rs), copyright marin-m and the SongRec contributors,
// https://github.com/marin-m/SongRec, licensed under the GNU GPL v3.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const sampleRate = 16000;

class _Peak {
  final int pass;
  final int magnitude;
  final int bin;

  _Peak(this.pass, this.magnitude, this.bin);
}

/// Peaks in Shazam's four bands (250–520 Hz, 520–1450, 1450–3500, 3500–5500).
class ShazamSignature {
  final int samples;
  final List<List<_Peak>> bands;

  ShazamSignature._(this.samples, this.bands);

  /// From 16-bit 16 kHz mono samples.
  factory ShazamSignature.fromPcm(Int16List pcm) {
    final g = _Generator();
    for (var i = 0; i + 128 <= pcm.length; i += 128) {
      g.doFft(pcm, i);
      g.doPeakSpreading();
      g.spreadDone++;
      if (g.spreadDone >= 46) g.doPeakRecognition();
    }
    return ShazamSignature._(pcm.length, g.bands);
  }

  int get durationMs => samples * 1000 ~/ sampleRate;
  int get peaks => bands.fold(0, (s, b) => s + b.length);

  Uint8List toBinary() {
    final b = BytesBuilder();
    void u32(int v) => b.add((ByteData(4)..setUint32(0, v & 0xFFFFFFFF, Endian.little)).buffer.asUint8List());
    u32(0xcafe2580);
    u32(0); // crc32
    u32(0); // size minus header
    u32(0x94119c00);
    for (var i = 0; i < 3; i++) {
      u32(0);
    }
    u32(3 << 27); // 16 kHz
    for (var i = 0; i < 2; i++) {
      u32(0);
    }
    u32(samples + (sampleRate * 0.24).toInt());
    u32((15 << 19) + 0x40000);
    u32(0x40000000);
    u32(0); // size minus header
    for (var band = 0; band < 4; band++) {
      final peaks = bands[band];
      if (peaks.isEmpty) continue;
      final pb = BytesBuilder();
      var pass = 0;
      for (final p in peaks) {
        if (p.pass - pass >= 255) {
          pb.addByte(0xff);
          pb.add((ByteData(4)..setUint32(0, p.pass, Endian.little)).buffer.asUint8List());
          pass = p.pass;
        }
        pb.addByte(p.pass - pass);
        pb.add((ByteData(2)..setUint16(0, p.magnitude & 0xFFFF, Endian.little)).buffer.asUint8List());
        pb.add((ByteData(2)..setUint16(0, p.bin & 0xFFFF, Endian.little)).buffer.asUint8List());
        pass = p.pass;
      }
      final bytes = pb.takeBytes();
      u32(0x60030040 + band);
      u32(bytes.length);
      b.add(bytes);
      b.add(Uint8List((4 - bytes.length % 4) % 4));
    }
    final out = b.takeBytes();
    final data = ByteData.sublistView(out);
    final size = out.length - 48;
    data.setUint32(8, size, Endian.little);
    data.setUint32(52, size, Endian.little);
    data.setUint32(4, _crc32(out, 8), Endian.little);
    return out;
  }

  String toUri() => 'data:audio/vnd.shazam.sig;base64,${base64Encode(toBinary())}';
}

final Uint32List _crcTable = () {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[n] = c;
  }
  return t;
}();

int _crc32(Uint8List b, int from) {
  var c = 0xFFFFFFFF;
  for (var i = from; i < b.length; i++) {
    c = _crcTable[(c ^ b[i]) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// A 2050-point Hanning window without its zero ends.
final Float64List _window = Float64List.fromList(List.generate(2048, (i) => 0.5 - 0.5 * math.cos(2 * math.pi * (i + 1) / 2049)));

class _Fft {
  static const n = 2048;
  final Float64List re = Float64List(n);
  final Float64List im = Float64List(n);
  final Float64List _cos = Float64List(n ~/ 2);
  final Float64List _sin = Float64List(n ~/ 2);
  final Int32List _rev = Int32List(n);

  _Fft() {
    for (var i = 0; i < n ~/ 2; i++) {
      _cos[i] = math.cos(-2 * math.pi * i / n);
      _sin[i] = math.sin(-2 * math.pi * i / n);
    }
    const bits = 11;
    for (var i = 0; i < n; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        if ((i >> b) & 1 != 0) r |= 1 << (bits - 1 - b);
      }
      _rev[i] = r;
    }
  }

  /// In place: re holds the input (im zero), both hold the spectrum after.
  void run() {
    for (var i = 0; i < n; i++) {
      final j = _rev[i];
      if (j > i) {
        final t = re[i];
        re[i] = re[j];
        re[j] = t;
      }
      im[i] = 0;
    }
    for (var size = 2; size <= n; size <<= 1) {
      final half = size >> 1;
      final step = n ~/ size;
      for (var start = 0; start < n; start += size) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step];
          final wi = _sin[k * step];
          final a = start + k;
          final b = a + half;
          final tr = re[b] * wr - im[b] * wi;
          final ti = re[b] * wi + im[b] * wr;
          re[b] = re[a] - tr;
          im[b] = im[a] - ti;
          re[a] += tr;
          im[a] += ti;
        }
      }
    }
  }
}

class _Generator {
  final Int16List ring = Int16List(2048);
  int ringAt = 0;
  final _Fft fft = _Fft();
  final List<Float64List> ffts = List.generate(256, (_) => Float64List(1025));
  int fftsAt = 0;
  final List<Float64List> spread = List.generate(256, (_) => Float64List(1025));
  int spreadAt = 0;
  int spreadDone = 0;
  final List<List<_Peak>> bands = [[], [], [], []];

  void doFft(Int16List pcm, int from) {
    for (var i = 0; i < 128; i++) {
      ring[ringAt + i] = pcm[from + i];
    }
    ringAt = (ringAt + 128) & 2047;
    for (var i = 0; i < 2048; i++) {
      fft.re[i] = ring[(i + ringAt) & 2047] * _window[i];
    }
    fft.run();
    final out = ffts[fftsAt];
    for (var i = 0; i < 1025; i++) {
      final v = (fft.re[i] * fft.re[i] + fft.im[i] * fft.im[i]) / (1 << 17);
      out[i] = v < 1e-10 ? 1e-10 : v;
    }
    fftsAt = (fftsAt + 1) & 255;
  }

  void doPeakSpreading() {
    final s = Float64List.fromList(ffts[(fftsAt - 1) & 255]);
    for (var i = 0; i <= 1022; i++) {
      s[i] = math.max(s[i], math.max(s[i + 1], s[i + 2]));
    }
    spread[spreadAt].setAll(0, s);
    for (final former in const [1, 3, 6]) {
      final f = spread[(spreadAt - former) & 255];
      for (var i = 0; i < 1025; i++) {
        if (s[i] > f[i]) f[i] = s[i];
      }
    }
    spreadAt = (spreadAt + 1) & 255;
  }

  static double _mag(double v) => math.max(math.log(v), 1 / 64) * 1477.3 + 6144;

  void doPeakRecognition() {
    final fft46 = ffts[(fftsAt - 46) & 255];
    final spread49 = spread[(spreadAt - 49) & 255];
    for (var bin = 10; bin <= 1014; bin++) {
      final v = fft46[bin];
      if (v < 1 / 64 || v < spread49[bin - 1]) continue;
      var around = 0.0;
      for (final o in const [-10, -7, -4, -3, 1, 2, 5, 8]) {
        around = math.max(around, spread49[bin + o]);
      }
      if (v <= around) continue;
      for (final o in const [-53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249]) {
        around = math.max(around, spread[(spreadAt + o) & 255][bin - 1]);
      }
      if (v <= around) continue;
      final m = _mag(v), before = _mag(fft46[bin - 1]), after = _mag(fft46[bin + 1]);
      final variation1 = m * 2 - before - after;
      if (variation1 <= 0 || !variation1.isFinite) continue;
      final variation2 = (after - before) * 32 / variation1;
      final corrected = (bin * 64 + variation2.truncate()) & 0xFFFF;
      final hz = corrected * (16000 / 2 / 1024 / 64);
      final h = hz.truncate();
      final band = h >= 250 && h <= 519
          ? 0
          : h >= 520 && h <= 1449
              ? 1
              : h >= 1450 && h <= 3499
                  ? 2
                  : h >= 3500 && h <= 5500
                      ? 3
                      : -1;
      if (band < 0) continue;
      bands[band].add(_Peak(spreadDone - 46, m.truncate(), corrected));
    }
  }
}

/// What Shazam heard.
class Heard {
  final String title;
  final String artist;
  final String? cover;

  Heard(this.title, this.artist, this.cover);
}

String _uuid() {
  final r = math.Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Asks Shazam; null when it knows no song like it.
Future<Heard?> identify(ShazamSignature sig) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final body = jsonEncode({
    'geolocation': {'altitude': 300, 'latitude': 45, 'longitude': 2},
    'signature': {'samplems': sig.durationMs, 'timestamp': now, 'uri': sig.toUri()},
    'timestamp': now,
    'timezone': 'Europe/Paris',
  });
  final url = Uri.parse(
    'https://amp.shazam.com/discovery/v5/en/US/android/-/tag/${_uuid().toUpperCase()}/${_uuid()}?sync=true&webv3=true&sampling=true&connected=&shazamapiversion=v3&sharehub=true&video=v3',
  );
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await http.postUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader, 'Dalvik/2.1.0 (Linux; U; Android 6.0.1; SM-G920F Build/MMB29K)');
    req.headers.set('Content-Language', 'en_US');
    req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    req.add(utf8.encode(body));
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode == 429) throw const HttpException('Shazam is busy; try again in a minute');
    if (resp.statusCode != 200) throw HttpException('Shazam ${resp.statusCode}');
    final v = jsonDecode(text);
    final t = v is Map ? v['track'] : null;
    if (t is! Map || t['title'] is! String) return null;
    final images = t['images'];
    return Heard(t['title'] as String, (t['subtitle'] as String?) ?? '', images is Map ? images['coverarthq'] as String? ?? images['coverart'] as String? : null);
  } finally {
    http.close();
  }
}
