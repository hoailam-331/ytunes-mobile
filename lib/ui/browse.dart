import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../strings.dart';
import 'home.dart';
import 'pages.dart';
import 'widgets.dart';

/// New: YouTube Music's new releases and charts, then Moods & genres.
class BrowseScreen extends StatelessWidget {
  const BrowseScreen({super.key});

  @override
  Widget build(BuildContext context) => FeedScreen(
        title: tr('browse'),
        load: (_) async => HomeFeed(shelves: await YtMusic.instance.explore()),
        footer: const [_Moods()],
      );
}

/// Moods & genres as coloured tiles, two to a row.
class _Moods extends StatefulWidget {
  const _Moods();

  @override
  State<_Moods> createState() => _MoodsState();
}

class _MoodsState extends State<_Moods> {
  late final Future<List<MoodGroup>> _future = YtMusic.instance.moods();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MoodGroup>>(
      future: _future,
      builder: (context, snap) {
        final groups = snap.data ?? const <MoodGroup>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final g in groups) ...[
              SectionHeader(g.title),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final w = (c.maxWidth - 12) / 2;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [for (final m in g.moods) _MoodTile(mood: m, width: w)],
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MoodTile extends StatelessWidget {
  final Mood mood;
  final double width;

  const _MoodTile({required this.mood, required this.width});

  @override
  Widget build(BuildContext context) {
    final color = mood.color == 0 ? const Color(0xFF8B6CFF) : Color(0xFF000000 | (mood.color & 0xFFFFFF));
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MoodPage(mood: mood))),
      child: Container(
        width: width,
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.bottomLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.black, 0.45)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(mood.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
        ),
      ),
    );
  }
}

/// A mood's or genre's playlists and songs.
class MoodPage extends StatefulWidget {
  final Mood mood;

  const MoodPage({super.key, required this.mood});

  @override
  State<MoodPage> createState() => _MoodPageState();
}

class _MoodPageState extends State<MoodPage> {
  late Future<List<Shelf>> _future = YtMusic.instance.mood(widget.mood.params);

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      child: FutureBuilder<List<Shelf>>(
        future: _future,
        builder: (context, snap) {
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: MediaQuery.paddingOf(context).bottom + 28),
            children: [
              LargeTitle(widget.mood.title),
              if (!snap.hasData) Loading(error: snap.error, retry: () => setState(() => _future = YtMusic.instance.mood(widget.mood.params))),
              for (final s in snap.data ?? const <Shelf>[]) ShelfView(shelf: s),
            ],
          );
        },
      ),
    );
  }
}
