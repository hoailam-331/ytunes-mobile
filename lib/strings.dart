// The app's words in 21 languages, the desktop Ytunes' own: English and Vietnamese
// here, the others from assets/i18n (generated from the desktop app's translations by
// tool/gen_i18n.py), with any word it doesn't have translated on the phone once and kept.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// The languages, by the desktop app's folder names.
const appLanguages = ['en-US', 'vi-VN', 'ar', 'de-DE', 'es-ES', 'fr-FR', 'hi-IN', 'id-ID', 'it-IT', 'ja-JP', 'ko-KR', 'nl-NL', 'pl-PL', 'pt-BR', 'pt-PT', 'ru-RU', 'th-TH', 'tr-TR', 'uk-UA', 'zh-CN', 'zh-TW'];

const languageNames = {
  'en-US': 'English',
  'vi-VN': 'Tiếng Việt',
  'ar': 'العربية',
  'de-DE': 'Deutsch',
  'es-ES': 'Español',
  'fr-FR': 'Français',
  'hi-IN': 'हिन्दी',
  'id-ID': 'Bahasa Indonesia',
  'it-IT': 'Italiano',
  'ja-JP': '日本語',
  'ko-KR': '한국어',
  'nl-NL': 'Nederlands',
  'pl-PL': 'Polski',
  'pt-BR': 'Português (Brasil)',
  'pt-PT': 'Português (Portugal)',
  'ru-RU': 'Русский',
  'th-TH': 'ไทย',
  'tr-TR': 'Türkçe',
  'uk-UA': 'Українська',
  'zh-CN': '简体中文',
  'zh-TW': '繁體中文',
};

/// The language in use, and its words.
class Lang extends ChangeNotifier {
  Lang._();
  static final Lang instance = Lang._();

  String code = 'en-US';
  Map<String, String> _words = const {};

  bool get vi => code == 'vi-VN';
  bool get rtl => code == 'ar';

  /// The language for [pick] ('' follows the phone's [locale]).
  static String resolve(String pick, Locale locale) {
    if (pick.isNotEmpty && appLanguages.contains(pick)) return pick;
    final full = '${locale.languageCode}-${locale.countryCode ?? ''}';
    if (appLanguages.contains(full)) return full;
    if (locale.languageCode == 'zh') return (locale.scriptCode == 'Hant' || locale.countryCode == 'TW' || locale.countryCode == 'HK') ? 'zh-TW' : 'zh-CN';
    if (locale.languageCode == 'pt') return locale.countryCode == 'BR' ? 'pt-BR' : 'pt-PT';
    for (final l in appLanguages) {
      if (l.split('-').first == locale.languageCode) return l;
    }
    return 'en-US';
  }

  /// The code Google Translate and YouTube know it by.
  String get short => switch (code) { 'zh-CN' || 'zh-TW' || 'pt-BR' || 'pt-PT' => code, _ => code.split('-').first };

  Future<void> use(String c) async {
    code = c;
    _words = const {};
    if (c != 'en-US' && c != 'vi-VN') {
      final words = <String, String>{};
      try {
        final j = jsonDecode(await rootBundle.loadString('assets/i18n/$c.json')) as Map;
        j.forEach((k, v) => words['$k'] = '$v');
      } catch (_) {}
      File? cache;
      try {
        cache = File('${(await getApplicationSupportDirectory()).path}/words-$c.json');
        if (await cache.exists()) {
          final j = jsonDecode(await cache.readAsString()) as Map;
          j.forEach((k, v) => words.putIfAbsent('$k', () => '$v'));
        }
      } catch (_) {}
      _words = words;
      notifyListeners();
      _translateMissing(c, cache);
    }
    notifyListeners();
  }

  /// Words the desktop app doesn't have: translated from English once, then kept.
  Future<void> _translateMissing(String c, File? cache) async {
    final missing = _strings.keys.where((k) => !_words.containsKey(k)).toList();
    if (missing.isEmpty) return;
    final got = <String, String>{};
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      for (var i = 0; i < missing.length; i += 40) {
        final keys = missing.sublist(i, i + 40 > missing.length ? missing.length : i + 40);
        final text = keys.map((k) => _strings[k]![0].replaceAll('\n', ' ')).join('\n');
        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {'client': 'gtx', 'sl': 'en', 'tl': short, 'dt': 't'});
        final req = await http.postUrl(uri);
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/x-www-form-urlencoded;charset=utf-8');
        req.add(utf8.encode('q=${Uri.encodeQueryComponent(text)}'));
        final resp = await req.close().timeout(const Duration(seconds: 15));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode != 200) break;
        final v = jsonDecode(body);
        final b = StringBuffer();
        for (final part in (v is List && v.isNotEmpty && v[0] is List) ? v[0] as List : const []) {
          if (part is List && part.isNotEmpty && part[0] is String) b.write(part[0]);
        }
        final lines = b.toString().split('\n');
        if (lines.length != keys.length) continue;
        for (var k = 0; k < keys.length; k++) {
          if (lines[k].trim().isNotEmpty) got[keys[k]] = lines[k].trim();
        }
      }
    } catch (_) {
    } finally {
      http.close();
    }
    if (got.isEmpty || code != c) return;
    _words = {..._words, ...got};
    try {
      final old = cache != null && await cache.exists() ? jsonDecode(await cache.readAsString()) as Map : const {};
      await cache?.writeAsString(jsonEncode({...old, ...got}));
    } catch (_) {}
    notifyListeners();
  }
}

void setLanguage(Locale l) => Lang.instance.code = Lang.resolve('', l);

String tr(String key) {
  final e = _strings[key];
  if (e == null) return key;
  final lang = Lang.instance;
  if (lang.code == 'vi-VN') return e[1];
  if (lang.code == 'en-US') return e[0];
  return lang._words[key] ?? e[0];
}

const _strings = <String, List<String>>{
  // key: [English, Vietnamese]
  'home': ['Home', 'Trang chủ'],
  'browse': ['New', 'Mới'],
  'library': ['Library', 'Thư viện'],
  'search': ['Search', 'Tìm kiếm'],
  'search_hint': ['Artists, Songs, Albums', 'Nghệ sĩ, bài hát, album'],
  'songs': ['Songs', 'Bài hát'],
  'albums': ['Albums', 'Album'],
  'artists': ['Artists', 'Nghệ sĩ'],
  'playlists': ['Playlists', 'Danh sách phát'],
  'play': ['Play', 'Phát'],
  'shuffle': ['Shuffle', 'Trộn bài'],
  'play_next': ['Play Next', 'Phát tiếp theo'],
  'play_last': ['Play Last', 'Phát sau cùng'],
  'added_next': ['Plays next', 'Sẽ phát tiếp theo'],
  'added_last': ['Added to queue', 'Đã thêm vào hàng đợi'],
  'favorite': ['Favorite', 'Yêu thích'],
  'unfavorite': ['Undo Favorite', 'Bỏ yêu thích'],
  'go_album': ['Go to Album', 'Đi tới album'],
  'go_artist': ['Go to Artist', 'Đi tới nghệ sĩ'],
  'start_station': ['Create Station', 'Tạo trạm phát'],
  'favorites': ['Favorite Songs', 'Bài hát yêu thích'],
  'recent': ['Recently Played', 'Đã phát gần đây'],
  'recent_searches': ['Recently Searched', 'Tìm kiếm gần đây'],
  'clear': ['Clear', 'Xoá'],
  'empty_library': ['Songs you favorite or play show up here.', 'Bài hát bạn yêu thích hoặc đã nghe sẽ hiện ở đây.'],
  'no_results': ['No Results', 'Không có kết quả'],
  'top_songs': ['Top Songs', 'Bài hát hàng đầu'],
  'lyrics': ['Lyrics', 'Lời bài hát'],
  'no_lyrics': ['Lyrics aren\'t available for this song.', 'Bài hát này chưa có lời.'],
  'up_next': ['Playing Next', 'Phát tiếp theo'],
  'autoplay': ['Autoplay', 'Tự động phát'],
  'autoplay_desc': ['Similar music plays when the queue ends.', 'Phát nhạc tương tự khi hết hàng đợi.'],
  'cant_play': ['Couldn\'t play this song', 'Không phát được bài này'],
  'cant_load': ['Couldn\'t load this page', 'Không tải được trang này'],
  'try_again': ['Try Again', 'Thử lại'],
  'not_playing': ['Not Playing', 'Không phát'],
  'songs_count': ['songs', 'bài hát'],
  'history_cleared': ['Cleared', 'Đã xoá'],
  'minutes': ['minutes', 'phút'],
  'settings': ['Settings', 'Cài đặt'],
  'account': ['Account', 'Tài khoản'],
  'sign_in': ['Sign in with Google', 'Đăng nhập bằng Google'],
  'sign_in_desc': ['Unlocks your feed, library, likes and history. Browsing and search work without it.', 'Mở khoá trang chủ cá nhân, thư viện, lượt thích và lịch sử. Duyệt và tìm kiếm vẫn dùng được khi chưa đăng nhập.'],
  'sign_in_cookie': ['Sign in with a cookie', 'Đăng nhập bằng cookie'],
  'sign_in_cookie_desc': ['Paste the Cookie header of a music.youtube.com request from a signed-in browser.', 'Dán header Cookie của một request music.youtube.com từ trình duyệt đã đăng nhập.'],
  'sign_out': ['Sign Out', 'Đăng xuất'],
  'signed_in': ['Signed in', 'Đã đăng nhập'],
  'sign_in_failed': ['That isn\'t a signed-in YouTube session.', 'Đây không phải phiên YouTube đã đăng nhập.'],
  'sign_in_first': ['Sign in to do this.', 'Đăng nhập để dùng tính năng này.'],
  'playback': ['Playback', 'Phát nhạc'],
  'content': ['Content', 'Nội dung'],
  'about': ['About', 'Giới thiệu'],
  'hide_explicit': ['Hide explicit songs', 'Ẩn bài hát explicit'],
  'hide_explicit_desc': ['Leaves them out of lists, search, the queue and autoplay.', 'Bỏ chúng khỏi danh sách, tìm kiếm, hàng đợi và tự động phát.'],
  'speed': ['Speed', 'Tốc độ'],
  'transpose': ['Transpose', 'Đổi tông'],
  'vinyl': ['Pitch follows speed', 'Tông theo tốc độ'],
  'vinyl_desc': ['Like a record, instead of keeping the pitch.', 'Như đĩa than, thay vì giữ nguyên tông.'],
  'skip_silence': ['Skip silence', 'Bỏ qua khoảng lặng'],
  'skip_silence_desc': ['Android only.', 'Chỉ trên Android.'],
  'keep_screen_on': ['Keep screen on while playing', 'Giữ màn hình sáng khi phát'],
  'report_history': ['Add to YouTube history', 'Thêm vào lịch sử YouTube'],
  'report_history_desc': ['Songs played here show in your YouTube Music history.', 'Bài nghe ở đây hiện trong lịch sử YouTube Music.'],
  'sleep_timer': ['Sleep Timer', 'Hẹn giờ tắt'],
  'sleep_off': ['Off', 'Tắt'],
  'sleep_end': ['End of Song', 'Hết bài này'],
  'sleep_in': ['Stops in', 'Dừng sau'],
  'like': ['Love', 'Thích'],
  'unlike': ['Remove Love', 'Bỏ thích'],
  'dislike': ['Suggest Less', 'Đề xuất ít hơn'],
  'add_to_playlist': ['Add to a Playlist…', 'Thêm vào playlist…'],
  'added_to': ['Added to', 'Đã thêm vào'],
  'new_playlist': ['New Playlist…', 'Playlist mới…'],
  'playlist_name': ['Playlist name', 'Tên playlist'],
  'create': ['Create', 'Tạo'],
  'save': ['Save', 'Lưu'],
  'rename': ['Rename', 'Đổi tên'],
  'delete_playlist': ['Delete Playlist', 'Xoá playlist'],
  'delete_confirm': ['Delete this playlist from YouTube Music?', 'Xoá playlist này khỏi YouTube Music?'],
  'delete': ['Delete', 'Xoá'],
  'remove_from_playlist': ['Remove from Playlist', 'Xoá khỏi playlist'],
  'removed': ['Removed', 'Đã xoá'],
  'add_library': ['Add to Library', 'Thêm vào thư viện'],
  'in_library': ['In Library', 'Trong thư viện'],
  'added_library': ['Added to Library', 'Đã thêm vào thư viện'],
  'removed_library': ['Removed from Library', 'Đã xoá khỏi thư viện'],
  'subscribe': ['Subscribe', 'Theo dõi'],
  'subscribed': ['Subscribed', 'Đang theo dõi'],
  'liked_songs': ['Liked Songs', 'Bài hát đã thích'],
  'history': ['History', 'Lịch sử'],
  'uploads': ['Uploads', 'Nhạc tải lên'],
  'on_this_phone': ['On This Phone', 'Trên điện thoại này'],
  'moods': ['Moods & Genres', 'Tâm trạng & thể loại'],
  'failed': ['Something went wrong', 'Có lỗi xảy ra'],
  'version': ['Version', 'Phiên bản'],
  'source_code': ['Source code', 'Mã nguồn'],
  'about_desc': ['Ytunes for iPhone and Android, after the desktop Ytunes (a fork of ytm-rs). GPL-3.0. Not affiliated with YouTube or Google.', 'Ytunes cho iPhone và Android, theo bản Ytunes máy tính (fork của ytm-rs). GPL-3.0. Không liên kết với YouTube hay Google.'],
  'explicit': ['Explicit', 'Explicit'],
  'appearance': ['Appearance', 'Giao diện'],
  'download': ['Download', 'Tải về'],
  'downloads': ['Downloaded', 'Đã tải về'],
  'downloaded': ['Downloaded', 'Đã tải'],
  'downloading': ['Downloading', 'Đang tải'],
  'remove_download': ['Remove Download', 'Xoá bản tải về'],
  'cancel_download': ['Cancel Download', 'Huỷ tải'],
  'download_failed': ['Download failed', 'Tải thất bại'],
  'no_downloads': ['Songs you download play without the internet.', 'Bài hát đã tải về nghe được khi không có mạng.'],
  'kept_offline': ['This playlist stays offline, new songs too', 'Playlist này được giữ offline, kể cả bài mới thêm'],
  'not_kept_offline': ['No longer kept offline', 'Đã thôi giữ offline'],
  'kept_playlists': ['Playlists Kept Offline', 'Playlist giữ offline'],
  'storage_used': ['Storage used', 'Dung lượng đã dùng'],
  'remove_all_downloads': ['Remove All Downloads', 'Xoá tất cả bản tải về'],
  'crossfade': ['Fade between songs', 'Chuyển bài mượt (fade)'],
  'crossfade_desc': ['Fades each song in and out over these seconds.', 'Nhỏ dần cuối bài và to dần đầu bài trong số giây này.'],
  'sponsorblock': ['SponsorBlock', 'SponsorBlock'],
  'sponsorblock_desc': ['Skips the parts of music videos that aren\'t music.', 'Tự bỏ qua đoạn không phải nhạc trong video ca nhạc.'],
  'loop_set_a': ['Repeat A-B: Set A Here', 'Lặp A-B: đặt điểm A'],
  'loop_set_b': ['Repeat A-B: Set B Here', 'Lặp A-B: đặt điểm B'],
  'loop_off': ['Turn Off Repeat A-B', 'Tắt lặp A-B'],
  'smart_shuffle': ['Smart Shuffle', 'Trộn thông minh'],
  'transparency': ['Glass transparency', 'Độ trong suốt của kính'],
  'transparency_desc': ['Tab bar, mini player and buttons: from frosted to clear.', 'Thanh tab, trình phát nhỏ và các nút: từ mờ đục đến trong suốt.'],
  'written_by': ['Written by', 'Sáng tác'],
  'lyrics_from': ['Lyrics from', 'Lời từ'],
  'lyrics_source': ['Source', 'Nguồn'],
  'translate_lyrics': ['Translate lyrics', 'Dịch lời bài hát'],
  'translate_to': ['Translate into', 'Dịch sang'],
  'romanize_lyrics': ['Romanize', 'Phiên âm'],
  'romanize_desc': ['Lines in other scripts in Latin letters too.', 'Hiện thêm cách đọc bằng chữ Latin cho lời viết bằng chữ khác.'],
  'lyrics_timing': ['Timing', 'Căn thời gian'],
  'lyrics_timing_desc': ['+ shows the lyrics earlier, − later. Kept for this song.', '+ cho lời hiện sớm hơn, − muộn hơn. Lưu riêng cho bài này.'],
  'netease_lyrics': ['Lyrics from NetEase', 'Lời từ NetEase'],
  'netease_desc': ['Word-by-word lyrics for many Asian songs.', 'Lời từng chữ cho nhiều bài hát châu Á.'],
  'cancel': ['Cancel', 'Huỷ'],
  'recently_added': ['Recently Played', 'Mới nghe gần đây'],
  'see_all': ['See All', 'Xem tất cả'],
  'listen_again': ['Listen Again', 'Nghe lại'],
  'theme': ['Theme', 'Chủ đề'],
  'themes_desc': ['The desktop Ytunes\' 34 themes: colours, Now Playing background, lyrics and font.', '34 chủ đề của Ytunes máy tính: màu sắc, nền màn hình đang phát, kiểu lời và phông chữ.'],
  'language': ['Language', 'Ngôn ngữ'],
  'language_phone': ['Same as the phone', 'Theo điện thoại'],
  'equalizer': ['Equalizer', 'Bộ chỉnh âm (EQ)'],
  'eq_on': ['Equalizer on', 'Bật bộ chỉnh âm'],
  'eq_android_only': ['iPhone doesn\'t let apps change the sound of what they play this way yet; the equalizer works on Android.', 'iPhone chưa cho app chỉnh âm theo cách này; bộ chỉnh âm hoạt động trên Android.'],
  'loudness': ['Loudness boost', 'Tăng âm lượng'],
  'presets': ['Presets', 'Mẫu có sẵn'],
  'eq_flat': ['Flat', 'Phẳng'],
  'eq_bass': ['Bass Boost', 'Tăng bass'],
  'eq_treble': ['Treble Boost', 'Tăng treble'],
  'eq_vocal': ['Vocal', 'Giọng hát'],
  'eq_rock': ['Rock', 'Rock'],
  'eq_pop': ['Pop', 'Pop'],
  'eq_electronic': ['Electronic', 'Điện tử'],
  'eq_acoustic': ['Acoustic', 'Acoustic'],
  'eq_night': ['Late Night', 'Nghe đêm'],
  'dark': ['Dark', 'Tối'],
  'light': ['Light', 'Sáng'],
  'system': ['System', 'Theo hệ thống'],
  'mode': ['Mode', 'Chế độ'],
  'accent': ['Accent colour', 'Màu nhấn'],
  'accent_theme': ['Theme\'s', 'Theo chủ đề'],
  'font': ['Font', 'Phông chữ'],
  'font_theme': ['Theme\'s', 'Theo chủ đề'],
  'font_system': ['Phone\'s', 'Của điện thoại'],
  'text_size': ['Text size', 'Cỡ chữ'],
  'by': ['by', 'bởi'],
  'in_use': ['In use', 'Đang dùng'],
  'bg_brightness': ['Background brightness', 'Độ sáng nền'],
  'play_on': ['Play On', 'Phát trên'],
  'related': ['Related', 'Liên quan'],
  'comments': ['Comments', 'Bình luận'],
  'comments_off': ['Comments are turned off for this song', 'Bài này đã tắt bình luận'],
  'comments_top': ['Top', 'Hàng đầu'],
  'comments_newest': ['Newest', 'Mới nhất'],
  'replies': ['replies', 'phản hồi'],
  'reply': ['Reply', 'Trả lời'],
  'reply_to': ['Reply to', 'Trả lời'],
  'add_comment': ['Add a comment…', 'Viết bình luận…'],
  'comment_posted': ['Comment posted', 'Đã đăng bình luận'],
  'comments_write_off': ['Turn on writing comments in Settings', 'Bật viết bình luận trong Cài đặt'],
  'show_comments': ['Show comments', 'Hiện bình luận'],
  'write_comments': ['Write and like comments', 'Viết và thích bình luận'],
  'write_comments_desc': ['They appear publicly under your Google account, as on YouTube.', 'Bình luận hiện công khai dưới tài khoản Google của bạn, như trên YouTube.'],
  'show_podcasts': ['Show podcasts', 'Hiện podcast'],
  'podcasts': ['Podcasts', 'Podcast'],
  'go_show': ['Go to Show', 'Đến chương trình'],
  'share': ['Share', 'Chia sẻ'],
  'undo': ['Undo', 'Hoàn tác'],
  'unliked': ['Removed from Liked', 'Đã bỏ thích'],
  'removed_queue': ['Removed from the queue', 'Đã xoá khỏi hàng đợi'],
  'playlist_deleted': ['Playlist deleted', 'Đã xoá playlist'],
  'edit_details': ['Edit Details', 'Sửa thông tin'],
  'description': ['Description', 'Mô tả'],
  'privacy': ['Who can see it', 'Ai được xem'],
  'public': ['Public', 'Công khai'],
  'unlisted': ['Unlisted', 'Không công khai'],
  'private': ['Private', 'Riêng tư'],
  'saved': ['Saved', 'Đã lưu'],
  'reorder': ['Reorder Songs', 'Sắp xếp bài'],
  'done': ['Done', 'Xong'],
  'change_cover': ['Change Cover', 'Đổi ảnh bìa'],
  'remove_cover': ['Remove Custom Cover', 'Bỏ ảnh bìa riêng'],
  'uploading': ['Uploading…', 'Đang tải lên…'],
  'collaborate': ['Collaborate', 'Cộng tác'],
  'collaborate_desc': ['Anyone with the invite link can add songs while new collaborators are allowed. Private playlists become unlisted.', 'Ai có link mời đều thêm được bài khi còn cho phép người mới. Playlist riêng tư sẽ chuyển sang không công khai.'],
  'allow_new_collaborators': ['Allow new collaborators', 'Cho phép người cộng tác mới'],
  'collaborators': ['Collaborators', 'Người cộng tác'],
  'link_copied': ['Link copied', 'Đã sao chép link'],
  'find_in_list': ['Find in list', 'Tìm trong danh sách'],
  'sort': ['Sort', 'Sắp xếp'],
  'sort_original': ['Original order', 'Thứ tự gốc'],
  'sort_title': ['Title', 'Tên bài'],
  'sort_artist': ['Artist', 'Nghệ sĩ'],
  'sort_length': ['Length', 'Thời lượng'],
  'open_copied_link': ['Open the YouTube link you copied?', 'Mở link YouTube vừa sao chép?'],
  'not_a_link': ['That isn\'t a YouTube link', 'Đây không phải link YouTube'],
  'whats_new': ['What\'s New', 'Có gì mới'],
  'spotify_account': ['Spotify account', 'Tài khoản Spotify'],
  'spotify_sign_in': ['Sign in to Spotify', 'Đăng nhập Spotify'],
  'spotify_sign_in_desc': ['For your library, Liked Songs and private playlists. No Premium needed.', 'Để lấy thư viện, bài đã thích và playlist riêng tư. Không cần Premium.'],
  'spotify_expired': ['The Spotify sign-in has expired; sign in again.', 'Đăng nhập Spotify đã hết hạn, hãy đăng nhập lại.'],
  'spotify_library': ['Your Spotify library', 'Thư viện Spotify của bạn'],
  'spotify_link': ['Or a public playlist link', 'Hoặc link playlist công khai'],
  'spotify_bad_link': ['Not a Spotify playlist link', 'Không phải link playlist Spotify'],
  'spotify_synced': ['Kept in sync', 'Đang đồng bộ'],
  'spotify_synced_desc': ['New songs on Spotify are added when Ytunes opens', 'Bài mới trên Spotify được thêm khi mở Ytunes'],
  'spotify_reading': ['Reading from Spotify', 'Đang đọc từ Spotify'],
  'spotify_sure': ['found', 'đã tìm thấy'],
  'spotify_doubtful': ['to check', 'cần kiểm tra'],
  'spotify_adding': ['Adding', 'Đang thêm'],
  'spotify_done': ['Done: on YouTube Music now', 'Xong: đã có trên YouTube Music'],
  'spotify_review': ['Check the Doubtful Ones', 'Kiểm tra bài chưa chắc'],
  'spotify_review_desc': ['These may not be the same song. Pick the right one, or leave it out.', 'Những bài này có thể không đúng. Chọn bài đúng, hoặc bỏ qua.'],
  'spotify_review_done': ['Looks Right', 'Đã kiểm tra xong'],
  'spotify_keep': ['Keep', 'Giữ'],
  'spotify_skip': ['Leave Out', 'Bỏ qua'],
  'spotify_keep_synced': ['Keep in sync', 'Đồng bộ định kỳ'],
  'spotify_keep_synced_desc': ['Add songs added on Spotify later, each time Ytunes opens.', 'Tự thêm bài mới bên Spotify mỗi khi mở Ytunes.'],
  'spotify_like_all': ['Add to Liked Songs', 'Thêm vào Bài hát đã thích'],
  'visualizer_desc_ios': ['Bars moving with the music under the cover.', 'Các thanh nhảy theo nhạc dưới ảnh bìa.'],
  'ios_player': ['Ytunes player', 'Trình phát Ytunes'],
  'ios_player_desc': ['Ytunes\' own iPhone player: equalizer, visualizer and songs overlapping as they change. Off: the classic player.', 'Trình phát riêng của Ytunes trên iPhone: bộ chỉnh âm, visualizer và chuyển bài chồng tiếng. Tắt: dùng trình phát cũ.'],
  'restart_needed': ['Close and reopen Ytunes to switch players', 'Đóng và mở lại Ytunes để đổi trình phát'],
  'eq_hls': ['This song streams in a format the equalizer can\'t reach; it applies from the next song.', 'Bài này phát theo định dạng bộ chỉnh âm không can thiệp được; sẽ áp dụng từ bài tiếp theo.'],
  'this_phone': ['This phone', 'Điện thoại này'],
  'casting_to': ['Playing on', 'Đang phát trên'],
  'cast_failed': ['Couldn\'t connect', 'Không kết nối được'],
  'cast_none': ['Looking for TVs and speakers with Chromecast on this Wi-Fi…', 'Đang tìm TV và loa có Chromecast trong mạng Wi-Fi này…'],
  'song': ['Song', 'Bài hát'],
  'video': ['Video', 'Video'],
  'recognize': ['Recognize Song', 'Nhận diện bài hát'],
  'listening': ['Listening…', 'Đang nghe…'],
  'identifying': ['Identifying…', 'Đang nhận diện…'],
  'no_match': ['Couldn\'t recognize this song', 'Không nhận ra bài này'],
  'recognize_hint': ['Hold the phone near the music.', 'Đưa điện thoại lại gần nguồn nhạc.'],
  'mic_denied': ['Ytunes needs the microphone for this. Allow it in Settings.', 'Ytunes cần micro cho tính năng này. Hãy cho phép trong Cài đặt của máy.'],
  'from_spotify': ['From Spotify', 'Chuyển từ Spotify'],
  'from_spotify_desc': ['Paste a link to a public Spotify playlist or album; its songs are found on YouTube Music.', 'Dán link playlist hoặc album Spotify công khai; các bài sẽ được tìm trên YouTube Music.'],
  'open': ['Open', 'Mở'],
  'matching': ['Finding on YouTube Music', 'Đang tìm trên YouTube Music'],
  'found_on_ytm': ['found on YouTube Music', 'bài tìm thấy trên YouTube Music'],
  'save_as_playlist': ['Save as a YouTube Music playlist', 'Lưu thành playlist YouTube Music'],
  'connections': ['Connections', 'Kết nối'],
  'listenbrainz_desc': ['Keep a record of what you play on ListenBrainz.', 'Ghi lại những gì bạn nghe lên ListenBrainz.'],
  'listenbrainz_token_desc': ['Your user token, from listenbrainz.org › Settings.', 'User token của bạn, ở listenbrainz.org › Settings.'],
  'token_invalid': ['That token isn\'t valid', 'Token không hợp lệ'],
  'forget_token': ['Forget ListenBrainz token', 'Xoá token ListenBrainz'],
  'visualizer': ['Visualizer', 'Visualizer'],
  'visualizer_desc': ['Bars moving with the music under the cover. Android asks for the microphone permission to read the sound.', 'Các thanh nhảy theo nhạc dưới ảnh bìa. Android cần quyền micro để đọc âm thanh.'],
  'check_updates': ['Check for new versions', 'Tự kiểm tra bản mới'],
  'check_now': ['Check Now', 'Kiểm tra ngay'],
  'up_to_date': ['You have the latest version', 'Bạn đang dùng bản mới nhất'],
  'update_available': ['New version', 'Có bản mới'],
  'update_desc': ['A new version of Ytunes is out.', 'Ytunes có phiên bản mới.'],
  'quality_auto': ['Auto', 'Tự động'],
  'quality_auto_desc': ['Auto plays 480p in Now Playing and up to 1080p full screen, to save battery and data.', 'Tự động: 480p trong màn hình Đang phát, tối đa 1080p khi xem toàn màn hình, để đỡ tốn pin và dữ liệu.'],
  'video_quality': ['Video Quality', 'Chất lượng video'],
  'no_video': ['This song has no music video', 'Bài này không có video ca nhạc'],
  'account_desc': ['YouTube Music account, history', 'Tài khoản YouTube Music, lịch sử nghe'],
  'group_listening': ['Listening', 'Nghe nhạc'],
  'group_look': ['Look', 'Giao diện'],
  'group_accounts': ['Accounts', 'Tài khoản'],
  'group_app': ['App', 'Ứng dụng'],
  'sound': ['Sound', 'Âm thanh'],
  'on': ['On', 'Bật'],
  'music_videos': ['Music Videos', 'Video ca nhạc'],
  'background': ['Background', 'Nền'],
  'sources': ['Sources', 'Nguồn lời'],
  'lyric_timing_desc': ['If a song\'s lyrics run early or late, fix it from the lyrics\' sliders button › Timing; it\'s kept for that song.', 'Nếu lời của một bài chạy sớm hay trễ, chỉnh ở nút thanh trượt trong màn hình lời › Căn thời gian; bài đó sẽ được nhớ.'],
  'now_playing_shows': ['Now Playing shows', 'Màn hình Đang phát hiện'],
  'animated_covers': ['Animated covers', 'Ảnh bìa động'],
  'animated_covers_desc': ['Apple Music\'s animated album covers, where the album has one (albums and EPs; not singles). Also on the lock screen with the Ytunes player on iOS 26.', 'Ảnh bìa động của Apple Music cho album có sẵn (album và EP, không có ở đĩa đơn). Hiện cả ở màn hình khoá khi dùng trình phát Ytunes trên iOS 26.'],
  'text': ['Text', 'Chữ'],
  'glass': ['Glass', 'Kính'],
  'bg_desc': ['The song\'s colours behind every page and Now Playing.', 'Màu của bài hát phía sau mọi trang và màn hình Đang phát.'],
  'bg_speed': ['Movement speed', 'Tốc độ chuyển động'],
  'bg_still': ['Still', 'Đứng yên'],
  'later': ['Later', 'Để sau'],
  'get_update': ['Download', 'Tải về'],
};

