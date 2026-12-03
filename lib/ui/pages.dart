// Album, playlist, artist and song-list pages, laid out as Apple Music lays them out.

import 'package:flutter/material.dart';

import '../api/account.dart';
import '../api/models.dart';
import '../api/ytmusic.dart';
import '../downloads.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../api/extra.dart';
import 'list_tools.dart';
import '../player.dart';
import '../strings.dart';
import '../theme.dart';
import 'backdrop.dart';
import 'widgets.dart';

/// A page with a round glass back button floating over its content.
class DetailScaffold extends StatelessWidget {
  final Widget child;
  final Color? tint;

  const DetailScaffold({super.key, required this.child, this.tint});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Brand.background,
      body: AppBackdrop(
        child: Stack(
          children: [
            Positioned.fill(child: child),
            if (Navigator.of(context).canPop())
              Positioned(
                left: 12,
                top: top + 6,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Glass(
                    radius: BorderRadius.circular(22),
                    opacity: 0.16,
                    blur: 20,
                    child: const SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left_rounded, size: 30)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

double _bottomPad(BuildContext context) => MediaQuery.paddingOf(context).bottom + 28;

/// An album's or playlist's songs: the cover centred, its title, the artist in the accent
/// colour, Play and Shuffle, the songs numbered, and how many and how long at the end.
class CollectionPage extends StatefulWidget {
  final MusicCard card;
  final bool isAlbum;

  const CollectionPage.album(this.card, {super.key}) : isAlbum = true;
  const CollectionPage.playlist(this.card, {super.key}) : isAlbum = false;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late Future<Collection> _future;
  final Set<String> _removed = {};
  String? _renamed;
  bool? _saved;

  /// Find in the list, and its order.
  String _query = '';
  bool _finding = false;
  SongSort _sort = SongSort.original;

  /// Dragging songs into a new order (own playlists); the order once moved.
  bool _reordering = false;
  List<Track>? _order;

  Future<void> _menu(Collection c) async {
    final id = c.playlistId;
    if (id == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.sheet,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(leading: const Icon(Icons.library_add_rounded), title: Text(tr('add_to_playlist')), onTap: () => Navigator.of(sheet).pop('add')),
          ListTile(leading: const Icon(Icons.ios_share_rounded), title: Text(tr('share')), onTap: () => Navigator.of(sheet).pop('share')),
          if (c.editable) ...[
            ListTile(leading: const Icon(Icons.edit_rounded), title: Text(tr('edit_details')), onTap: () => Navigator.of(sheet).pop('edit')),
            ListTile(leading: const Icon(Icons.swap_vert_rounded), title: Text(tr('reorder')), onTap: () => Navigator.of(sheet).pop('reorder')),
            ListTile(leading: const Icon(Icons.image_rounded), title: Text(tr('change_cover')), onTap: () => Navigator.of(sheet).pop('cover')),
            ListTile(leading: const Icon(Icons.hide_image_rounded), title: Text(tr('remove_cover')), onTap: () => Navigator.of(sheet).pop('nocover')),
            ListTile(leading: const Icon(Icons.group_add_rounded), title: Text(tr('collaborate')), onTap: () => Navigator.of(sheet).pop('collab')),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF6B6B)),
              title: Text(tr('delete_playlist'), style: const TextStyle(color: Color(0xFFFF6B6B))),
              onTap: () => Navigator.of(sheet).pop('delete'),
            ),
          ],
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'add':
        await showAddToPlaylist(context, visible(c.tracks));
      case 'share':
        final link = id.startsWith('MPSP') ? 'https://music.youtube.com/browse/$id' : 'https://music.youtube.com/playlist?list=$id';
        await SharePlus.instance.share(ShareParams(text: '${_renamed ?? c.title}\n$link'));
      case 'edit':
        final r = await showEditPlaylist(context, title: _renamed ?? c.title, description: c.description);
        if (r == null || !mounted) return;
        if (await attempt(context, () => YtMusic.instance.editPlaylist(id, title: r.$1, description: r.$2, privacy: r.$3), done: tr('saved'))) {
          setState(() {
            _renamed = r.$1;
            _load();
          });
        }
      case 'reorder':
        setState(() {
          _reordering = true;
          _finding = false;
          _query = '';
          _sort = SongSort.original;
        });
      case 'cover':
        final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, maxHeight: 1200, imageQuality: 88);
        if (picked == null || !mounted) return;
        final bytes = await picked.readAsBytes();
        if (!mounted) return;
        toast(context, tr('uploading'), icon: Icons.cloud_upload_rounded);
        if (await attempt(context, () => setPlaylistCover(id, bytes), done: tr('saved')) && mounted) setState(_load);
      case 'nocover':
        if (await attempt(context, () => removePlaylistCover(id), done: tr('saved')) && mounted) setState(_load);
      case 'collab':
        await showCollaboration(context, id);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            backgroundColor: Brand.sheet,
            title: Text(tr('delete_confirm')),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr('cancel'))),
              TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tr('delete'), style: const TextStyle(color: Color(0xFFFF6B6B)))),
            ],
          ),
        );
        if (ok != true || !mounted) return;
        // Gone at once; YouTube Music is told when the Undo toast goes.
        final messengerContext = Navigator.of(context).context;
        Navigator.of(context).pop();
        undoToast(messengerContext, tr('playlist_deleted'), undo: () {}, commit: () => YtMusic.instance.deletePlaylist(id));
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final c = widget.card;
    _future = widget.isAlbum ? YtMusic.instance.album(c.id) : YtMusic.instance.playlist(c.id, title: c.title, cover: c.thumb);
  }

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      child: FutureBuilder<Collection>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return Loading(error: snap.error, retry: () => setState(_load));
          }
          final c = snap.data!;
          final all = visible(_order ?? c.tracks).where((t) => !_removed.contains(t.setVideoId ?? t.id)).toList();
          final tracks = sortAndFind(all, _query, _sort);
          final minutes = tracks.fold<int>(0, (s, t) => s + (t.seconds ?? 0)) ~/ 60;
          final signedIn = Account.instance.signedIn;
          final parts = c.subtitle.split(' • ');
          final artist = widget.isAlbum && parts.isNotEmpty ? parts.first : widget.card.subtitle;
          final rest = widget.isAlbum && parts.length > 1 ? parts.sublist(1).join(' • ') : '';
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 60, bottom: _bottomPad(context)),
            children: [
              Center(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 36, offset: Offset(0, 16))],
                  ),
                  child: Artwork(url: c.thumb ?? widget.card.thumb, size: 250, radius: 12),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(_renamed ?? (c.title.isEmpty ? widget.card.title : c.title), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(artist, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.accentText, fontSize: 20, fontWeight: FontWeight.w500)),
              ),
              if (rest.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(rest, textAlign: TextAlign.center, style: TextStyle(color: Brand.textDim, fontSize: 13, fontWeight: FontWeight.w600)),
              ],
              if (c.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
                  child: Text(c.description, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 13)),
                ),
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (signedIn && c.playlistId != null && !c.editable)
                        _CircleAction(
                          icon: _saved == true ? Icons.check_rounded : Icons.add_rounded,
                          label: tr(_saved == true ? 'in_library' : 'add_library'),
                          onTap: () async {
                            final on = _saved != true;
                            if (await attempt(context, () => YtMusic.instance.saveToLibrary(c.playlistId!, on), done: tr(on ? 'added_library' : 'removed_library'))) {
                              setState(() => _saved = on);
                            }
                          },
                        ),
                      const SizedBox(width: 18),
                      ListenableBuilder(
                        listenable: Downloads.instance,
                        builder: (context, _) {
                          final d = Downloads.instance;
                          final all = tracks.isNotEmpty && tracks.every((t) => d.isDownloaded(t.id));
                          final busy = tracks.any((t) => d.of(t.id) != null && !d.isDownloaded(t.id) && d.of(t.id)!.state != DownloadState.failed);
                          final kept = c.playlistId != null && d.offlinePlaylists.containsKey(c.playlistId);
                          return _CircleAction(
                            icon: all || kept ? Icons.download_done_rounded : (busy ? Icons.downloading_rounded : Icons.download_rounded),
                            label: tr(all || kept ? 'downloaded' : (busy ? 'downloading' : 'download')),
                            onTap: () {
                              if (kept) {
                                d.stopKeeping(c.playlistId!);
                                toast(context, tr('not_kept_offline'));
                              } else if (!widget.isAlbum && c.playlistId != null) {
                                d.keepOffline(c.playlistId!, _renamed ?? c.title, tracks);
                                toast(context, tr('kept_offline'));
                              } else {
                                d.download(tracks);
                                toast(context, tr('downloading'));
                              }
                            },
                          );
                        },
                      ),
                      if (signedIn && c.playlistId != null) ...[
                        const SizedBox(width: 18),
                        _CircleAction(icon: Icons.more_horiz_rounded, label: '', onTap: () => _menu(c)),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              PlayShuffle(tracks: tracks),
              const SizedBox(height: 14),
              FindBar(
                open: _finding,
                query: _query,
                sort: _sort,
                onOpen: (v) => setState(() {
                  _finding = v;
                  if (!v) _query = '';
                }),
                onQuery: (q) => setState(() => _query = q),
                onSort: (v) => setState(() => _sort = v),
                trailing: _reordering
                    ? TextButton(onPressed: () => setState(() => _reordering = false), child: Text(tr('done'), style: TextStyle(color: Brand.accentText, fontWeight: FontWeight.w700)))
                    : null,
              ),
              if (_reordering)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: all.length,
                  onReorder: (from, to) async {
                    final list = List.of(all);
                    final moved = list.removeAt(from);
                    final at = to > from ? to - 1 : to;
                    list.insert(at, moved);
                    final before = at + 1 < list.length ? list[at + 1] : null;
                    setState(() => _order = list);
                    final ok = await attempt(context, () => YtMusic.instance.moveInPlaylist(c.playlistId!, moved, before));
                    if (!ok && mounted) setState(() => _order = null);
                  },
                  itemBuilder: (context, i) => SizedBox(
                    key: ValueKey('r${all[i].setVideoId ?? all[i].id}$i'),
                    height: 62,
                    child: Row(children: [
                      Expanded(child: TrackTile(track: all[i], tracks: all, index: i)),
                      ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.drag_handle_rounded, color: Brand.textDim))),
                    ]),
                  ),
                ),
              if (!_reordering)
              for (var i = 0; i < tracks.length; i++)
                Arrive(
                  index: i,
                  child: SizedBox(
                  height: widget.isAlbum ? 54 : 66,
                  child: TrackTile(
                    track: tracks[i],
                    tracks: tracks,
                    index: i,
                    showArt: !widget.isAlbum,
                    playlistId: c.editable ? c.playlistId : null,
                    onRemoved: c.editable ? () => setState(() => _removed.add(tracks[i].setVideoId ?? tracks[i].id)) : null,
                    onRestored: c.editable
                        ? () {
                            if (mounted) setState(() => _removed.remove(tracks[i].setVideoId ?? tracks[i].id));
                          }
                        : null,
                  ),
                ),
                ),
              if (tracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    '${tracks.length} ${tr('songs_count')}${minutes > 0 ? ', $minutes ${tr('minutes')}' : ''}',
                    style: TextStyle(color: Brand.textDim, fontSize: 14),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// An artist: a full-width picture with the name over it and a play button, then top
/// songs and the artist's albums, singles and videos.
class ArtistScreen extends StatefulWidget {
  final MusicCard card;

  const ArtistScreen({super.key, required this.card});

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  late Future<ArtistPage> _future;
  bool? _subscribed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = YtMusic.instance.artist(widget.card.id);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return DetailScaffold(
      child: FutureBuilder<ArtistPage>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return Loading(error: snap.error, retry: () => setState(_load));
          }
          final a = snap.data!;
          final name = a.name.isEmpty ? widget.card.title : a.name;
          final pic = a.thumb ?? widget.card.thumb;
          final top = a.top.take(20).toList();
          return ListView(
            padding: EdgeInsets.only(bottom: _bottomPad(context)),
            children: [
              SizedBox(
                height: width * 0.95,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (pic != null) Image.network(pic, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, 0.25, 0.65, 1],
                          colors: [Color(0x66000000), Color(0x00000000), Color(0x33000000), Brand.background],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      right: 18,
                      bottom: 16,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.05)),
                          ),
                          if (a.top.isNotEmpty)
                            Material(
                              color: Brand.violet,
                              shape: const CircleBorder(),
                              elevation: 6,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => PlayerController.instance.playAll(a.top),
                                child: Padding(padding: EdgeInsets.all(12), child: Icon(Icons.play_arrow_rounded, size: 30, color: Brand.onAccent)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (a.channelId != null && Account.instance.signedIn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                  child: Row(children: [
                    Builder(builder: (context) {
                      final on = _subscribed ?? a.subscribed;
                      return OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: on ? Brand.textDim : Brand.accentText,
                          side: BorderSide(color: on ? Brand.divider : Brand.accentText),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                        icon: Icon(on ? Icons.check_rounded : Icons.add_rounded, size: 18),
                        label: Text(tr(on ? 'subscribed' : 'subscribe')),
                        onPressed: () async {
                          if (await attempt(context, () => YtMusic.instance.subscribe(a.channelId!, !on))) setState(() => _subscribed = !on);
                        },
                      );
                    }),
                    const SizedBox(width: 12),
                    if (a.subscribers != null) Flexible(child: Text(a.subscribers!, style: TextStyle(color: Brand.textDim, fontSize: 13))),
                  ]),
                ),
              if (top.isNotEmpty) ShelfView(shelf: Shelf(title: tr('top_songs'), songs: top, cards: const [])),
              for (final s in a.shelves) ShelfView(shelf: s),
            ],
          );
        },
      ),
    );
  }
}

/// Every song in a shelf or list, with Play and Shuffle.
class SongListPage extends StatelessWidget {
  final String title;
  final List<Track> tracks;

  const SongListPage({super.key, required this.title, required this.tracks});

  @override
  Widget build(BuildContext context) => _SongList(title: title, tracks: tracks);
}

class _SongList extends StatefulWidget {
  final String title;
  final List<Track> tracks;

  const _SongList({required this.title, required this.tracks});

  @override
  State<_SongList> createState() => _SongListState();
}

class _SongListState extends State<_SongList> {
  String _query = '';
  bool _finding = false;
  SongSort _sort = SongSort.original;

  @override
  Widget build(BuildContext context) {
    final shown = sortAndFind(visible(widget.tracks), _query, _sort);
    return DetailScaffold(
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: _bottomPad(context)),
        children: [
          LargeTitle(widget.title),
          const SizedBox(height: 10),
          PlayShuffle(tracks: shown),
          FindBar(
            open: _finding,
            query: _query,
            sort: _sort,
            onOpen: (v) => setState(() {
              _finding = v;
              if (!v) _query = '';
            }),
            onQuery: (q) => setState(() => _query = q),
            onSort: (v) => setState(() => _sort = v),
          ),
          for (var i = 0; i < shown.length; i++) Arrive(index: i, child: SizedBox(height: 66, child: TrackTile(track: shown[i], tracks: shown, index: i))),
        ],
      ),
    );
  }
}

/// A round button with a label under it, under an album's title.
class _CircleAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _CircleAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.fill),
          child: Icon(icon, color: Brand.accentText, size: 22),
        ),
        if (label.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(label, style: TextStyle(color: Brand.textDim, fontSize: 11)),
        ],
      ]),
    );
  }
}

/// Songs that load first (liked songs, history, uploads), then show as a song list.
class LoadingSongsPage extends StatefulWidget {
  final String title;
  final Future<List<Track>> Function() load;

  const LoadingSongsPage({super.key, required this.title, required this.load});

  @override
  State<LoadingSongsPage> createState() => _LoadingSongsPageState();
}

class _LoadingSongsPageState extends State<LoadingSongsPage> {
  late Future<List<Track>> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Track>>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return DetailScaffold(child: Loading(error: snap.error, retry: () => setState(() => _future = widget.load())));
        }
        return SongListPage(title: widget.title, tracks: snap.data!);
      },
    );
  }
}

/// Albums, playlists or artists that load first, in a grid of covers.
class CardGridPage extends StatefulWidget {
  final String title;
  final Future<List<MusicCard>> Function() load;
  final Widget? header;

  const CardGridPage({super.key, required this.title, required this.load, this.header});

  @override
  State<CardGridPage> createState() => _CardGridPageState();
}

class _CardGridPageState extends State<CardGridPage> {
  late Future<List<MusicCard>> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return DetailScaffold(
      child: FutureBuilder<List<MusicCard>>(
        future: _future,
        builder: (context, snap) {
          final cards = snap.data ?? const <MusicCard>[];
          return CustomScrollView(
            slivers: [
              SliverPadding(padding: EdgeInsets.only(top: pad.top + 58), sliver: SliverToBoxAdapter(child: LargeTitle(widget.title))),
              if (widget.header != null) SliverToBoxAdapter(child: widget.header!),
              if (!snap.hasData) SliverToBoxAdapter(child: Loading(error: snap.error, retry: () => setState(() => _future = widget.load()))),
              if (snap.hasData && cards.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Text(tr('no_results'), textAlign: TextAlign.center, style: TextStyle(color: Brand.textDim)),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, _bottomPad(context)),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 18, crossAxisSpacing: 16, childAspectRatio: 0.78),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => LayoutBuilder(builder: (context, c) => CardTile(card: cards[i], width: c.maxWidth)),
                    childCount: cards.length,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}


/// Downloaded songs: what's on the phone, what's downloading, and the space it takes.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  String _query = '';
  bool _finding = false;
  SongSort _sort = SongSort.original;

  @override
  Widget build(BuildContext context) {
    return DetailScaffold(
      child: ListenableBuilder(
        listenable: Downloads.instance,
        builder: (context, _) {
          final d = Downloads.instance;
          final done = sortAndFind(d.done.map((e) => e.track).toList(), _query, _sort);
          final pending = d.pending;
          final mb = d.totalBytes / (1024 * 1024);
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 58, bottom: _bottomPad(context)),
            children: [
              LargeTitle(tr('downloads')),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('${done.length} ${tr('songs_count')} · ${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB', style: TextStyle(color: Brand.textDim)),
              ),
              if (done.isNotEmpty) PlayShuffle(tracks: done),
              if (pending.isNotEmpty) ...[
                SectionHeader(tr('downloading')),
                for (final e in pending)
                  ListTile(
                    leading: Artwork(url: e.track.thumb, size: 44, radius: 6),
                    title: Text(e.track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: e.state == DownloadState.failed
                        ? Text(tr('download_failed'), style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12.5))
                        : LinearProgressIndicator(value: e.state == DownloadState.running && e.progress > 0 ? e.progress : null, color: Brand.violet, backgroundColor: Brand.fill),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (e.state == DownloadState.failed) IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => d.download([e.track])),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => d.remove(e.track.id)),
                    ]),
                  ),
              ],
              if (d.offlinePlaylists.isNotEmpty) ...[
                SectionHeader(tr('kept_playlists')),
                for (final p in d.offlinePlaylists.entries)
                  ListTile(
                    leading: Icon(Icons.playlist_add_check_rounded, color: Brand.accentText),
                    title: Text(p.value),
                    trailing: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => d.stopKeeping(p.key)),
                  ),
              ],
              if (done.isNotEmpty || _query.isNotEmpty) SectionHeader(tr('songs')),
              if (d.done.isNotEmpty)
                FindBar(
                  open: _finding,
                  query: _query,
                  sort: _sort,
                  onOpen: (v) => setState(() {
                    _finding = v;
                    if (!v) _query = '';
                  }),
                  onQuery: (q) => setState(() => _query = q),
                  onSort: (v) => setState(() => _sort = v),
                ),
              for (var i = 0; i < done.length; i++)
                Dismissible(
                  key: ValueKey('dl${done[i].id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(color: const Color(0xCCFF3B30), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete_rounded)),
                  onDismissed: (_) => d.remove(done[i].id),
                  child: SizedBox(height: 66, child: TrackTile(track: done[i], tracks: done, index: i)),
                ),
              if (done.isEmpty && pending.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(40),
                  child: Text(tr('no_downloads'), textAlign: TextAlign.center, style: TextStyle(color: Brand.textDim)),
                ),
            ],
          );
        },
      ),
    );
  }
}
