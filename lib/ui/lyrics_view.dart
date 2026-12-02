// Lyrics the way Apple Music sings them: big bold lines on the left, the one being sung
// lighting up from left to right as it goes, the others dimmed and blurred by how far
// they are, and the page gliding to keep up. Tap a line to jump there.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../player.dart';
import '../strings.dart';

class LyricsView extends StatefulWidget {
  final Lyrics lyrics;
  final bool loading;

  const LyricsView({super.key, required this.lyrics, required this.loading});

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  int _active = -2;
  DateTime _userScrolled = DateTime.fromMillisecondsSinceEpoch(0);
  late final Stream<Duration> _position = PlayerController.instance.player.createPositionStream(
    minPeriod: const Duration(milliseconds: 33),
    maxPeriod: const Duration(milliseconds: 66),
  );

  @override
  void didUpdateWidget(LyricsView old) {
    super.didUpdateWidget(old);
    if (!identical(old.lyrics, widget.lyrics)) {
      _active = -2;
      _keys.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow(int i) {
    if (i == _active) return;
    _active = i;
    if (DateTime.now().difference(_userScrolled) < const Duration(seconds: 3)) return;
    final ctx = _keys[i < 0 ? 0 : i]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.28, duration: const Duration(milliseconds: 650), curve: Curves.easeOutQuart);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lyrics;
    if (l.isEmpty) {
      return Center(
        child: widget.loading
            ? const CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5)
            : Padding(
                padding: const EdgeInsets.all(32),
                child: Text(tr('no_lyrics'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 17, fontWeight: FontWeight.w600)),
              ),
      );
    }
    if (!l.synced) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 80),
        child: Text(l.plain!, style: const TextStyle(fontSize: 26, height: 1.35, fontWeight: FontWeight.w800, color: Colors.white)),
      );
    }
    final player = PlayerController.instance.player;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is UserScrollNotification) _userScrolled = DateTime.now();
        return false;
      },
      child: StreamBuilder<Duration>(
        stream: _position,
        builder: (context, snap) {
          final pos = snap.data ?? player.position;
          var current = -1;
          for (var i = 0; i < l.lines.length; i++) {
            if (l.lines[i].at <= pos) current = i;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _follow(current);
          });
          // Before the first line, and in a long break, three dots breathe.
          final firstAt = l.lines.first.at;
          final intro = current < 0 && firstAt > const Duration(seconds: 3);
          return ShaderMask(
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.10, 0.82, 1],
            ).createShader(r),
            blendMode: BlendMode.dstIn,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(24, 90, 24, 320),
              itemCount: l.lines.length + 1,
              itemBuilder: (context, j) {
                if (j == 0) {
                  return AnimatedSize(
                    duration: const Duration(milliseconds: 300),
                    child: intro ? _Dots(progress: pos.inMilliseconds / firstAt.inMilliseconds) : const SizedBox(width: double.infinity),
                  );
                }
                final i = j - 1;
                final line = l.lines[i];
                final key = _keys.putIfAbsent(i, () => GlobalKey());
                final distance = (i - current).abs();
                final active = i == current;
                // How far through the line the song is, for the left-to-right light.
                final end = i + 1 < l.lines.length ? l.lines[i + 1].at : line.at + const Duration(seconds: 5);
                final span = (end - line.at).inMilliseconds;
                final progress = active && span > 0 ? ((pos - line.at).inMilliseconds / span).clamp(0.0, 1.0).toDouble() : (i < current ? 1.0 : 0.0);
                final blur = active ? 0.0 : (distance * 0.9).clamp(0.0, 3.2).toDouble();
                final text = line.text.trim().isEmpty ? '♪' : line.text;
                Widget words = Text(
                  text,
                  style: const TextStyle(fontSize: 31, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Colors.white),
                );
                if (active) {
                  words = ShaderMask(
                    blendMode: BlendMode.modulate,
                    shaderCallback: (r) => LinearGradient(
                      colors: const [Colors.white, Colors.white, Color(0x66FFFFFF), Color(0x66FFFFFF)],
                      stops: [0, progress, (progress + 0.08).clamp(0.0, 1.0).toDouble(), 1],
                    ).createShader(r),
                    child: words,
                  );
                }
                return GestureDetector(
                  key: key,
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    player.seek(line.at);
                    _userScrolled = DateTime.fromMillisecondsSinceEpoch(0);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AnimatedScale(
                      scale: active ? 1.0 : 0.965,
                      alignment: Alignment.centerLeft,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      child: AnimatedOpacity(
                        opacity: active ? 1.0 : (i < current ? 0.32 : 0.42),
                        duration: const Duration(milliseconds: 350),
                        child: ImageFiltered(
                          enabled: blur > 0.05,
                          imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                          child: Container(
                            alignment: Alignment.centerLeft,
                            decoration: active
                                ? const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x22FFFFFF), blurRadius: 30, spreadRadius: -10)])
                                : null,
                            child: words,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Three dots that fill one by one through an instrumental intro.
class _Dots extends StatelessWidget {
  final double progress;

  const _Dots({required this.progress});

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withAlpha((((p * 3 - i).clamp(0.0, 1.0).toDouble()) * 200 + 55).round()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
