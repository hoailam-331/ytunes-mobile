import 'package:flutter/material.dart';

import '../api/models.dart';
import '../api/ytmusic.dart';
import '../theme.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with AutomaticKeepAliveClientMixin {
  late Future<List<Shelf>> _future;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _future = YtMusic.instance.home();
  }

  Future<void> _refresh() async {
    final f = YtMusic.instance.home();
    setState(() {
      _future = f;
    });
    await f;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<List<Shelf>>(
      future: _future,
      builder: (context, snap) {
        return RefreshIndicator(
          color: Brand.violet,
          onRefresh: _refresh,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.asset('assets/logo.png', width: 34, height: 34),
                        ),
                        const SizedBox(width: 10),
                        const Text('Ytunes', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                      ],
                    ),
                  ),
                ),
              ),
              if (!snap.hasData)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Loading(error: snap.error, retry: () => _refresh()),
                )
              else
                SliverList.builder(
                  itemCount: snap.data!.length,
                  itemBuilder: (_, i) => ShelfView(shelf: snap.data![i]),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}
