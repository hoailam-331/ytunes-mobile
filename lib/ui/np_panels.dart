// Now Playing's lower panel: Playing Next, Related (songs, playlists and artists like
// this one) and Comments (the song's YouTube comments, with replies, likes and, when
// Settings allows it, writing), as the desktop app's Related and Comments panels.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/account.dart';
import '../api/extra.dart';
import '../api/models.dart';
import '../player.dart';
import '../settings.dart';
import '../strings.dart';
import 'now_playing.dart' show QueuePanel;
import 'widgets.dart';

class QueueTabs extends StatefulWidget {
  const QueueTabs({super.key});

  @override
  State<QueueTabs> createState() => _QueueTabsState();
}

class _QueueTabsState extends State<QueueTabs> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = [tr('up_next'), tr('related'), if (Settings.instance.showComments) tr('comments')];
    if (_tab >= tabs.length) _tab = 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: Colors.white.withAlpha(30), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _tab = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _tab == i ? Colors.white.withAlpha(235) : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                      child: Text(tabs[i], style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _tab == i ? Colors.black : Colors.white)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            0 => const QueuePanel(),
            1 => const RelatedPanel(),
            _ => const CommentsPanel(),
          },
        ),
      ],
    );
  }
}

const _white = TextStyle(color: Colors.white);
TextStyle _dim([double size = 13]) => TextStyle(color: Colors.white.withAlpha(150), fontSize: size);

class RelatedPanel extends StatefulWidget {
  const RelatedPanel({super.key});

  @override
  State<RelatedPanel> createState() => _RelatedPanelState();
}

class _RelatedPanelState extends State<RelatedPanel> {
  String? _for;
  Future<List<Shelf>>? _future;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlayerController.instance,
      builder: (context, _) {
        final t = PlayerController.instance.current;
        if (t == null) return const SizedBox();
        if (_for != t.id) {
          _for = t.id;
          _future = related(t.id);
        }
        return FutureBuilder<List<Shelf>>(
          future: _future,
          builder: (context, snap) {
            if (!snap.hasData) {
              return Center(child: snap.hasError ? Text(tr('cant_load'), style: _dim(15)) : const CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5));
            }
            final shelves = snap.data!;
            if (shelves.isEmpty) return Center(child: Text(tr('no_results'), style: _dim(15)));
            return ListView(
              padding: const EdgeInsets.only(top: 6, bottom: 12),
              children: [for (final s in shelves) _DarkShelf(shelf: s)],
            );
          },
        );
      },
    );
  }
}

class CommentsPanel extends StatefulWidget {
  const CommentsPanel({super.key});

  @override
  State<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends State<CommentsPanel> {
  String? _for;
  CommentPage? _first;
  final List<Comment> _list = [];
  String? _more;
  bool _loading = false;
  Object? _error;
  bool _newest = false;
  final Map<String, List<Comment>> _replies = {};
  final Set<String> _open = {};
  final _input = TextEditingController();
  Comment? _replyTo;
  bool _sending = false;

  Future<void> _load(String id) async {
    setState(() {
      _loading = true;
      _error = null;
      _list.clear();
      _replies.clear();
      _open.clear();
      _first = null;
      _more = null;
    });
    try {
      final p = await comments(id);
      if (!mounted || _for != id) return;
      setState(() {
        _first = p;
        _list.addAll(p.comments);
        _more = p.more;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _sort(bool newest) async {
    final token = _first?.sorts[newest ? 1 : 0];
    if (token == null || _newest == newest) return;
    setState(() {
      _newest = newest;
      _loading = true;
      _list.clear();
    });
    try {
      final p = await commentsPage(token);
      if (mounted) {
        setState(() {
          _list.addAll(p.comments);
          _more = p.more;
        });
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    final token = _more;
    if (token == null || _loading) return;
    _loading = true;
    try {
      final p = await commentsPage(token);
      if (mounted) {
        setState(() {
          _list.addAll(p.comments);
          _more = p.more;
        });
      }
    } catch (_) {}
    _loading = false;
  }

  Future<void> _openReplies(Comment c) async {
    if (_open.remove(c.id)) {
      setState(() {});
      return;
    }
    setState(() => _open.add(c.id));
    if (_replies.containsKey(c.id) || c.repliesToken == null) return;
    try {
      final p = await commentsPage(c.repliesToken!);
      if (mounted) setState(() => _replies[c.id] = p.comments);
    } catch (_) {}
  }

  Future<void> _like(Comment c) async {
    if (!Settings.instance.writeComments || !Account.instance.signedIn) {
      toast(context, tr('comments_write_off'));
      return;
    }
    final action = c.liked ? c.unlikeAction : c.likeAction;
    if (action == null) return;
    setState(() => c.liked = !c.liked);
    try {
      await commentAction(action);
    } catch (_) {
      if (mounted) setState(() => c.liked = !c.liked);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final r = _replyTo;
      if (r != null && r.replyParams != null) {
        await replyComment(r.replyParams!, text);
      } else if (_first?.createParams != null) {
        await postComment(_first!.createParams!, text);
      }
      _input.clear();
      _replyTo = null;
      if (mounted) toast(context, tr('comment_posted'));
    } catch (_) {
      if (mounted) toast(context, tr('failed'), icon: Icons.error_outline_rounded);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlayerController.instance,
      builder: (context, _) {
        final t = PlayerController.instance.current;
        if (t == null) return const SizedBox();
        if (_for != t.id) {
          _for = t.id;
          WidgetsBinding.instance.addPostFrameCallback((_) => _load(t.id));
        }
        if (_first == null) {
          return Center(
            child: _error != null ? Text(tr('cant_load'), style: _dim(15)) : const CircularProgressIndicator(color: Colors.white70, strokeWidth: 2.5),
          );
        }
        if (_first!.off) return Center(child: Text(tr('comments_off'), style: _dim(15)));
        final canWrite = Settings.instance.writeComments && Account.instance.signedIn && _first!.createParams != null;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 16, 0),
              child: Row(children: [
                Expanded(child: Text(_first!.count, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                for (final (label, newest) in [(tr('comments_top'), false), (tr('comments_newest'), true)])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(label, style: TextStyle(color: _newest == newest ? Colors.black : Colors.white, fontSize: 12)),
                      selected: _newest == newest,
                      selectedColor: Colors.white,
                      backgroundColor: Colors.white.withAlpha(30),
                      side: BorderSide.none,
                      showCheckmark: false,
                      onSelected: (_) => _sort(newest),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _loadMore();
                  return false;
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  children: [
                    for (final c in _list) ...[
                      _CommentTile(c: c, onLike: () => _like(c), onReply: canWrite && c.replyParams != null ? () => setState(() => _replyTo = c) : null),
                      if (c.repliesToken != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 44),
                          child: TextButton(
                            style: TextButton.styleFrom(foregroundColor: const Color(0xFFB39DFF), padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                            onPressed: () => _openReplies(c),
                            child: Text('${_open.contains(c.id) ? '▲' : '▼'} ${c.replies} ${tr('replies')}'),
                          ),
                        ),
                      if (_open.contains(c.id))
                        for (final r in _replies[c.id] ?? const <Comment>[])
                          Padding(padding: const EdgeInsets.only(left: 44), child: _CommentTile(c: r, onLike: () => _like(r), small: true)),
                    ],
                    if (_more != null) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(color: Colors.white54, strokeWidth: 2))),
                  ],
                ),
              ),
            ),
            if (canWrite)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      style: const TextStyle(color: Colors.white),
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _replyTo != null ? '${tr('reply_to')} ${_replyTo!.author}' : tr('add_comment'),
                        hintStyle: _dim(14),
                        filled: true,
                        fillColor: Colors.white.withAlpha(30),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                        suffixIcon: _replyTo == null ? null : IconButton(icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18), onPressed: () => setState(() => _replyTo = null)),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded, color: Colors.white),
                    onPressed: _send,
                  ),
                ]),
              ),
          ],
        );
      },
    );
  }
}

class _CommentTile extends StatelessWidget {
  final Comment c;
  final VoidCallback onLike;
  final VoidCallback? onReply;
  final bool small;

  const _CommentTile({required this.c, required this.onLike, this.onReply, this.small = false});

  @override
  Widget build(BuildContext context) {
    final likes = c.liked ? c.likesLiked : c.likes;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Artwork(url: c.avatar.isEmpty ? null : c.avatar, size: small ? 26 : 34, round: true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Container(
                      padding: c.creator ? const EdgeInsets.symmetric(horizontal: 6, vertical: 1) : EdgeInsets.zero,
                      decoration: c.creator ? BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(8)) : null,
                      child: Text(c.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(c.published, style: _dim(12)),
                ]),
                const SizedBox(height: 3),
                Text(c.text, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.3)),
                const SizedBox(height: 4),
                Row(children: [
                  GestureDetector(
                    onTap: onLike,
                    child: Row(children: [
                      Icon(c.liked ? Icons.thumb_up_alt_rounded : Icons.thumb_up_alt_outlined, size: 15, color: Colors.white70),
                      const SizedBox(width: 4),
                      Text(likes, style: _dim(12)),
                    ]),
                  ),
                  if (c.hearted) const Padding(padding: EdgeInsets.only(left: 10), child: Icon(Icons.favorite_rounded, size: 14, color: Color(0xFFFF4D6D))),
                  if (onReply != null) TextButton(onPressed: onReply, child: Text(tr('reply'), style: _dim(12))),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// A shelf drawn for Now Playing's dark background: songs as rows, the rest as covers.
class _DarkShelf extends StatelessWidget {
  final Shelf shelf;

  const _DarkShelf({required this.shelf});

  @override
  Widget build(BuildContext context) {
    final p = PlayerController.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 6),
          child: Text(shelf.title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        ),
        for (var i = 0; i < shelf.songs.length && i < 8; i++)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 22),
            leading: Artwork(url: shelf.songs[i].thumb, size: 42, radius: 5),
            title: Text(shelf.songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _white),
            subtitle: Text(shelf.songs[i].artists, maxLines: 1, overflow: TextOverflow.ellipsis, style: _dim()),
            onTap: () => p.playAll(shelf.songs, i),
            onLongPress: () => showTrackMenu(context, shelf.songs[i]),
          ),
        if (shelf.cards.isNotEmpty)
          SizedBox(
            height: 176,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final c in shelf.cards)
                  GestureDetector(
                    onTap: () {
                      final nav = Navigator.of(context);
                      nav.pop();
                      openCard(nav.context, c);
                    },
                    child: Container(
                      width: 120,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Artwork(url: c.thumb, size: 120, radius: c.kind == CardKind.artist ? 60 : 8),
                        const SizedBox(height: 6),
                        Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(c.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _dim(12)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
