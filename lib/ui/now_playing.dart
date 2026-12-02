import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../api/models.dart';
import '../player.dart';
import '../theme.dart';
import 'widgets.dart';

void openNowPlaying(BuildContext context) {
  Navigator.of(context).push(
    PageRouteBuilder(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, __, ___) => const NowPlaying(),
      transitionsBuilder: (_, anim, __, child) {
        final curve = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curve), child: child);
      },
    ),
  );
}

/// The full player: cover, controls and synced lyrics over the song's own colours.
class NowPlaying extends StatefulWidget {
  const NowPlaying({super.key});

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  bool _lyrics = false;

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final t = p.current;
        if (t == null) {
          return const Scaffold(body: SizedBox.shrink());
        }
        return Scaffold(
          backgroundColor: Brand.background,
          body: Stack(
            children: [
              // The cover, blurred huge behind everything.
              if (t.thumb != null)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.55,
                    child: ImageFiltered(
                      imageFilter: _blur,
                      child: Image.network(t.thumb!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                    ),
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Brand.background.withAlpha(90), Brand.background.withAlpha(235)],
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        _Toggle(label: 'Lyrics', on: _lyrics, onTap: () => setState(() => _lyrics = !_lyrics)),
                        const SizedBox(width: 6),
                        IconButton(
                          icon: const Icon(Icons.queue_music_rounded),
                          onPressed: () => _showQueue(context),
                        ),
                      ],
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        child: _lyrics ? LyricsView(key: const ValueKey('lyrics'), lyrics: p.lyrics, loading: p.lyricsLoading) : _Cover(key: const ValueKey('cover'), track: t),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(t.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, color: Brand.textDim)),
                          if (p.error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(p.error!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.pink, fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const _Seek(),
                    const _Controls(),
                    const SizedBox(height: 18),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showQueue(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Brand.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.75, child: QueueView()),
    );
  }
}

final ui.ImageFilter _blur = ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40);

class _Toggle extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;

  const _Toggle({required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: on ? Colors.white : Colors.white.withAlpha(30),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  final Track track;

  const _Cover({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final room = c.maxWidth - 48 < c.maxHeight - 24 ? c.maxWidth - 48 : c.maxHeight - 24;
        final size = room < 80 ? 80.0 : room;
        return Center(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 40, offset: Offset(0, 18))],
            ),
            child: Hero(tag: 'art', child: Artwork(url: track.thumb, size: size, radius: 22)),
          ),
        );
      },
    );
  }
}

class _Seek extends StatefulWidget {
  const _Seek();

  @override
  State<_Seek> createState() => _SeekState();
}

class _SeekState extends State<_Seek> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance.player;
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snap) {
        final total = player.duration ?? Duration.zero;
        final pos = snap.data ?? Duration.zero;
        final max = total.inMilliseconds.toDouble().clamp(1.0, double.infinity).toDouble();
        final value = (_drag ?? pos.inMilliseconds.toDouble()).clamp(0.0, max).toDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              Slider(
                value: value,
                max: max,
                onChanged: (v) => setState(() => _drag = v),
                onChangeEnd: (v) {
                  player.seek(Duration(milliseconds: v.round()));
                  setState(() => _drag = null);
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Text(formatDuration(Duration(milliseconds: value.round())), style: const TextStyle(color: Brand.textDim, fontSize: 12)),
                    const Spacer(),
                    Text(formatDuration(total), style: const TextStyle(color: Brand.textDim, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return StreamBuilder<PlayerState>(
      stream: p.player.playerStateStream,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              iconSize: 26,
              color: Colors.white70,
              icon: const Icon(Icons.shuffle_rounded),
              onPressed: () {
                p.shuffleUpNext();
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Up next shuffled'), duration: Duration(seconds: 1)));
              },
            ),
            IconButton(iconSize: 40, icon: const Icon(Icons.skip_previous_rounded), onPressed: p.previous),
            GestureDetector(
              onTap: p.toggle,
              child: Container(
                width: 74,
                height: 74,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                child: p.loading
                    ? const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(strokeWidth: 3, color: Brand.background))
                    : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 44, color: Brand.background),
              ),
            ),
            IconButton(iconSize: 40, icon: const Icon(Icons.skip_next_rounded), onPressed: p.hasNext ? p.next : null),
            StreamBuilder<LoopMode>(
              stream: p.player.loopModeStream,
              builder: (context, s) {
                final mode = s.data ?? LoopMode.off;
                return IconButton(
                  iconSize: 26,
                  color: mode == LoopMode.off ? Colors.white70 : Brand.teal,
                  icon: Icon(mode == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded),
                  onPressed: () => p.player.setLoopMode(mode == LoopMode.off ? LoopMode.one : LoopMode.off),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Synced lyrics that follow the song, the line being sung bright and centred.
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
  int _active = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow(int i) {
    if (i == _active) return;
    _active = i;
    final key = _keys[i];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lyrics;
    if (l.isEmpty) {
      return Center(
        child: widget.loading
            ? const CircularProgressIndicator(color: Brand.violet)
            : const Text('No lyrics for this song', style: TextStyle(color: Brand.textDim)),
      );
    }
    if (!l.synced) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Text(l.plain!, style: const TextStyle(fontSize: 22, height: 1.5, fontWeight: FontWeight.w700)),
      );
    }
    final player = PlayerController.instance.player;
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        var current = -1;
        for (var i = 0; i < l.lines.length; i++) {
          if (l.lines[i].at <= pos) current = i;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow(current));
        return ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
            stops: [0, 0.12, 0.85, 1],
          ).createShader(r),
          blendMode: BlendMode.dstIn,
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 120),
            itemCount: l.lines.length,
            itemBuilder: (context, i) {
              final line = l.lines[i];
              final key = _keys.putIfAbsent(i, () => GlobalKey());
              final active = i == current;
              return GestureDetector(
                key: key,
                onTap: () => player.seek(line.at),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 250),
                    style: TextStyle(
                      fontSize: active ? 28 : 24,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                      color: active ? Colors.white : Colors.white.withAlpha(i < current ? 80 : 110),
                      shadows: active ? const [Shadow(color: Color(0xAA8B6CFF), blurRadius: 18)] : null,
                    ),
                    child: Text(line.text.isEmpty ? '♪' : line.text),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// The queue: what's playing and what comes next.
class QueueView extends StatelessWidget {
  const QueueView({super.key});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        return ListView.builder(
          itemCount: p.queue.length,
          itemBuilder: (context, i) {
            final t = p.queue[i];
            final here = i == p.index;
            return ListTile(
              leading: Artwork(url: t.thumb, size: 46),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: here ? Brand.violet : Colors.white)),
              subtitle: Text(t.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Brand.textDim)),
              trailing: here
                  ? const Icon(Icons.graphic_eq_rounded, color: Brand.violet)
                  : IconButton(icon: const Icon(Icons.close_rounded, color: Brand.textDim), onPressed: () => p.removeAt(i)),
              onTap: () => p.jumpTo(i),
            );
          },
        );
      },
    );
  }
}
