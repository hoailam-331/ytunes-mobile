// "Recognize song": listens through the microphone for up to 12 seconds, asks Shazam at
// 4, 8 and 12 (each time about all it has heard), then finds the song on YouTube Music,
// as the desktop Ytunes does (src/recognize).

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../api/models.dart';
import '../api/shazam.dart';
import '../api/ytmusic.dart';
import '../player.dart';
import '../strings.dart';
import '../theme.dart';
import 'widgets.dart';

void openRecognize(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const RecognizeSheet(),
  );
}

enum _Phase { listening, identifying, found, noMatch, failed }

class RecognizeSheet extends StatefulWidget {
  const RecognizeSheet({super.key});

  @override
  State<RecognizeSheet> createState() => _RecognizeSheetState();
}

class _RecognizeSheetState extends State<RecognizeSheet> with SingleTickerProviderStateMixin {
  final _rec = AudioRecorder();
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  StreamSubscription<Uint8List>? _sub;
  final _bytes = BytesBuilder();
  _Phase _phase = _Phase.listening;
  double _level = 0;
  Heard? _heard;
  Track? _track;
  String? _error;
  final _asked = <int>{};
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final p = PlayerController.instance;
    if (p.player.playing) await p.player.pause();
    try {
      if (!await _rec.hasPermission()) {
        _fail(tr('mic_denied'));
        return;
      }
      final stream = await _rec.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: sampleRate, numChannels: 1));
      final started = DateTime.now();
      _sub = stream.listen((chunk) {
        _bytes.add(chunk);
        // A rough level for the rings.
        var peak = 0;
        final d = ByteData.sublistView(chunk);
        for (var i = 0; i + 1 < chunk.length; i += 32) {
          final v = d.getInt16(i, Endian.little).abs();
          if (v > peak) peak = v;
        }
        _level = _level * 0.7 + (peak / 32768) * 0.3;
        final secs = DateTime.now().difference(started).inSeconds;
        for (final at in const [4, 8, 12]) {
          if (secs >= at && _asked.add(at)) _ask(final_: at == 12);
        }
        if (mounted) setState(() {});
      });
    } catch (e) {
      _fail('$e');
    }
  }

  Int16List _pcm() {
    final b = Uint8List.fromList(_bytes.toBytes());
    return Int16List.view(b.buffer, 0, b.length ~/ 2);
  }

  Future<void> _ask({required bool final_}) async {
    if (_done) return;
    if (final_) {
      await _stop();
      if (mounted) setState(() => _phase = _Phase.identifying);
    }
    try {
      final sig = ShazamSignature.fromPcm(_pcm());
      final h = await identify(sig);
      if (_done) return;
      if (h == null) {
        if (final_ && mounted) setState(() => _phase = _Phase.noMatch);
        return;
      }
      _done = true;
      await _stop();
      _heard = h;
      if (mounted) setState(() => _phase = _Phase.identifying);
      final hits = await YtMusic.instance.searchSongs('${h.title} ${h.artist}');
      if (!mounted) return;
      setState(() {
        _track = hits.isEmpty ? null : hits.first;
        _phase = _Phase.found;
      });
    } catch (e) {
      if (final_ || _done) _fail('$e');
    }
  }

  void _fail(String e) {
    _done = true;
    _stop();
    if (mounted) {
      setState(() {
        _error = e;
        _phase = _Phase.failed;
      });
    }
  }

  Future<void> _stop() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _rec.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _done = true;
    _stop();
    _rec.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('recognize'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text)),
            const SizedBox(height: 24),
            SizedBox(
              height: 170,
              child: Center(
                child: switch (_phase) {
                  _Phase.listening || _Phase.identifying => AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) => CustomPaint(
                        size: const Size(170, 170),
                        painter: _Rings(_pulse.value, _phase == _Phase.listening ? _level : 0.2, Brand.violet),
                        child: SizedBox(width: 170, height: 170, child: Icon(Icons.mic_rounded, size: 52, color: Brand.onAccent)),
                      ),
                    ),
                  _Phase.found => _found(),
                  _Phase.noMatch => Icon(Icons.music_off_rounded, size: 64, color: Brand.textDim),
                  _Phase.failed => Icon(Icons.error_outline_rounded, size: 64, color: Brand.textDim),
                },
              ),
            ),
            const SizedBox(height: 18),
            Text(
              switch (_phase) {
                _Phase.listening => tr('listening'),
                _Phase.identifying => tr('identifying'),
                _Phase.found => _heard == null ? '' : '${_heard!.title} — ${_heard!.artist}',
                _Phase.noMatch => tr('no_match'),
                _Phase.failed => _error ?? tr('failed'),
              },
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Brand.text),
            ),
            if (_phase == _Phase.listening)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('recognize_hint'), textAlign: TextAlign.center, style: TextStyle(color: Brand.textDim, fontSize: 13))),
            const SizedBox(height: 18),
            if (_phase == _Phase.found && _track != null)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent, minimumSize: const Size(220, 46)),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(tr('play')),
                onPressed: () {
                  Navigator.of(context).pop();
                  PlayerController.instance.station(_track!);
                },
              ),
            if (_phase == _Phase.noMatch || _phase == _Phase.failed)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent, minimumSize: const Size(220, 46)),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('cancel')),
              ),
          ],
        ),
      ),
    );
  }

  Widget _found() {
    final t = _track;
    final cover = t?.art(400) ?? _heard?.cover;
    return Container(
      decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10))]),
      child: Artwork(url: cover, size: 160, radius: 12),
    );
  }
}

class _Rings extends CustomPainter {
  final double t;
  final double level;
  final Color color;

  _Rings(this.t, this.level, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final f = (t + i / 3) % 1;
      final r = 44 + f * (40 + level * 120);
      canvas.drawCircle(c, r, Paint()..color = color.withAlpha(((1 - f) * 90).round()));
    }
    canvas.drawCircle(c, 44 + math.min(level * 30, 10), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Rings old) => true;
}
