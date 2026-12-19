import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

/// Cihaz ayarları (küçük değerler).
class Settings {
  static late SharedPreferences _p;
  static Future<void> load() async => _p = await SharedPreferences.getInstance();

  static String get role => _p.getString('role') ?? '';
  static set role(String v) => _p.setString('role', v);

  /// Ölçüm telefonunun eşleşme kodu: kalıcı (her açılışta değişirse kayıtlı tabletler bağlanamaz).
  static String get code {
    var c = _p.getString('code');
    if (c == null || c.length != 4) {
      c = (1000 + Random.secure().nextInt(9000)).toString();
      _p.setString('code', c);
    }
    return c;
  }

  static void newCode() => _p.remove('code');

  static bool get voice => _p.getBool('voice_$role') ?? (role == 'display');
  static set voice(bool v) => _p.setBool('voice_$role', v);

  static String get half => _p.getString('half') ?? 'player';
  static set half(String v) => _p.setString('half', v);

  static String get deviceName => _p.getString('deviceName') ?? '';
  static set deviceName(String v) => _p.setString('deviceName', v);

  /// Ekran cihazı: son bağlanılan ölçüm telefonunun adı ve kodu (otomatik yeniden bağlanma).
  static String get lastPhone => _p.getString('lastPhone') ?? '';
  static set lastPhone(String v) => _p.setString('lastPhone', v);
  static String get lastCode => _p.getString('lastCode') ?? '';
  static set lastCode(String v) => _p.setString('lastCode', v);

  /// Son kalibrasyon dokunuşları (yeni karede önerilir, kullanıcı onaylar).
  static String get lastTaps => _p.getString('lastTaps') ?? '';
  static set lastTaps(String v) => _p.setString('lastTaps', v);

  static double get iso => _p.getDouble('iso') ?? 0.6;
  static set iso(double v) => _p.setDouble('iso', v);
}

/// Kalıcı kayıt: sporcular, vuruşlar, seanslar, notlar. Ölçüm telefonunda asıl kayıt, ekran cihazında kopya.
/// Vuruş/seans/not dosyaları satır başına bir JSON (yalnız ekleme): yarıda kalan yazma tek satırı bozar, gerisi okunur.
class Store extends ChangeNotifier {
  static final Store I = Store._();
  Store._();

  late Directory _dir; // iç kayıt: uygulama destek klasörü (Dosyalar'da görünmez, yanlışlıkla silinmez)
  late Directory _exportDir; // dışa aktarma: Belgeler (iPhone'da Dosyalar › Spin Ölçer, Windows'ta Belgeler)
  final Map<String, Player> _players = {};
  final List<Shot> _shots = [];
  final Set<String> _shotIds = {};
  final Map<String, SessionRecord> _sessions = {};
  final Map<String, Note> _notes = {};
  Future<void> _q = Future.value();
  bool loaded = false;

  File _f(String n) => File('${_dir.path}/$n');

  Future<void> load() async {
    _dir = await getApplicationSupportDirectory();
    await _dir.create(recursive: true);
    _exportDir = await getApplicationDocumentsDirectory();
    final pf = _f('players.json');
    if (await pf.exists()) {
      try {
        for (final e in jsonDecode(await pf.readAsString()) as List) {
          final p = Player.fromJson(e as Map);
          _players[p.id] = p;
        }
      } catch (e) {
        debugPrint('players.json okunamadı: $e');
      }
    }
    for (final j in await _readLines('shots.jsonl')) {
      final s = Shot.fromJson(j);
      if (_shotIds.add(s.id)) _shots.add(s);
    }
    _shots.sort((a, b) => a.time.compareTo(b.time));
    for (final j in await _readLines('sessions.jsonl')) {
      final r = SessionRecord.fromJson(j);
      _sessions[r.id] = r; // sonraki satır öncekini günceller
    }
    for (final j in await _readLines('notes.jsonl')) {
      final n = Note.fromJson(j);
      _notes[n.id] = n;
    }
    loaded = true;
    notifyListeners();
  }

  Future<List<Map>> _readLines(String name) async {
    final f = _f(name);
    if (!await f.exists()) return const [];
    final out = <Map>[];
    for (final line in await f.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        out.add(jsonDecode(line) as Map);
      } catch (_) {
        // yarıda kalmış son satır: atla
      }
    }
    return out;
  }

  /// Yazmaları sıraya al: iki ekleme iç içe geçmesin.
  Future<void> _enqueue(Future<void> Function() job) {
    final next = _q.then((_) => job()).catchError((Object e) => debugPrint('kayıt hatası: $e'));
    _q = next;
    return next;
  }

  Future<void> _append(String name, List<Map<String, dynamic>> rows) => _enqueue(() async {
        if (rows.isEmpty) return;
        final sink = _f(name).openWrite(mode: FileMode.append);
        for (final r in rows) {
          sink.writeln(jsonEncode(r));
        }
        await sink.flush();
        await sink.close();
      });

  Future<void> _writeAtomic(String name, String content) => _enqueue(() async {
        final tmp = _f('$name.tmp');
        await tmp.writeAsString(content, flush: true);
        await tmp.rename(_f(name).path);
      });

  // ---- sporcular
  List<Player> get players => _players.values.where((p) => !p.archived).toList()..sort((a, b) => a.created.compareTo(b.created));
  List<Player> get allPlayers => _players.values.toList();
  Player? player(String id) => _players[id];
  String playerName(String id) => _players[id]?.name ?? 'Sporcu';

  Future<void> putPlayer(Player p) async {
    _players[p.id] = p;
    await _writeAtomic('players.json', jsonEncode(_players.values.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  /// Ekran cihazı: telefondaki listeyi olduğu gibi al.
  Future<void> replacePlayers(List<Player> list) async {
    _players
      ..clear()
      ..addEntries(list.map((p) => MapEntry(p.id, p)));
    await _writeAtomic('players.json', jsonEncode(list.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  // ---- vuruşlar
  List<Shot> get shots => List.unmodifiable(_shots);
  List<Shot> shotsOf(String pid) => _shots.where((s) => s.player == pid).toList();
  List<Shot> shotsOfSession(String sid) => _shots.where((s) => s.session == sid).toList();
  int get maxSeq => _shots.fold(0, (m, s) => max(m, s.seq));

  /// 1..n arası kesintisiz sahip olunan en büyük sıra numarası (ekran cihazı senkronu bundan sonrasını ister).
  int get contiguousSeq {
    final seqs = _shots.map((s) => s.seq).where((q) => q > 0).toList()..sort();
    var n = 0;
    for (final q in seqs) {
      if (q == n + 1) {
        n = q;
      } else if (q > n + 1) {
        break;
      }
    }
    return n;
  }

  Future<void> addShot(Shot s) => mergeShots([s]);

  /// Kimliğe göre birleştir: aynı vuruş iki kez gelirse bir kez kaydedilir.
  Future<void> mergeShots(List<Shot> list) async {
    final fresh = <Shot>[];
    for (final s in list) {
      if (_shotIds.add(s.id)) fresh.add(s);
    }
    if (fresh.isEmpty) return;
    _shots.addAll(fresh);
    _shots.sort((a, b) => a.time.compareTo(b.time));
    await _append('shots.jsonl', fresh.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  List<Shot> shotsAfterSeq(int since) => _shots.where((s) => s.seq > since).toList()..sort((a, b) => a.seq.compareTo(b.seq));

  // ---- seanslar
  List<SessionRecord> get sessions => _sessions.values.toList()..sort((a, b) => b.start.compareTo(a.start));
  List<SessionRecord> sessionsOf(String pid) => sessions.where((s) => s.player == pid).toList();
  SessionRecord? session(String id) => _sessions[id];

  Future<void> putSessions(List<SessionRecord> list) async {
    final changed = <SessionRecord>[];
    for (final r in list) {
      final old = _sessions[r.id];
      if (old == null || jsonEncode(old.toJson()) != jsonEncode(r.toJson())) {
        _sessions[r.id] = r;
        changed.add(r);
      }
    }
    if (changed.isEmpty) return;
    await _append('sessions.jsonl', changed.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // ---- notlar
  List<Note> notesOf(String pid) => _notes.values.where((n) => n.player == pid).toList()..sort((a, b) => b.time.compareTo(a.time));
  List<Note> get notes => _notes.values.toList();

  Future<void> putNotes(List<Note> list) async {
    final fresh = list.where((n) => !_notes.containsKey(n.id)).toList();
    if (fresh.isEmpty) return;
    for (final n in fresh) {
      _notes[n.id] = n;
    }
    await _append('notes.jsonl', fresh.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  // ---- dışa aktarma
  String exportCsv([String? pid]) {
    final b = StringBuffer('zaman;sporcu;mod;seans;spin_rps;ust_alt_rpm;yan_rpm;gyro_rpm;hiz_kmh;spin_etkisi;guc;guvenilir;sayildi;dusus_u_cm;dusus_v_cm;ag_ustu_cm\n');
    for (final s in _shots) {
      if (pid != null && s.player != pid) continue;
      b.writeln([
        s.dateTime.toIso8601String(),
        playerName(s.player).replaceAll(';', ' '),
        s.mode,
        s.session,
        s.spinRps.toStringAsFixed(1),
        s.topspinRpm.round(),
        s.sidespinRpm.round(),
        s.gyroRpm.round(),
        s.speedKmh.toStringAsFixed(1),
        s.spinEffect.toStringAsFixed(2),
        s.power.toStringAsFixed(1),
        s.reliable ? 1 : 0,
        s.counted ? 1 : 0,
        s.bounced ? (s.bounceU * 100).round() : '',
        s.bounced ? (s.bounceV * 100).round() : '',
        s.crossedNet ? (s.netClear * 100).round() : '',
      ].join(';'));
    }
    return b.toString();
  }

  /// Tam yedek (JSON): sporcular, seanslar, notlar, vuruşlar.
  String exportJson() => jsonEncode({
        'v': 1,
        'at': DateTime.now().toIso8601String(),
        'players': _players.values.map((e) => e.toJson()).toList(),
        'sessions': _sessions.values.map((e) => e.toJson()).toList(),
        'notes': _notes.values.map((e) => e.toJson()).toList(),
        'shots': _shots.map((e) => e.toJson()).toList(),
      });

  Future<File> writeExport(String name, String content) async {
    final f = File('${_exportDir.path}/$name');
    await f.writeAsString(content, flush: true);
    return f;
  }
}
