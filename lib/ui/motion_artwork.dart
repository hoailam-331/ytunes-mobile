// The cover in Now Playing: the still cover, and over it Apple Music's animated cover
// when the album has one, fading in once it's ready and looping while the music plays.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../api/apple_motion.dart';
import 'widgets.dart';

class MotionArtwork extends StatefulWidget {
  final String? still;
  final MotionCover? motion;
  final double size;
  final double radius;
  final bool playing;

  const MotionArtwork({super.key, required this.still, required this.motion, required this.size, required this.radius, required this.playing});

  @override
  State<MotionArtwork> createState() => _MotionArtworkState();
}

class _MotionArtworkState extends State<MotionArtwork> {
  VideoPlayerController? _c;
  bool _ready = false;
  bool _visible = true;
  int _opening = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    _run();
  }

  @override
  void didUpdateWidget(MotionArtwork old) {
    super.didUpdateWidget(old);
    if (old.motion?.id != widget.motion?.id || old.motion?.file != widget.motion?.file) {
      _close();
      _open();
    } else {
      _run();
    }
  }

  Future<void> _open() async {
    final m = widget.motion;
    if (m == null || (m.file == null && m.stream == null)) return;
    final me = ++_opening;
    final opts = VideoPlayerOptions(mixWithOthers: true);
    final c = m.file != null
        ? VideoPlayerController.file(File(m.file!), videoPlayerOptions: opts)
        : VideoPlayerController.networkUrl(m.stream!, formatHint: VideoFormat.hls, videoPlayerOptions: opts);
    try {
      await c.initialize();
      await c.setVolume(0);
      await c.setLooping(true);
    } catch (_) {
      c.dispose();
      return;
    }
    if (!mounted || me != _opening) {
      c.dispose();
      return;
    }
    setState(() => _c = c);
    _run();
    // Show it once the first frame is up, so the still cover doesn't blink.
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted && identical(_c, c)) setState(() => _ready = true);
    });
  }

  void _run() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    if (widget.playing && _visible) {
      if (!c.value.isPlaying) c.play();
    } else if (c.value.isPlaying) {
      c.pause();
    }
  }

  void _close() {
    _opening++;
    _c?.dispose();
    _c = null;
    _ready = false;
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Artwork(url: widget.still, size: widget.size, radius: widget.radius),
          if (c != null && c.value.isInitialized)
            AnimatedOpacity(
              opacity: _ready ? 1 : 0,
              duration: const Duration(milliseconds: 500),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
