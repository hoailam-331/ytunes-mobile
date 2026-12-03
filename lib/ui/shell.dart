import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services.dart';
import '../settings.dart';
import '../strings.dart';
import '../theme.dart';
import 'backdrop.dart';
import 'browse.dart';
import 'home.dart';
import 'library.dart';
import 'mini_player.dart';
import 'search.dart';
import 'settings_kit.dart';
import 'settings_screen.dart';

/// Home, New and Library in a floating glass tab bar, Search in its own circle beside it,
/// and the mini player floating above, as in Apple Music on iOS 26. Each tab keeps its
/// own navigation, so an album opened from Home stays there when you switch away.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _navs = List.generate(5, (_) => GlobalKey<NavigatorState>());

  @override
  void initState() {
    super.initState();
    shellJump.addListener(_jump);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) showWhatsNew(context);
      });
    });
    // A new version on GitHub, once a launch.
    if (Settings.instance.checkUpdates) {
      Future.delayed(const Duration(seconds: 6), () async {
        final r = await newerRelease(appVersion);
        if (r != null && mounted) showUpdate(context, r);
      });
    }
  }

  @override
  void dispose() {
    shellJump.removeListener(_jump);
    super.dispose();
  }

  void _jump() {
    final i = shellJump.value;
    if (i == null) return;
    shellJump.value = null;
    setState(() => _tab = i);
  }

  void _go(int i) {
    HapticFeedback.selectionClick();
    if (i == _tab) {
      _navs[i].currentState?.popUntil((r) => r.isFirst);
    } else {
      setState(() => _tab = i);
    }
  }

  Widget _nav(int i, Widget root) => Navigator(
        key: _navs[i],
        onGenerateRoute: (s) => MaterialPageRoute(builder: (_) => root, settings: s),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final nav = _navs[_tab].currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        extendBody: true,
        // The background stays whole behind the keyboard (its rounded corners show
        // the same colours as above it); each page keeps its rows above the keyboard.
        resizeToAvoidBottomInset: false,
        body: AppBackdrop(
          child: IndexedStack(
            index: _tab,
            children: [
              _nav(0, const HomeScreen()),
              _nav(1, const BrowseScreen()),
              _nav(2, const LibraryScreen()),
              _nav(3, const SettingsScreen()),
              _nav(4, const SearchScreen()),
            ],
          ),
        ),
        bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 80
            ? const SizedBox.shrink()
            : Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayer(padBottom: false),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Glass(
                        radius: BorderRadius.circular(32),
                        opacity: 0.14,
                        blur: 30,
                        child: Row(
                          children: [
                            _TabButton(icon: Icons.home_rounded, label: tr('home'), on: _tab == 0, onTap: () => _go(0)),
                            _TabButton(icon: Icons.grid_view_rounded, label: tr('browse'), on: _tab == 1, onTap: () => _go(1)),
                            _TabButton(icon: Icons.library_music_rounded, label: tr('library'), on: _tab == 2, onTap: () => _go(2)),
                            _TabButton(icon: Icons.settings_rounded, label: tr('settings'), on: _tab == 3, onTap: () => _go(3)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () => _go(4),
                      child: Glass(
                        radius: BorderRadius.circular(32),
                        opacity: _tab == 4 ? 0.30 : 0.14,
                        blur: 30,
                        child: SizedBox(
                          width: 62,
                          height: 62,
                          child: Icon(Icons.search_rounded, size: 28, color: _tab == 4 ? Brand.accentText : Brand.text),
                        ),
                      ),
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

class _TabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  const _TabButton({required this.icon, required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.all(5),
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: on ? Brand.fill : Colors.transparent,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: on ? Brand.accentText : Brand.text, size: 24),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: on ? Brand.accentText : Brand.text)),
            ],
          ),
        ),
      ),
    );
  }
}
