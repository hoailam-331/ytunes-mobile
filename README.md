<div align="center">
  <img src="assets/logo.png" alt="Ytunes app icon" width="96">
  <h1>Ytunes Mobile</h1>
  <p><strong>Ytunes for Android and iOS: YouTube Music with the Ytunes look.</strong></p>
  <p>The phone companion to <a href="https://github.com/hoailam-331/ytunes">Ytunes for Windows, macOS and Linux</a>. Built with Flutter.</p>
</div>

> [!NOTE]
> This is an early version (0.1). It's signed out: browsing, search and playback work without a Google account. Signing in, your library and downloads come later.

## Features

- **Home:** YouTube Music's shelves of mixes, charts, albums and playlists.
- **Search:** songs, albums, artists and playlists.
- **Albums, playlists and artists:** open any of them and play all or shuffle.
- **Playback in the background,** with controls on the lock screen and in the notification.
- **Queue:** play next, add to queue, reorder by removing, and songs like the last one when it runs out.
- **Synced lyrics** from LRCLib that follow the song; tap a line to jump to it.
- **The Ytunes look:** violet and teal, frosted glass tab bar and mini player, and the glass opening with the Ytunes logo.

## Install

Downloads are on the [releases page](https://github.com/hoailam-331/ytunes-mobile/releases), and every build on main is also under [Actions](https://github.com/hoailam-331/ytunes-mobile/actions) › the run › **Artifacts**.

**Android:** download `ytunes-<version>-android.apk`, open it and allow installing from this source when Android asks.

**iOS:** download `ytunes-<version>-ios-unsigned.ipa` and sign it with ESign, Feather, Scarlet or a similar app using your certificate, then install it. The IPA isn't signed by Apple, so it can't come from the App Store. If your certificate is revoked, sign the IPA again with a new one.

## Building

Pushing to `main` runs `.github/workflows/build.yml`, which makes the Android and iOS projects with `flutter create`, adds background playback and the app's name with `tool/patch_platforms.py`, makes the icons and builds the APK and the unsigned IPA. A tag like `v0.1.0` also attaches both to its release.

To build on your own machine, install [Flutter](https://docs.flutter.dev/get-started/install), then:

```sh
flutter create --org io.github.hoailam331 --project-name ytunes --platforms android,ios .
python3 tool/patch_platforms.py
flutter pub get
dart run flutter_launcher_icons
flutter build apk --release                  # Android
flutter build ios --release --no-codesign    # iOS (on a Mac)
```

## Notes

- Ytunes is an unofficial client, not affiliated with or endorsed by YouTube or Google. Changes on YouTube's side can stop playback until the app is updated.
- Music is fetched the way the desktop Ytunes does it: YouTube Music's own web API for browsing and search, and the visionOS player's AAC audio for playback.

## License

[GPL-3.0](LICENSE), like Ytunes for desktop and ytm-rs, which it's built on.
