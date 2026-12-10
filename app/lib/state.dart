import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

class AppState extends ChangeNotifier {
  static final AppState I = AppState._();
  AppState._();

  late SharedPreferences _p;
  List<Player> players = [];
  String currentId = '';
  bool voice = true;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final raw = _p.getString('players');
    if (raw != null) {
      players = (jsonDecode(raw) as List).map((e) => Player.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    }
    if (players.isEmpty) players = [Player('p1', 'Oyuncu 1')];
    currentId = _p.getString('current') ?? players.first.id;
    if (!players.any((p) => p.id == currentId)) currentId = players.first.id;
    voice = _p.getBool('voice') ?? true;
    await _savePlayers();
  }

  Player get current => players.firstWhere((p) => p.id == currentId);

  Future<void> _savePlayers() async {
    await _p.setString('players', jsonEncode(players.map((e) => e.toJson()).toList()));
    await _p.setString('current', currentId);
  }

  Future<void> setCurrent(String id) async {
    currentId = id;
    await _savePlayers();
    notifyListeners();
  }

  Future<void> addPlayer(String name) async {
    final id = 'p${DateTime.now().millisecondsSinceEpoch}';
    players.add(Player(id, name.trim().isEmpty ? 'Oyuncu ${players.length + 1}' : name.trim()));
    currentId = id;
    await _savePlayers();
    notifyListeners();
  }

  Future<void> renamePlayer(String id, String name) async {
    players.firstWhere((p) => p.id == id).name = name.trim();
    await _savePlayers();
    notifyListeners();
  }

  Future<void> deletePlayer(String id) async {
    if (players.length <= 1) return;
    players.removeWhere((p) => p.id == id);
    await _p.remove('shots_$id');
    await _p.remove('sessions_$id');
    if (currentId == id) currentId = players.first.id;
    await _savePlayers();
    notifyListeners();
  }

  Future<void> setVoice(bool v) async {
    voice = v;
    await _p.setBool('voice', v);
    notifyListeners();
  }

  List<Shot> shots([String? pid]) {
    final raw = _p.getString('shots_${pid ?? currentId}');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => Shot.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> addShot(Shot s) async {
    final list = shots();
    list.add(s);
    final cut = list.length > 2000 ? list.sublist(list.length - 2000) : list;
    await _p.setString('shots_$currentId', jsonEncode(cut.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<void> clearShots() async {
    await _p.remove('shots_$currentId');
    await _p.remove('sessions_$currentId');
    notifyListeners();
  }

  List<SessionRecord> sessions([String? pid]) {
    final raw = _p.getString('sessions_${pid ?? currentId}');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => SessionRecord.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> addSession(SessionRecord r) async {
    final list = sessions();
    list.add(r);
    final cut = list.length > 300 ? list.sublist(list.length - 300) : list;
    await _p.setString('sessions_$currentId', jsonEncode(cut.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  /// CSV (panoya kopyalamak için).
  String exportCsv() {
    final b = StringBuffer('zaman,mod,hiz_kmh,spin_rps,ust_alt_rpm,yan_rpm,gyro_rpm,spin_etkisi,guc,dusus_u_cm,dusus_v_cm,ag_ustu_cm\n');
    for (final s in shots()) {
      b.writeln([
        s.time.toIso8601String(),
        s.mode,
        s.speedKmh.toStringAsFixed(1),
        s.spinRps.toStringAsFixed(1),
        s.topspinRpm.round(),
        s.sidespinRpm.round(),
        s.gyroRpm.round(),
        s.spinEffect.toStringAsFixed(2),
        s.power.toStringAsFixed(1),
        s.bounced ? (s.bounceU * 100).toStringAsFixed(0) : '',
        s.bounced ? (s.bounceV * 100).toStringAsFixed(0) : '',
        s.crossedNet ? (s.netClear * 100).toStringAsFixed(0) : '',
      ].join(','));
    }
    return b.toString();
  }
}
