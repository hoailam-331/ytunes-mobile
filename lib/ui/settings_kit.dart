// The pieces Settings is built from, in the app's own look: each page over the song's
// colours like Home (so moving between them changes nothing behind), groups as frosted
// cards, rows with a coloured icon as on iPhone, switches, sliders and choices.

import 'dart:ui' show FontFeature;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'backdrop.dart';

/// Asks the tab bar to show a tab (Settings, from the account picture).
final ValueNotifier<int?> shellJump = ValueNotifier(null);

/// The card fill: see-through, so the song's colours show as on Home.
Color get _card => Brand.light ? Colors.white.withAlpha(190) : Colors.white.withAlpha(16);
Color get _rim => Brand.light ? Colors.black.withAlpha(14) : Colors.white.withAlpha(22);

/// A Settings page: the background behind it, a back button and the title, its rows.
class SettingsScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const SettingsScaffold({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Brand.background,
      body: AppBackdrop(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, pad.top + 6, 12, 4),
                child: Row(
                  children: [
                    if (Navigator.of(context).canPop())
                      GestureDetector(
                        onTap: () => Navigator.of(context).maybePop(),
                        child: Glass(
                          radius: BorderRadius.circular(22),
                          opacity: 0.16,
                          blur: 18,
                          child: SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left_rounded, size: 30, color: Brand.text)),
                        ),
                      )
                    else
                      const SizedBox(width: 44),
                    Expanded(
                      child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Brand.text)),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(bottom: pad.bottom + 150),
              sliver: SliverList(delegate: SliverChildListDelegate(children)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A Settings page holding any scrolling [child] under the same header.
class SettingsFrame extends StatelessWidget {
  final String title;
  final Widget child;

  const SettingsFrame({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Brand.background,
      body: AppBackdrop(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(12, pad.top + 6, 12, 4),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop())
                    GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Glass(
                        radius: BorderRadius.circular(22),
                        opacity: 0.16,
                        blur: 18,
                        child: SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left_rounded, size: 30, color: Brand.text)),
                      ),
                    )
                  else
                    const SizedBox(width: 44),
                  Expanded(child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Brand.text))),
                  const SizedBox(width: 44),
                ],
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a Settings page within the Settings tab.
void pushSettings(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

/// A group of rows under a small heading, on a frosted card, with a note under it.
class SettingsGroup extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final String? footer;

  const SettingsGroup({super.key, this.title, required this.children, this.footer});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1 && children[i] is! SettingsNote) {
        rows.add(Padding(padding: const EdgeInsets.only(left: 16), child: Divider(height: 1, thickness: 0.6, color: Brand.divider)));
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 16, bottom: 7),
              child: Text(title!.toUpperCase(), style: TextStyle(color: Brand.textDim, fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
            ),
          Container(
            decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _rim, width: 0.8)),
            clipBehavior: Clip.antiAlias,
            child: Material(type: MaterialType.transparency, child: Column(children: rows)),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(footer!, style: TextStyle(color: Brand.textDim, fontSize: 12.5, height: 1.3)),
            ),
        ],
      ),
    );
  }
}

/// A coloured rounded square with a white symbol, as iPhone's Settings has.
class SettingsIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const SettingsIcon(this.icon, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
      child: Icon(icon, color: Colors.white, size: 19),
    );
  }
}

TextStyle get _label => TextStyle(fontSize: 16, color: Brand.text);
TextStyle get _detail => TextStyle(fontSize: 12.5, color: Brand.textDim, height: 1.3);

/// A row that opens a page or a choice: icon, name, its current value and ›.
class SettingsRow extends StatelessWidget {
  final IconData? icon;
  final Color? color;
  final String label;
  final String? detail;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? labelColor;

  const SettingsRow({super.key, this.icon, this.color, required this.label, this.detail, this.value, this.onTap, this.trailing, this.labelColor});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[SettingsIcon(icon!, color ?? Brand.violet), const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: labelColor == null ? _label : _label.copyWith(color: labelColor, fontWeight: FontWeight.w600)),
                  if (detail != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(detail!, style: _detail)),
                ],
              ),
            ),
            if (value != null)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(color: Brand.textDim, fontSize: 15)),
                ),
              ),
            if (trailing != null) trailing!,
            if (onTap != null && trailing == null && labelColor == null) Icon(Icons.chevron_right_rounded, color: Brand.textDim, size: 22),
          ],
        ),
      ),
    );
  }
}

/// A switch with its name and what it does.
class SettingsSwitch extends StatelessWidget {
  final IconData? icon;
  final Color? color;
  final String label;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SettingsSwitch({super.key, this.icon, this.color, required this.label, this.detail, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: icon,
      color: color,
      label: label,
      detail: detail,
      onTap: () => onChanged(!value),
      trailing: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: CupertinoSwitch(value: value, activeTrackColor: Brand.violet, onChanged: onChanged),
      ),
    );
  }
}

/// A slider with its name and value on one line, the bar under it.
class SettingsSlider extends StatelessWidget {
  final String label;
  final String? detail;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String show;
  final ValueChanged<double> onChanged;

  const SettingsSlider({super.key, required this.label, this.detail, required this.value, required this.min, required this.max, this.divisions, required this.show, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [Expanded(child: Text(label, style: _label)), Text(show, style: TextStyle(color: Brand.textDim, fontSize: 15, fontFeatures: const [FontFeature.tabularFigures()]))]),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 4,
              activeTrackColor: Brand.violet,
              inactiveTrackColor: Brand.fill,
              thumbColor: Colors.white,
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11, elevation: 2),
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
            ),
          ),
          if (detail != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(detail!, style: _detail)),
        ],
      ),
    );
  }
}

/// A choice among a few, as a segmented control across the card.
class SettingsSegments<T extends Object> extends StatelessWidget {
  final String label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  const SettingsSegments({super.key, required this.label, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _label),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<T>(
              groupValue: value,
              backgroundColor: Brand.fill,
              thumbColor: Brand.light ? Colors.white : Colors.white.withAlpha(60),
              children: {
                for (final e in options.entries)
                  e.key: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Brand.text)),
                  ),
              },
              onValueChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A line of explanation inside a card.
class SettingsNote extends StatelessWidget {
  final String text;

  const SettingsNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(text, style: _detail));
}

/// A page listing choices with a tick on the one in use.
class SettingsChoicePage<T> extends StatelessWidget {
  final String title;
  final Map<T, String> options;
  final T Function() current;
  final ValueChanged<T> onChanged;
  final Listenable listenable;
  final String? footer;

  const SettingsChoicePage({super.key, required this.title, required this.options, required this.current, required this.onChanged, required this.listenable, this.footer});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => SettingsScaffold(title: title, children: [
        SettingsGroup(footer: footer, children: [
          for (final e in options.entries)
            SettingsRow(
              label: e.value,
              onTap: () => onChanged(e.key),
              trailing: current() == e.key ? Icon(Icons.check_rounded, color: Brand.accentText) : const SizedBox(width: 24),
            ),
        ]),
      ]),
    );
  }
}
