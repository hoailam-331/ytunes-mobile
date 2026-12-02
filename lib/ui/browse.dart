import 'package:flutter/material.dart';

import '../api/ytmusic.dart';
import '../strings.dart';
import 'home.dart';

/// New: YouTube Music's new releases, charts, moods and genres.
class BrowseScreen extends StatelessWidget {
  const BrowseScreen({super.key});

  @override
  Widget build(BuildContext context) => FeedScreen(title: tr('browse'), load: YtMusic.instance.explore);
}
