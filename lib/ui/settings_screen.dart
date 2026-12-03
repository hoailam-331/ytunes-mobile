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
import 'settings_kit.dart';
import 'transfer.dart';
import 'video_view.dart';
import '../player.dart';
import 'widgets.dart';

const appVersion = '0.11.0';

/// A release's notes, as GitHub writes them: headings, paragraphs, bullets, **bold**,
/// `code` and [links](…).
class ReleaseNotes extends StatelessWidget {
  final String text;

  const ReleaseNotes(this.text, {super.key});

  List<InlineSpan> _inline(String s, TextStyle base) {
    final out = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`|\[([^\]]+)\]\(([^)]+)\)');
    var pos = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > pos) out.add(TextSpan(text: s.substring(pos, m.start), style: base));
      if (m.group(1) != null) {
        out.add(TextSpan(text: m.group(1), style: base.copyWith(fontWeight: FontWeight.w700)));
      } else if (m.group(2) != null) {
        out.add(TextSpan(text: m.group(2), style: base.copyWith(fontFamily: 'monospace', backgroundColor: Brand.fill)));
      } else {
        out.add(TextSpan(text: m.group(3), style: base.copyWith(color: Brand.accentText, decoration: TextDecoration.underline)));
      }
      pos = m.end;
    }
    if (pos < s.length) out.add(TextSpan(text: s.substring(pos), style: base));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(color: Brand.text, fontSize: 14, height: 1.35);
    final children = <Widget>[];
    for (final raw in text.split('\n')) {
      final l = raw.trimRight();
      if (l.trim().isEmpty) {
        children.add(const SizedBox(height: 6));
      } else if (l.startsWith('#')) {
        final level = l.indexOf(' ');
        children.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Text.rich(TextSpan(children: _inline(l.substring(level + 1), base.copyWith(fontWeight: FontWeight.w700, fontSize: level <= 2 ? 17 : 15)))),
        ));
      } else if (RegExp(r'^\s*[-*] ').hasMatch(l)) {
        final indent = l.length - l.trimLeft().length;
        children.add(Padding(
          padding: EdgeInsets.only(left: 6.0 + indent * 4, top: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('•  ', style: base.copyWith(color: Brand.accentText)),
            Expanded(child: Text.rich(TextSpan(children: _inline(l.trimLeft().substring(2), base)))),
          ]),
        ));
      } else {
        children.add(Text.rich(TextSpan(children: _inline(l, base))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}

/// After an update: what's new in this version, once.
Future<void> showWhatsNew(BuildContext context) async {
  final s = Settings.instance;
  final last = s.lastVersion;
  if (last == appVersion) return;
  s.update((s) => s.lastVersion = appVersion);
  if (last.isEmpty) return;
  final notes = await releaseNotes(appVersion);
  if (notes == null || !context.mounted) return;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Brand.sheet,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 30),
        children: [
          Text('${tr('whats_new')} · $appVersion', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Brand.text)),
          const SizedBox(height: 12),
          ReleaseNotes(notes),
        ],
      ),
    ),
  );
}

/// A new version is out: what's new, and where to get it.
void showUpdate(BuildContext context, Release r) {
  showDialog(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: Brand.sheet,
      title: Text('${tr('update_available')} ${r.version}'),
      content: SingleChildScrollView(child: r.notes.isEmpty ? Text(tr('update_desc'), style: TextStyle(color: Brand.textDim)) : ReleaseNotes(r.notes)),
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

/// Settings is a tab: the account picture switches to it.
void openSettings(BuildContext context) {
  Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  shellJump.value = 3;
}

/// Settings' first page, as the desktop app groups it (Listening, Look, Accounts, App),
/// each category opening its own page.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: Listenable.merge([Settings.instance, Account.instance, Look.instance]),
        builder: (context, _) {
          final s = Settings.instance;
          final a = Account.instance;
          void go(Widget page) => pushSettings(context, page);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(top: pad.top + 10),
                sliver: SliverToBoxAdapter(child: LargeTitle(tr('settings'))),
              ),
              SliverToBoxAdapter(
                child: SettingsGroup(children: [
                  InkWell(
                    onTap: () => go(const _AccountSettings()),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        a.photo != null
                            ? Artwork(url: a.photo, size: 58, round: true)
                            : Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.fill),
                                child: Icon(Icons.person_rounded, size: 34, color: Brand.accentText),
                              ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(a.signedIn ? (a.name ?? tr('signed_in')) : tr('sign_in'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Brand.text)),
                            const SizedBox(height: 2),
                            Text(a.signedIn ? tr('account_desc') : tr('sign_in_desc'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Brand.textDim)),
                          ]),
                        ),
                        Icon(Icons.chevron_right_rounded, color: Brand.textDim),
                      ]),
                    ),
                  ),
                ]),
              ),
              SliverToBoxAdapter(
                child: SettingsGroup(title: tr('group_listening'), children: [
                  SettingsRow(icon: Icons.play_arrow_rounded, color: const Color(0xFFFA2D48), label: tr('playback'), onTap: () => go(const _PlaybackSettings())),
                  SettingsRow(icon: Icons.volume_up_rounded, color: const Color(0xFFFF8A3D), label: tr('sound'), onTap: () => go(const _SoundSettings())),
                  SettingsRow(icon: Icons.tune_rounded, color: const Color(0xFFF5A623), label: tr('equalizer'), value: s.eqOn ? tr('on') : tr('sleep_off'), onTap: () => go(const EqualizerPage())),
                  SettingsRow(icon: Icons.mic_rounded, color: const Color(0xFFFF3EA5), label: tr('lyrics'), onTap: () => go(const _LyricsSettings())),
                  SettingsRow(icon: Icons.movie_rounded, color: const Color(0xFF8B6CFF), label: tr('music_videos'), onTap: () => go(const _VideoSettings())),
                  SettingsRow(icon: Icons.shield_rounded, color: const Color(0xFF3D7BFF), label: tr('content'), onTap: () => go(const _ContentSettings())),
                ]),
              ),
              SliverToBoxAdapter(
                child: SettingsGroup(title: tr('group_look'), children: [
                  SettingsRow(icon: Icons.palette_rounded, color: const Color(0xFFB455F5), label: tr('theme'), value: Look.instance.theme.name, onTap: () => go(const ThemePickerPage())),
                  SettingsRow(icon: Icons.brush_rounded, color: const Color(0xFF22B8CF), label: tr('appearance'), onTap: () => go(const _AppearanceSettings())),
                  SettingsRow(icon: Icons.blur_on_rounded, color: const Color(0xFF14B8A6), label: tr('background'), onTap: () => go(const _BackgroundSettings())),
                  SettingsRow(
                    icon: Icons.language_rounded,
                    color: const Color(0xFF1DB954),
                    label: tr('language'),
                    value: s.language.isEmpty ? tr('language_phone') : (languageNames[s.language] ?? s.language),
                    onTap: () => go(const LanguagePage()),
                  ),
                ]),
              ),
              SliverToBoxAdapter(
                child: SettingsGroup(title: tr('group_accounts'), children: [
                  SettingsRow(icon: Icons.account_circle_rounded, color: const Color(0xFFFA2D48), label: tr('account'), value: a.signedIn ? (a.name ?? '') : null, onTap: () => go(const _AccountSettings())),
                  SettingsRow(icon: Icons.link_rounded, color: const Color(0xFF3D7BFF), label: tr('connections'), onTap: () => go(const _ConnectionSettings())),
                ]),
              ),
              SliverToBoxAdapter(
                child: SettingsGroup(title: tr('group_app'), children: [
                  ListenableBuilder(
                    listenable: Downloads.instance,
                    builder: (context, _) => SettingsRow(
                      icon: Icons.download_rounded,
                      color: const Color(0xFF1DB954),
                      label: tr('downloads'),
                      value: '${Downloads.instance.done.length} ${tr('songs_count')}',
                      onTap: () => go(const _DownloadSettings()),
                    ),
                  ),
                  SettingsRow(icon: Icons.info_rounded, color: const Color(0xFF8E8E93), label: tr('about'), value: appVersion, onTap: () => go(const _AboutSettings())),
                ]),
              ),
              SliverToBoxAdapter(child: SizedBox(height: pad.bottom + 150)),
            ],
          );
        },
      ),
    );
  }
}

/// A Settings page that redraws with the settings.
class _Live extends StatelessWidget {
  final String title;
  final List<Widget> Function(Settings s) build_;
  final Listenable? also;

  const _Live({required this.title, required this.build_, this.also});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: also == null ? Settings.instance : Listenable.merge([Settings.instance, also!]),
      builder: (context, _) => SettingsScaffold(title: title, children: build_(Settings.instance)),
    );
  }
}

class _AccountSettings extends StatelessWidget {
  const _AccountSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('account'),
      also: Account.instance,
      build_: (s) {
        final a = Account.instance;
        return [
          if (a.signedIn) ...[
            SettingsGroup(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  a.photo != null ? Artwork(url: a.photo, size: 52, round: true) : Icon(Icons.account_circle_rounded, size: 52, color: Brand.accentText),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.name ?? tr('signed_in'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Brand.text)),
                      Text(tr('signed_in'), style: TextStyle(color: Brand.textDim)),
                    ]),
                  ),
                ]),
              ),
            ]),
            SettingsGroup(children: [
              SettingsSwitch(label: tr('report_history'), detail: tr('report_history_desc'), value: s.history, onChanged: (v) => s.update((s) => s.history = v)),
            ]),
            SettingsGroup(children: [SettingsRow(label: tr('sign_out'), labelColor: const Color(0xFFFF6B6B), onTap: a.signOut)]),
          ] else
            SettingsGroup(footer: tr('sign_in_desc'), children: [
              SettingsRow(label: tr('sign_in'), labelColor: Brand.accentText, onTap: () => openLogin(context)),
              SettingsRow(label: tr('sign_in_cookie'), labelColor: Brand.accentText, onTap: () => openCookieSignIn(context)),
            ]),
        ];
      },
    );
  }
}

class _PlaybackSettings extends StatelessWidget {
  const _PlaybackSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('playback'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSwitch(label: tr('autoplay'), detail: tr('autoplay_desc'), value: s.autoplay, onChanged: (v) => s.update((s) => s.autoplay = v)),
          SettingsSwitch(label: tr('keep_screen_on'), value: s.keepScreenOn, onChanged: (v) => s.update((s) => s.keepScreenOn = v)),
        ]),
        SettingsGroup(title: tr('speed'), children: [
          SettingsSlider(
            label: tr('speed'),
            value: s.speed,
            min: 0.5,
            max: 2.0,
            divisions: 30,
            show: '${s.speed.toStringAsFixed(2)}×',
            onChanged: (v) => s.update((s) => s.speed = (v * 20).round() / 20),
          ),
          SettingsSlider(
            label: tr('transpose'),
            value: s.semitones.toDouble(),
            min: -6,
            max: 6,
            divisions: 12,
            show: s.semitones > 0 ? '+${s.semitones}' : '${s.semitones}',
            onChanged: (v) => s.update((s) => s.semitones = v.round()),
          ),
          SettingsSwitch(label: tr('vinyl'), detail: tr('vinyl_desc'), value: s.vinyl, onChanged: (v) => s.update((s) => s.vinyl = v)),
        ]),
        SettingsGroup(children: [
          SettingsSlider(
            label: tr('crossfade'),
            detail: tr('crossfade_desc'),
            value: s.crossfade.toDouble(),
            min: 0,
            max: 12,
            divisions: 12,
            show: s.crossfade == 0 ? tr('sleep_off') : '${s.crossfade} s',
            onChanged: (v) => s.update((s) => s.crossfade = v.round()),
          ),
          if (Platform.isAndroid)
            SettingsSwitch(label: tr('skip_silence'), detail: tr('skip_silence_desc'), value: s.skipSilence, onChanged: (v) => s.update((s) => s.skipSilence = v)),
        ]),
      ],
    );
  }
}

class _SoundSettings extends StatelessWidget {
  const _SoundSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('sound'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsRow(icon: Icons.tune_rounded, color: const Color(0xFFF5A623), label: tr('equalizer'), value: s.eqOn ? tr('on') : tr('sleep_off'), onTap: () => pushSettings(context, const EqualizerPage())),
        ]),
        if (Platform.isIOS)
          SettingsGroup(children: [
            SettingsSwitch(
              label: tr('ios_player'),
              detail: tr('ios_player_desc'),
              value: s.iosNativePlayer,
              onChanged: (v) {
                s.update((s) => s.iosNativePlayer = v);
                toast(context, tr('restart_needed'), icon: Icons.restart_alt_rounded);
              },
            ),
          ]),
        if (Platform.isAndroid || PlayerController.instance.native != null)
          SettingsGroup(children: [
            SettingsSwitch(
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
      ],
    );
  }
}

class _LyricsSettings extends StatelessWidget {
  const _LyricsSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('lyrics'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSwitch(
            label: tr('translate_lyrics'),
            value: s.translateLyrics,
            onChanged: (v) {
              s.update((s) => s.translateLyrics = v);
              PlayerController.instance.refreshLyricExtras();
            },
          ),
          if (s.translateLyrics)
            SettingsRow(
              label: tr('translate_to'),
              value: lyricLanguages[s.translateTo] ?? s.translateTo,
              onTap: () => pushSettings(
                context,
                SettingsChoicePage<String>(
                  title: tr('translate_to'),
                  options: lyricLanguages,
                  listenable: Settings.instance,
                  current: () => Settings.instance.translateTo,
                  onChanged: (v) {
                    Settings.instance.update((s) => s.translateTo = v);
                    PlayerController.instance.refreshLyricExtras();
                  },
                ),
              ),
            ),
          SettingsSwitch(
            label: tr('romanize_lyrics'),
            detail: tr('romanize_desc'),
            value: s.romanizeLyrics,
            onChanged: (v) {
              s.update((s) => s.romanizeLyrics = v);
              PlayerController.instance.refreshLyricExtras();
            },
          ),
        ]),
        SettingsGroup(title: tr('sources'), children: [
          SettingsSwitch(label: tr('netease_lyrics'), detail: tr('netease_desc'), value: s.neteaseLyrics, onChanged: (v) => s.update((s) => s.neteaseLyrics = v)),
        ], footer: tr('lyric_timing_desc')),
      ],
    );
  }
}

class _VideoSettings extends StatelessWidget {
  const _VideoSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('music_videos'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSegments<bool>(
            label: tr('now_playing_shows'),
            options: {false: tr('song'), true: tr('video')},
            value: s.videoMode,
            onChanged: (v) => s.update((s) => s.videoMode = v),
          ),
          SettingsRow(
            label: tr('video_quality'),
            value: qualityLabel(s.videoQuality),
            onTap: () => pushSettings(
              context,
              SettingsChoicePage<String>(
                title: tr('video_quality'),
                options: {for (final q in videoQualities) q: qualityLabel(q)},
                listenable: Settings.instance,
                current: () => Settings.instance.videoQuality,
                onChanged: (v) => Settings.instance.update((s) => s.videoQuality = v),
                footer: tr('quality_auto_desc'),
              ),
            ),
          ),
        ]),
        SettingsGroup(footer: tr('animated_covers_desc'), children: [
          SettingsSwitch(label: tr('animated_covers'), value: s.animatedCovers, onChanged: (v) => s.update((s) => s.animatedCovers = v)),
        ]),
        SettingsGroup(children: [
          SettingsSwitch(label: tr('sponsorblock'), detail: tr('sponsorblock_desc'), value: s.sponsorBlock, onChanged: (v) => s.update((s) => s.sponsorBlock = v)),
        ]),
      ],
    );
  }
}

class _ContentSettings extends StatelessWidget {
  const _ContentSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('content'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSwitch(label: tr('hide_explicit'), detail: tr('hide_explicit_desc'), value: s.hideExplicit, onChanged: (v) => s.update((s) => s.hideExplicit = v)),
          SettingsSwitch(label: tr('show_podcasts'), value: s.showPodcasts, onChanged: (v) => s.update((s) => s.showPodcasts = v)),
        ]),
        SettingsGroup(title: tr('comments'), children: [
          SettingsSwitch(label: tr('show_comments'), value: s.showComments, onChanged: (v) => s.update((s) => s.showComments = v)),
          if (s.showComments)
            SettingsSwitch(label: tr('write_comments'), detail: tr('write_comments_desc'), value: s.writeComments, onChanged: (v) => s.update((s) => s.writeComments = v)),
        ]),
      ],
    );
  }
}

class _AppearanceSettings extends StatelessWidget {
  const _AppearanceSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('appearance'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSegments<String>(
            label: tr('mode'),
            options: {'dark': tr('dark'), 'light': tr('light'), 'system': tr('system')},
            value: s.appearance,
            onChanged: (v) => s.update((s) => s.appearance = v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Align(alignment: Alignment.centerLeft, child: Text(tr('accent'), style: TextStyle(fontSize: 16, color: Brand.text))),
          ),
          const Padding(padding: EdgeInsets.only(bottom: 8), child: AccentPicker()),
        ]),
        SettingsGroup(title: tr('text'), children: [
          SettingsRow(
            label: tr('font'),
            value: fontChoices[s.font] == null ? s.font : (fontChoices[s.font]!.startsWith('font_') ? tr(fontChoices[s.font]!) : fontChoices[s.font]!),
            onTap: () => pushSettings(context, const FontPickerPage()),
          ),
          SettingsSlider(
            label: tr('text_size'),
            value: s.textScale,
            min: 0.8,
            max: 1.4,
            divisions: 12,
            show: '${(s.textScale * 100).round()}%',
            onChanged: (v) => s.update((s) => s.textScale = (v * 20).round() / 20),
          ),
        ]),
        SettingsGroup(title: tr('glass'), children: [
          SettingsSlider(
            label: tr('transparency'),
            detail: tr('transparency_desc'),
            value: s.transparency,
            min: 0,
            max: 1,
            divisions: 20,
            show: '${(s.transparency * 100).round()}%',
            onChanged: (v) => s.update((s) => s.transparency = v),
          ),
        ]),
      ],
    );
  }
}

class _BackgroundSettings extends StatelessWidget {
  const _BackgroundSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('background'),
      build_: (s) => [
        SettingsGroup(footer: tr('bg_desc'), children: [
          SettingsSlider(
            label: tr('bg_speed'),
            value: s.bgSpeed,
            min: 0,
            max: 3,
            divisions: 12,
            show: s.bgSpeed == 0 ? tr('bg_still') : '${s.bgSpeed.toStringAsFixed(2)}×',
            onChanged: (v) => s.update((s) => s.bgSpeed = (v * 4).round() / 4),
          ),
          SettingsSlider(
            label: tr('bg_brightness'),
            value: s.bgBrightness,
            min: 0.4,
            max: 1.8,
            divisions: 14,
            show: '${(s.bgBrightness * 100).round()}%',
            onChanged: (v) => s.update((s) => s.bgBrightness = (v * 10).round() / 10),
          ),
        ]),
      ],
    );
  }
}

class _ConnectionSettings extends StatelessWidget {
  const _ConnectionSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('connections'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsSwitch(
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
            SettingsRow(
              label: tr('forget_token'),
              labelColor: const Color(0xFFFF6B6B),
              onTap: () => s.update((s) {
                s.listenBrainz = false;
                s.listenBrainzToken = '';
                s.listenBrainzUser = '';
              }),
            ),
        ]),
        SettingsGroup(children: [
          SettingsRow(icon: Icons.swap_horiz_rounded, color: const Color(0xFF1DB954), label: tr('from_spotify'), onTap: () => pushSettings(context, const SpotifyImportPage())),
        ]),
      ],
    );
  }
}

class _DownloadSettings extends StatelessWidget {
  const _DownloadSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('downloads'),
      also: Downloads.instance,
      build_: (s) {
        final mb = Downloads.instance.totalBytes / (1024 * 1024);
        return [
          SettingsGroup(children: [
            SettingsRow(label: tr('storage_used'), value: '${Downloads.instance.done.length} ${tr('songs_count')} · ${mb.toStringAsFixed(0)} MB'),
            if (Downloads.instance.entries.isNotEmpty)
              SettingsRow(
                label: tr('remove_all_downloads'),
                labelColor: const Color(0xFFFF6B6B),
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
          ]),
        ];
      },
    );
  }
}

class _AboutSettings extends StatelessWidget {
  const _AboutSettings();

  @override
  Widget build(BuildContext context) {
    return _Live(
      title: tr('about'),
      build_: (s) => [
        SettingsGroup(children: [
          SettingsRow(label: tr('version'), value: appVersion),
          SettingsSwitch(label: tr('check_updates'), value: s.checkUpdates, onChanged: (v) => s.update((s) => s.checkUpdates = v)),
          SettingsRow(
            label: tr('check_now'),
            labelColor: Brand.accentText,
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
        ]),
        SettingsGroup(footer: tr('about_desc'), children: [
          SettingsRow(
            label: tr('source_code'),
            value: 'GitHub',
            onTap: () => launchUrl(Uri.parse('https://github.com/hoailam-331/ytunes-mobile'), mode: LaunchMode.externalApplication),
          ),
        ]),
      ],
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
