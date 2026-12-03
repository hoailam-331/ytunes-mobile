import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/account.dart';
import '../api/extra.dart';
import '../api/models.dart';
import '../api/ytmusic.dart';
import '../downloads.dart';
import '../player.dart';
import '../settings.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'pages.dart';

/// Cover art with rounded corners and a placeholder while it loads.
class Artwork extends StatelessWidget {
  final String? url;
  final double size;
  final double radius;
  final bool round;

  const Artwork({super.key, required this.url, this.size = 52, this.radius = 8, this.round = false});

  @override
  Widget build(BuildContext context) {
    final r = round ? size / 2 : radius;
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        color: const Color(0xFF241F38),
      ),
      child: Icon(Icons.music_note_rounded, color: Colors.white24, size: size * 0.4),
    );
    if (url == null) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => placeholder,
        frameBuilder: (_, child, frame, sync) => sync || frame != null
            ? child
            : AnimatedOpacity(opacity: 0, duration: const Duration(milliseconds: 200), child: child),
      ),
    );
  }
}

String formatDuration(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  if (m >= 60) {
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

void toast(BuildContext context, String text, {IconData icon = Icons.check_circle_rounded}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Brand.sheet,
    margin: const EdgeInsets.fromLTRB(60, 0, 60, 150),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    duration: const Duration(milliseconds: 1400),
    content: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Brand.accentText, size: 20),
        const SizedBox(width: 10),
        Flexible(child: Text(text, style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600))),
      ],
    ),
  ));
}

/// A toast with Undo, for what has no button to take it back. [commit] runs once the
/// toast goes without Undo (so YouTube Music is told only then); [undo] puts it back.
void undoToast(BuildContext context, String text, {required VoidCallback undo, Future<void> Function()? commit}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) {
    commit?.call();
    return;
  }
  messenger.hideCurrentSnackBar();
  var undone = false;
  messenger
      .showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Brand.sheet,
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 150),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        duration: const Duration(seconds: 5),
        content: Text(text, style: TextStyle(color: Brand.text, fontWeight: FontWeight.w600)),
        action: SnackBarAction(
          label: tr('undo'),
          textColor: Brand.accentText,
          onPressed: () {
            undone = true;
            HapticFeedback.selectionClick();
            undo();
          },
        ),
      ))
      .closed
      .then((_) {
    if (!undone) commit?.call();
  });
}

/// The songs a list shows: without explicit ones when Settings hides them.
List<Track> visible(List<Track> tracks) => Settings.instance.hideExplicit ? tracks.where((t) => !t.explicit).toList() : tracks;

/// Loved: liked on YouTube Music when signed in, a favorite on the phone otherwise.
bool isLoved(Track t) => Account.instance.signedIn ? Account.instance.liked.contains(t.id) : Store.instance.isFavorite(t.id);

Future<void> toggleLove(BuildContext context, Track t, {bool offerUndo = true}) async {
  HapticFeedback.lightImpact();
  final on = !isLoved(t);
  if (!on && offerUndo && context.mounted) {
    undoToast(context, tr('unliked'), undo: () => toggleLove(context, t, offerUndo: false));
  }
  if (on != Store.instance.isFavorite(t.id)) Store.instance.toggleFavorite(t);
  if (!Account.instance.signedIn) return;
  try {
    await YtMusic.instance.like(t.id, on);
  } catch (e) {
    if (context.mounted) toast(context, tr('failed'), icon: Icons.error_outline_rounded);
  }
}

/// Runs a change on YouTube Music with a toast for how it went.
Future<bool> attempt(BuildContext context, Future<void> Function() f, {String? done}) async {
  if (!Account.instance.signedIn) {
    toast(context, tr('sign_in_first'), icon: Icons.person_outline_rounded);
    return false;
  }
  try {
    await f();
    if (done != null && context.mounted) toast(context, done);
    return true;
  } catch (e) {
    if (context.mounted) toast(context, tr('failed'), icon: Icons.error_outline_rounded);
    return false;
  }
}

/// Asks for a name; null when cancelled.
Future<String?> askText(BuildContext context, String title, {String initial = '', String action = 'save'}) {
  final input = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: Brand.sheet,
      title: Text(title),
      content: TextField(controller: input, autofocus: true, decoration: InputDecoration(hintText: tr('playlist_name'))),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: Text(tr('cancel'))),
        FilledButton(
          onPressed: () => Navigator.of(d).pop(input.text.trim().isEmpty ? null : input.text.trim()),
          child: Text(tr(action)),
        ),
      ],
    ),
  );
}

/// Add to a Playlist: the account's playlists, and New Playlist.
Future<void> showAddToPlaylist(BuildContext context, List<Track> tracks) async {
  if (!Account.instance.signedIn) {
    toast(context, tr('sign_in_first'), icon: Icons.person_outline_rounded);
    return;
  }
  final ids = tracks.map((t) => t.id).toList();
  final lists = YtMusic.instance.libraryPlaylists();
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (context, scroll) => FutureBuilder<List<MusicCard>>(
        future: lists,
        builder: (context, snap) {
          final mine = (snap.data ?? const <MusicCard>[]).where((c) => c.id != 'LM' && c.id != 'SE').toList();
          return ListView(
            controller: scroll,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Text(tr('add_to_playlist'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              ListTile(
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: Brand.fill, borderRadius: BorderRadius.circular(6)),
                  child: Icon(Icons.add_rounded, color: Brand.accentText),
                ),
                title: Text(tr('new_playlist'), style: TextStyle(color: Brand.accentText, fontWeight: FontWeight.w600)),
                onTap: () async {
                  final name = await askText(context, tr('new_playlist'), action: 'create');
                  if (name == null || !context.mounted) return;
                  Navigator.of(sheet).pop();
                  await attempt(context, () => YtMusic.instance.createPlaylist(name, videoIds: ids), done: '${tr('added_to')} $name');
                },
              ),
              if (!snap.hasData && !snap.hasError) const Loading(),
              for (final c in mine)
                ListTile(
                  leading: Artwork(url: c.thumb, size: 48, radius: 6),
                  title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(c.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim)),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    attempt(context, () => YtMusic.instance.addToPlaylist(c.id, ids), done: '${tr('added_to')} ${c.title}');
                  },
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// The sleep timer's choices.
void showSleepTimer(BuildContext context) {
  final p = PlayerController.instance;
  showModalBottomSheet(
    context: context,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) {
      Widget item(String label, VoidCallback onTap, {bool on = false}) => ListTile(
            title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: on ? Icon(Icons.check_rounded, color: Brand.accentText) : null,
            onTap: () {
              Navigator.of(sheet).pop();
              onTap();
            },
          );
      final at = p.sleepAt;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Row(children: [
                Text(tr('sleep_timer'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (at != null) Text('${tr('sleep_in')} ${formatDuration(at.difference(DateTime.now()))}', style: TextStyle(color: Brand.textDim)),
              ]),
            ),
            item(tr('sleep_off'), () => p.setSleepTimer(null), on: at == null && !p.sleepAfterSong),
            for (final m in const [5, 10, 15, 30, 45, 60, 90]) item('$m ${tr('minutes')}', () => p.setSleepTimer(Duration(minutes: m))),
            item(tr('sleep_end'), p.setSleepAfterSong, on: p.sleepAfterSong),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// The menu a song opens on a long press or its ellipsis: queue, love, playlists, go to.
/// In a playlist of the account's own, [playlistId] and [onRemoved] add Remove.
void showTrackMenu(BuildContext context, Track t, {String? playlistId, VoidCallback? onRemoved, VoidCallback? onRestored, bool nowPlaying = false}) {
  HapticFeedback.mediumImpact();
  final p = PlayerController.instance;
  final loved = isLoved(t);
  final signedIn = Account.instance.signedIn;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) {
      Widget item(IconData icon, String label, VoidCallback onTap, {Color? color}) => ListTile(
            dense: true,
            leading: Icon(icon, color: color),
            title: Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5, color: color)),
            onTap: () {
              Navigator.of(sheet).pop();
              onTap();
            },
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(width: 36, height: 5, decoration: BoxDecoration(color: Brand.divider, borderRadius: BorderRadius.circular(3))),
              ListTile(
                leading: Artwork(url: t.thumb, size: 48, radius: 6),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim)),
              ),
              Divider(color: Brand.divider, height: 1),
              if (!nowPlaying) ...[
                item(Icons.playlist_play_rounded, tr('play_next'), () {
                  p.addNext(t);
                  toast(context, tr('added_next'));
                }),
                item(Icons.playlist_add_rounded, tr('play_last'), () {
                  p.addToQueue(t);
                  toast(context, tr('added_last'));
                }),
              ],
              item(Icons.library_add_rounded, tr('add_to_playlist'), () => showAddToPlaylist(context, [t])),
              item(loved ? Icons.favorite_rounded : Icons.favorite_border_rounded, tr(loved ? 'unlike' : 'like'), () => toggleLove(context, t)),
              if (signedIn) item(Icons.thumb_down_alt_outlined, tr('dislike'), () => attempt(context, () => YtMusic.instance.dislike(t.id), done: tr('dislike'))),
              item(Icons.radio_rounded, tr('start_station'), () => p.station(t)),
              if (playlistId != null && onRemoved != null)
                item(Icons.remove_circle_outline_rounded, tr('remove_from_playlist'), () {
                  onRemoved();
                  undoToast(
                    context,
                    tr('removed'),
                    undo: () => onRestored?.call(),
                    commit: () => YtMusic.instance.removeFromPlaylist(playlistId, t).catchError((_) => onRestored?.call()),
                  );
                }, color: const Color(0xFFFF6B6B)),
              _downloadItem(t, item),
              if (nowPlaying) item(Icons.bedtime_rounded, tr('sleep_timer'), () => showSleepTimer(context)),
              if (nowPlaying && p.loopA == null) item(Icons.repeat_on_rounded, tr('loop_set_a'), p.setLoopA),
              if (nowPlaying && p.loopA != null && p.loopB == null) item(Icons.repeat_on_rounded, tr('loop_set_b'), p.setLoopB),
              if (nowPlaying && p.loopA != null) item(Icons.repeat_rounded, tr('loop_off'), p.clearLoop),
              if (t.episode && t.albumId != null)
                item(Icons.podcasts_rounded, tr('go_show'), () {
                  final nav = Navigator.of(context);
                  if (nowPlaying) nav.pop();
                  nav.push(MaterialPageRoute(builder: (_) => CollectionPage.playlist(MusicCard(title: t.album ?? '', subtitle: '', kind: CardKind.playlist, id: t.albumId!, thumb: t.thumb))));
                }),
              item(Icons.ios_share_rounded, tr('share'), () => SharePlus.instance.share(ShareParams(text: '${t.title} — ${t.artists}\n${shareLink(t)}'))),
              if (t.albumId != null && !t.episode)
                item(Icons.album_rounded, tr('go_album'), () {
                  final nav = Navigator.of(context);
                  if (nowPlaying) nav.pop();
                  nav.push(MaterialPageRoute(builder: (_) => CollectionPage.album(MusicCard(title: t.album ?? '', subtitle: t.artists, kind: CardKind.album, id: t.albumId!, thumb: t.thumb))));
                }),
              if (t.artistId != null)
                item(Icons.person_rounded, tr('go_artist'), () {
                  final nav = Navigator.of(context);
                  if (nowPlaying) nav.pop();
                  nav.push(MaterialPageRoute(builder: (_) => ArtistScreen(card: MusicCard(title: t.artists, subtitle: '', kind: CardKind.artist, id: t.artistId!))));
                }),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

Widget _downloadItem(Track t, Widget Function(IconData, String, VoidCallback, {Color? color}) item) {
  final d = Downloads.instance;
  final e = d.of(t.id);
  if (e == null || e.state == DownloadState.failed) return item(Icons.download_rounded, tr('download'), () => d.download([t]));
  if (e.state == DownloadState.done) return item(Icons.delete_outline_rounded, tr('remove_download'), () => d.remove(t.id));
  return item(Icons.close_rounded, '${tr('cancel_download')} (${(e.progress * 100).round()}%)', () => d.remove(t.id));
}

/// A downloaded song's mark, or its progress while downloading.
class DownloadMark extends StatelessWidget {
  final String id;

  const DownloadMark({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Downloads.instance,
      builder: (context, _) {
        final e = Downloads.instance.of(id);
        if (e == null || e.state == DownloadState.failed) return const SizedBox.shrink();
        if (e.state == DownloadState.done) {
          return Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.arrow_circle_down_rounded, size: 14, color: Brand.textDim));
        }
        return Padding(
          padding: const EdgeInsets.only(right: 5),
          child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, value: e.progress > 0 ? e.progress : null, color: Brand.accentText)),
        );
      },
    );
  }
}

/// The little "E" for explicit songs.
class ExplicitBadge extends StatelessWidget {
  const ExplicitBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(color: Colors.white.withAlpha(70), borderRadius: BorderRadius.circular(3)),
      child: const Text('E', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.black)),
    );
  }
}

/// A song in a list, as Apple Music lists them: cover (or number), title, artist and an
/// ellipsis, a hairline between rows. Tap plays the list from here.
class TrackTile extends StatelessWidget {
  final Track track;
  final List<Track> tracks;
  final int index;
  final bool showArt;
  final int? number;
  final String? playlistId;
  final VoidCallback? onRemoved;
  final VoidCallback? onRestored;

  const TrackTile({super.key, required this.track, required this.tracks, required this.index, this.showArt = true, this.number, this.playlistId, this.onRemoved, this.onRestored});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final playing = p.current?.id == track.id;
        return InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            p.playAll(tracks, index);
          },
          onLongPress: () => showTrackMenu(context, track, playlistId: playlistId, onRemoved: onRemoved, onRestored: onRestored),
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                if (showArt)
                  Artwork(url: track.thumb, size: 48, radius: 6)
                else
                  SizedBox(
                    width: 26,
                    child: playing
                        ? Icon(Icons.graphic_eq_rounded, color: Brand.accentText, size: 18)
                        : Text('${number ?? index + 1}', style: TextStyle(color: Brand.textDim, fontSize: 15)),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Brand.divider, width: 0.5))),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: playing ? Brand.accentText : Brand.text),
                              ),
                              if (true) ...[
                                const SizedBox(height: 2),
                                Row(children: [
                                  DownloadMark(id: track.id),
                                  if (track.explicit) const ExplicitBadge(),
                                  Expanded(child: Text(track.artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 13.5))),
                                ]),
                              ],
                            ],
                          ),
                        ),
                        if (!showArt && track.seconds != null)
                          Text(formatDuration(Duration(seconds: track.seconds!)), style: TextStyle(color: Brand.textDim, fontSize: 13)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.more_horiz_rounded, color: Brand.textDim),
                          onPressed: () => showTrackMenu(context, track, playlistId: playlistId, onRemoved: onRemoved, onRestored: onRestored),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Opens what a card stands for: plays a song, or opens an album, playlist or artist.
void openCard(BuildContext context, MusicCard c) {
  switch (c.kind) {
    case CardKind.song:
      PlayerController.instance.playOne(c.asTrack());
    case CardKind.album:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionPage.album(c)));
    case CardKind.playlist:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollectionPage.playlist(c)));
    case CardKind.artist:
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArtistScreen(card: c)));
  }
}

/// A cover with its title under it, in a carousel; round for an artist.
class CardTile extends StatelessWidget {
  final MusicCard card;
  final double width;

  const CardTile({super.key, required this.card, this.width = 160});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => openCard(context, card),
      onLongPress: card.kind == CardKind.song ? () => showTrackMenu(context, card.asTrack()) : null,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: card.round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(card.round ? width / 2 : 10),
                boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 14, offset: Offset(0, 6))],
              ),
              child: Artwork(url: card.thumb, size: width, radius: 10, round: card.round),
            ),
            const SizedBox(height: 8),
            Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: card.round ? TextAlign.center : TextAlign.start, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

/// A big card with the title over its cover, for a shelf's first place (Top Picks).
class FeatureCard extends StatelessWidget {
  final MusicCard card;

  const FeatureCard({super.key, required this.card});

  @override
  Widget build(BuildContext context) {
    const w = 260.0;
    return GestureDetector(
      onTap: () => openCard(context, card),
      child: Container(
        width: w,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            children: [
              Artwork(url: card.thumb, size: w, radius: 0),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.45, 1],
                      colors: [Colors.transparent, Colors.black.withAlpha(200)],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.15)),
                    const SizedBox(height: 4),
                    Text(card.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row in a list of albums, artists or playlists.
class CardRow extends StatelessWidget {
  final MusicCard card;

  const CardRow({super.key, required this.card});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => openCard(context, card),
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            Artwork(url: card.thumb, size: 56, radius: 6, round: card.round),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Brand.divider, width: 0.5))),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                          if (card.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(card.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 13.5)),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A shelf's title, bold with a chevron, as Apple Music heads its sections.
class SectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;

  const SectionHeader(this.title, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 26, 16, 10),
        child: Row(
          children: [
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3))),
            if (onTap != null) Icon(Icons.chevron_right_rounded, color: Brand.textDim, size: 26),
          ],
        ),
      ),
    );
  }
}

/// A shelf: a carousel of covers, or songs in a grid of four rows paged sideways.
class ShelfView extends StatelessWidget {
  final Shelf shelf;
  final bool feature;

  const ShelfView({super.key, required this.shelf, this.feature = false});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final songs = visible(shelf.songs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(shelf.title, onTap: songs.isNotEmpty ? () => _openSongs(context) : null),
        if (shelf.cards.isNotEmpty)
          SizedBox(
            height: feature ? 268 : 218,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shelf.cards.length,
              separatorBuilder: (_, __) => SizedBox(width: feature ? 12 : 14),
              itemBuilder: (_, i) => feature ? FeatureCard(card: shelf.cards[i]) : CardTile(card: shelf.cards[i]),
            ),
          ),
        if (songs.isNotEmpty)
          SizedBox(
            height: 4 * 66,
            child: PageView.builder(
              controller: PageController(viewportFraction: (w - 40) / w),
              padEnds: false,
              itemCount: (songs.length / 4).ceil(),
              itemBuilder: (_, page) => Column(
                children: [
                  for (var i = page * 4; i < page * 4 + 4 && i < songs.length; i++)
                    SizedBox(height: 66, child: TrackTile(track: songs[i], tracks: songs, index: i)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  void _openSongs(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SongListPage(title: shelf.title, tracks: shelf.songs),
    ));
  }
}

/// A big bold page title, as at the top of each Apple Music tab.
class LargeTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const LargeTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.6))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Play and Shuffle, side by side, as album pages have them.
class PlayShuffle extends StatelessWidget {
  final List<Track> tracks;

  const PlayShuffle({super.key, required this.tracks});

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String label, VoidCallback? onTap) => Expanded(
          child: Material(
            color: Brand.fill,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: Brand.accentText, size: 22),
                    const SizedBox(width: 6),
                    Text(label, style: TextStyle(color: Brand.accentText, fontSize: 16, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        );
    final empty = tracks.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          button(Icons.play_arrow_rounded, tr('play'), empty ? null : () => PlayerController.instance.playAll(tracks)),
          const SizedBox(width: 14),
          button(Icons.shuffle_rounded, tr('shuffle'), empty ? null : () => PlayerController.instance.playAll(List.of(tracks)..shuffle())),
        ],
      ),
    );
  }
}

/// A spinner, or what went wrong with a retry button.
class Loading extends StatelessWidget {
  final Object? error;
  final VoidCallback? retry;

  const Loading({super.key, this.error, this.retry});

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: Brand.violet, strokeWidth: 2.5)));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, color: Brand.textDim, size: 40),
            const SizedBox(height: 12),
            Text(tr('cant_load'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('$error', textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.textDim, fontSize: 12)),
            if (retry != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: retry, child: Text(tr('try_again'))),
            ],
          ],
        ),
      ),
    );
  }
}
