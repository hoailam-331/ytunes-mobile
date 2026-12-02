import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../player.dart';
import '../strings.dart';
import '../theme.dart';
import 'now_playing.dart';
import 'widgets.dart';

/// The glass capsule over the tab bar with the song, play/pause and next; tap or swipe
/// up opens Now playing.
class MiniPlayer extends StatelessWidget {
  final bool padBottom;

  const MiniPlayer({super.key, this.padBottom = true});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final t = p.current;
        if (t == null) return const SizedBox.shrink();
        final bar = Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: GestureDetector(
            onTap: () => openNowPlaying(context),
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -200) openNowPlaying(context);
            },
            child: Glass(
              radius: BorderRadius.circular(30),
              opacity: 0.14,
              blur: 30,
              child: SizedBox(
                height: 58,
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Artwork(url: t.thumb, size: 42, radius: 21),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                          Text(
                            p.error != null ? tr('cant_play') : t.artists,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.error != null ? Brand.pink : Brand.textDim, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<PlayerState>(
                      stream: p.player.playerStateStream,
                      builder: (context, snap) {
                        final playing = snap.data?.playing ?? false;
                        if (p.loading) {
                          return const Padding(
                            padding: EdgeInsets.all(13),
                            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                          );
                        }
                        return IconButton(
                          iconSize: 32,
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            p.toggle();
                          },
                          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        );
                      },
                    ),
                    IconButton(
                      iconSize: 30,
                      onPressed: p.hasNext ? p.next : null,
                      icon: const Icon(Icons.fast_forward_rounded),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        );
        return padBottom ? SafeArea(top: false, child: bar) : bar;
      },
    );
  }
}
