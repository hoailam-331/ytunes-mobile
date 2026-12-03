import 'dart:async';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'recognize.dart';
import 'widgets.dart';

/// Search: a large title and a rounded field; recent searches while it is empty,
/// suggestions while typing, then results with Songs, Albums, Artists, Playlists.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  SearchFilter _filter = SearchFilter.songs;
  String _query = '';
  Future<Object>? _future;
  List<String> _suggestions = const [];
  List<Track> _suggestedSongs = const [];
  List<MusicCard> _suggestedCards = const [];
  Timer? _debounce;
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) {
    setState(() => _typing = true);
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() {
        _suggestions = const [];
        _suggestedSongs = const [];
        _suggestedCards = const [];
      });
      return;
    }
    // Words to finish the search, and the songs they point to, a moment after typing.
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      try {
        final (words, songs, cards) = await YtMusic.instance.suggestionsRich(q);
        if (!mounted || _input.text.trim() != q) return;
        setState(() {
          _suggestions = words.take(5).toList();
          _suggestedSongs = songs;
          _suggestedCards = cards.take(3).toList();
        });
        if (songs.length < 3) {
          final more = await YtMusic.instance.searchSongs(q);
          if (!mounted || _input.text.trim() != q) return;
          final seen = {for (final t in songs) t.id};
          setState(() => _suggestedSongs = [...songs, ...more.where((t) => !seen.contains(t.id))].take(6).toList());
        }
      } catch (_) {}
    });
  }

  void _run([String? text]) {
    final q = (text ?? _input.text).trim();
    if (q.isEmpty) return;
    if (text != null) _input.text = text;
    _focus.unfocus();
    Store.instance.searched(q);
    setState(() {
      _query = q;
      _typing = false;
      _future = _filter == SearchFilter.songs ? YtMusic.instance.searchSongs(q) : YtMusic.instance.searchCards(q, _filter);
    });
  }

  void _clear() {
    _input.clear();
    setState(() {
      _future = null;
      _query = '';
      _suggestions = const [];
      _suggestedSongs = const [];
      _suggestedCards = const [];
      _typing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final labels = {
      SearchFilter.songs: tr('songs'),
      SearchFilter.albums: tr('albums'),
      SearchFilter.artists: tr('artists'),
      SearchFilter.playlists: tr('playlists'),
    };
    final editing = _focus.hasFocus;
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Padding(
        padding: EdgeInsets.only(top: pad.top + 10),
        child: Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: editing ? const SizedBox(width: double.infinity) : LargeTitle(tr('search')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.only(left: 12, right: 4),
                      decoration: BoxDecoration(color: Brand.fill, borderRadius: BorderRadius.circular(14)),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, color: Brand.textDim, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              focusNode: _focus,
                              textInputAction: TextInputAction.search,
                              textAlignVertical: TextAlignVertical.center,
                              onChanged: _changed,
                              onSubmitted: (_) => _run(),
                              cursorColor: Brand.accentText,
                              cursorHeight: 20,
                              style: TextStyle(fontSize: 17, height: 1.2, color: Brand.text),
                              decoration: InputDecoration.collapsed(
                                hintText: tr('search_hint'),
                                hintStyle: TextStyle(color: Brand.textDim, fontSize: 17, height: 1.2),
                              ),
                            ),
                          ),
                          if (_input.text.isEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.mic_rounded, color: Brand.accentText, size: 22),
                              tooltip: tr('recognize'),
                              onPressed: () => openRecognize(context),
                            )
                          else
                            IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.cancel_rounded, color: Brand.textDim, size: 19), onPressed: _clear),
                        ],
                      ),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    child: editing
                        ? TextButton(
                            onPressed: () {
                              _focus.unfocus();
                              if (_query.isEmpty) _clear();
                            },
                            child: Text(tr('cancel'), style: TextStyle(color: Brand.accentText, fontSize: 16)),
                          )
                        : const SizedBox(width: 8),
                  ),
                ],
              ),
            ),
            if (_future != null && !(_typing && editing))
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final f in SearchFilter.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _filter = f);
                            _run(_query);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _filter == f ? Brand.text : Brand.fill,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Text(labels[f]!, style: TextStyle(fontWeight: FontWeight.w600, color: _filter == f ? Brand.background : Brand.text)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: _body(pad.bottom + 28, editing),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(double bottom, bool editing) {
    // Suggestions while typing.
    if (editing && _typing && _input.text.trim().isNotEmpty) {
      return ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(bottom: bottom + MediaQuery.viewInsetsOf(context).bottom),
        children: [
          for (final s in _suggestions) _Suggestion(text: s, typed: _input.text.trim(), onTap: () => _run(s)),
          if (_suggestedSongs.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(tr('songs'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text)),
            ),
            for (var i = 0; i < _suggestedSongs.length; i++)
              SizedBox(height: 64, child: TrackTile(track: _suggestedSongs[i], tracks: _suggestedSongs, index: i)),
          ],
          if (_suggestedCards.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final c in _suggestedCards) CardRow(card: c),
          ],
        ],
      );
    }
    // Recent searches when there is nothing yet.
    if (_future == null) {
      return ListenableBuilder(
        listenable: Store.instance,
        builder: (context, _) {
          final recent = Store.instance.searches;
          if (recent.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 120),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.music_note_rounded, size: 54, color: Brand.textDim),
                    const SizedBox(height: 10),
                    Text(tr('search_hint'), style: TextStyle(color: Brand.textDim, fontSize: 15)),
                  ],
                ),
              ),
            );
          }
          return ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(bottom: bottom + MediaQuery.viewInsetsOf(context).bottom),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                child: Row(
                  children: [
                    Expanded(child: Text(tr('recent_searches'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                    TextButton(
                      onPressed: Store.instance.clearSearches,
                      child: Text(tr('clear'), style: TextStyle(color: Brand.accentText, fontSize: 16)),
                    ),
                  ],
                ),
              ),
              for (final q in recent)
                InkWell(
                  onTap: () => _run(q),
                  child: Container(
                    margin: const EdgeInsets.only(left: 16),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Brand.divider, width: 0.5))),
                    child: Row(
                      children: [
                        Icon(Icons.history_rounded, color: Brand.textDim, size: 20),
                        const SizedBox(width: 12),
                        Expanded(child: Text(q, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17))),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }
    return FutureBuilder<Object>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) return Loading(error: snap.error, retry: () => _run(_query));
        final data = snap.data!;
        Widget none() => Center(child: Text(tr('no_results'), style: TextStyle(color: Brand.textDim, fontSize: 17, fontWeight: FontWeight.w600)));
        if (data is List<Track>) {
          if (data.isEmpty) return none();
          return ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(bottom: bottom),
            itemCount: data.length,
            itemBuilder: (_, i) => SizedBox(height: 66, child: TrackTile(track: data[i], tracks: data, index: i)),
          );
        }
        final cards = data as List<MusicCard>;
        if (cards.isEmpty) return none();
        return ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: bottom),
          itemCount: cards.length,
          itemBuilder: (_, i) => CardRow(card: cards[i]),
        );
      },
    );
  }
}

/// A search to finish the words: what was typed dim, the rest bold, as iPhone shows it.
class _Suggestion extends StatelessWidget {
  final String text;
  final String typed;
  final VoidCallback onTap;

  const _Suggestion({required this.text, required this.typed, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final starts = typed.isNotEmpty && text.toLowerCase().startsWith(typed.toLowerCase());
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Icon(Icons.search_rounded, color: Brand.textDim, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  if (starts) TextSpan(text: text.substring(0, typed.length), style: TextStyle(color: Brand.textDim, fontWeight: FontWeight.w400)),
                  TextSpan(text: starts ? text.substring(typed.length) : text, style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17),
              ),
            ),
            Icon(Icons.north_west_rounded, color: Brand.textDim, size: 18),
          ],
        ),
      ),
    );
  }
}
