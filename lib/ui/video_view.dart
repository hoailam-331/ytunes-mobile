// A music video's picture in Now Playing, kept in step with the sound, which still plays
// through the app's player (so the lock screen, background play and downloads work as
// for songs). The video itself stays muted.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../api/stream.dart';
import '../player.dart';

class VideoView extends StatefulWidget {
  final String videoId;
  final double radius;

  const VideoView({super.key, required this.videoId, required this.radius});

  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  VideoPlayerController? _c;
  Timer? _sync;
  VoidCallback? _listener;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(VideoView old) {
    super.didUpdateWidget(old);
    if (old.videoId != widget.videoId) {
      _close();
      _open();
    }
  }

  Future<void> _open() async {
    try {
      final uri = await StreamResolver.instance.videoHls(widget.videoId);
      final c = VideoPlayerController.networkUrl(uri, formatHint: VideoFormat.hls, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      await c.initialize();
      await c.setVolume(0);
      if (!mounted) {
        c.dispose();
        return;
      }
      setState(() => _c = c);
      final player = PlayerController.instance;
      Future<void> follow() async {
        final want = player.position;
        final have = c.value.position;
        if ((want - have).inMilliseconds.abs() > 350) await c.seekTo(want);
        if (player.isPlaying && !c.value.isPlaying) await c.play();
        if (!player.isPlaying && c.value.isPlaying) await c.pause();
      }

      await follow();
      _sync = Timer.periodic(const Duration(milliseconds: 700), (_) => follow());
      _listener = () => follow();
      player.addListener(_listener!);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _close() {
    _sync?.cancel();
    if (_listener != null) PlayerController.instance.removeListener(_listener!);
    _listener = null;
    _c?.dispose();
    _c = null;
    _failed = false;
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AspectRatio(
        aspectRatio: c != null && c.value.isInitialized && c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
        child: c == null
            ? ColoredBox(
                color: Colors.black,
                child: Center(child: _failed ? const Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 40) : const CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5)),
              )
            : VideoPlayer(c),
      ),
    );
  }
}
