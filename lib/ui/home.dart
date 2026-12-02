import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../store.dart';
import '../strings.dart';
import 'widgets.dart';

/// Home: a large title, what you played lately, then YouTube Music's shelves with the
/// first carousel shown as big feature cards.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => FeedScreen(title: tr('home'), load: YtMusic.instance.home, withRecent: true);
}

/// A tab made of shelves: Home and New.
class FeedScreen extends StatefulWidget {
  final String title;
  final Future<List<Shelf>> Function() load;
  final bool withRecent;

  const FeedScreen({super.key, required this.title, required this.load, this.withRecent = false});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  late Future<List<Shelf>> _future = widget.load();

  Future<void> _refresh() async {
    final f = widget.load();
    setState(() {
      _future = f;
    });
    await f.catchError((_) => <Shelf>[]);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _refresh,
        edgeOffset: pad.top,
        child: FutureBuilder<List<Shelf>>(
          future: _future,
          builder: (context, snap) {
            final shelves = (snap.data ?? const <Shelf>[]).where((s) => !s.isEmpty).toList();
            final featureAt = shelves.indexWhere((s) => s.cards.isNotEmpty);
            return ListenableBuilder(
              listenable: Store.instance,
              builder: (context, _) {
                final recent = widget.withRecent ? Store.instance.recent.take(12).toList() : const <Track>[];
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(top: pad.top + 10, bottom: pad.bottom + 28),
                  children: [
                    LargeTitle(widget.title),
                    if (recent.isNotEmpty)
                      ShelfView(
                        shelf: Shelf(
                          title: tr('listen_again'),
                          cards: [
                            for (final t in recent)
                              MusicCard(title: t.title, subtitle: t.artists, thumb: t.art(320) ?? t.thumb, kind: CardKind.song, id: t.id),
                          ],
                        ),
                      ),
                    if (!snap.hasData) Loading(error: snap.error, retry: _refresh),
                    for (var i = 0; i < shelves.length; i++) ShelfView(shelf: shelves[i], feature: i == featureAt),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
