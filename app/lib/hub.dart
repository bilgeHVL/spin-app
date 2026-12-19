import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'bridge.dart';
import 'models.dart';
import 'modes.dart';
import 'protocol.dart';
import 'store.dart';

class Calib {
  bool table = false, ball = false, valid = false;
  String half = 'player';
  double rms = 0, camH = 0, ballR = 0, ballScale = 1;
  bool get ready => table && ball && valid;
  Map<String, dynamic> toJson() => {'table': table, 'ball': ball, 'valid': valid, 'half': half, 'rms': rms, 'camH': camH};
}

class LiveSession {
  final String id, player;
  final Mode mode;
  final int start;
  String state = 'running'; // running | paused | ending | ended
  final List<Shot> shots = []; // tüm ölçümler (sayılmayanlar dahil)
  int points = 0, counted = 0;
  LiveSession(this.id, this.mode, this.player, this.start);

  Map<String, dynamic> toJson({bool withShots = true}) => {
        'id': id,
        'mode': mode.id,
        'title': mode.title,
        'total': mode.totalShots,
        'target': mode.target,
        'cell': mode.targetCell,
        'hint': mode.hint(counted),
        'state': state,
        'player': player,
        'points': points,
        'counted': counted,
        'measured': shots.length,
        'start': start,
        if (withShots) 'shots': shots.skip(max(0, shots.length - 300)).map((e) => e.toJson()).toList(),
      };
}

class Client {
  final String id, transport; // transport: 'peer' | 'ws' | 'local'
  String name = '';
  bool auth = false;
  Client(this.id, this.transport);
}

/// Ölçüm telefonundaki tek otorite: seans, puan, sporcular, kayıt. Ekranlar yalnız gösterir ve komut gönderir.
class Hub extends ChangeNotifier {
  static final Hub I = Hub._();
  Hub._();

  final calib = Calib();
  final Map<String, Client> clients = {};
  final Map<String, void Function(String)> _senders = {};
  final Map<String, Map<String, dynamic>> _done = {}; // cmdId -> cevap (yeniden gönderimde aynı cevap)
  final List<String> _doneOrder = [];
  LiveSession? session;
  String currentPlayer = '';
  int pending = 0;
  int rev = 0;
  String status = '';
  Shot? lastShot;
  ShotFeedback? lastFeedback;
  SessionRecord? lastSummary;
  String phoneName = 'iPhone';
  Timer? _endTimer;
  final List<StreamSubscription> _subs = [];
  bool started = false;

  Store get store => Store.I;

  Future<void> start() async {
    if (started) return;
    started = true;
    phoneName = Settings.deviceName.isNotEmpty ? Settings.deviceName : await Bridge.I.deviceName();
    calib.half = Settings.half;
    if (store.players.isEmpty) await store.putPlayer(Player(id: newId('p'), name: 'Sporcu 1'));
    currentPlayer = store.players.first.id;
    await _recoverOrphans();
    _subs.add(Bridge.I.on('shotStarted').listen((_) => _shotStarted()));
    _subs.add(Bridge.I.on('result').listen(_onResult));
    _subs.add(Bridge.I.on('drift').listen((m) => cameraInvalid(m['message'] as String? ?? 'Kamera oynadı')));
    _subs.add(Bridge.I.on('notice').listen(_onNotice));
    _subs.add(Bridge.I.on('link').listen(_onLink));
    _senders['local'] = (_) {};
    clients['local'] = Client('local', 'local')
      ..auth = true
      ..name = 'Bu telefon';
    await startLink();
  }

  Future<void> startLink() async {
    try {
      await Bridge.I.call('linkStart', {'role': 'measure', 'name': phoneName});
    } catch (e) {
      debugPrint('linkStart: $e');
    }
  }

  /// Uygulama arka plandan dönünce: yakın bağlantı yeniden kurulur (iOS arka planda bağlantıyı keser).
  Future<void> onResume() async {
    clients.removeWhere((k, c) => c.transport == 'peer');
    _senders.removeWhere((k, _) => k.startsWith('peer:'));
    await startLink();
    notifyListeners();
  }

  /// Çökme/kapanma sonrası: seans kaydı olmayan vuruşlar "yarım kaldı" seansı olarak toplanır.
  Future<void> _recoverOrphans() async {
    final known = store.sessions.map((s) => s.id).toSet();
    final bySession = <String, List<Shot>>{};
    for (final s in store.shots) {
      if (s.session.isEmpty || known.contains(s.session)) continue;
      bySession.putIfAbsent(s.session, () => []).add(s);
    }
    final recs = <SessionRecord>[];
    bySession.forEach((sid, list) {
      final first = list.first;
      recs.add(_summary(sid, first.player, first.mode, modeTitle(first.mode), first.target, list.first.time, list.last.time, list,
          list.where((s) => s.counted).length, 0, 'aborted'));
    });
    if (recs.isNotEmpty) await store.putSessions(recs);
  }

  // ---------------------------------------------------------------- bağlantı
  void attach(String id, String transport, void Function(String) send) {
    clients[id] = Client(id, transport);
    _senders[id] = send;
    send(enc({'t': 'hello', 'proto': protoVersion, 'name': phoneName, 'needCode': true}));
    notifyListeners();
  }

  void detach(String id) {
    clients.remove(id);
    _senders.remove(id);
    notifyListeners();
  }

  void _send(String id, Map<String, dynamic> m) {
    final f = _senders[id];
    if (f != null) f(enc(m));
  }

  void _broadcast(Map<String, dynamic> m) {
    final text = enc(m);
    clients.forEach((id, c) {
      if (c.auth && c.transport != 'local') _senders[id]?.call(text);
    });
  }

  int get displays => clients.values.where((c) => c.auth && c.transport != 'local').length;

  void _onLink(Map m) {
    final ev = m['event'], peer = 'peer:${m['peer']}';
    if (ev == 'state') {
      if (m['state'] == 'connected') {
        final key = m['peer'] as String;
        attach(peer, 'peer', (t) => Bridge.I.call('linkSend', {'peer': key, 'data': t}));
      } else if (m['state'] == 'disconnected') {
        detach(peer);
      }
    } else if (ev == 'msg') {
      receive(peer, m['data'] as String? ?? '');
    } else if (ev == 'error') {
      _setStatus(m['message'] as String? ?? 'Bağlantı hatası');
    }
  }

  /// Bir istemciden metin geldi (yakın bağlantı ya da WebSocket).
  void receive(String id, String text) {
    final c = clients[id];
    final m = dec(text);
    if (c == null || m == null) return;
    final t = m['t'];
    if (t == 'auth') {
      if (m['proto'] != protoVersion) {
        _send(id, {'t': 'auth_fail', 'reason': 'Sürüm uyumsuz: iki cihazdaki uygulamayı da güncelle.'});
        return;
      }
      if ('${m['code']}' != Settings.code) {
        _send(id, {'t': 'auth_fail', 'reason': 'Kod yanlış. Ölçüm telefonundaki 4 haneli kodu gir.'});
        return;
      }
      c.auth = true;
      c.name = (m['name'] as String?) ?? 'Ekran';
      _send(id, {'t': 'auth_ok', 'name': phoneName});
      _send(id, stateMsg());
      notifyListeners();
      return;
    }
    if (!c.auth) {
      _send(id, {'t': 'auth_fail', 'reason': 'Önce kod gerekli.'});
      return;
    }
    if (t == 'cmd') {
      command(id, m);
    } else if (t == 'sync') {
      _sync(id, (m['since'] as num?)?.toInt() ?? 0);
    }
  }

  void _sync(String id, int since) {
    final rows = store.shotsAfterSeq(since);
    const page = 200;
    var first = true;
    for (var i = 0; i < rows.length || first; i += page) {
      final part = rows.sublist(min(i, rows.length), min(i + page, rows.length));
      _send(id, {
        't': 'history',
        'shots': part.map((e) => e.toJson()).toList(),
        'more': i + page < rows.length,
        if (first) 'players': store.allPlayers.map((e) => e.toJson()).toList(),
        if (first) 'sessions': store.sessions.map((e) => e.toJson()).toList(),
        if (first) 'notes': store.notes.map((e) => e.toJson()).toList(),
      });
      first = false;
    }
  }

  Map<String, dynamic> stateMsg() => {
        't': 'state',
        'rev': rev,
        'phone': phoneName,
        'calib': calib.toJson(),
        'ready': calib.ready,
        'player': currentPlayer,
        'players': store.allPlayers.map((e) => e.toJson()).toList(),
        'session': session?.toJson(),
        'pending': pending,
        'status': status,
      };

  void _bump() {
    rev++;
    _broadcast(stateMsg());
    notifyListeners();
  }

  void _setStatus(String s) {
    status = s;
    _broadcast({'t': 'notice', 'message': s});
    notifyListeners();
  }

  // ---------------------------------------------------------------- komutlar
  Map<String, dynamic> _reply(String id, Map m, bool ok, [String reason = '']) {
    final r = <String, dynamic>{'t': 'ack', 'cmdId': m['cmdId'], 'ok': ok, 'reason': reason};
    final cid = m['cmdId'];
    if (cid is String) {
      _done[cid] = r;
      _doneOrder.add(cid);
      if (_doneOrder.length > 300) _done.remove(_doneOrder.removeAt(0));
    }
    _send(id, r);
    return r;
  }

  /// Komut işle. Telefonun kendi arayüzü de buradan geçer (id = 'local'), kurallar herkes için aynı.
  Map<String, dynamic> command(String id, Map m) {
    final cid = m['cmdId'];
    if (cid is String && _done.containsKey(cid)) {
      _send(id, _done[cid]!);
      return _done[cid]!;
    }
    switch (m['c']) {
      case 'start':
        return _start(id, m);
      case 'stop':
        final s = session;
        if (s == null || s.state == 'ended') return _reply(id, m, false, 'Sürmekte olan seans yok');
        if (m['sessionId'] != s.id) return _reply(id, m, false, 'Bu seans çoktan bitmiş');
        final r = _reply(id, m, true);
        requestStop();
        return r;
      case 'player':
        if (_active) return _reply(id, m, false, 'Seans sürerken sporcu değişmez');
        final p = store.player('${m['id']}');
        if (p == null || p.archived) return _reply(id, m, false, 'Sporcu bulunamadı');
        currentPlayer = p.id;
        final r = _reply(id, m, true);
        _bump();
        return r;
      case 'player_add':
        final name = '${m['name'] ?? ''}'.trim();
        if (name.isEmpty) return _reply(id, m, false, 'İsim boş olamaz');
        final p = Player(id: newId('p'), name: name, hand: m['hand'] == 'Sol' ? 'Sol' : 'Sağ');
        store.putPlayer(p);
        if (!_active) currentPlayer = p.id;
        final r = _reply(id, m, true);
        _bump();
        return r;
      case 'player_edit':
        final p = store.player('${m['id']}');
        if (p == null) return _reply(id, m, false, 'Sporcu bulunamadı');
        if (m['archived'] == true) {
          if (_active && session!.player == p.id) return _reply(id, m, false, 'Seanstaki sporcu arşivlenemez');
          if (store.players.length <= 1) return _reply(id, m, false, 'En az bir sporcu kalmalı');
        }
        final name = '${m['name'] ?? p.name}'.trim();
        p.name = name.isEmpty ? p.name : name;
        if (m['hand'] is String) p.hand = m['hand'] == 'Sol' ? 'Sol' : 'Sağ';
        if (m.containsKey('goalRps')) {
          final g = (m['goalRps'] as num?)?.toDouble();
          p.goalRps = g?.clamp(10.0, maxReliableRps).toDouble();
        }
        if (m.containsKey('goalDate')) p.goalDate = (m['goalDate'] as num?)?.toInt();
        if (m['archived'] is bool) p.archived = m['archived'] as bool;
        store.putPlayer(p);
        if (p.archived && currentPlayer == p.id) currentPlayer = store.players.first.id;
        final r = _reply(id, m, true);
        _bump();
        return r;
      case 'note_add':
        final text = '${m['text'] ?? ''}'.trim();
        if (text.isEmpty) return _reply(id, m, false, 'Not boş');
        final n = Note(
            id: (m['id'] as String?) ?? newId('n'),
            player: '${m['player'] ?? currentPlayer}',
            session: '${m['session'] ?? ''}',
            text: text.length > 2000 ? text.substring(0, 2000) : text,
            time: DateTime.now().millisecondsSinceEpoch);
        store.putNotes([n]);
        final r = _reply(id, m, true);
        _broadcast({'t': 'history', 'shots': const [], 'more': false, 'notes': [n.toJson()]});
        return r;
    }
    return _reply(id, m, false, 'Bilinmeyen komut');
  }

  bool get _active => session != null && session!.state != 'ended';

  Map<String, dynamic> _start(String id, Map m) {
    if (!calib.ready) return _reply(id, m, false, 'Önce telefonda kalibrasyonu tamamla');
    if (_active) return _reply(id, m, false, 'Zaten bir seans sürüyor: ${session!.mode.title}');
    final target = (m['target'] as num?)?.toDouble();
    if (m['mode'] == 'serve' && (target == null || target < 20 || target > maxReliableRps)) {
      return _reply(id, m, false, 'Hedef 20–${maxReliableRps.round()} rps olmalı');
    }
    final mode = modeById('${m['mode']}', target: target);
    if (mode == null) return _reply(id, m, false, 'Bilinmeyen mod');
    final pid = m['player'] is String && store.player(m['player'] as String) != null ? m['player'] as String : currentPlayer;
    currentPlayer = pid;
    session = LiveSession(newId('x'), mode, pid, DateTime.now().millisecondsSinceEpoch);
    lastShot = null;
    lastFeedback = null;
    lastSummary = null;
    final r = _reply(id, m, true);
    _bump();
    if (Settings.voice) Bridge.I.speak('${mode.title} başladı');
    return r;
  }

  /// Bitir: analizi süren vuruş varsa onu bekler (en çok 5 sn), sonra özet çıkarır.
  void requestStop() {
    final s = session;
    if (s == null || s.state == 'ended') return;
    s.state = 'ending';
    if (pending <= 0) {
      _finish();
    } else {
      _endTimer?.cancel();
      _endTimer = Timer(const Duration(seconds: 5), _finish);
      _bump();
    }
  }

  // ---------------------------------------------------------------- ölçüm olayları
  void _shotStarted() {
    pending++;
    notifyListeners();
  }

  void _onNotice(Map m) {
    final code = m['code'];
    final msg = m['message'] as String? ?? '';
    if (code == 'interrupted') {
      calib.valid = false;
      if (session?.state == 'running') session!.state = 'paused';
      _setStatus(msg);
      _bump();
    } else if (code == 'resumed') {
      _setStatus(msg);
    } else {
      _setStatus(msg);
    }
  }

  void _onResult(Map m) {
    pending = max(0, pending - 1);
    final s = session;
    if (m['ok'] != true) {
      _setStatus(m['message'] as String? ?? 'Ölçülemedi');
      _afterShot();
      return;
    }
    if (!calib.valid) {
      _setStatus('Kamera kalibrasyonu geçersizken ölçülen vuruş kaydedilmedi.');
      _afterShot();
      return;
    }
    if (s == null || (s.state != 'running' && s.state != 'ending')) {
      // seans dışı vuruş: gösterilir, kaydedilmez (geçmiş ısınma atışlarıyla dolmasın)
      final shot = Shot.fromNative(m, player: currentPlayer, session: '', mode: 'free', seq: 0)
          .copyWith(feedback: 'Seans yok: kaydedilmedi');
      lastShot = shot;
      lastFeedback = const ShotFeedback('Seans yok: kaydedilmedi', 0);
      _broadcast({'t': 'shot', 'shot': shot.toJson(), 'sessionId': null, 'saved': false});
      notifyListeners();
      _afterShot();
      return;
    }
    var shot = Shot.fromNative(m, player: s.player, session: s.id, mode: s.mode.id, target: s.mode.target, seq: store.maxSeq + 1);
    ShotFeedback fb;
    if (shot.reliable) {
      fb = s.mode.evaluate(shot, s.counted, calib.half);
      s.counted++;
      s.points += fb.points;
      shot = shot.copyWith(counted: true, feedback: fb.text, hit: fb.hit);
    } else {
      fb = ShotFeedback(
          shot.spinRps > maxReliableRps
              ? 'Spin ${shot.spinRps.round()} rps: 240 fps sınırının üstü, sayılmadı'
              : 'Spin güvenilir ölçülemedi, sayılmadı',
          0);
      shot = shot.copyWith(counted: false, feedback: fb.text);
    }
    s.shots.add(shot);
    store.addShot(shot); // kalıcı: seans bitmeden de kayıtlı
    lastShot = shot;
    lastFeedback = fb;
    _broadcast({
      't': 'shot',
      'shot': shot.toJson(),
      'sessionId': s.id,
      'saved': true,
      'session': s.toJson(withShots: false),
    });
    if (Settings.voice) Bridge.I.speak(_speech(shot, fb));
    notifyListeners();
    if (s.state == 'running' && s.mode.totalShots > 0 && s.counted >= s.mode.totalShots) {
      s.state = 'ending';
    }
    _afterShot();
  }

  void _afterShot() {
    final s = session;
    if (s != null && s.state == 'ending' && pending == 0) _finish();
  }

  String _speech(Shot s, ShotFeedback fb) {
    var t = 'Hız ${s.speedKmh.round()}, spin ${s.spinRps.round()}';
    if (fb.hit != null) t += fb.hit! ? ', tamam' : ', olmadı';
    return t;
  }

  SessionRecord _summary(String id, String player, String mode, String title, double? target, int start, int end, List<Shot> all,
      int counted, int points, String state) {
    final c = all.where((s) => s.counted).toList();
    final rps = c.map((s) => s.spinRps).toList();
    final spd = c.map((s) => s.speedKmh).where((v) => v > 0).toList();
    double? mean(List<double> x) => x.isEmpty ? null : x.reduce((a, b) => a + b) / x.length;
    double? sd;
    if (rps.length >= 2) {
      final m = mean(rps)!;
      sd = sqrt(rps.map((v) => (v - m) * (v - m)).reduce((a, b) => a + b) / (rps.length - 1));
    }
    return SessionRecord(
        id: id,
        player: player,
        mode: mode,
        modeTitle: title,
        target: target,
        start: start,
        end: end,
        points: points,
        shots: counted,
        measured: all.length,
        avgRps: mean(rps),
        maxRps: rps.isEmpty ? null : rps.reduce(max),
        avgSpeed: mean(spd),
        spinStd: sd,
        state: state);
  }

  void _finish() {
    _endTimer?.cancel();
    final s = session;
    if (s == null || s.state == 'ended') return;
    s.state = 'ended';
    final rec = _summary(s.id, s.player, s.mode.id, s.mode.title, s.mode.target, s.start, DateTime.now().millisecondsSinceEpoch,
        s.shots, s.counted, s.points, 'ended');
    lastSummary = rec;
    store.putSessions([rec]);
    rev++;
    _broadcast({'t': 'session_end', 'rev': rev, 'summary': rec.toJson()});
    _bump();
    if (Settings.voice) Bridge.I.speak('${s.mode.title} bitti. Puan ${s.points}');
  }

  // ---------------------------------------------------------------- kalibrasyon durumu
  void setCalibrated({required double rms, required double camH, required double ballR, required double ballScale}) {
    calib
      ..table = true
      ..ball = true
      ..valid = true
      ..rms = rms
      ..camH = camH
      ..ballR = ballR
      ..ballScale = ballScale;
    if (session?.state == 'paused') session!.state = 'running';
    _setStatus('Kalibrasyon tamam. Ölçüme hazır.');
    _bump();
  }

  /// Kamera oynadı / ışık değişti / kesinti: ölçüm geçersiz, seans duraklar (biten seans değil).
  void cameraInvalid(String message) {
    calib.valid = false;
    if (session?.state == 'running') session!.state = 'paused';
    _setStatus(message);
    _bump();
  }

  /// Yeniden kalibrasyona başlarken (arka plan baştan alınacak).
  void beginRecalibration() {
    calib
      ..table = false
      ..ball = false
      ..valid = false;
    if (session?.state == 'running') session!.state = 'paused';
    _bump();
  }

  void setHalf(String h) {
    calib.half = h;
    Settings.half = h;
    _bump();
  }
}
