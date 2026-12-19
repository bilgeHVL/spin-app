import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'bridge.dart';
import 'models.dart';
import 'protocol.dart';
import 'store.dart';

/// Ekran cihazından ölçüm telefonuna giden tek bağlantı.
abstract class Transport {
  void Function(String text)? onMessage;
  void Function()? onOpen;
  void Function(String reason)? onClosed;
  String get label;
  Future<void> open();
  void send(String text);
  void close();
}

/// Wi-Fi / hotspot üzerinden WebSocket: iOS, Android ve Windows'ta aynı.
class WsTransport extends Transport {
  final String host;
  final int port;
  WebSocket? _ws;
  bool _closed = false;
  WsTransport(this.host, this.port);
  @override
  String get label => 'Wi-Fi';
  @override
  Future<void> open() async {
    try {
      final ws = await WebSocket.connect('ws://$host:$port/ws').timeout(const Duration(seconds: 6));
      if (_closed) {
        await ws.close();
        return;
      }
      ws.pingInterval = const Duration(seconds: 5);
      _ws = ws;
      onOpen?.call();
      ws.listen((d) => onMessage?.call(d is String ? d : utf8.decode(d as List<int>)),
          onDone: () => onClosed?.call('Bağlantı kapandı'), onError: (Object e) => onClosed?.call('Bağlantı hatası'), cancelOnError: true);
    } catch (e) {
      onClosed?.call('Telefona ulaşılamadı ($host:$port)');
    }
  }

  @override
  void send(String text) {
    try {
      _ws?.add(text);
    } catch (_) {}
  }

  @override
  void close() {
    _closed = true;
    _ws?.close();
    _ws = null;
  }
}

/// iPhone/iPad arası yakın bağlantı (MultipeerConnectivity: Wi-Fi, cihazdan cihaza Wi-Fi ya da Bluetooth).
class PeerTransport extends Transport {
  final String peer;
  StreamSubscription? _sub;
  bool _open = false;
  PeerTransport(this.peer);
  @override
  String get label => 'Yakın bağlantı';
  @override
  Future<void> open() async {
    _sub = Bridge.I.on('link').listen((m) {
      if (m['peer'] != peer) return;
      if (m['event'] == 'state') {
        if (m['state'] == 'connected' && !_open) {
          _open = true;
          onOpen?.call();
        } else if (m['state'] == 'disconnected') {
          final was = _open;
          _open = false;
          onClosed?.call(was ? 'Yakın bağlantı koptu' : 'Telefon daveti kabul etmedi');
        }
      } else if (m['event'] == 'msg') {
        onMessage?.call(m['data'] as String? ?? '');
      }
    });
    final ok = await Bridge.I.call<bool>('linkInvite', {'peer': peer}) ?? false;
    if (!ok) onClosed?.call('Telefon artık görünmüyor');
  }

  @override
  void send(String text) => Bridge.I.call('linkSend', {'peer': peer, 'data': text});
  @override
  void close() {
    _sub?.cancel();
    _sub = null;
    _open = false;
  }
}

class PhoneEntry {
  final String key, name, kind; // kind: 'peer' | 'ws'
  final String host, peer;
  final int port;
  const PhoneEntry({required this.key, required this.name, required this.kind, this.host = '', this.port = httpPort, this.peer = ''});
}

class Voice {
  static FlutterTts? _tts;
  static Future<void> speak(String t) async {
    try {
      if (Platform.isIOS) {
        await Bridge.I.speak(t);
        return;
      }
      if (_tts == null) {
        _tts = FlutterTts();
        await _tts!.setLanguage('tr-TR');
      }
      await _tts!.stop();
      await _tts!.speak(t);
    } catch (_) {}
  }
}

/// Ekran cihazı istemcisi (prototype/protocol_model.py'deki Display'in karşılığı).
class DisplayClient extends ChangeNotifier {
  static final DisplayClient I = DisplayClient._();
  DisplayClient._();

  final Map<String, PhoneEntry> phones = {};
  bool scanning = false;
  String conn = 'idle'; // idle | connecting | auth | ok | lost | failed
  String reason = '';
  PhoneEntry? target;
  String _code = '';
  Transport? _t;
  Map? state;
  final List<Shot> liveShots = [];
  Shot? lastShot;
  Map? lastSummary;
  String notice = '';
  DateTime noticeAt = DateTime(2000);
  final List<Map<String, dynamic>> _outbox = [];
  final Map<String, Completer<Map>> _waiting = {};
  int _cmdN = 0;
  Timer? _retry;
  int _attempt = 0;
  bool _started = false;

  bool get connected => conn == 'ok';
  Map? get session => state?['session'] as Map?;
  bool get sessionActive => session != null && session!['state'] != 'ended';
  Map? get calib => state?['calib'] as Map?;
  bool get phoneReady => state?['ready'] == true;
  String get phoneName => (state?['phone'] as String?) ?? target?.name ?? '';
  String get transportLabel => _t?.label ?? '';

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (Platform.isIOS) {
      Bridge.I.on('link').listen(_onLinkDiscovery);
      try {
        await Bridge.I.call('linkStart', {'role': 'display', 'name': Settings.deviceName.isEmpty ? 'Ekran' : Settings.deviceName});
      } catch (_) {}
    }
    unawaited(scanLan());
    // son bağlanılan telefona doğrudan dene (Wi-Fi)
    final last = Settings.lastPhone, code = Settings.lastCode;
    if (code.isNotEmpty && last.startsWith('ws|')) {
      final p = last.split('|');
      if (p.length >= 4) {
        connectTo(PhoneEntry(key: 'ws:${p[1]}', name: p[3], kind: 'ws', host: p[1], port: int.tryParse(p[2]) ?? httpPort), code);
      }
    }
  }

  Future<void> onResume() async {
    if (Platform.isIOS) {
      try {
        await Bridge.I.call('linkStart', {'role': 'display', 'name': Settings.deviceName.isEmpty ? 'Ekran' : Settings.deviceName});
      } catch (_) {}
    }
    if (conn != 'ok' && target != null && _code.isNotEmpty) _reconnect();
  }

  void _onLinkDiscovery(Map m) {
    final ev = m['event'];
    if (ev == 'found') {
      final name = m['name'] as String? ?? 'iPhone';
      final e = PhoneEntry(key: 'peer:$name', name: name, kind: 'peer', peer: m['peer'] as String? ?? '');
      phones[e.key] = e;
      notifyListeners();
      // kopmuş bağlantıyı aynı telefonda otomatik yenile; ya da son bağlanılan telefonu otomatik bağla
      final code = _code.isNotEmpty ? _code : Settings.lastCode;
      final sameAsTarget = target != null && target!.kind == 'peer' && target!.name == name;
      final sameAsLast = target == null && Settings.lastPhone == 'peer|$name';
      if (code.isNotEmpty && conn != 'ok' && conn != 'connecting' && (sameAsTarget || sameAsLast)) connectTo(e, code);
    } else if (ev == 'lost') {
      phones.remove('peer:${m['name']}');
      notifyListeners();
    } else if (ev == 'error') {
      _notice(m['message'] as String? ?? 'Bağlantı hatası');
    }
  }

  /// Yerel ağı (ve iPhone hotspot ağ geçidini) /info ile tara. Çoklu yayın izni gerektirmez.
  Future<void> scanLan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    final hosts = <String>{'172.20.10.1'}; // iPhone kişisel erişim noktası
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in ni.addresses) {
          final p = a.address.split('.');
          if (a.isLoopback || p.length != 4) continue;
          final first = int.tryParse(p[0]) ?? 0, second = int.tryParse(p[1]) ?? 0;
          final private = first == 10 || (first == 192 && second == 168) || (first == 172 && second >= 16 && second <= 31);
          if (!private) continue;
          for (var i = 1; i < 255; i++) {
            final h = '${p[0]}.${p[1]}.${p[2]}.$i';
            if (h != a.address) hosts.add(h);
          }
        }
      }
    } catch (_) {}
    final list = hosts.toList();
    const batch = 48;
    for (var i = 0; i < list.length; i += batch) {
      await Future.wait(list.sublist(i, min(i + batch, list.length)).map(_probe));
    }
    scanning = false;
    notifyListeners();
  }

  Future<void> _probe(String host) async {
    for (final port in [httpPort, httpPort + 1]) {
      final c = HttpClient()..connectionTimeout = const Duration(milliseconds: 700);
      try {
        final req = await c.get(host, port, '/info').timeout(const Duration(milliseconds: 900));
        final res = await req.close().timeout(const Duration(milliseconds: 900));
        final body = await res.transform(utf8.decoder).join().timeout(const Duration(milliseconds: 900));
        final m = dec(body);
        if (m != null && m['app'] == appTag) {
          final e = PhoneEntry(key: 'ws:$host', name: (m['name'] as String?) ?? host, kind: 'ws', host: host, port: port);
          phones[e.key] = e;
          notifyListeners();
          return;
        }
      } catch (_) {
      } finally {
        c.close(force: true);
      }
    }
  }

  /// Elle girilen adres: "192.168.1.34" ya da "192.168.1.34:8080".
  PhoneEntry? manual(String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final parts = t.split(':');
    final host = parts[0].trim();
    final port = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? httpPort : httpPort;
    if (InternetAddress.tryParse(host) == null) return null;
    return PhoneEntry(key: 'ws:$host', name: host, kind: 'ws', host: host, port: port);
  }

  void connectTo(PhoneEntry e, String code) {
    _retry?.cancel();
    _t?.close();
    target = e;
    _code = code;
    _attempt = 0;
    _open();
  }

  void _open() {
    final e = target;
    if (e == null) return;
    conn = 'connecting';
    reason = '';
    notifyListeners();
    final t = e.kind == 'peer' ? PeerTransport(e.peer) : WsTransport(e.host, e.port);
    _t = t;
    t.onOpen = () {
      if (_t != t) return;
      conn = 'auth';
      notifyListeners();
    };
    t.onMessage = (text) {
      if (_t == t) _handle(text);
    };
    t.onClosed = (why) {
      if (_t != t) return;
      if (conn == 'failed') return; // kod yanlış vb.: yeniden deneme yok
      final wasOk = conn == 'ok';
      conn = wasOk || _attempt > 0 ? 'lost' : 'failed';
      reason = why;
      notifyListeners();
      _scheduleRetry();
    };
    t.open();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (target == null || _code.isEmpty) return;
    _attempt++;
    final secs = _attempt < 3 ? 2 : (_attempt < 10 ? 5 : 10);
    _retry = Timer(Duration(seconds: secs), _reconnect);
  }

  int get attempt => _attempt;

  void _reconnect() {
    final e = target;
    if (e == null || conn == 'ok') return;
    if (e.kind == 'peer') {
      // yakın bağlantıda eş anahtarı değişebilir: aynı isimli telefon yeniden bulunmuşsa onu kullan
      final again = phones['peer:${e.name}'];
      if (again == null) {
        _scheduleRetry();
        return;
      }
      target = again;
    }
    _t?.close();
    _open();
  }

  void retryNow() {
    _attempt = 1;
    _reconnect();
  }

  void disconnect() {
    _retry?.cancel();
    _t?.close();
    _t = null;
    target = null;
    conn = 'idle';
    state = null;
    Settings.lastCode = '';
    notifyListeners();
  }

  void _send(Map<String, dynamic> m) => _t?.send(enc(m));

  void _notice(String s) {
    notice = s;
    noticeAt = DateTime.now();
    notifyListeners();
  }

  void _handle(String text) {
    final m = dec(text);
    if (m == null) return;
    switch (m['t']) {
      case 'hello':
        if (m['proto'] != protoVersion) {
          conn = 'failed';
          reason = 'Sürüm uyumsuz: iki cihazdaki uygulamayı da güncelle.';
          notifyListeners();
          return;
        }
        _send({'t': 'auth', 'code': _code, 'proto': protoVersion, 'name': Settings.deviceName.isEmpty ? 'Ekran' : Settings.deviceName});
        break;
      case 'auth_fail':
        conn = 'failed';
        reason = m['reason'] as String? ?? 'Bağlanılamadı';
        _retry?.cancel();
        notifyListeners();
        break;
      case 'auth_ok':
        conn = 'ok';
        reason = '';
        _attempt = 0;
        final e = target!;
        Settings.lastCode = _code;
        Settings.lastPhone = e.kind == 'ws' ? 'ws|${e.host}|${e.port}|${m['name'] ?? e.name}' : 'peer|${e.name}';
        _send({'t': 'sync', 'since': Store.I.contiguousSeq});
        final out = List<Map<String, dynamic>>.from(_outbox);
        _outbox.clear();
        for (final c in out) {
          _send(c); // aynı cmdId: telefon iki kez uygulamaz
        }
        notifyListeners();
        break;
      case 'state':
        state = m;
        final players = (m['players'] as List?)?.map((e) => Player.fromJson(e as Map)).toList();
        if (players != null) Store.I.replacePlayers(players);
        final s = m['session'] as Map?;
        liveShots
          ..clear()
          ..addAll(((s?['shots'] as List?) ?? const []).map((e) => Shot.fromJson(e as Map)));
        if (liveShots.isNotEmpty) lastShot = liveShots.last;
        if (s == null || s['state'] != 'ended') lastSummary = s == null ? lastSummary : null;
        notifyListeners();
        break;
      case 'shot':
        final shot = Shot.fromJson(m['shot'] as Map);
        lastShot = shot;
        if (m['saved'] == true) {
          Store.I.addShot(shot);
          if (session != null && session!['id'] == m['sessionId']) {
            liveShots.add(shot);
            final upd = m['session'] as Map?;
            if (upd != null) state = {...state!, 'session': {...upd, 'shots': const []}};
          }
        }
        if (Settings.voice) Voice.speak(_speech(shot));
        notifyListeners();
        break;
      case 'session_end':
        final sum = m['summary'] as Map;
        lastSummary = sum;
        Store.I.putSessions([SessionRecord.fromJson(sum)]);
        if (Settings.voice) Voice.speak('${sum['mt']} bitti. Puan ${sum['pt']}');
        notifyListeners();
        break;
      case 'history':
        final shots = ((m['shots'] as List?) ?? const []).map((e) => Shot.fromJson(e as Map)).toList();
        Store.I.mergeShots(shots);
        final ss = (m['sessions'] as List?)?.map((e) => SessionRecord.fromJson(e as Map)).toList();
        if (ss != null) Store.I.putSessions(ss);
        final ns = (m['notes'] as List?)?.map((e) => Note.fromJson(e as Map)).toList();
        if (ns != null) Store.I.putNotes(ns);
        final ps = (m['players'] as List?)?.map((e) => Player.fromJson(e as Map)).toList();
        if (ps != null) Store.I.replacePlayers(ps);
        break;
      case 'notice':
        _notice(m['message'] as String? ?? '');
        break;
      case 'ack':
        final c = _waiting.remove(m['cmdId']);
        if (c != null && !c.isCompleted) c.complete(m);
        break;
    }
  }

  String _speech(Shot s) {
    var t = 'Hız ${s.speedKmh.round()}, spin ${s.spinRps.round()}';
    if (s.hit != null) t += s.hit! ? ', tamam' : ', olmadı';
    if (!s.counted && s.session.isNotEmpty) t += ', sayılmadı';
    return t;
  }

  /// Telefona komut gönder; cevap (ack) döner. Kopukken kuyruğa alınır, bağlanınca aynı kimlikle gönderilir.
  Future<Map> cmd(String c, [Map<String, dynamic> args = const {}]) {
    final id = '${Settings.deviceName.isEmpty ? 'ekran' : Settings.deviceName}-${DateTime.now().millisecondsSinceEpoch}-${_cmdN++}';
    final m = <String, dynamic>{'t': 'cmd', 'cmdId': id, 'c': c, ...args};
    final done = Completer<Map>();
    _waiting[id] = done;
    if (connected) {
      _send(m);
    } else if (conn == 'lost') {
      _outbox.add(m);
    } else {
      _waiting.remove(id);
      return Future.value({'ok': false, 'reason': 'Telefona bağlı değil'});
    }
    return done.future.timeout(const Duration(seconds: 20), onTimeout: () {
      _waiting.remove(id);
      return {'ok': false, 'reason': 'Telefon cevap vermedi'};
    });
  }
}
