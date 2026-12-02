// The app's words in Vietnamese or English, by the phone's language.

import 'package:flutter/widgets.dart';

bool _vi = false;

void setLanguage(Locale l) => _vi = l.languageCode == 'vi';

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
  'cancel': ['Cancel', 'Huỷ'],
  'recently_added': ['Recently Played', 'Mới nghe gần đây'],
  'see_all': ['See All', 'Xem tất cả'],
  'listen_again': ['Listen Again', 'Nghe lại'],
};

/// The word for [key] in the phone's language.
String tr(String key) {
  final s = _strings[key];
  if (s == null) return key;
  return _vi ? s[1] : s[0];
}
