// Chromecast, without Google's SDK: devices found over Bonjour (_googlecast._tcp), then
// the Cast v2 protocol over TLS on port 8009 — protobuf-framed JSON messages to the
// Default Media Receiver — to play, pause, seek and follow what the TV or speaker plays.
// Songs stream from YouTube to the device directly; downloaded ones from a small server
// on the phone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import 'api/models.dart';
import 'api/stream.dart';
import 'downloads.dart';

class CastDevice {
  final String id;
  final String name;
  final String host;
  final int port;
  final String model;

  CastDevice(this.id, this.name, this.host, this.port, this.model);
}

/// Finds Cast devices on the Wi-Fi while something listens.
class CastScanner extends ChangeNotifier {
  CastScanner._();
  static final CastScanner instance = CastScanner._();

  final Map<String, CastDevice> devices = {};
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _sub;
  bool scanning = false;

  Future<void> start() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final d = BonsoirDiscovery(type: '_googlecast._tcp');
      _discovery = d;
      await d.ready;
      _sub = d.eventStream?.listen((e) {
        final s = e.service;
        if (s == null) return;
        if (e.type == BonsoirDiscoveryEventType.discoveryServiceFound) {
          s.resolve(d.serviceResolver);
        } else if (e.type == BonsoirDiscoveryEventType.discoveryServiceResolved && s is ResolvedBonsoirService) {
          final host = s.host;
          if (host == null) return;
          final a = s.attributes;
          final id = a['id'] ?? s.name;
          devices[id] = CastDevice(id, a['fn'] ?? s.name, host, s.port, a['md'] ?? '');
          notifyListeners();
        } else if (e.type == BonsoirDiscoveryEventType.discoveryServiceLost) {
          devices.removeWhere((_, v) => v.name == s.name || v.id == s.attributes['id']);
          notifyListeners();
        }
      });
      await d.start();
    } catch (_) {
      scanning = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    scanning = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _discovery?.stop();
    } catch (_) {}
    _discovery = null;
  }
}

// ------------------------------------------------------------------ protobuf framing

Uint8List _varint(int v) {
  final b = <int>[];
  while (v >= 0x80) {
    b.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  b.add(v);
  return Uint8List.fromList(b);
}

Uint8List _encode(String source, String dest, String ns, String payload) {
  final out = BytesBuilder();
  void str(int field, String s) {
    final bytes = utf8.encode(s);
    out.add([(field << 3) | 2]);
    out.add(_varint(bytes.length));
    out.add(bytes);
  }

  out.add([(1 << 3) | 0, 0]); // protocol_version CASTV2_1_0
  str(2, source);
  str(3, dest);
  str(4, ns);
  out.add([(5 << 3) | 0, 0]); // payload_type STRING
  str(6, payload);
  final body = out.takeBytes();
  final framed = ByteData(4)..setUint32(0, body.length);
  return Uint8List.fromList([...framed.buffer.asUint8List(), ...body]);
}

/// (namespace, source, payload) of one CastMessage.
(String, String, String)? _decode(Uint8List b) {
  var i = 0;
  String ns = '', src = '', payload = '';
  int varint() {
    var r = 0, shift = 0;
    while (true) {
      final x = b[i++];
      r |= (x & 0x7f) << shift;
      if (x < 0x80) return r;
      shift += 7;
    }
  }

  try {
    while (i < b.length) {
      final key = varint();
      final field = key >> 3, type = key & 7;
      if (type == 0) {
        varint();
      } else if (type == 2) {
        final len = varint();
        final v = b.sublist(i, i + len);
        i += len;
        if (field == 2) src = utf8.decode(v);
        if (field == 4) ns = utf8.decode(v);
        if (field == 6) payload = utf8.decode(v);
      } else {
        return null;
      }
    }
  } catch (_) {
    return null;
  }
  return (ns, src, payload);
}

const _nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
const _nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
const _nsReceiver = 'urn:x-cast:com.google.cast.receiver';
const _nsMedia = 'urn:x-cast:com.google.cast.media';
const _defaultReceiver = 'CC1AD845';

/// One connection to a Cast device, playing through its Default Media Receiver.
class CastSession {
  final CastDevice device;
  SecureSocket? _socket;
  final _buf = BytesBuilder();
  Timer? _ping;
  int _req = 1;
  String? _transport;
  int? _mediaSession;
  final _pending = <int, Completer<Map>>{};

  /// What the device last said: playing, where, how long; and when it said so.
  String playerState = 'IDLE';
  double _time = 0;
  DateTime _timeAt = DateTime.now();
  double? duration;
  String? idleReason;
  double volume = 1;
  bool closed = false;

  void Function()? onStatus;
  void Function()? onFinished;
  void Function()? onClosed;

  CastSession(this.device);

  Duration get position {
    var t = _time;
    if (playerState == 'PLAYING') t += DateTime.now().difference(_timeAt).inMilliseconds / 1000;
    return Duration(milliseconds: (t * 1000).round());
  }

  bool get playing => playerState == 'PLAYING' || playerState == 'BUFFERING';

  Future<void> connect() async {
    _socket = await SecureSocket.connect(device.host, device.port, onBadCertificate: (_) => true, timeout: const Duration(seconds: 8));
    _socket!.listen(_read, onDone: _gone, onError: (_) => _gone(), cancelOnError: true);
    _send('receiver-0', _nsConnection, {'type': 'CONNECT'});
    _ping = Timer.periodic(const Duration(seconds: 5), (_) => _send('receiver-0', _nsHeartbeat, {'type': 'PING'}));
    final status = await _request('receiver-0', _nsReceiver, {'type': 'LAUNCH', 'appId': _defaultReceiver});
    _readApp(status);
    for (var i = 0; _transport == null && i < 20; i++) {
      await Future.delayed(const Duration(milliseconds: 300));
      final s = await _request('receiver-0', _nsReceiver, {'type': 'GET_STATUS'});
      _readApp(s);
    }
    if (_transport == null) throw Exception('The device did not start the player');
    _send(_transport!, _nsConnection, {'type': 'CONNECT'});
  }

  void _readApp(Map status) {
    final apps = (status['status'] as Map?)?['applications'];
    if (apps is List) {
      for (final a in apps) {
        if (a is Map && a['appId'] == _defaultReceiver) _transport = a['transportId'] as String?;
      }
    }
    final v = (status['status'] as Map?)?['volume'];
    if (v is Map && v['level'] is num) volume = (v['level'] as num).toDouble();
  }

  void _send(String dest, String ns, Map<String, dynamic> msg) {
    final s = _socket;
    if (s == null || closed) return;
    s.add(_encode('sender-0', dest, ns, jsonEncode(msg)));
  }

  Future<Map> _request(String dest, String ns, Map<String, dynamic> msg) {
    final id = _req++;
    final c = Completer<Map>();
    _pending[id] = c;
    _send(dest, ns, {...msg, 'requestId': id});
    return c.future.timeout(const Duration(seconds: 10), onTimeout: () {
      _pending.remove(id);
      return const {};
    });
  }

  void _read(Uint8List data) {
    _buf.add(data);
    var all = _buf.takeBytes();
    while (all.length >= 4) {
      final len = ByteData.sublistView(all, 0, 4).getUint32(0);
      if (all.length < 4 + len) break;
      final m = _decode(Uint8List.sublistView(all, 4, 4 + len));
      all = Uint8List.sublistView(all, 4 + len);
      if (m != null) _handle(m.$1, m.$3);
    }
    _buf.add(all);
  }

  void _handle(String ns, String payload) {
    Map msg;
    try {
      msg = jsonDecode(payload) as Map;
    } catch (_) {
      return;
    }
    final type = msg['type'];
    if (ns == _nsHeartbeat && type == 'PING') {
      _send('receiver-0', _nsHeartbeat, {'type': 'PONG'});
      return;
    }
    if (ns == _nsConnection && type == 'CLOSE') {
      _gone();
      return;
    }
    if (ns == _nsMedia && type == 'MEDIA_STATUS') {
      final list = msg['status'];
      if (list is List && list.isNotEmpty && list.first is Map) {
        final s = list.first as Map;
        _mediaSession = s['mediaSessionId'] as int? ?? _mediaSession;
        final was = playerState;
        playerState = '${s['playerState'] ?? playerState}';
        if (s['currentTime'] is num) {
          _time = (s['currentTime'] as num).toDouble();
          _timeAt = DateTime.now();
        }
        final media = s['media'];
        if (media is Map && media['duration'] is num) duration = (media['duration'] as num).toDouble();
        idleReason = s['idleReason'] as String?;
        if (playerState == 'IDLE' && idleReason == 'FINISHED' && was != 'IDLE') onFinished?.call();
      }
      onStatus?.call();
    }
    if (ns == _nsReceiver && type == 'RECEIVER_STATUS') {
      final apps = (msg['status'] as Map?)?['applications'];
      final v = (msg['status'] as Map?)?['volume'];
      if (v is Map && v['level'] is num) volume = (v['level'] as num).toDouble();
      // Someone else took the device over, or it was stopped from the TV.
      if (_transport != null && (apps is! List || !apps.any((a) => a is Map && a['transportId'] == _transport))) {
        _gone();
        return;
      }
      onStatus?.call();
    }
    final id = msg['requestId'];
    if (id is int) _pending.remove(id)?.complete(msg);
  }

  void _gone() {
    if (closed) return;
    closed = true;
    _ping?.cancel();
    try {
      _socket?.destroy();
    } catch (_) {}
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete(const {});
    }
    _pending.clear();
    onClosed?.call();
  }

  Future<void> load(String url, String contentType, Track t, {Duration start = Duration.zero}) async {
    final tr = _transport;
    if (tr == null) return;
    playerState = 'BUFFERING';
    _time = start.inMilliseconds / 1000;
    _timeAt = DateTime.now();
    final r = await _request(tr, _nsMedia, {
      'type': 'LOAD',
      'autoplay': true,
      'currentTime': start.inMilliseconds / 1000,
      'media': {
        'contentId': url,
        'contentType': contentType,
        'streamType': 'BUFFERED',
        'metadata': {
          'metadataType': 3,
          'title': t.title,
          'artist': t.artists,
          if (t.album != null) 'albumName': t.album,
          'images': [if (t.art(544) != null) {'url': t.art(544)}],
        },
      },
    });
    if (r['type'] == 'LOAD_FAILED' || r['type'] == 'INVALID_REQUEST') throw Exception('The device could not play this song');
  }

  void _media(Map<String, dynamic> msg) {
    final tr = _transport, ms = _mediaSession;
    if (tr == null || ms == null) return;
    _send(tr, _nsMedia, {...msg, 'mediaSessionId': ms, 'requestId': _req++});
  }

  void play() {
    _time = position.inMilliseconds / 1000;
    _timeAt = DateTime.now();
    playerState = 'PLAYING';
    _media({'type': 'PLAY'});
  }

  void pause() {
    _time = position.inMilliseconds / 1000;
    _timeAt = DateTime.now();
    playerState = 'PAUSED';
    _media({'type': 'PAUSE'});
  }

  void seek(Duration d) {
    _time = d.inMilliseconds / 1000;
    _timeAt = DateTime.now();
    _media({'type': 'SEEK', 'currentTime': d.inMilliseconds / 1000});
  }

  void setVolume(double v) {
    volume = v;
    _send('receiver-0', _nsReceiver, {
      'type': 'SET_VOLUME',
      'volume': {'level': v.clamp(0.0, 1.0)},
      'requestId': _req++,
    });
  }

  /// Stops the receiver app and hangs up.
  Future<void> close({bool stopApp = true}) async {
    if (closed) return;
    final tr = _transport;
    if (stopApp) {
      // The session id is the receiver app's; STOP by it.
      _send('receiver-0', _nsReceiver, {'type': 'STOP', 'requestId': _req++, if (tr != null) 'sessionId': tr});
      await Future.delayed(const Duration(milliseconds: 200));
    }
    _gone();
  }
}

/// Serves downloaded songs to the Cast device, with ranges, from the phone's Wi-Fi address.
class LocalMediaServer {
  LocalMediaServer._();
  static final LocalMediaServer instance = LocalMediaServer._();

  HttpServer? _server;
  String? _address;

  Future<String?> urlFor(String videoId) async {
    final file = Downloads.instance.fileFor(videoId);
    if (file == null) return null;
    _address ??= await _wifiAddress();
    if (_address == null) return null;
    _server ??= await _start();
    return 'http://$_address:${_server!.port}/$videoId.m4a';
  }

  static Future<String?> _wifiAddress() async {
    final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
    String? any;
    for (final i in all) {
      for (final a in i.addresses) {
        final ip = a.address;
        if (a.isLoopback) continue;
        if (ip.startsWith('192.168.') || ip.startsWith('10.') || RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) return ip;
        any ??= ip;
      }
    }
    return any;
  }

  Future<HttpServer> _start() async {
    final s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    s.listen((req) async {
      final id = req.uri.pathSegments.isEmpty ? '' : req.uri.pathSegments.last.replaceAll('.m4a', '');
      final path = Downloads.instance.fileFor(id);
      final res = req.response;
      if (path == null) {
        res.statusCode = 404;
        await res.close();
        return;
      }
      final f = File(path);
      final len = await f.length();
      res.headers.set('Access-Control-Allow-Origin', '*');
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      res.headers.contentType = ContentType('audio', 'mp4');
      var start = 0, end = len - 1;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
      if (m != null) {
        if (m.group(1)!.isNotEmpty) start = int.parse(m.group(1)!);
        if (m.group(2)!.isNotEmpty) end = int.parse(m.group(2)!).clamp(0, len - 1).toInt();
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$len');
      }
      res.contentLength = end - start + 1;
      if (req.method == 'HEAD') {
        await res.close();
        return;
      }
      await res.addStream(f.openRead(start, end + 1));
      await res.close();
    });
    return s;
  }
}

/// What to send the device for [t]: a downloaded file through the phone, else YouTube's
/// AAC file, else its HLS playlist.
Future<(String, String)> castSource(Track t) async {
  final local = await LocalMediaServer.instance.urlFor(t.id);
  if (local != null) return (local, 'audio/mp4');
  final src = await StreamResolver.instance.downloadSource(t.id);
  return (src.uri.toString(), src.hls ? 'application/x-mpegurl' : 'audio/mp4');
}
