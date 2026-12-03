// From Spotify: sign in (or paste a public link), pick a playlist or Liked Songs, let it
// find every song on YouTube Music, review the doubtful ones, then make the playlist or
// like the songs, and keep it in sync if wanted.

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../api/account.dart';
import '../api/models.dart';
import '../player.dart';
import '../spotify.dart';
import '../strings.dart';
import '../theme.dart';
import '../transfer_job.dart';
import 'pages.dart';
import 'widgets.dart';

class SpotifyImportPage extends StatefulWidget {
  const SpotifyImportPage({super.key});

  @override
  State<SpotifyImportPage> createState() => _SpotifyImportPageState();
}

class _SpotifyImportPageState extends State<SpotifyImportPage> {
  final _link = TextEditingController();
  SpotifyClient? _client;
  List<SpEntry> _library = const [];
  bool _loading = false;
  String? _error;
  bool _keepSynced = true;

  @override
  void initState() {
    super.initState();
    if (SpotifySync.instance.spDc != null) _connect();
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _client?.close();
      final c = await SpotifyClient.connect(spDc: SpotifySync.instance.spDc);
      _client = c;
      if (SpotifySync.instance.spDc != null) {
        final (user, lib) = await c.account();
        SpotifySync.instance.spotifyUser = user;
        await SpotifySync.instance.save();
        _library = lib;
      }
    } on SpotifySignedOut {
      SpotifySync.instance.spDc = null;
      await SpotifySync.instance.save();
      _error = tr('spotify_expired');
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _signIn() async {
    final dc = await Navigator.of(context, rootNavigator: true).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _SpotifyLogin()));
    if (dc == null) return;
    SpotifySync.instance.spDc = dc;
    await SpotifySync.instance.save();
    await _connect();
  }

  Future<void> _start(String id, String title) async {
    if (_client == null) await _connect();
    final c = _client;
    if (c == null) return;
    await TransferJob.instance.start(c, id, title);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return DetailScaffold(
      child: ListenableBuilder(
        listenable: TransferJob.instance,
        builder: (context, _) {
          final job = TransferJob.instance;
          return ListView(
            padding: EdgeInsets.only(top: pad.top + 58, bottom: pad.bottom + 28),
            children: [
              LargeTitle(tr('from_spotify')),
              if (job.sourceId != null) _JobCard(keepSynced: _keepSynced, onKeep: (v) => setState(() => _keepSynced = v)),
              _section(tr('spotify_account')),
              if (SpotifySync.instance.spDc == null)
                ListTile(
                  leading: const Icon(Icons.login_rounded, color: Color(0xFF1DB954)),
                  title: Text(tr('spotify_sign_in'), style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
                  subtitle: Text(tr('spotify_sign_in_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                  onTap: _signIn,
                )
              else
                ListTile(
                  leading: const Icon(Icons.account_circle_rounded, color: Color(0xFF1DB954)),
                  title: Text(SpotifySync.instance.spotifyUser.isEmpty ? 'Spotify' : SpotifySync.instance.spotifyUser, style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
                  trailing: TextButton(
                    onPressed: () async {
                      SpotifySync.instance.spDc = null;
                      SpotifySync.instance.spotifyUser = '';
                      await SpotifySync.instance.save();
                      setState(() => _library = const []);
                    },
                    child: Text(tr('sign_out')),
                  ),
                ),
              if (_loading) const Loading(),
              if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Color(0xFFFF6B6B)))),
              if (_library.isNotEmpty) ...[
                _section(tr('spotify_library')),
                for (final e in _library)
                  ListTile(
                    leading: e.liked
                        ? Container(width: 48, height: 48, decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: const LinearGradient(colors: [Color(0xFF4A2FBD), Color(0xFF8FB4E0)])), child: const Icon(Icons.favorite_rounded, color: Colors.white))
                        : Artwork(url: e.art, size: 48, radius: 6),
                    title: Text(e.liked ? tr('liked_songs') : e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.text)),
                    subtitle: Text([if (e.owner.isNotEmpty) e.owner, if (e.count != null) '${e.count} ${tr('songs_count')}'].join(' · '), style: TextStyle(color: Brand.textDim)),
                    trailing: SpotifySync.instance.links.containsKey(e.id) ? Icon(Icons.sync_rounded, color: Brand.accentText) : null,
                    onTap: job.running ? null : () => _start(e.id, e.liked ? tr('liked_songs') : e.name),
                  ),
              ],
              _section(tr('spotify_link')),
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
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent),
                    onPressed: job.running
                        ? null
                        : () {
                            final id = spotifyPlaylistId(_link.text);
                            if (id == null) {
                              toast(context, tr('spotify_bad_link'), icon: Icons.error_outline_rounded);
                              return;
                            }
                            FocusScope.of(context).unfocus();
                            _start(id, 'Spotify');
                          },
                    child: Text(tr('open')),
                  ),
                ]),
              ),
              if (SpotifySync.instance.links.isNotEmpty) ...[
                _section(tr('spotify_synced')),
                for (final e in SpotifySync.instance.links.entries)
                  ListTile(
                    leading: Icon(Icons.sync_rounded, color: Brand.accentText),
                    title: Text(e.value.title, style: TextStyle(color: Brand.text)),
                    subtitle: Text(tr('spotify_synced_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                    trailing: IconButton(
                      icon: Icon(Icons.close_rounded, color: Brand.textDim),
                      onPressed: () => setState(() => SpotifySync.instance.stop(e.key)),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
        child: Text(t.toUpperCase(), style: TextStyle(color: Brand.textDim, fontSize: 12.5, letterSpacing: 0.4)),
      );
}

/// The transfer under way: reading, finding, the review, adding, done.
class _JobCard extends StatelessWidget {
  final bool keepSynced;
  final ValueChanged<bool> onKeep;

  const _JobCard({required this.keepSynced, required this.onKeep});

  @override
  Widget build(BuildContext context) {
    final job = TransferJob.instance;
    final sure = job.matches.where((m) => !m.doubtful && m.track != null).length;
    final doubtful = job.matches.where((m) => m.doubtful).length;
    final liked = job.sourceId == 'liked';
    Widget bar(double? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(value: v, color: Brand.violet, backgroundColor: Brand.fill),
        );
    final status = switch (job.stage) {
      Stage.reading => '${tr('spotify_reading')} ${job.progress}${job.total > 0 ? ' / ${job.total}' : ''}',
      Stage.matching => '${tr('matching')} ${job.matches.length} / ${job.tracks.length}',
      Stage.review => '$sure ${tr('spotify_sure')} · $doubtful ${tr('spotify_doubtful')}',
      Stage.adding => job.running ? '${tr('spotify_adding')} ${job.progress} / ${job.total}' : '${job.chosen.length} ${tr('songs_count')}',
      Stage.done => tr('spotify_done'),
      Stage.failed => job.error ?? tr('failed'),
    };
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Brand.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Brand.text))),
            if (!job.running) IconButton(icon: Icon(Icons.close_rounded, color: Brand.textDim), onPressed: job.clear),
          ]),
          Text(status, style: TextStyle(color: job.stage == Stage.failed ? const Color(0xFFFF6B6B) : Brand.textDim)),
          if (job.stage == Stage.reading || job.stage == Stage.matching || (job.stage == Stage.adding && job.running))
            bar(job.total > 0 ? (job.stage == Stage.matching ? job.matches.length / job.tracks.length.clamp(1, 1 << 30) : job.progress / job.total) : null),
          if (job.stage == Stage.failed && !job.running)
            TextButton.icon(onPressed: job.resume, icon: const Icon(Icons.refresh_rounded), label: Text(tr('try_again'))),
          if (job.stage == Stage.review)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _ReviewPage())),
                child: Text('${tr('spotify_review')} ($doubtful)'),
              ),
            ),
          if (job.stage == Stage.adding && !job.running) ...[
            if (Account.instance.signedIn)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('spotify_keep_synced'), style: TextStyle(color: Brand.text)),
                subtitle: Text(tr('spotify_keep_synced_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12)),
                value: keepSynced,
                activeTrackColor: Brand.violet,
                onChanged: onKeep,
              ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (Account.instance.signedIn)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent),
                  icon: Icon(liked ? Icons.favorite_rounded : Icons.playlist_add_rounded),
                  label: Text(liked ? tr('spotify_like_all') : tr('save_as_playlist')),
                  onPressed: () async {
                    final id = job.sourceId!;
                    final tracks = List.of(job.tracks);
                    final made = await job.finish(likeThem: liked);
                    if (job.stage == Stage.done && keepSynced) {
                      SpotifySync.instance.keep(id, liked ? 'liked' : (made ?? ''), job.name, tracks);
                    }
                    if (context.mounted && job.stage == Stage.done) toast(context, tr('spotify_done'));
                  },
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(tr('play')),
                onPressed: () => PlayerController.instance.playAll(job.chosen),
              ),
            ]),
          ],
          if (!Account.instance.signedIn && job.stage == Stage.adding)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('sign_in_first'), style: TextStyle(color: Brand.textDim, fontSize: 12.5))),
        ],
      ),
    );
  }
}

/// The doubtful matches: keep, pick another, or leave out.
class _ReviewPage extends StatelessWidget {
  const _ReviewPage();

  @override
  Widget build(BuildContext context) {
    final job = TransferJob.instance;
    return DetailScaffold(
      child: ListenableBuilder(
        listenable: job,
        builder: (context, _) {
          final items = [for (var i = 0; i < job.matches.length; i++) if (job.matches[i].doubtful) i];
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: MediaQuery.paddingOf(context).bottom + 90),
            children: [
              LargeTitle(tr('spotify_review')),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(tr('spotify_review_desc'), style: TextStyle(color: Brand.textDim, fontSize: 13)),
              ),
              for (final i in items) _ReviewRow(index: i),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent, minimumSize: const Size.fromHeight(48)),
                  onPressed: () {
                    job.reviewed();
                    Navigator.of(context).pop();
                  },
                  child: Text(tr('spotify_review_done')),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  final int index;

  const _ReviewRow({required this.index});

  @override
  Widget build(BuildContext context) {
    final job = TransferJob.instance;
    final s = job.tracks[index];
    final m = job.matches[index];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Brand.surface, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Artwork(url: s.art, size: 40, radius: 4),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: Brand.text)),
                Text(s.artistLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
              ]),
            ),
            TextButton(
              onPressed: () {
                m.skip = !m.skip;
                job.changed();
              },
              child: Text(m.skip ? tr('spotify_keep') : tr('spotify_skip')),
            ),
          ]),
          if (!m.skip)
            for (final o in (m.options.isEmpty && m.track != null ? [m.track!] : m.options))
              RadioListTile<String>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: o.id,
                groupValue: m.track?.id,
                activeColor: Brand.violet,
                title: Text(o.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.text)),
                subtitle: Text('${o.artists}${o.seconds != null ? ' · ${formatDuration(Duration(seconds: o.seconds!))}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim)),
                secondary: Artwork(url: o.thumb, size: 36, radius: 4),
                onChanged: (_) {
                  m.track = o;
                  job.changed();
                },
              ),
          if (!m.skip && m.track == null && m.options.isEmpty) Text(tr('no_results'), style: TextStyle(color: Brand.textDim)),
        ],
      ),
    );
  }
}

/// Spotify's sign-in; returns the sp_dc cookie once signed in.
class _SpotifyLogin extends StatefulWidget {
  const _SpotifyLogin();

  @override
  State<_SpotifyLogin> createState() => _SpotifyLoginState();
}

class _SpotifyLoginState extends State<_SpotifyLogin> {
  bool _done = false;

  Future<void> _check(WebUri? url) async {
    if (_done || url == null || url.host != 'open.spotify.com') return;
    final cookies = await CookieManager.instance().getCookies(url: WebUri('https://open.spotify.com/'));
    for (final c in cookies) {
      if (c.name == 'sp_dc' && '${c.value}'.isNotEmpty) {
        _done = true;
        if (mounted) Navigator.of(context).pop('${c.value}');
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('spotify_sign_in')), leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop())),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri('https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F')),
        initialSettings: InAppWebViewSettings(thirdPartyCookiesEnabled: true, sharedCookiesEnabled: true),
        onLoadStop: (_, url) => _check(url),
        onUpdateVisitedHistory: (_, url, __) => _check(url),
      ),
    );
  }
}

/// A Track built only to show a Spotify song (no YouTube id).
Track spotifyShown(SpTrack s) => Track(id: '', title: s.name, artists: s.artistLine, thumb: s.art);
