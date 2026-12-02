import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../theme.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with AutomaticKeepAliveClientMixin {
  final _input = TextEditingController();
  SearchFilter _filter = SearchFilter.songs;
  String _query = '';
  Future<Object>? _future;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _run() {
    final q = _input.text.trim();
    if (q.isEmpty) return;
    _query = q;
    setState(() {
      _future = _filter == SearchFilter.songs ? YtMusic.instance.searchSongs(q) : YtMusic.instance.searchCards(q, _filter);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    const labels = {
      SearchFilter.songs: 'Songs',
      SearchFilter.albums: 'Albums',
      SearchFilter.artists: 'Artists',
      SearchFilter.playlists: 'Playlists',
    };
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Glass(
              radius: BorderRadius.circular(18),
              opacity: 0.10,
              child: TextField(
                controller: _input,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _run(),
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Songs, albums, artists',
                  hintStyle: const TextStyle(color: Brand.textDim),
                  border: InputBorder.none,
                  prefixIcon: const Icon(Icons.search_rounded, color: Brand.textDim),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.close_rounded, color: Brand.textDim),
                    onPressed: () {
                      _input.clear();
                      setState(() {
                        _future = null;
                        _query = '';
                      });
                    },
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in SearchFilter.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(labels[f]!),
                      selected: _filter == f,
                      selectedColor: Brand.violet,
                      onSelected: (_) {
                        setState(() => _filter = f);
                        if (_query.isNotEmpty) _run();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _future == null
                ? const Center(child: Text('Search YouTube Music', style: TextStyle(color: Brand.textDim)))
                : FutureBuilder<Object>(
                    future: _future,
                    builder: (context, snap) {
                      if (!snap.hasData) return Loading(error: snap.error, retry: _run);
                      final data = snap.data!;
                      if (data is List<Track>) {
                        if (data.isEmpty) return const Center(child: Text('No results', style: TextStyle(color: Brand.textDim)));
                        return ListView.builder(
                          itemCount: data.length,
                          itemBuilder: (_, i) => TrackTile(track: data[i], tracks: data, index: i),
                        );
                      }
                      final cards = data as List<MusicCard>;
                      if (cards.isEmpty) return const Center(child: Text('No results', style: TextStyle(color: Brand.textDim)));
                      return ListView.builder(
                        itemCount: cards.length,
                        itemBuilder: (_, i) => CardRow(card: cards[i]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
