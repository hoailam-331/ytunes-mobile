import 'dart:io';

import 'package:flutter/material.dart';

import '../api/account.dart';
import '../settings.dart';
import '../strings.dart';
import '../theme.dart';
import 'appearance.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services.dart';
import 'login.dart';
import '../downloads.dart';
import 'lyrics_view.dart';
import '../player.dart';
import 'widgets.dart';

const appVersion = '0.9.0';

/// A new version is out: what's new, and where to get it.
void showUpdate(BuildContext context, Release r) {
  showDialog(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: Brand.sheet,
      title: Text('${tr('update_available')} ${r.version}'),
      content: SingleChildScrollView(child: Text(r.notes.isEmpty ? tr('update_desc') : r.notes, style: TextStyle(color: Brand.textDim))),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: Text(tr('later'))),
        FilledButton(
          onPressed: () {
            Navigator.of(d).pop();
            launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication);
          },
          child: Text(tr('get_update')),
        ),
      ],
    ),
  );
}

/// The round account picture at the top right of Home, New and Library; opens Settings.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Account.instance,
      builder: (context, _) {
        final a = Account.instance;
        return GestureDetector(
          onTap: () => openSettings(context),
          child: a.photo != null
              ? Artwork(url: a.photo, size: 36, round: true)
              : Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.fill),
                  child: Icon(a.signedIn ? Icons.person_rounded : Icons.person_outline_rounded, size: 22, color: Brand.accentText),
                ),
        );
      },
    );
  }
}

void openSettings(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SettingsScreen()));
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.groupedBackground,
      appBar: AppBar(
        backgroundColor: Brand.groupedBackground,
        title: Text(tr('settings'), style: const TextStyle(fontWeight: FontWeight.w700)),
        centerTitle: true,
        leading: const SizedBox(),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('OK', style: TextStyle(color: Brand.accentText, fontSize: 17, fontWeight: FontWeight.w600))),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([Settings.instance, Account.instance]),
        builder: (context, _) {
          final s = Settings.instance;
          final a = Account.instance;
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              _Group(title: tr('account'), children: [
                if (a.signedIn) ...[
                  ListTile(
                    leading: a.photo != null ? Artwork(url: a.photo, size: 44, round: true) : const Icon(Icons.account_circle_rounded, size: 44),
                    title: Text(a.name ?? tr('signed_in'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(tr('signed_in'), style: TextStyle(color: Brand.textDim)),
                  ),
                  _Action(label: tr('sign_out'), color: const Color(0xFFFF6B6B), onTap: a.signOut),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(tr('sign_in_desc'), style: TextStyle(color: Brand.textDim, fontSize: 13)),
                  ),
                  _Action(label: tr('sign_in'), onTap: () => openLogin(context)),
                  _Action(label: tr('sign_in_cookie'), onTap: () => openCookieSignIn(context)),
                ],
              ]),
              _Group(title: tr('appearance'), children: [
                ListTile(
                  title: Text(tr('theme')),
                  subtitle: Text(tr('themes_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(Look.instance.theme.name, style: TextStyle(color: Brand.textDim)),
                    Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ThemePickerPage())),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Row(children: [
                    Expanded(child: Text(tr('mode'), style: const TextStyle(fontSize: 16))),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: 'dark', label: Text(tr('dark'))),
                        ButtonSegment(value: 'light', label: Text(tr('light'))),
                        ButtonSegment(value: 'system', label: Text(tr('system'))),
                      ],
                      selected: {s.appearance},
                      onSelectionChanged: (v) => s.update((s) => s.appearance = v.first),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(alignment: Alignment.centerLeft, child: Text(tr('accent'), style: const TextStyle(fontSize: 16))),
                ),
                const AccentPicker(),
                ListTile(
                  title: Text(tr('font')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                      fontChoices[s.font] == null ? s.font : (fontChoices[s.font]!.startsWith('font_') ? tr(fontChoices[s.font]!) : fontChoices[s.font]!),
                      style: TextStyle(color: Brand.textDim),
                    ),
                    Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FontPickerPage())),
                ),
                _Slider(
                  label: tr('text_size'),
                  value: s.textScale,
                  min: 0.8,
                  max: 1.4,
                  divisions: 12,
                  show: '${(s.textScale * 100).round()}%',
                  onChanged: (v) => s.update((s) => s.textScale = (v * 20).round() / 20),
                ),
                ListTile(
                  title: Text(tr('language')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(s.language.isEmpty ? tr('language_phone') : (languageNames[s.language] ?? s.language), style: TextStyle(color: Brand.textDim)),
                    Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LanguagePage())),
                ),
                _Slider(
                  label: tr('transparency'),
                  value: s.transparency,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  show: '${(s.transparency * 100).round()}%',
                  onChanged: (v) => s.update((s) => s.transparency = v),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(tr('transparency_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                ),
                _Slider(
                  label: tr('bg_brightness'),
                  value: s.bgBrightness,
                  min: 0.4,
                  max: 1.8,
                  divisions: 14,
                  show: '${(s.bgBrightness * 100).round()}%',
                  onChanged: (v) => s.update((s) => s.bgBrightness = (v * 10).round() / 10),
                ),
              ]),
              _Group(title: tr('playback'), children: [
                _Switch(label: tr('autoplay'), detail: tr('autoplay_desc'), value: s.autoplay, onChanged: (v) => s.update((s) => s.autoplay = v)),
                _Slider(
                  label: tr('speed'),
                  value: s.speed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 30,
                  show: '${s.speed.toStringAsFixed(2)}×',
                  onChanged: (v) => s.update((s) => s.speed = (v * 20).round() / 20),
                ),
                _Slider(
                  label: tr('transpose'),
                  value: s.semitones.toDouble(),
                  min: -6,
                  max: 6,
                  divisions: 12,
                  show: s.semitones > 0 ? '+${s.semitones}' : '${s.semitones}',
                  onChanged: (v) => s.update((s) => s.semitones = v.round()),
                ),
                _Switch(label: tr('vinyl'), detail: tr('vinyl_desc'), value: s.vinyl, onChanged: (v) => s.update((s) => s.vinyl = v)),
                _Switch(label: tr('skip_silence'), detail: tr('skip_silence_desc'), value: s.skipSilence, onChanged: (v) => s.update((s) => s.skipSilence = v)),
                _Slider(
                  label: tr('crossfade'),
                  value: s.crossfade.toDouble(),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  show: s.crossfade == 0 ? tr('sleep_off') : '${s.crossfade} s',
                  onChanged: (v) => s.update((s) => s.crossfade = v.round()),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(tr('crossfade_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                ),
                ListTile(
                  title: Text(tr('equalizer')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(s.eqOn ? 'ON' : tr('sleep_off'), style: TextStyle(color: Brand.textDim)),
                    Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EqualizerPage())),
                ),
                if (Platform.isIOS)
                  _Switch(
                    label: tr('ios_player'),
                    detail: tr('ios_player_desc'),
                    value: s.iosNativePlayer,
                    onChanged: (v) {
                      s.update((s) => s.iosNativePlayer = v);
                      toast(context, tr('restart_needed'), icon: Icons.restart_alt_rounded);
                    },
                  ),
                _Switch(label: tr('sponsorblock'), detail: tr('sponsorblock_desc'), value: s.sponsorBlock, onChanged: (v) => s.update((s) => s.sponsorBlock = v)),
                _Switch(label: tr('keep_screen_on'), value: s.keepScreenOn, onChanged: (v) => s.update((s) => s.keepScreenOn = v)),
              ]),
              _Group(title: tr('lyrics'), children: [
                _Switch(
                  label: tr('translate_lyrics'),
                  value: s.translateLyrics,
                  onChanged: (v) {
                    s.update((s) => s.translateLyrics = v);
                    PlayerController.instance.refreshLyricExtras();
                  },
                ),
                if (s.translateLyrics)
                  ListTile(
                    title: Text(tr('translate_to')),
                    trailing: DropdownButton<String>(
                      value: lyricLanguages.containsKey(s.translateTo) ? s.translateTo : null,
                      hint: Text(s.translateTo),
                      dropdownColor: Brand.sheet,
                      underline: const SizedBox(),
                      items: [for (final e in lyricLanguages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                      onChanged: (v) {
                        if (v == null) return;
                        s.update((s) => s.translateTo = v);
                        PlayerController.instance.refreshLyricExtras();
                      },
                    ),
                  ),
                _Switch(
                  label: tr('romanize_lyrics'),
                  detail: tr('romanize_desc'),
                  value: s.romanizeLyrics,
                  onChanged: (v) {
                    s.update((s) => s.romanizeLyrics = v);
                    PlayerController.instance.refreshLyricExtras();
                  },
                ),
                _Switch(label: tr('netease_lyrics'), detail: tr('netease_desc'), value: s.neteaseLyrics, onChanged: (v) => s.update((s) => s.neteaseLyrics = v)),
              ]),
              _Group(title: tr('content'), children: [
                _Switch(label: tr('hide_explicit'), detail: tr('hide_explicit_desc'), value: s.hideExplicit, onChanged: (v) => s.update((s) => s.hideExplicit = v)),
                _Switch(label: tr('report_history'), detail: tr('report_history_desc'), value: s.history, onChanged: (v) => s.update((s) => s.history = v)),
              ]),
              ListenableBuilder(
                listenable: Downloads.instance,
                builder: (context, _) {
                  final mb = Downloads.instance.totalBytes / (1024 * 1024);
                  return _Group(title: tr('downloads'), children: [
                    ListTile(
                      title: Text(tr('storage_used')),
                      trailing: Text('${Downloads.instance.done.length} ${tr('songs_count')} · ${mb.toStringAsFixed(0)} MB', style: TextStyle(color: Brand.textDim)),
                    ),
                    if (Downloads.instance.entries.isNotEmpty)
                      _Action(
                        label: tr('remove_all_downloads'),
                        color: const Color(0xFFFF6B6B),
                        onTap: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (d) => AlertDialog(
                              backgroundColor: Brand.sheet,
                              title: Text(tr('remove_all_downloads')),
                              actions: [
                                TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(tr('cancel'))),
                                TextButton(onPressed: () => Navigator.of(d).pop(true), child: Text(tr('delete'), style: const TextStyle(color: Color(0xFFFF6B6B)))),
                              ],
                            ),
                          );
                          if (ok == true) Downloads.instance.removeAll();
                        },
                      ),
                  ]);
                },
              ),
              _Group(title: tr('connections'), children: [
                _Switch(
                  label: 'ListenBrainz',
                  detail: s.listenBrainzUser.isNotEmpty ? '${tr('signed_in')}: ${s.listenBrainzUser}' : tr('listenbrainz_desc'),
                  value: s.listenBrainz,
                  onChanged: (v) async {
                    if (v && s.listenBrainzToken.isEmpty) {
                      final token = await askToken(context);
                      if (token == null) return;
                      final user = await ListenBrainz.check(token);
                      if (user == null) {
                        if (context.mounted) toast(context, tr('token_invalid'), icon: Icons.error_outline_rounded);
                        return;
                      }
                      s.update((s) {
                        s.listenBrainzToken = token;
                        s.listenBrainzUser = user;
                      });
                    }
                    s.update((s) => s.listenBrainz = v);
                  },
                ),
                if (s.listenBrainzToken.isNotEmpty)
                  _Action(
                    label: tr('forget_token'),
                    color: const Color(0xFFFF6B6B),
                    onTap: () => s.update((s) {
                      s.listenBrainz = false;
                      s.listenBrainzToken = '';
                      s.listenBrainzUser = '';
                    }),
                  ),
                if (Platform.isAndroid || PlayerController.instance.native != null)
                  _Switch(
                    label: tr('visualizer'),
                    detail: Platform.isIOS ? tr('visualizer_desc_ios') : tr('visualizer_desc'),
                    value: s.visualizer,
                    onChanged: (v) async {
                      if (v && Platform.isAndroid) {
                        final r = AudioRecorder();
                        final ok = await r.hasPermission();
                        r.dispose();
                        if (!ok) return;
                      }
                      s.update((s) => s.visualizer = v);
                    },
                  ),
              ]),
              _Group(title: tr('about'), children: [
                _Switch(label: tr('check_updates'), value: s.checkUpdates, onChanged: (v) => s.update((s) => s.checkUpdates = v)),
                _Action(
                  label: tr('check_now'),
                  onTap: () async {
                    final r = await newerRelease(appVersion);
                    if (!context.mounted) return;
                    if (r == null) {
                      toast(context, tr('up_to_date'));
                    } else {
                      showUpdate(context, r);
                    }
                  },
                ),
                ListTile(title: Text(tr('version')), trailing: Text(appVersion, style: TextStyle(color: Brand.textDim))),
                ListTile(title: Text(tr('source_code')), subtitle: Text('github.com/hoailam-331/ytunes-mobile', style: TextStyle(color: Brand.textDim))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: Text(tr('about_desc'), style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
                ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Group({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 6),
            child: Text(title.toUpperCase(), style: TextStyle(color: Brand.textDim, fontSize: 12.5, letterSpacing: 0.4)),
          ),
          Container(
            decoration: BoxDecoration(color: Brand.surface, borderRadius: BorderRadius.circular(12)),
            clipBehavior: Clip.antiAlias,
            child: Material(type: MaterialType.transparency, child: Column(children: children)),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _Action({required this.label, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) => ListTile(title: Text(label, style: TextStyle(color: color ?? Brand.accentText, fontWeight: FontWeight.w500)), onTap: onTap);
}

class _Switch extends StatelessWidget {
  final String label;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _Switch({required this.label, this.detail, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      title: Text(label),
      subtitle: detail == null ? null : Text(detail!, style: TextStyle(color: Brand.textDim, fontSize: 12.5)),
      value: value,
      activeTrackColor: Brand.violet,
      onChanged: onChanged,
    );
  }
}

class _Slider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String show;
  final ValueChanged<double> onChanged;

  const _Slider({required this.label, required this.value, required this.min, required this.max, required this.divisions, required this.show, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
      child: Column(
        children: [
          Row(children: [Expanded(child: Text(label, style: const TextStyle(fontSize: 16))), Text(show, style: TextStyle(color: Brand.textDim))]),
          Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, activeColor: Brand.violet, onChanged: onChanged),
        ],
      ),
    );
  }
}


Future<String?> askToken(BuildContext context) {
  final input = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: Brand.sheet,
      title: const Text('ListenBrainz'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('listenbrainz_token_desc'), style: TextStyle(color: Brand.textDim, fontSize: 13)),
        const SizedBox(height: 10),
        TextField(controller: input, decoration: const InputDecoration(hintText: 'User token')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: Text(tr('cancel'))),
        FilledButton(onPressed: () => Navigator.of(d).pop(input.text.trim().isEmpty ? null : input.text.trim()), child: Text(tr('save'))),
      ],
    ),
  );
}
