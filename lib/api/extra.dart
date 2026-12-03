// More of YouTube Music, as the desktop Ytunes reads it (src/ytm.rs, src/ui/comments.rs,
// src/webmusic.rs): a song's Related tab, its rating, its comments, saved podcasts, a
// playlist's collaboration and cover, and what a YouTube link points to.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'account.dart';
import 'json.dart';
import 'models.dart';
import 'ytmusic.dart';

YtMusic get _y => YtMusic.instance;

dynamic _tabs(dynamic watch) => list(watch, ['contents', 'singleColumnMusicWatchNextResultsRenderer', 'tabbedRenderer', 'watchNextTabbedResultsRenderer', 'tabs']);

/// A song's Related tab: similar songs, playlists and artists.
Future<List<Shelf>> related(String videoId) async {
  final watch = await _y.call('next', {'videoId': videoId});
  String? id;
  for (final t in _tabs(watch)) {
    final b = str(t, ['tabRenderer', 'endpoint', 'browseEndpoint', 'browseId']);
    if (b != null && b.startsWith('MPTR')) id = b;
  }
  if (id == null) return const [];
  final page = await _y.call('browse', {'browseId': id});
  return parseShelves(list(page, ['contents', 'sectionListRenderer', 'contents']));
}

/// Whether the account likes [videoId]: true, false (disliked or not), null if unknown.
Future<bool?> likedOnYouTube(String videoId) async {
  if (!Account.instance.signedIn) return null;
  final v = await _y.call('next', {'videoId': videoId});
  String? status;
  void walk(dynamic x) {
    if (status != null) return;
    if (x is Map) {
      final b = x['likeButtonRenderer'];
      if (b is Map && str(b, ['target', 'videoId']) == videoId && b['likeStatus'] is String) {
        status = b['likeStatus'] as String;
        return;
      }
      final e = x['likeStatusEntity'];
      if (e is Map && e['likeStatus'] is String && (e['key'] == null || '${e['key']}'.isNotEmpty)) status ??= e['likeStatus'] as String;
      for (final y in x.values) {
        walk(y);
      }
    } else if (x is List) {
      for (final y in x) {
        walk(y);
      }
    }
  }

  walk(v);
  return status == null ? null : status == 'LIKE';
}

// ------------------------------------------------------------------ comments

class Comment {
  final String id;
  final String author;
  final String avatar;
  final String published;
  final String text;
  final String likes;
  final String likesLiked;
  final String replies;
  final bool creator;
  final bool hearted;
  bool liked;
  final String? repliesToken;
  final String? replyParams;
  final String? likeAction;
  final String? unlikeAction;

  Comment({
    required this.id,
    required this.author,
    required this.avatar,
    required this.published,
    required this.text,
    required this.likes,
    required this.likesLiked,
    required this.replies,
    required this.creator,
    required this.hearted,
    required this.liked,
    this.repliesToken,
    this.replyParams,
    this.likeAction,
    this.unlikeAction,
  });
}

/// One page of comments: comments, the token for more, and (for a first page) the count,
/// what posting takes, and the Top / Newest tokens.
class CommentPage {
  final List<Comment> comments;
  final String? more;
  final String count;
  final String? createParams;
  final List<String?> sorts;
  final bool off;

  CommentPage({this.comments = const [], this.more, this.count = '', this.createParams, this.sorts = const [null, null], this.off = false});
}

String? _findStr(dynamic v, String key) {
  if (v is Map) {
    final x = v[key];
    if (x is String) return x;
    for (final y in v.values) {
      final r = _findStr(y, key);
      if (r != null) return r;
    }
  } else if (v is List) {
    for (final y in v) {
      final r = _findStr(y, key);
      if (r != null) return r;
    }
  }
  return null;
}

String? _tokenOf(dynamic cir) =>
    str(cir, ['continuationEndpoint', 'continuationCommand', 'token']) ?? str(cir, ['button', 'buttonRenderer', 'command', 'continuationCommand', 'token']);

CommentPage _readComments(Map<String, dynamic> v) {
  final items = <dynamic>[];
  for (final ep in list(v, ['onResponseReceivedEndpoints'])) {
    for (final k in ['reloadContinuationItemsCommand', 'appendContinuationItemsAction']) {
      items.addAll(list(ep, [k, 'continuationItems']));
    }
  }
  final muts = list(v, ['frameworkUpdates', 'entityBatchUpdate', 'mutations']);
  dynamic byKey(dynamic k) {
    if (k is! String) return null;
    for (final m in muts) {
      if (m is Map && m['entityKey'] == k) return m['payload'];
    }
    return null;
  }

  Comment? comment(dynamic vm, String? repliesToken) {
    if (vm is Map && vm['commentKey'] == null && vm['commentViewModel'] != null) return comment(vm['commentViewModel'], repliesToken);
    final e = at(byKey(at(vm, ['commentKey'])), ['commentEntityPayload']);
    if (e == null) return null;
    final state = at(byKey(at(vm, ['toolbarStateKey'])), ['engagementToolbarStateEntityPayload']);
    final surface = at(byKey(at(vm, ['toolbarSurfaceKey'])), ['engagementToolbarSurfaceEntityPayload']);
    String? action(String k) => str(surface, [k, 'innertubeCommand', 'performCommentActionEndpoint', 'action']);
    return Comment(
      id: str(vm, ['commentId']) ?? '',
      author: str(e, ['author', 'displayName']) ?? '',
      avatar: str(e, ['author', 'avatarThumbnailUrl']) ?? '',
      published: str(e, ['properties', 'publishedTime']) ?? '',
      text: str(e, ['properties', 'content', 'content']) ?? '',
      likes: str(e, ['toolbar', 'likeCountNotliked']) ?? '',
      likesLiked: str(e, ['toolbar', 'likeCountLiked']) ?? '',
      replies: str(e, ['toolbar', 'replyCount']) ?? '',
      creator: at(e, ['author', 'isCreator']) == true,
      hearted: str(state, ['heartState']) == 'TOOLBAR_HEART_STATE_HEARTED',
      liked: str(state, ['likeState']) == 'TOOLBAR_LIKE_STATE_LIKED',
      repliesToken: repliesToken,
      replyParams: surface == null ? null : _findStr(at(surface, ['replyCommand']), 'createReplyParams'),
      likeAction: action('likeCommand'),
      unlikeAction: action('unlikeCommand'),
    );
  }

  final out = <Comment>[];
  String? more;
  var count = '';
  String? create;
  final sorts = <String?>[null, null];
  for (final item in items) {
    final h = at(item, ['commentsHeaderRenderer']);
    if (h != null) {
      count = runs(at(h, ['countText'])).map((r) => str(r, ['text']) ?? '').join();
      create = _findStr(at(h, ['createRenderer']), 'createCommentParams');
      final subs = list(h, ['sortMenu', 'sortFilterSubMenuRenderer', 'subMenuItems']);
      for (var i = 0; i < subs.length && i < 2; i++) {
        sorts[i] = _findStr(at(subs[i], ['continuation']), 'continuation') ?? _findStr(at(subs[i], ['serviceEndpoint']), 'token');
      }
      continue;
    }
    final t = at(item, ['commentThreadRenderer']);
    if (t != null) {
      String? token;
      for (final x in list(t, ['replies', 'commentRepliesRenderer', 'subThreads'])) {
        token ??= _tokenOf(at(x, ['continuationItemRenderer']));
      }
      final c = comment(at(t, ['commentViewModel', 'commentViewModel']), token);
      if (c != null) out.add(c);
      continue;
    }
    if (at(item, ['commentViewModel']) != null) {
      final c = comment(at(item, ['commentViewModel']), null);
      if (c != null) out.add(c);
      continue;
    }
    more ??= _tokenOf(at(item, ['continuationItemRenderer']));
  }
  return CommentPage(comments: out, more: more, count: count, createParams: create, sorts: sorts);
}

/// A song's first page of comments, from its Comments tab.
Future<CommentPage> comments(String videoId) async {
  final watch = await _y.call('next', {'videoId': videoId});
  dynamic tab;
  for (final t in _tabs(watch)) {
    if (str(t, ['tabRenderer', 'title']) == 'Comments') tab = t;
  }
  if (tab == null) {
    for (final t in _tabs(watch)) {
      if (at(t, ['tabRenderer', 'content', 'sectionListRenderer']) != null && str(t, ['tabRenderer', 'endpoint', 'browseEndpoint', 'browseId']) == null) tab = t;
    }
  }
  final token = tab == null ? null : _findStr(at(tab, ['tabRenderer', 'content']), 'continuation');
  if (token == null) return CommentPage(off: true);
  return _readComments(await _y.call('next', {'continuation': token}));
}

/// More comments, replies, or another sort's first page.
Future<CommentPage> commentsPage(String token) async => _readComments(await _y.call('next', {'continuation': token}));

Future<void> postComment(String params, String text) async {
  await _y.call('comment/create_comment', {'commentText': text, 'createCommentParams': params});
}

Future<void> replyComment(String params, String text) async {
  await _y.call('comment/create_comment_reply', {'commentText': text, 'createReplyParams': params});
}

Future<void> commentAction(String action) async {
  await _y.call('comment/perform_comment_action', {
    'actions': [action],
  });
}

// ------------------------------------------------------------------ podcasts

/// The podcast shows saved to the library.
Future<List<MusicCard>> libraryPodcasts() async {
  final v = await _y.call('browse', {'browseId': 'FEmusic_library_non_music_audio_list'});
  final out = <MusicCard>[];
  for (final sct in list(v, ['contents', 'singleColumnBrowseResultsRenderer', 'tabs', 0, 'tabRenderer', 'content', 'sectionListRenderer', 'contents'])) {
    for (final i in list(sct, ['gridRenderer', 'items'])) {
      final c = twoRow(at(i, ['musicTwoRowItemRenderer']));
      if (c != null) out.add(c);
    }
  }
  return out;
}

/// Home's Podcasts chip, by name or by what it selects.
bool isPodcastChip(Mood m) => m.title == 'Podcasts' || (m.params.startsWith('ggNC') && m.params.contains('SgQIDBAD'));

// ------------------------------------------------------------------ playlists

/// A playlist's collaboration, as music.youtube.com's Collaborate panel has it.
class Collaboration {
  final String playlistId;
  final bool private;
  bool on;
  bool allowNew;
  final String? link;
  final List<String> collaborators;
  final Map<String, dynamic>? turnOn;
  final Map<String, dynamic>? turnOff;
  final Map<String, dynamic>? allow;
  final Map<String, dynamic>? revoke;

  Collaboration(this.playlistId, {required this.private, this.on = false, this.allowNew = false, this.link, this.collaborators = const [], this.turnOn, this.turnOff, this.allow, this.revoke});
}

Future<Collaboration> collaboration(String playlistId) async {
  final page = await _y.call('browse', {'browseId': 'VL$playlistId'});
  final header = findKey(page, 'musicPlaylistEditHeaderRenderer');
  if (header == null) throw StateError('Only your own playlists can be shared for collaboration');
  final privacy = jsonEncode(header);
  final private = privacy.contains('"PRIVATE"');
  final params = str(header, ['collaborationSettingsCommand', 'showEngagementPanelEndpoint', 'globalConfiguration', 'params']);
  if (params == null) return Collaboration(playlistId, private: private);
  final panel = await _y.call('get_panel', {'panelId': 'PAplaylist_collaborate', 'params': params});
  final vm = findKey(panel, 'playlistCollaborationViewModel');
  if (vm == null) throw StateError('Couldn\'t read the playlist\'s collaboration settings');
  final values = at(vm, ['playlistCollaborationFormSchema', 'initialValues']);
  dynamic sw(String k) => at(vm, [k, 'switchListItemViewModel']);
  Map<String, dynamic>? edit(dynamic cmd) {
    final e = findKey(cmd, 'playlistEditEndpoint');
    return e is Map<String, dynamic> && e['actions'] is List ? e : null;
  }

  final collab = sw('collaboratePlaylistCollaborationSetting');
  final allowNew = sw('allowNewCollaboratorsPlaylistCollaborationSetting');
  final names = <String>[];
  void titles(dynamic v) {
    if (v is Map) {
      final t = at(v, ['title', 'content']);
      if (t is String) {
        names.add(t);
        return;
      }
      v.values.forEach(titles);
    } else if (v is List) {
      v.forEach(titles);
    }
  }

  titles(at(vm, ['playlistCollaborators']));
  final link = findKey(at(vm, ['copyLinkButton']), 'copyLinkCommand');
  return Collaboration(
    playlistId,
    private: private,
    on: (at(values, ['isCollaborationEnabled']) ?? at(collab, ['switchedOnByDefault'])) == true,
    allowNew: (at(values, ['isAllowNewCollaboratorsEnabled']) ?? at(allowNew, ['switchedOnByDefault'])) == true,
    link: str(link, ['shortUrl']),
    collaborators: names,
    turnOn: edit(at(collab, ['switchOnCommand'])),
    turnOff: edit(at(collab, ['switchOffCommand'])),
    allow: edit(at(allowNew, ['switchOnCommand'])),
    revoke: edit(at(allowNew, ['switchOffCommand'])),
  );
}

Future<void> setCollaboration(Collaboration c, {bool? on, bool? allowNew}) async {
  Map<String, dynamic> fallback(Map<String, dynamic> action) => {
        'playlistId': c.playlistId,
        'actions': [action],
      };
  Map<String, dynamic> body;
  if (on == true && c.private) {
    await _y.editPlaylist(c.playlistId, privacy: 'UNLISTED');
    final invite = fallback({'action': 'ACTION_CREATE_COLLABORATION_INVITE_LINK'});
    for (var i = 0; i < 8; i++) {
      try {
        await _y.call('browse/edit_playlist', invite);
        return;
      } catch (_) {
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    body = invite;
  } else if (on == true) {
    body = c.turnOn ?? fallback({'action': 'ACTION_CREATE_COLLABORATION_INVITE_LINK'});
  } else if (on == false) {
    body = c.turnOff ?? fallback({'action': 'ACTION_SET_CLOSED_TO_CONTRIBUTIONS', 'closedToContributions': true});
  } else if (allowNew == true) {
    body = c.allow ?? fallback({'action': 'ACTION_CREATE_COLLABORATION_INVITE_LINK'});
  } else {
    body = c.revoke ?? fallback({'action': 'ACTION_REVOKE_COLLABORATION_TOKENS'});
  }
  await _y.call('browse/edit_playlist', body);
}

/// Uploads a JPEG and makes it the playlist's cover.
Future<void> setPlaylistCover(String playlistId, Uint8List jpeg) async {
  const origin = 'https://music.youtube.com';
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    Future<HttpClientResponse> send(String url, Map<String, String> extra, List<int> body) async {
      final req = await http.postUrl(Uri.parse(url));
      final h = {
        'User-Agent': webUserAgent,
        'Origin': origin,
        'X-Origin': origin,
        'Referer': '$origin/playlist?list=$playlistId',
        'X-YouTube-Client-Name': '67',
        'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8',
        'X-Goog-Upload-Protocol': 'resumable',
        'X-Goog-Upload-Header-Content-Length': '${jpeg.length}',
        if (_y.visitorData.isNotEmpty) 'X-Goog-Visitor-Id': _y.visitorData,
        ...Account.instance.headers(origin),
        ...extra,
      };
      h.forEach(req.headers.set);
      req.contentLength = body.length;
      req.add(body);
      return req.close().timeout(const Duration(seconds: 60));
    }

    final started = await send('$origin/playlist_image_upload/playlist_custom_thumbnail', {'X-Goog-Upload-Command': 'start'}, const []);
    await started.drain<void>();
    final url = started.headers.value('X-Goog-Upload-URL');
    if (url == null) throw StateError('YouTube Music didn\'t accept the picture');
    final done = await send(url, {'X-Goog-Upload-Command': 'upload, finalize', 'X-Goog-Upload-Offset': '0'}, jpeg);
    final answer = jsonDecode(await done.transform(utf8.decoder).join());
    final blob = answer is Map ? answer['encryptedBlobId'] : null;
    if (blob is! String) throw StateError('YouTube Music didn\'t take the picture');
    await _y.call('browse/edit_playlist', {
      'playlistId': playlistId,
      'actions': [
        {
          'action': 'ACTION_SET_CUSTOM_THUMBNAIL',
          'addedCustomThumbnail': {
            'imageKey': {'type': 'PLAYLIST_IMAGE_TYPE_CUSTOM_THUMBNAIL', 'name': 'studio_square_thumbnail'},
            'playlistScottyEncryptedBlobId': blob,
          },
        },
      ],
    });
  } finally {
    http.close();
  }
}

Future<void> removePlaylistCover(String playlistId) => _y.call('browse/edit_playlist', {
      'playlistId': playlistId,
      'actions': [
        {
          'action': 'ACTION_REMOVE_CUSTOM_THUMBNAIL',
          'deletedCustomThumbnail': {'type': 'PLAYLIST_IMAGE_TYPE_CUSTOM_THUMBNAIL', 'name': 'studio_square_thumbnail'},
        },
      ],
    });

// ------------------------------------------------------------------ links

/// What a YouTube or YouTube Music link opens.
sealed class LinkTarget {}

class SongLink extends LinkTarget {
  final String videoId;
  final String? playlistId;
  SongLink(this.videoId, this.playlistId);
}

class PageLink extends LinkTarget {
  final MusicCard card;
  PageLink(this.card);
}

/// The first YouTube link in [text], read.
LinkTarget? parseLink(String text) {
  final m = RegExp(r'(https?://)?(www\.|m\.|music\.)?(youtube\.com|youtu\.be)/[^\s]+', caseSensitive: false).firstMatch(text) ??
      RegExp(r'ytunes://[^\s]+').firstMatch(text);
  if (m == null) return null;
  var raw = m.group(0)!;
  if (!raw.contains('://')) raw = 'https://$raw';
  final u = Uri.tryParse(raw);
  if (u == null) return null;
  final seg = u.pathSegments;
  final q = u.queryParameters;
  if (u.host.endsWith('youtu.be') && seg.isNotEmpty) return SongLink(seg.first, q['list']);
  if (q['v'] != null) return SongLink(q['v']!, q['list']);
  if (seg.isNotEmpty && seg.first == 'shorts' && seg.length > 1) return SongLink(seg[1], null);
  if (q['list'] != null) {
    final id = q['list']!;
    final kind = id.startsWith('OLAK5uy') ? CardKind.playlist : CardKind.playlist;
    return PageLink(MusicCard(title: '', subtitle: '', kind: kind, id: id));
  }
  if (seg.length > 1 && seg.first == 'browse') {
    final id = seg[1];
    if (id.startsWith('MPRE')) return PageLink(MusicCard(title: '', subtitle: '', kind: CardKind.album, id: id));
    if (id.startsWith('MPSP')) return PageLink(MusicCard(title: '', subtitle: '', kind: CardKind.playlist, id: id));
    if (id.startsWith('UC')) return PageLink(MusicCard(title: '', subtitle: '', kind: CardKind.artist, id: id));
  }
  if (seg.length > 1 && seg.first == 'channel') return PageLink(MusicCard(title: '', subtitle: '', kind: CardKind.artist, id: seg[1]));
  return null;
}

/// The song a link names, with its title and artists.
Future<Track?> songFor(String videoId) async {
  final v = await _y.call('next', {'videoId': videoId, 'isAudioOnly': true});
  for (final c in list(findKey(v, 'playlistPanelRenderer'), ['contents'])) {
    final t = panelItem(at(c, ['playlistPanelVideoRenderer']) ?? at(c, ['playlistPanelVideoWrapperRenderer', 'primaryRenderer', 'playlistPanelVideoRenderer']));
    if (t != null && t.id == videoId) return t;
  }
  return null;
}

/// The link to share for [t].
String shareLink(Track t) => 'https://music.youtube.com/watch?v=${t.id}';
