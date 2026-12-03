import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/account.dart';
import '../api/extra.dart';
import '../api/models.dart';
import '../api/ytmusic.dart';
import '../settings.dart';
import '../store.dart';
import '../strings.dart';
import '../theme.dart';
import 'list_tools.dart';
import 'settings_screen.dart';
import 'widgets.dart';

/// Home: a large title, the mood chips, what you played lately, then YouTube Music's
/// shelves (your own when signed in), more of them as you scroll.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Account.instance,
      builder: (context, _) => FeedScreen(
        key: ValueKey(Account.instance.signedIn),
        title: tr('home'),
        load: (params) => YtMusic.instance.homeFeed(params: params),
        more: YtMusic.instance.homeMore,
        withRecent: true,
      ),
    );
  }
}

/// A tab made of shelves: Home and New.
class FeedScreen extends StatefulWidget {
  final String title;
  final Future<HomeFeed> Function(String? params) load;
  final Future<HomeFeed> Function(String token)? more;
  final bool withRecent;
  final List<Widget> footer;

  const FeedScreen({super.key, required this.title, required this.load, this.more, this.withRecent = false, this.footer = const []});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  List<Mood> _chips = const [];
  String? _chip;
  final List<Shelf> _shelves = [];
  String? _next;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final f = await widget.load(_chip);
      if (!mounted) return;
      setState(() {
        if (_chip == null || f.chips.isNotEmpty) _chips = f.chips;
        _shelves
          ..clear()
          ..addAll(f.shelves);
        _next = f.more;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    final token = _next;
    final more = widget.more;
    if (token == null || more == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final f = await more(token);
      if (!mounted) return;
      setState(() {
        _shelves.addAll(f.shelves);
        _next = f.more;
      });
    } catch (_) {
      _next = null;
    } finally {
      _loadingMore = false;
    }
  }

  void _pick(Mood m) {
    HapticFeedback.selectionClick();
    _chip = _chip == m.params ? null : m.params;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final shelves = _shelves.where((s) => !s.isEmpty && (Settings.instance.showPodcasts || !s.podcast)).toList();
    final chips = _chips.where((m) => Settings.instance.showPodcasts || !isPodcastChip(m)).toList();
    final featureAt = shelves.indexWhere((s) => s.cards.isNotEmpty);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _refresh,
        edgeOffset: pad.top,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.pixels > n.metrics.maxScrollExtent - 800) _loadMore();
            return false;
          },
          child: ListenableBuilder(
            listenable: Store.instance,
            builder: (context, _) {
              final recent = widget.withRecent && _chip == null ? Store.instance.recent.take(12).toList() : const <Track>[];
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(top: pad.top + 10, bottom: pad.bottom + 28),
                children: [
                  LargeTitle(widget.title, trailing: const AccountButton()),
                  if (chips.isNotEmpty)
                    SizedBox(
                      height: 46,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                        children: [
                          for (final m in chips)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: GestureDetector(
                                onTap: () => _pick(m),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _chip == m.params ? Brand.text : Brand.fill,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Text(m.title, style: TextStyle(fontWeight: FontWeight.w600, color: _chip == m.params ? Brand.background : Brand.text)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (recent.isNotEmpty)
                    ShelfView(
                      shelf: Shelf(
                        title: tr('listen_again'),
                        cards: [
                          for (final t in recent) MusicCard(title: t.title, subtitle: t.artists, thumb: t.art(320) ?? t.thumb, kind: CardKind.song, id: t.id),
                        ],
                      ),
                    ),
                  if (_loading || _error != null) Loading(error: _error, retry: _refresh),
                  if (!_loading)
                    for (var i = 0; i < shelves.length; i++) Arrive(index: i, child: ShelfView(shelf: shelves[i], feature: i == featureAt)),
                  if (_next != null && !_loading) const Loading(),
                  if (!_loading) ...widget.footer,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
