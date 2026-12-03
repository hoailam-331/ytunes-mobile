// A music video's picture in Now Playing, kept in step with the sound, which still plays
// through the app's player (so the lock screen, background play and downloads work as
// for songs). The video itself stays muted. It plays at the quality chosen in Settings
// (by default 480p in Now Playing and up to 1080p full screen), and pauses whenever it
// isn't on screen.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../api/stream.dart';
import '../player.dart';
import '../settings.dart';
import '../strings.dart';

const videoQualities = ['auto', '360', '480', '720', '1080'];

String qualityLabel(String q) => q == 'auto' ? tr('quality_auto') : '${q}p';

class VideoView extends StatefulWidget {
  final String videoId;
  final double radius;
  final bool fullscreen;

  const VideoView({super.key, required this.videoId, required this.radius, this.fullscreen = false});

  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  VideoPlayerController? _c;
  Timer? _sync;
  VoidCallback? _listener;
  bool _failed = false;
  bool _visible = true;
  String _quality = Settings.instance.videoQuality;
  int _opening = 0;

  @override
  void initState() {
    super.initState();
    Settings.instance.addListener(_settings);
    _open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = TickerMode.of(context);
    if (v != _visible) {
      _visible = v;
      if (!v) _c?.pause();
      _follow();
    }
  }

  @override
  void didUpdateWidget(VideoView old) {
    super.didUpdateWidget(old);
    if (old.videoId != widget.videoId) {
      _close();
      _open();
    }
  }

  void _settings() {
    if (Settings.instance.videoQuality == _quality) return;
    _quality = Settings.instance.videoQuality;
    _close();
    _open();
  }

  int get _maxHeight {
    final q = int.tryParse(_quality);
    return q ?? (widget.fullscreen ? 1080 : 480);
  }

  Future<void> _open() async {
    final me = ++_opening;
    try {
      final variants = await StreamResolver.instance.videoVariants(widget.videoId);
      var pick = variants.first;
      for (final v in variants) {
        if (v.$1 <= _maxHeight) pick = v;
      }
      final c = VideoPlayerController.networkUrl(pick.$2, formatHint: VideoFormat.hls, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      await c.initialize();
      await c.setVolume(0);
      if (!mounted || me != _opening) {
        c.dispose();
        return;
      }
      setState(() => _c = c);
      _sync = Timer.periodic(const Duration(seconds: 2), (_) => _follow());
      _listener = _follow;
      PlayerController.instance.addListener(_listener!);
      await _follow();
    } catch (_) {
      if (mounted && me == _opening) setState(() => _failed = true);
    }
  }

  bool _seeking = false;

  /// Keeps the picture with the sound: same play state, same moment (within 0.4 s).
  Future<void> _follow() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _seeking) return;
    final player = PlayerController.instance;
    final run = player.isPlaying && _visible;
    if (!run) {
      if (c.value.isPlaying) await c.pause();
      return;
    }
    final want = player.position;
    if ((want - c.value.position).inMilliseconds.abs() > 400) {
      _seeking = true;
      try {
        await c.seekTo(want + const Duration(milliseconds: 150));
      } finally {
        _seeking = false;
      }
    }
    if (!c.value.isPlaying) await c.play();
  }

  void _close() {
    _opening++;
    _sync?.cancel();
    _sync = null;
    if (_listener != null) PlayerController.instance.removeListener(_listener!);
    _listener = null;
    _c?.dispose();
    _c = null;
    _failed = false;
  }

  @override
  void dispose() {
    Settings.instance.removeListener(_settings);
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ratio = c != null && c.value.isInitialized && c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AspectRatio(
        aspectRatio: ratio,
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

/// Picks the video's quality, kept for every video.
Future<void> showQualityPicker(BuildContext context) async {
  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF1C1C1E),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: Text(tr('video_quality'), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          ),
          for (final q in videoQualities)
            ListTile(
              title: Text(qualityLabel(q), style: const TextStyle(color: Colors.white)),
              subtitle: q == 'auto' ? Text(tr('quality_auto_desc'), style: const TextStyle(color: Colors.white54, fontSize: 12.5)) : null,
              trailing: Settings.instance.videoQuality == q ? const Icon(Icons.check_rounded, color: Colors.white) : null,
              onTap: () {
                Settings.instance.update((s) => s.videoQuality = q);
                Navigator.pop(context);
              },
            ),
        ],
      ),
    ),
  );
}

/// The video full screen, turned sideways, with its own controls.
Future<void> openFullscreenVideo(BuildContext context, String videoId) async {
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, __, ___) => _FullscreenVideo(videoId: videoId),
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
}

class _FullscreenVideo extends StatefulWidget {
  final String videoId;

  const _FullscreenVideo({required this.videoId});

  @override
  State<_FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<_FullscreenVideo> {
  bool _controls = true;
  Timer? _hide;
  double? _drag;

  @override
  void initState() {
    super.initState();
    _later();
  }

  void _later() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  String _fmt(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() => _controls = !_controls);
          if (_controls) _later();
        },
        child: Stack(
          children: [
            Center(child: VideoView(videoId: widget.videoId, radius: 0, fullscreen: true)),
            IgnorePointer(
              ignoring: !_controls,
              child: AnimatedOpacity(
                opacity: _controls ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)], stops: [0, 0.25, 0.6, 1]),
                  ),
                  child: SafeArea(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([p, Settings.instance]),
                      builder: (context, _) {
                        final t = p.current;
                        return Column(
                          children: [
                            Row(
                              children: [
                                IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 32), onPressed: () => Navigator.pop(context)),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(t?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                                      Text(t?.artists ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                                    ],
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    _later();
                                    showQualityPicker(context);
                                  },
                                  icon: const Icon(Icons.hd_rounded, color: Colors.white),
                                  label: Text(qualityLabel(Settings.instance.videoQuality), style: const TextStyle(color: Colors.white)),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ),
                            const Spacer(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(iconSize: 40, icon: const Icon(Icons.skip_previous_rounded, color: Colors.white), onPressed: () => p.previous()),
                                const SizedBox(width: 24),
                                IconButton(
                                  iconSize: 56,
                                  icon: Icon(p.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                                  onPressed: () {
                                    _later();
                                    p.isPlaying ? p.pause() : p.play();
                                  },
                                ),
                                const SizedBox(width: 24),
                                IconButton(iconSize: 40, icon: const Icon(Icons.skip_next_rounded, color: Colors.white), onPressed: () => p.next()),
                              ],
                            ),
                            const Spacer(),
                            StreamBuilder<Duration>(
                              stream: p.positions(const Duration(milliseconds: 500)),
                              builder: (context, _) {
                                final total = p.duration ?? Duration.zero;
                                final at = p.position;
                                final f = total.inMilliseconds == 0 ? 0.0 : (at.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0).toDouble();
                                return Padding(
                                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                                  child: Row(
                                    children: [
                                      Text(_fmt(at), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                      Expanded(
                                        child: SliderTheme(
                                          data: const SliderThemeData(trackHeight: 3, thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: RoundSliderOverlayShape(overlayRadius: 14)),
                                          child: Slider(
                                            value: _drag ?? f,
                                            activeColor: Colors.white,
                                            inactiveColor: Colors.white30,
                                            onChanged: (v) {
                                              _later();
                                              setState(() => _drag = v);
                                            },
                                            onChangeEnd: (v) {
                                              p.seek(Duration(milliseconds: (v * total.inMilliseconds).round()));
                                              setState(() => _drag = null);
                                            },
                                          ),
                                        ),
                                      ),
                                      Text(_fmt(total), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
