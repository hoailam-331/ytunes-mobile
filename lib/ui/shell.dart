import 'package:flutter/material.dart';

import '../theme.dart';
import 'home.dart';
import 'mini_player.dart';
import 'search.dart';

/// Home and Search behind a glass tab bar, with the mini player above it.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _pages = PageController();
  int _tab = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    setState(() => _tab = i);
    _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Aurora(
        child: PageView(
          controller: _pages,
          onPageChanged: (i) => setState(() => _tab = i),
          children: const [HomeScreen(), SearchScreen()],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 0, 40, 10),
              child: Glass(
                radius: BorderRadius.circular(28),
                opacity: 0.12,
                child: Row(
                  children: [
                    _TabButton(icon: Icons.home_rounded, label: 'Home', on: _tab == 0, onTap: () => _go(0)),
                    _TabButton(icon: Icons.search_rounded, label: 'Search', on: _tab == 1, onTap: () => _go(1)),
                  ],
                ),
              ),
            ),
          ),
        ],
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
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          margin: const EdgeInsets.all(6),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: on ? Brand.violet.withAlpha(70) : Colors.transparent,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: on ? Colors.white : Brand.textDim, size: 22),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: on ? Colors.white : Brand.textDim, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}
