// Move a Spotify playlist or album to YouTube Music: its songs matched one by one,
// then played, or saved as a playlist on the account, as the desktop app's transfer does.

import 'package:flutter/material.dart';

import '../api/account.dart';
import '../api/models.dart';
import '../api/ytmusic.dart';
import '../player.dart';
import '../services.dart';
import '../strings.dart';
import '../theme.dart';
import 'pages.dart';
import 'widgets.dart';

class SpotifyImportPage extends StatefulWidget {
  const SpotifyImportPage({super.key});

  @override
  State<SpotifyImportPage> createState() => _SpotifyImportPageState();
}

class _SpotifyImportPageState extends State<SpotifyImportPage> {
  final _link = TextEditingController();
  SpotifyPlaylist? _list;
  String? _error;
  bool _loading = false;
  int _matched = 0;
  bool _matching = false;

  Future<void> _load() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _list = null;
    });
    try {
      final l = await spotifyPlaylist(_link.text.trim());
      if (!mounted) return;
      setState(() {
        _list = l;
        _loading = false;
      });
      _match(l);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _match(SpotifyPlaylist l) async {
    setState(() {
      _matching = true;
      _matched = 0;
    });
    for (final t in l.tracks) {
      if (!mounted || _list != l) return;
      try {
        t.match = await matchOnYouTube(t);
      } catch (_) {}
      if (mounted) setState(() => _matched++);
    }
    if (mounted) setState(() => _matching = false);
  }

  List<Track> get _tracks => [for (final t in _list?.tracks ?? const <SpotifyTrack>[]) if (t.match != null) t.match!];

  @override
  Widget build(BuildContext context) {
    final l = _list;
    return DetailScaffold(
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [
          LargeTitle(tr('from_spotify')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(tr('from_spotify_desc'), style: TextStyle(color: Brand.textDim, fontSize: 13)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _link,
                  decoration: InputDecoration(
                    hintText: 'https://open.spotify.com/playlist/…',
                    filled: true,
                    fillColor: Brand.fill,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _load(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent),
                onPressed: _loading ? null : _load,
                child: Text(tr('open')),
              ),
            ]),
          ),
          if (_loading) const Loading(),
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B)))),
          if (l != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
              child: Text(l.name, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Brand.text)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                _matching ? '${tr('matching')} $_matched / ${l.tracks.length}' : '${_tracks.length} / ${l.tracks.length} ${tr('found_on_ytm')}',
                style: TextStyle(color: Brand.textDim),
              ),
            ),
            if (_matching) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: LinearProgressIndicator(value: l.tracks.isEmpty ? null : _matched / l.tracks.length, color: Brand.violet, backgroundColor: Brand.fill)),
            if (!_matching && _tracks.isNotEmpty) ...[
              const SizedBox(height: 8),
              PlayShuffle(tracks: _tracks),
              if (Account.instance.signedIn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Brand.accentText, minimumSize: const Size.fromHeight(44)),
                    icon: const Icon(Icons.playlist_add_rounded),
                    label: Text(tr('save_as_playlist')),
                    onPressed: () => attempt(context, () => YtMusic.instance.createPlaylist(l.name, videoIds: _tracks.map((t) => t.id).toList()), done: '${tr('added_to')} ${l.name}'),
                  ),
                ),
            ],
            for (final t in l.tracks)
              ListTile(
                dense: true,
                leading: t.match == null
                    ? Icon(_matching ? Icons.hourglass_empty_rounded : Icons.help_outline_rounded, color: Brand.textDim)
                    : Artwork(url: t.match!.thumb, size: 40, radius: 4),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.text)),
                subtitle: Text(t.match == null ? t.artists : '→ ${t.match!.title} · ${t.match!.artists}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim)),
                onTap: t.match == null ? null : () => PlayerController.instance.playAll(_tracks, _tracks.indexOf(t.match!)),
              ),
          ],
        ],
      ),
    );
  }
}
