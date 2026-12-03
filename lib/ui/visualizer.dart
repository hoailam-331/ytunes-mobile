// Bars that move with the music, from Android's Visualizer on the player's audio session
// (see tool/patch_platforms.py), as the desktop app's visualizer draws them.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../native_audio.dart';
import '../player.dart';
import 'cover_flow.dart';

class VisualizerBars extends StatefulWidget {
  final double height;

  const VisualizerBars({super.key, this.height = 70});

  @override
  State<VisualizerBars> createState() => _VisualizerBarsState();
}

class _VisualizerBarsState extends State<VisualizerBars> {
  static const _channel = EventChannel('ytunes/visualizer');
  static const _bars = 32;
  final _target = List<double>.filled(_bars, 0);
  final _shown = List<double>.filled(_bars, 0);
  StreamSubscription<dynamic>? _fft;
  StreamSubscription<int?>? _session;

  @override
  void initState() {
    super.initState();
    // Steps with the shared 30-a-second clock, only while music plays.
    BackdropClock.instance.addListener(_step);
    if (PlayerController.instance.native != null) {
      // iPhone: the spectrum comes straight from Ytunes' own player.
      _fft = NativeAudio.fft.receiveBroadcastStream().listen((data) {
        if (data is List) {
          for (var i = 0; i < _bars && i < data.length; i++) {
            final v = (data[i] as num).toDouble();
            if (v > _target[i]) _target[i] = v;
          }
        }
      }, onError: (_) {});
    } else if (Platform.isAndroid) {
      _session = PlayerController.instance.player.androidAudioSessionIdStream.listen(_listen);
      _listen(PlayerController.instance.player.androidAudioSessionId);
    }
  }

  void _listen(int? session) {
    _fft?.cancel();
    if (session == null) return;
    _fft = _channel.receiveBroadcastStream(session).listen((data) {
      if (data is Uint8List) _take(data);
    }, onError: (_) {});
  }

  /// FFT bytes ([r0, rN/2, r1, i1, r2, i2, …], signed) into bars on a log scale.
  void _take(Uint8List b) {
    final n = b.length ~/ 2;
    if (n < 8) return;
    final mags = List<double>.filled(n, 0);
    for (var k = 1; k < n; k++) {
      final r = b[2 * k].toSigned(8).toDouble();
      final i = b[2 * k + 1].toSigned(8).toDouble();
      mags[k] = math.sqrt(r * r + i * i);
    }
    for (var bar = 0; bar < _bars; bar++) {
      final lo = math.pow(n, bar / _bars).floor().clamp(1, n - 1).toInt();
      final hi = math.pow(n, (bar + 1) / _bars).ceil().clamp(lo + 1, n).toInt();
      var m = 0.0;
      for (var k = lo; k < hi; k++) {
        m = math.max(m, mags[k]);
      }
      _target[bar] = (math.log(1 + m) / math.log(1 + 128 * 1.42)).clamp(0.0, 1.0).toDouble();
    }
  }

  void _step() {
    var moved = false;
    for (var i = 0; i < _bars; i++) {
      final t = _target[i];
      final s = _shown[i];
      final n = t > s ? s + (t - s) * 0.65 : s + (t - s) * 0.22;
      if ((n - s).abs() > 0.002) moved = true;
      _shown[i] = n;
      _target[i] *= 0.92;
    }
    if (moved && mounted) setState(() {});
  }

  @override
  void dispose() {
    BackdropClock.instance.removeListener(_step);
    _fft?.cancel();
    _session?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(painter: _BarsPainter(List.of(_shown))),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> v;

  _BarsPainter(this.v);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / v.length;
    final paint = Paint()..color = Colors.white.withAlpha(70);
    for (var i = 0; i < v.length; i++) {
      final h = math.max(3.0, v[i] * size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(i * w + w * 0.18, size.height - h, w * 0.64, h), const Radius.circular(3)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}
