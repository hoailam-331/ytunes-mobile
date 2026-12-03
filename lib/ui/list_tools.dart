// Tools for song lists, as the desktop app has them: find in a list and sort it
// (src/ui/find.rs), things arriving on a page in a cascade (src/ui/arrive.rs), and the
// playlist sheets: details, privacy and collaboration.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/extra.dart';
import '../api/models.dart';
import '../strings.dart';
import '../theme.dart';
import 'widgets.dart';

enum SongSort { original, title, artist, length }

String _fold(String s) => s.toLowerCase();

/// [tracks] narrowed to those matching [query] (title, artist or album), in [sort] order.
List<Track> sortAndFind(List<Track> tracks, String query, SongSort sort) {
  final q = _fold(query.trim());
  var out = q.isEmpty ? List.of(tracks) : tracks.where((t) => _fold('${t.title} ${t.artists} ${t.album ?? ''}').contains(q)).toList();
  switch (sort) {
    case SongSort.title:
      out.sort((a, b) => _fold(a.title).compareTo(_fold(b.title)));
    case SongSort.artist:
      out.sort((a, b) => _fold(a.artists).compareTo(_fold(b.artists)));
    case SongSort.length:
      out.sort((a, b) => (a.seconds ?? 0).compareTo(b.seconds ?? 0));
    case SongSort.original:
      break;
  }
  return out;
}

/// The find box and sort menu above a list.
class FindBar extends StatelessWidget {
  final bool open;
  final String query;
  final SongSort sort;
  final ValueChanged<bool> onOpen;
  final ValueChanged<String> onQuery;
  final ValueChanged<SongSort> onSort;
  final Widget? trailing;

  const FindBar({super.key, required this.open, required this.query, required this.sort, required this.onOpen, required this.onQuery, required this.onSort, this.trailing});

  @override
  Widget build(BuildContext context) {
    final labels = {SongSort.original: tr('sort_original'), SongSort.title: tr('sort_title'), SongSort.artist: tr('sort_artist'), SongSort.length: tr('sort_length')};
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: open
                  ? TextField(
                      key: const ValueKey('find'),
                      autofocus: true,
                      onChanged: onQuery,
                      style: TextStyle(color: Brand.text),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: tr('find_in_list'),
                        hintStyle: TextStyle(color: Brand.textDim),
                        prefixIcon: Icon(Icons.search_rounded, color: Brand.textDim, size: 20),
                        suffixIcon: IconButton(icon: Icon(Icons.close_rounded, color: Brand.textDim, size: 18), onPressed: () => onOpen(false)),
                        filled: true,
                        fillColor: Brand.fill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                    )
                  : Align(
                      key: const ValueKey('icon'),
                      alignment: Alignment.centerLeft,
                      child: IconButton(icon: Icon(Icons.search_rounded, color: Brand.accentText), tooltip: tr('find_in_list'), onPressed: () => onOpen(true)),
                    ),
            ),
          ),
          PopupMenuButton<SongSort>(
            tooltip: tr('sort'),
            initialValue: sort,
            color: Brand.sheet,
            icon: Icon(Icons.sort_rounded, color: sort == SongSort.original ? Brand.textDim : Brand.accentText),
            onSelected: onSort,
            itemBuilder: (_) => [for (final e in labels.entries) PopupMenuItem(value: e.key, child: Text(e.value, style: TextStyle(color: Brand.text)))],
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Comes in from a little below, fading in, a moment after the one before it.
class Arrive extends StatefulWidget {
  final int index;
  final Widget child;

  const Arrive({super.key, required this.index, required this.child});

  @override
  State<Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<Arrive> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    // Only the first screenful cascades; further rows come in at once.
    final delay = widget.index < 14 ? widget.index * 35 : 0;
    if (delay == 0) {
      _c.forward();
    } else {
      Future.delayed(Duration(milliseconds: delay), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(offset: Offset(0, (1 - _t.value) * 18), child: child),
      ),
      child: widget.child,
    );
  }
}

/// Title, description and who can see it; null when cancelled.
Future<(String, String, String?)?> showEditPlaylist(BuildContext context, {required String title, required String description}) {
  final name = TextEditingController(text: title);
  final desc = TextEditingController(text: description);
  String? privacy;
  return showModalBottomSheet<(String, String, String?)>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => StatefulBuilder(
      builder: (context, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('edit_details'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text)),
            const SizedBox(height: 14),
            TextField(controller: name, style: TextStyle(color: Brand.text), decoration: InputDecoration(labelText: tr('playlist_name'))),
            const SizedBox(height: 10),
            TextField(controller: desc, style: TextStyle(color: Brand.text), minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: tr('description'))),
            const SizedBox(height: 14),
            Text(tr('privacy'), style: TextStyle(color: Brand.textDim)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final (v, label) in [('PUBLIC', tr('public')), ('UNLISTED', tr('unlisted')), ('PRIVATE', tr('private'))])
                ChoiceChip(label: Text(label), selected: privacy == v, onSelected: (_) => set(() => privacy = v)),
            ]),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Brand.violet, foregroundColor: Brand.onAccent, minimumSize: const Size.fromHeight(46)),
                onPressed: () => Navigator.of(sheet).pop((name.text.trim().isEmpty ? title : name.text.trim(), desc.text.trim(), privacy)),
                child: Text(tr('save')),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The Collaborate sheet: on or off, new collaborators, the invite link.
Future<void> showCollaboration(BuildContext context, String playlistId) async {
  await showModalBottomSheet(
    context: context,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _CollabSheet(playlistId: playlistId),
  );
}

class _CollabSheet extends StatefulWidget {
  final String playlistId;

  const _CollabSheet({required this.playlistId});

  @override
  State<_CollabSheet> createState() => _CollabSheetState();
}

class _CollabSheetState extends State<_CollabSheet> {
  Collaboration? _c;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await collaboration(widget.playlistId);
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _set({bool? on, bool? allowNew}) async {
    final c = _c;
    if (c == null) return;
    setState(() => _busy = true);
    try {
      await setCollaboration(c, on: on, allowNew: allowNew);
      await _load();
    } catch (_) {
      if (mounted) toast(context, tr('failed'), icon: Icons.error_outline_rounded);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(tr('collaborate'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Brand.text))),
            Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Text(tr('collaborate_desc'), style: TextStyle(color: Brand.textDim, fontSize: 13))),
            if (c == null) Padding(padding: const EdgeInsets.all(20), child: _error != null ? Text('$_error', style: TextStyle(color: Brand.textDim)) : const Center(child: CircularProgressIndicator())),
            if (c != null) ...[
              SwitchListTile.adaptive(
                title: Text(tr('collaborate'), style: TextStyle(color: Brand.text)),
                value: c.on,
                activeTrackColor: Brand.violet,
                onChanged: _busy ? null : (v) => _set(on: v),
              ),
              if (c.on)
                SwitchListTile.adaptive(
                  title: Text(tr('allow_new_collaborators'), style: TextStyle(color: Brand.text)),
                  value: c.allowNew,
                  activeTrackColor: Brand.violet,
                  onChanged: _busy ? null : (v) => _set(allowNew: v),
                ),
              if (c.on && c.link != null)
                ListTile(
                  leading: Icon(Icons.link_rounded, color: Brand.accentText),
                  title: Text(c.link!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Brand.text)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      icon: Icon(Icons.copy_rounded, color: Brand.textDim),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: c.link!));
                        toast(context, tr('link_copied'));
                      },
                    ),
                    IconButton(icon: Icon(Icons.ios_share_rounded, color: Brand.textDim), onPressed: () => SharePlus.instance.share(ShareParams(text: c.link!))),
                  ]),
                ),
              if (c.collaborators.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text('${tr('collaborators')}: ${c.collaborators.join(', ')}', style: TextStyle(color: Brand.textDim)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
