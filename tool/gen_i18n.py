"""Writes assets/i18n/<language>.json: the app's words in each of the desktop Ytunes'
21 languages, taken from its translations (locales/<lang>/*.ftl) where the desktop
app says the same thing. Words it doesn't have are translated on the phone."""
import glob, json, os, re, sys

src, out = sys.argv[1], sys.argv[2]
MAP = {
    'home': 'settings-home', 'library': 'nav-library', 'search': 'settings-search', 'songs': 'nav-songs',
    'albums': 'nav-albums', 'artists': 'nav-artists', 'playlists': 'nav-playlists', 'play': 'ui-play',
    'shuffle': 'ui-shuffle', 'play_next': 'player-play-next', 'added_last': 'status-added-queue',
    'go_album': 'player-go-to-album', 'go_artist': 'player-go-to-artist', 'recent': 'ui-recently-played',
    'recently_added': 'ui-recently-played', 'clear': 'settings-clear', 'no_results': 'nav-no-results',
    'top_songs': 'nav-top-songs', 'lyrics': 'settings-lyrics', 'up_next': 'status-playing-next',
    'autoplay': 'settings-autoplay', 'cant_load': 'nav-load-failed', 'try_again': 'ui-try-again',
    'settings': 'settings-title', 'account': 'settings-account', 'sign_in': 'settings-sign-in-with-google',
    'sign_out': 'settings-sign-out', 'signed_in': 'status-signed-in', 'playback': 'settings-playback',
    'content': 'settings-content', 'about': 'settings-about', 'hide_explicit': 'settings-hide-explicit-songs',
    'speed': 'settings-speed', 'transpose': 'settings-transpose', 'sleep_timer': 'player-sleep-timer',
    'sleep_off': 'player-sleep-off', 'sleep_end': 'player-sleep-song-end', 'new_playlist': 'ui-new-playlist',
    'playlist_name': 'dialog-playlist-name', 'create': 'ui-create', 'save': 'settings-save',
    'delete_playlist': 'dialog-delete-playlist', 'delete': 'ui-delete', 'remove_from_playlist': 'ui-remove-playlist',
    'removed_library': 'status-library-removed', 'subscribe': 'ui-subscribe', 'subscribed': 'ui-subscribed',
    'liked_songs': 'nav-liked-songs', 'history': 'nav-history', 'uploads': 'nav-uploads', 'moods': 'nav-mood-genres',
    'appearance': 'settings-appearance', 'download': 'settings-download', 'downloads': 'ui-downloaded',
    'downloaded': 'ui-downloaded', 'cancel_download': 'ui-cancel-download', 'smart_shuffle': 'settings-smart-shuffle',
    'translate_to': 'settings-translate-into', 'lyrics_timing': 'player-timing', 'cancel': 'ui-cancel',
    'listen_again': 'nav-listen-again', 'theme': 'settings-theme', 'language': 'settings-language',
    'equalizer': 'settings-equalizer', 'dark': 'settings-appearance-dark', 'light': 'settings-appearance-light',
    'system': 'settings-appearance-system',
}

def load(lang):
    d = {}
    for f in glob.glob(os.path.join(src, lang, '*.ftl')):
        for m in re.finditer(r'^([a-z0-9-]+) = (.+)$', open(f, encoding='utf-8').read(), re.M):
            v = m.group(2).strip()
            if '{' not in v:
                d[m.group(1)] = v
    return d

os.makedirs(out, exist_ok=True)
names = {}
for lang in sorted(os.listdir(src)):
    d = load(lang)
    names[lang] = d.get('language-name', lang)
    if lang in ('en-US', 'vi-VN'):
        continue
    words = {k: d[v] for k, v in MAP.items() if v in d}
    json.dump(words, open(os.path.join(out, f'{lang}.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0, sort_keys=True)
    print(lang, len(words))
json.dump(names, open(os.path.join(out, 'names.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0, sort_keys=True)
