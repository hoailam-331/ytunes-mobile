import 'package:flutter/material.dart';

import '../player.dart';
import '../theme.dart';
import 'now_playing.dart';
import 'widgets.dart';

/// The glass strip above the tabs with the song and play/pause; tap opens Now playing.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final t = p.current;
        if (t == null) return const SizedBox.shrink();
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: GestureDetector(
              onTap: () => openNowPlaying(context),
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < -200) openNowPlaying(context);
              },
              child: Glass(
                radius: BorderRadius.circular(20),
                opacity: 0.12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
                      child: Row(
                        children: [
                          Hero(tag: 'art', child: Artwork(url: t.thumb, size: 44, radius: 10)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  p.error != null ? 'Couldn\'t play this song' : t.artists,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.error != null ? Brand.pink : Brand.textDim, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (p.loading)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                            )
                          else
                            IconButton(
                              iconSize: 32,
                              onPressed: p.toggle,
                              icon: Icon(p.player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                            ),
                          IconButton(
                            onPressed: p.hasNext ? p.next : null,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<Duration>(
                      stream: p.player.positionStream,
                      builder: (context, snap) {
                        final pos = snap.data ?? Duration.zero;
                        final total = p.player.duration ?? Duration.zero;
                        final double f = total.inMilliseconds == 0 ? 0.0 : (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0).toDouble();
                        return Container(
                          height: 3,
                          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(2)),
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: f,
                            child: Container(decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(2))),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
