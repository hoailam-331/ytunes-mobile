// The song's cover as a moving background, the way Apple Music paints it: the cover
// itself, several copies turning slowly at different sizes and speeds, blurred into one
// field of its own colours, so the background always matches the cover.
//
// It's drawn small (a few dozen pixels wide), blurred there, and stretched to the screen,
// which looks the same as blurring the full screen and costs a tiny fraction of it. One
// frame is drawn per tick of the shared clock, and every background showing the same
// cover at the same size reuses it.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../player.dart';

/// One clock for every moving background and the lyrics, so they draw on the same
/// frames: 30 a second, only while music plays, the app is on screen and something
/// visible is listening.
class BackdropClock extends ChangeNotifier with WidgetsBindingObserver {
  BackdropClock._() {
    WidgetsBinding.instance.addObserver(this);
    PlayerController.instance.addListener(_check);
  }
  static final BackdropClock instance = BackdropClock._();

  Timer? _timer;
  final Stopwatch _watch = Stopwatch();
  double _seconds = 0;
  bool _foreground = true;
  int _users = 0;

  /// Now Playing covers the pages; their backgrounds hold still meanwhile.
  final ValueNotifier<bool> pagesCovered = ValueNotifier(false);

  /// Seconds the backgrounds have moved (only while playing).
  double get seconds => _seconds;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _check();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _users++;
    _check();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _users = math.max(0, _users - 1);
    _check();
  }

  void _check() {
    final run = _foreground && _users > 0 && PlayerController.instance.isPlaying;
    if (run && _timer == null) {
      _watch
        ..reset()
        ..start();
      _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
    } else if (!run && _timer != null) {
      _timer!.cancel();
      _timer = null;
      _watch.stop();
    }
  }

  void _tick() {
    final dt = _watch.elapsedMicroseconds / 1e6;
    _watch
      ..reset()
      ..start();
    _seconds += dt.clamp(0.0, 0.1);
    // Ask for one frame; nothing runs between ticks.
    SchedulerBinding.instance.scheduleFrame();
    notifyListeners();
  }
}

/// A cover, small, ready to draw.
class CoverSource {
  final ui.Image image;
  final Color base;

  CoverSource(this.image, this.base);

  static final Map<String, CoverSource> _cache = {};
  static final Map<String, Future<CoverSource?>> _loading = {};
  static final List<String> _order = [];
  static final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);

  static CoverSource? cached(String? url) => url == null ? null : _cache[url];

  static Future<CoverSource?> load(String? url) {
    if (url == null) return Future.value(null);
    final hit = _cache[url];
    if (hit != null) return Future.value(hit);
    return _loading[url] ??= _fetch(url).whenComplete(() => _loading.remove(url));
  }

  static Future<CoverSource?> _fetch(String url) async {
    try {
      final req = await _http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final b = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        b.add(chunk);
      }
      final codec = await ui.instantiateImageCodec(b.takeBytes(), targetWidth: 64, targetHeight: 64);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      var r = 0, g = 0, bl = 0, n = 0;
      if (data != null) {
        for (var i = 0; i < data.lengthInBytes; i += 16) {
          r += data.getUint8(i);
          g += data.getUint8(i + 1);
          bl += data.getUint8(i + 2);
          n++;
        }
      }
      final avg = n == 0 ? const Color(0xFF111111) : Color.fromARGB(255, r ~/ n, g ~/ n, bl ~/ n);
      final src = CoverSource(img, avg);
      _cache[url] = src;
      _order.add(url);
      while (_order.length > 10) {
        _cache.remove(_order.removeAt(0));
      }
      return src;
    } catch (_) {
      return null;
    }
  }
}

/// A saturation matrix (Rec. 709 weights).
List<double> saturationMatrix(double s) {
  const r = 0.2126, g = 0.7152, b = 0.0722;
  return <double>[
    r * (1 - s) + s, g * (1 - s), b * (1 - s), 0, 0,
    r * (1 - s), g * (1 - s) + s, b * (1 - s), 0, 0,
    r * (1 - s), g * (1 - s), b * (1 - s) + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Draws the small frames, and keeps the last one for each cover and size so every
/// background showing it shares it.
class FlowFrames {
  static final Map<String, (double, ui.Image)> _last = {};

  /// The moving field for [src] at time [t] (in turns), [w]×[h] pixels.
  static ui.Image moving(String key, CoverSource src, double t, int w, int h, double saturation, double intensity) {
    final k = '$key|$w|$h|${saturation.toStringAsFixed(2)}|${intensity.toStringAsFixed(2)}';
    final hit = _last[k];
    if (hit != null && hit.$1 == t) return hit.$2;
    final img = _draw(src, t, w, h, saturation, intensity, still: false);
    _last[k] = (t, img);
    if (_last.length > 12) _last.remove(_last.keys.first);
    return img;
  }

  /// The cover blurred and still, filling [w]×[h].
  static ui.Image still(String key, CoverSource src, int w, int h, double saturation) {
    final k = 'still|$key|$w|$h|${saturation.toStringAsFixed(2)}';
    final hit = _last[k];
    if (hit != null) return hit.$2;
    final img = _draw(src, 0, w, h, saturation, 0, still: true);
    _last[k] = (0, img);
    if (_last.length > 12) _last.remove(_last.keys.first);
    return img;
  }

  static ui.Image _draw(CoverSource src, double t, int w, int h, double saturation, double intensity, {required bool still}) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final full = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final img = src.image;
    final from = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    c.drawRect(full, Paint()..color = src.base);
    final sigma = w * (still ? 0.06 : 0.09);
    c.saveLayer(
      full,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.mirror)
        ..colorFilter = ColorFilter.matrix(saturationMatrix(saturation)),
    );
    c.drawRect(full, Paint()..color = src.base);
    final paint = Paint()..filterQuality = FilterQuality.low;
    if (still) {
      final side = math.max(w, h) * 1.15;
      c.drawImageRect(img, from, Rect.fromCenter(center: full.center, width: side, height: side), paint);
    } else {
      final a = t * 2 * math.pi;
      final big = math.max(w, h).toDouble();
      final k = intensity.clamp(0.2, 1.2).toDouble();
      // (x, y, size, turn speed, phase, wander, alpha)
      const layers = <(double, double, double, double, double, double, double)>[
        (0.50, 0.45, 1.30, 0.35, 0.0, 0.10, 1.00),
        (0.20, 0.18, 0.85, -0.60, 1.1, 0.22, 0.90),
        (0.85, 0.62, 0.80, 0.75, 2.3, 0.20, 0.88),
        (0.30, 0.92, 0.70, -0.50, 3.7, 0.18, 0.85),
      ];
      for (final (x, y, size, turn, phase, wander, alpha) in layers) {
        final cx = w * (x + wander * k * math.sin(a * 0.7 + phase));
        final cy = h * (y + wander * 0.45 * k * math.cos(a * 0.55 + phase));
        final s = big * size;
        c.save();
        c.translate(cx, cy);
        c.rotate(a * turn + phase);
        c.drawImageRect(img, from, Rect.fromCenter(center: Offset.zero, width: s, height: s), paint..color = Color.fromRGBO(255, 255, 255, alpha));
        c.restore();
      }
    }
    c.restore();
    final pic = rec.endRecording();
    final out = pic.toImageSync(w, h);
    pic.dispose();
    return out;
  }
}

/// Paints a small frame stretched over the whole box, smoothly.
class _Stretch extends CustomPainter {
  final ui.Image image;

  _Stretch(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_Stretch old) => !identical(old.image, image);
}

/// The cover moving (or still) behind a page.
class CoverField extends StatefulWidget {
  final String? cover;
  final bool still;
  final double saturation;
  final double speed;
  final double intensity;

  /// Behind the pages: holds still while Now Playing covers them.
  final bool pages;

  const CoverField({super.key, required this.cover, this.still = false, required this.saturation, this.speed = 1, this.intensity = 1, this.pages = false});

  @override
  State<CoverField> createState() => _CoverFieldState();
}

class _CoverFieldState extends State<CoverField> {
  CoverSource? _src;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    _src = CoverSource.cached(widget.cover);
    if (_src == null) {
      CoverSource.load(widget.cover).then((s) {
        if (mounted && s != null) setState(() => _src = s);
      });
    }
    BackdropClock.instance.pagesCovered.addListener(_sync);
  }

  bool _onScreen = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.of(context);
    _sync();
  }

  @override
  void didUpdateWidget(CoverField old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// Listen to the clock only while this is on screen and moving.
  void _sync() {
    if (!mounted) return;
    final want = !widget.still &&
        widget.speed > 0.01 &&
        _onScreen &&
        !(widget.pages && BackdropClock.instance.pagesCovered.value);
    if (want == _listening) return;
    _listening = want;
    if (want) {
      BackdropClock.instance.addListener(_tick);
    } else {
      BackdropClock.instance.removeListener(_tick);
    }
  }

  void _tick() => setState(() {});

  @override
  void dispose() {
    BackdropClock.instance.pagesCovered.removeListener(_sync);
    if (_listening) BackdropClock.instance.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final src = _src;
    if (src == null) return const SizedBox.expand();
    return LayoutBuilder(builder: (context, box) {
      final aspect = box.maxHeight.isFinite && box.maxWidth > 0 ? box.maxHeight / box.maxWidth : 2.0;
      const w = 48;
      final h = (w * aspect).round().clamp(24, 160);
      final key = widget.cover ?? '';
      final img = widget.still
          ? FlowFrames.still(key, src, w, h, widget.saturation)
          : FlowFrames.moving(key, src, BackdropClock.instance.seconds / 40 * widget.speed, w, h, widget.saturation, widget.intensity);
      return CustomPaint(size: Size.infinite, painter: _Stretch(img));
    });
  }
}
