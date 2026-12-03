// Now playing, as Apple Music lays it out: the cover over the song's flowing colours
// (smaller while paused), title and artist with Favorite and More, a thin seek bar,
// the transport, volume, and Lyrics and Playing Next at the bottom.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/account.dart';
import '../api/models.dart';
import '../player.dart';
import '../settings.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'backdrop.dart';
import 'cast_sheet.dart';
import 'cover_flow.dart';
import 'video_view.dart';
import 'visualizer.dart';
import 'lyrics_view.dart';
import 'motion_artwork.dart';
import 'np_panels.dart';
import 'widgets.dart';

void openNowPlaying(BuildContext context, {bool lyrics = false}) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => NowPlaying(startWithLyrics: lyrics),
      transitionsBuilder: (_, anim, __, child) {
        final curve = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curve), child: child);
      },
    ),
  );
}

enum _Panel { cover, lyrics, queue }

class NowPlaying extends StatefulWidget {
  final bool startWithLyrics;

  const NowPlaying({super.key, this.startWithLyrics = false});

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> {
  late _Panel _panel = widget.startWithLyrics ? _Panel.lyrics : _Panel.cover;
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    // Once it covers the pages, their background holds still (nobody sees it).
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) BackdropClock.instance.pagesCovered.value = true;
    });
  }

  @override
  void dispose() {
    BackdropClock.instance.pagesCovered.value = false;
    super.dispose();
  }

  void _toggle(_Panel p) {
    HapticFeedback.selectionClick();
    setState(() => _panel = _panel == p ? _Panel.cover : p);
  }

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([p, Store.instance, Account.instance]),
      builder: (context, _) {
        final t = p.current;
        if (t == null) return const SizedBox.shrink();
        return GestureDetector(
          onVerticalDragStart: (_) => BackdropClock.instance.pagesCovered.value = false,
          onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0.0, 600.0).toDouble()),
          onVerticalDragEnd: (d) {
            if (_drag > 140 || (d.primaryVelocity ?? 0) > 900) {
              Navigator.of(context).pop();
            } else {
              setState(() => _drag = 0);
              BackdropClock.instance.pagesCovered.value = true;
            }
          },
          child: AnimatedContainer(
            duration: Duration(milliseconds: _drag == 0 ? 250 : 0),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, _drag, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(top: Radius.circular(_drag > 0 ? 28 : 0)),
              child: Material(
                color: Colors.black,
                child: Builder(
                  builder: (context) {
                    final playing = p.isPlaying;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        ThemedBackdrop(coverUrl: t.art(226), bigCoverUrl: t.art(720), playing: playing),
                        SafeArea(
                          child: Column(
                            children: [
                              const SizedBox(height: 6),
                              Container(width: 38, height: 5, decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(3))),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 320),
                                  switchInCurve: Curves.easeOutCubic,
                                  child: switch (_panel) {
                                    _Panel.cover => _CoverPanel(key: const ValueKey('cover'), track: t, playing: playing),
                                    _Panel.lyrics => Column(
                                        key: const ValueKey('lyrics'),
                                        children: [
                                          _CompactHeader(track: t),
                                          Expanded(child: LyricsView(lyrics: p.lyrics, loading: p.lyricsLoading)),
                                        ],
                                      ),
                                    _Panel.queue => Column(
                                        key: const ValueKey('queue'),
                                        children: [
                                          _CompactHeader(track: t),
                                          const Expanded(child: QueueTabs()),
                                        ],
                                      ),
                                  },
                                ),
                              ),
                              if (_panel == _Panel.cover) _TitleRow(track: t),
                              if (p.error != null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(28, 4, 28, 0),
                                  child: Text('${tr('cant_play')}: ${p.error}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFF8FB8), fontSize: 12)),
                                ),
                              const _SeekBar(),
                              _Transport(playing: playing),
                              if (_panel == _Panel.cover) const _Volume(),
                              _BottomBar(panel: _panel, onLyrics: () => _toggle(_Panel.lyrics), onQueue: () => _toggle(_Panel.queue)),
                              const SizedBox(height: 4),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The cover (Apple Music's animated one where the album has it), full size while
/// playing and settling smaller when paused; or, in Video mode, the music video with
/// full screen and quality buttons. Song | Video sits on top.
class _CoverPanel extends StatelessWidget {
  final Track track;
  final bool playing;

  const _CoverPanel({super.key, required this.track, required this.playing});

  void _pick(BuildContext context, bool video) {
    HapticFeedback.selectionClick();
    final p = PlayerController.instance;
    Settings.instance.update((s) => s.videoMode = video);
    // The other version plays where there is one, as YouTube Music switches.
    if (p.counterpart != null && p.currentIsVideo != video) p.switchVersion();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => LayoutBuilder(
        builder: (context, c) {
          final p = PlayerController.instance;
          final showToggle = !track.episode;
          final videoMode = showToggle && Settings.instance.videoMode;
          final hasVideo = p.currentIsVideo || p.counterpart != null;
          final room = c.maxWidth - 56 < c.maxHeight - (showToggle ? 90 : 40) ? c.maxWidth - 56 : c.maxHeight - (showToggle ? 90 : 40);
          final size = room < 120 ? 120.0 : room;
          final radius = Look.instance.theme.coverRadius;
          Widget picture;
          if (videoMode && p.currentIsVideo) {
            picture = SizedBox(
              width: c.maxWidth - 32,
              child: Stack(
                children: [
                  VideoView(videoId: track.id, radius: radius),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Row(
                      children: [
                        _VideoChip(
                          label: qualityLabel(Settings.instance.videoQuality),
                          icon: Icons.hd_rounded,
                          onTap: () => showQualityPicker(context),
                        ),
                        const SizedBox(width: 8),
                        _VideoChip(icon: Icons.fullscreen_rounded, onTap: () => openFullscreenVideo(context, track.id)),
                      ],
                    ),
                  ),
                ],
              ),
            );
          } else {
            // A video's cover is its song's when known (square, as Apple Music shows it).
            final still = p.currentIsVideo ? (p.counterpart?.art(720) ?? track.art(720)) : track.art(720);
            picture = AnimatedScale(
              scale: playing ? 1.0 : 0.80,
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  boxShadow: [BoxShadow(color: Colors.black.withAlpha(playing ? 110 : 60), blurRadius: playing ? 44 : 20, offset: Offset(0, playing ? 22 : 10))],
                ),
                child: MotionArtwork(still: still, motion: Settings.instance.animatedCovers ? p.motion : null, size: size, radius: radius, playing: playing),
              ),
            );
          }
          return Stack(
            children: [
              if (Settings.instance.visualizer && (Platform.isAndroid || p.native != null)) const Positioned(left: 0, right: 0, bottom: 0, child: VisualizerBars()),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showToggle)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _VersionSwitch(video: videoMode, onChanged: (v) => _pick(context, v)),
                      ),
                    picture,
                    if (videoMode && !hasVideo)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(tr('no_video'), style: TextStyle(color: Colors.white.withAlpha(170), fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _VideoChip extends StatelessWidget {
  final String? label;
  final IconData icon;
  final VoidCallback onTap;

  const _VideoChip({this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: label == null ? 7 : 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.black.withAlpha(140), borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 20),
            if (label != null) ...[
              const SizedBox(width: 4),
              Text(label!, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Song | Video, as YouTube Music switches between a song and its music video.
class _VersionSwitch extends StatelessWidget {
  final bool video;
  final ValueChanged<bool> onChanged;

  const _VersionSwitch({required this.video, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, bool on, bool value) => GestureDetector(
          onTap: on ? null : () => onChanged(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
            decoration: BoxDecoration(color: on ? Colors.white.withAlpha(235) : Colors.transparent, borderRadius: BorderRadius.circular(18)),
            child: Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: on ? Colors.black : Colors.white)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(21)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg(tr('song'), !video, false), seg(tr('video'), video, true)]),
    );
  }
}

/// Title and artist on the left; Favorite and More on the right.
class _TitleRow extends StatelessWidget {
  final Track track;

  const _TitleRow({required this.track});

  @override
  Widget build(BuildContext context) {
    final fav = isLoved(track);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 14, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 2),
                Text(track.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, color: Colors.white.withAlpha(165))),
              ],
            ),
          ),
          _RoundButton(icon: fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, onTap: () => toggleLove(context, track)),
          const SizedBox(width: 10),
          _RoundButton(icon: Icons.more_horiz_rounded, onTap: () => showTrackMenu(context, track, nowPlaying: true)),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _RoundButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withAlpha(36),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(7), child: Icon(icon, color: Colors.white, size: 22)),
      ),
    );
  }
}

/// A small cover and the song's names, over Lyrics and Playing Next.
class _CompactHeader extends StatelessWidget {
  final Track track;

  const _CompactHeader({required this.track});

  @override
  Widget build(BuildContext context) {
    final fav = isLoved(track);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 14, 4),
      child: Row(
        children: [
          Container(
            decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 12, offset: Offset(0, 4))]),
            child: Artwork(url: track.art(226), size: 64, radius: 8),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
                Text(track.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: Colors.white.withAlpha(165))),
              ],
            ),
          ),
          _RoundButton(icon: fav ? Icons.favorite_rounded : Icons.favorite_border_rounded, onTap: () => toggleLove(context, track)),
          const SizedBox(width: 10),
          _RoundButton(icon: Icons.more_horiz_rounded, onTap: () => showTrackMenu(context, track, nowPlaying: true)),
        ],
      ),
    );
  }
}

/// A thin bar that thickens while dragged, with the times under it.
class _SeekBar extends StatefulWidget {
  const _SeekBar();

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  final Stream<Duration> _positions = PlayerController.instance.positions(const Duration(milliseconds: 200));
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    return StreamBuilder<Duration>(
      stream: _positions,
      builder: (context, snap) {
        final total = player.duration ?? Duration.zero;
        final pos = player.restoredPosition ?? snap.data ?? Duration.zero;
        final totalMs = total.inMilliseconds;
        final f = _drag ?? (totalMs == 0 ? 0.0 : (pos.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble());
        final shown = Duration(milliseconds: (f * totalMs).round());
        return Padding(
          padding: const EdgeInsets.fromLTRB(28, 18, 28, 0),
          child: LayoutBuilder(
            builder: (context, c) {
              void at(double x) => setState(() => _drag = (x / c.maxWidth).clamp(0.0, 1.0).toDouble());
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => at(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
                onHorizontalDragEnd: (_) {
                  final v = _drag;
                  if (v != null) player.seek(Duration(milliseconds: (v * totalMs).round()));
                  setState(() => _drag = null);
                },
                onTapUp: (d) => player.seek(Duration(milliseconds: (d.localPosition.dx / c.maxWidth * totalMs).round())),
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: _drag == null ? 7 : 12,
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(color: Colors.white.withAlpha(60), borderRadius: BorderRadius.circular(6)),
                          child: FractionallySizedBox(
                            widthFactor: f,
                            heightFactor: 1,
                            child: Container(decoration: BoxDecoration(color: Colors.white.withAlpha(_drag == null ? 200 : 255), borderRadius: BorderRadius.circular(6))),
                          ),
                        ),
                        for (final (label, at) in [('A', PlayerController.instance.loopA), ('B', PlayerController.instance.loopB)])
                          if (at != null && totalMs > 0)
                            Positioned(
                              left: (at.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble() * c.maxWidth - 7,
                              top: -16,
                              child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFB39DFF))),
                            ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text(formatDuration(shown), style: TextStyle(color: Colors.white.withAlpha(150), fontSize: 12, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        Text('-${formatDuration(total - shown)}', style: TextStyle(color: Colors.white.withAlpha(150), fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _Transport extends StatelessWidget {
  final bool playing;

  const _Transport({required this.playing});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _PressIcon(icon: Icons.fast_rewind_rounded, size: 46, onTap: p.previous),
          SizedBox(
            width: 80,
            height: 80,
            child: p.loading
                ? const Center(child: SizedBox(width: 34, height: 34, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)))
                : _PressIcon(
                    icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 68,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      p.toggle();
                    },
                  ),
          ),
          _PressIcon(icon: Icons.fast_forward_rounded, size: 46, onTap: p.hasNext ? p.next : null),
        ],
      ),
    );
  }
}

/// An icon that shrinks a little under the finger, as the player's buttons do.
class _PressIcon extends StatefulWidget {
  final IconData icon;
  final double size;
  final VoidCallback? onTap;

  const _PressIcon({required this.icon, required this.size, required this.onTap});

  @override
  State<_PressIcon> createState() => _PressIconState();
}

class _PressIconState extends State<_PressIcon> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: () => setState(() => _down = false),
      onTapUp: enabled
          ? (_) {
              setState(() => _down = false);
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.82 : 1,
        duration: const Duration(milliseconds: 140),
        child: Icon(widget.icon, size: widget.size, color: enabled ? Colors.white : Colors.white38),
      ),
    );
  }
}

/// The app's volume, from quiet to loud.
class _Volume extends StatelessWidget {
  const _Volume();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 2, 22, 0),
      child: Row(
        children: [
          Icon(Icons.volume_mute_rounded, color: Colors.white.withAlpha(150), size: 20),
          Expanded(
            child: ListenableBuilder(
              listenable: PlayerController.instance,
              builder: (context, _) => SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 6,
                  activeTrackColor: Colors.white.withAlpha(210),
                  inactiveTrackColor: Colors.white.withAlpha(60),
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 0),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(value: PlayerController.instance.userVolume, onChanged: PlayerController.instance.setUserVolume),
              ),
            ),
          ),
          Icon(Icons.volume_up_rounded, color: Colors.white.withAlpha(150), size: 20),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final _Panel panel;
  final VoidCallback onLyrics;
  final VoidCallback onQueue;

  const _BottomBar({required this.panel, required this.onLyrics, required this.onQueue});

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, bool on, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: on ? Colors.white.withAlpha(235) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 24, color: on ? Colors.black : Colors.white.withAlpha(190)),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 10, 40, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          button(Icons.format_quote_rounded, panel == _Panel.lyrics, onLyrics),
          if (Platform.isIOS) const SizedBox(width: 42, height: 42, child: UiKitView(viewType: 'ytunes/airplay')),
          const CastButton(),
          button(Icons.bedtime_rounded, PlayerController.instance.sleepAt != null || PlayerController.instance.sleepAfterSong, () => showSleepTimer(context)),
          button(Icons.list_rounded, panel == _Panel.queue, onQueue),
        ],
      ),
    );
  }
}

/// Playing Next: shuffle, repeat and autoplay, then the songs to come, dragged to reorder.
class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final start = p.index + 1;
        final upcoming = start < p.queue.length ? p.queue.length - start : 0;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
              child: Row(
                children: [
                  _Pill(icon: Icons.shuffle_rounded, on: false, onTap: p.shuffleUpNext),
                  const SizedBox(width: 10),
                  _Pill(icon: Icons.auto_awesome_rounded, on: false, onTap: p.smartShuffle),
                  const SizedBox(width: 10),
                  _Pill(icon: p.repeatOne ? Icons.repeat_one_rounded : Icons.repeat_rounded, on: p.repeatOne, onTap: p.toggleRepeat),
                  const SizedBox(width: 10),
                  _Pill(icon: Icons.all_inclusive_rounded, on: p.autoplay, onTap: () => p.setAutoplay(!p.autoplay)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
              child: Row(
                children: [
                  Text(tr('up_next'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                  const Spacer(),
                  if (p.autoplay) Text(tr('autoplay'), style: TextStyle(color: Colors.white.withAlpha(150), fontSize: 13)),
                ],
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: upcoming,
                onReorder: (from, to) => p.move(start + from, start + to),
                proxyDecorator: (child, _, __) => Material(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(10), child: child),
                itemBuilder: (context, i) {
                  final t = p.queue[start + i];
                  return Dismissible(
                    key: ValueKey('q${t.id}$i'),
                    direction: DismissDirection.endToStart,
                    background: Container(color: const Color(0xCCFF3B30), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete_rounded)),
                    onDismissed: (_) {
                      final at = start + i;
                      final removed = p.removeAt(at);
                      if (removed != null) undoToast(context, tr('removed_queue'), undo: () => p.insertAt(at, removed));
                    },
                    child: ListTile(
                      contentPadding: const EdgeInsets.only(left: 22, right: 8),
                      leading: Artwork(url: t.thumb, size: 44, radius: 6),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500)),
                      subtitle: Row(children: [
                        if (p.suggested.contains(t.id)) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.auto_awesome_rounded, size: 13, color: Color(0xFFB39DFF))),
                        Expanded(child: Text(t.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withAlpha(150)))),
                      ]),
                      trailing: ReorderableDragStartListener(index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle_rounded, color: Colors.white54))),
                      onTap: () => p.jumpTo(start + i),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  const _Pill({required this.icon, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(color: on ? Colors.white.withAlpha(235) : Colors.white.withAlpha(36), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: 22, color: on ? Colors.black : Colors.white),
        ),
      ),
    );
  }
}
