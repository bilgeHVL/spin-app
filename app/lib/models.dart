import 'dart:math';

const double tableLength = 2.74, tableWidth = 1.525, netU = 1.37;

/// 240 fps'te güvenilir ölçülen en yüksek spin (≈100°/kare). Üstü kaydedilir ama puanlanmaz.
const double maxReliableRps = 65.0;

final _rnd = Random.secure();
String newId([String prefix = '']) {
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = List.generate(6, (_) => _rnd.nextInt(36).toRadixString(36)).join();
  return '$prefix$t$r';
}

double _d(Object? v) => (v as num?)?.toDouble() ?? 0.0;
double? _dn(Object? v) => (v as num?)?.toDouble();
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
List<double> _dl(Object? v) => v is List ? v.map((e) => (e as num).toDouble()).toList() : const [];

double _r(double v, [int p = 3]) {
  final k = pow(10, p).toDouble();
  return (v * k).roundToDouble() / k;
}

class Player {
  final String id;
  String name;
  String hand; // 'Sağ' | 'Sol'
  double? goalRps;
  int? goalDate; // ms
  bool archived;
  final int created;
  Player({required this.id, required this.name, this.hand = 'Sağ', this.goalRps, this.goalDate, this.archived = false, int? created})
      : created = created ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'hand': hand, 'goalRps': goalRps, 'goalDate': goalDate, 'archived': archived, 'created': created};
  factory Player.fromJson(Map j) => Player(
      id: j['id'] as String,
      name: (j['name'] as String?) ?? 'Sporcu',
      hand: (j['hand'] as String?) ?? 'Sağ',
      goalRps: _dn(j['goalRps']),
      goalDate: (j['goalDate'] as num?)?.toInt(),
      archived: j['archived'] == true,
      created: (j['created'] as num?)?.toInt());
  String get initial => name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();
}

/// Tek vuruş. Telefonda üretilir; seq telefonun kalıcı sıra numarasıdır (geçmiş senkronu için).
class Shot {
  final String id;
  final int seq;
  final int time; // ms
  final String player, session, mode;
  final double? target;
  final double speedKmh, topspinRpm, sidespinRpm, gyroRpm, totalRpm;
  final bool reliable, counted, hasTable, bounced, inTable, crossedNet;
  final double bounceU, bounceV, netClear, maxH;
  final List<double> trajU, trajH;
  final String feedback;
  final bool? hit;

  const Shot({
    required this.id,
    required this.seq,
    required this.time,
    required this.player,
    required this.session,
    required this.mode,
    this.target,
    required this.speedKmh,
    required this.topspinRpm,
    required this.sidespinRpm,
    required this.gyroRpm,
    required this.totalRpm,
    required this.reliable,
    required this.counted,
    required this.hasTable,
    required this.bounced,
    required this.inTable,
    required this.crossedNet,
    required this.bounceU,
    required this.bounceV,
    required this.netClear,
    required this.maxH,
    this.trajU = const [],
    this.trajH = const [],
    this.feedback = '',
    this.hit,
  });

  /// Doğal katmandan gelen ölçüm. Güvenilirlik: çekirdeğin kararı ve 65 rps sınırı birlikte.
  static Shot fromNative(Map m,
      {required String player, required String session, required String mode, double? target, required int seq}) {
    final total = _d(m['totalRpm']);
    return Shot(
      id: newId('s'),
      seq: seq,
      time: DateTime.now().millisecondsSinceEpoch,
      player: player,
      session: session,
      mode: mode,
      target: target,
      speedKmh: _d(m['speedKmh']),
      topspinRpm: _d(m['topspinRpm']),
      sidespinRpm: _d(m['sidespinRpm']),
      gyroRpm: _d(m['gyroRpm']),
      totalRpm: total,
      reliable: m['reliable'] == true && total / 60.0 <= maxReliableRps,
      counted: false,
      hasTable: m['hasTable'] == true,
      bounced: m['bounced'] == true,
      inTable: m['inTable'] == true,
      crossedNet: m['crossedNet'] == true,
      bounceU: _d(m['bounceU']),
      bounceV: _d(m['bounceV']),
      netClear: _d(m['netClear']),
      maxH: _d(m['maxH']),
      trajU: _dl(m['trajU']),
      trajH: _dl(m['trajH']),
    );
  }

  Shot copyWith({bool? counted, String? feedback, bool? hit}) => Shot(
        id: id,
        seq: seq,
        time: time,
        player: player,
        session: session,
        mode: mode,
        target: target,
        speedKmh: speedKmh,
        topspinRpm: topspinRpm,
        sidespinRpm: sidespinRpm,
        gyroRpm: gyroRpm,
        totalRpm: totalRpm,
        reliable: reliable,
        counted: counted ?? this.counted,
        hasTable: hasTable,
        bounced: bounced,
        inTable: inTable,
        crossedNet: crossedNet,
        bounceU: bounceU,
        bounceV: bounceV,
        netClear: netClear,
        maxH: maxH,
        trajU: trajU,
        trajH: trajH,
        feedback: feedback ?? this.feedback,
        hit: hit ?? this.hit,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'q': seq,
        't': time,
        'p': player,
        'ss': session,
        'm': mode,
        'tg': target,
        'sp': _r(speedKmh, 2),
        'tp': _r(topspinRpm, 1),
        'sd': _r(sidespinRpm, 1),
        'gy': _r(gyroRpm, 1),
        'tt': _r(totalRpm, 1),
        'ok': reliable,
        'c': counted,
        'ht': hasTable,
        'bo': bounced,
        'it': inTable,
        'cn': crossedNet,
        'u': _r(bounceU),
        'v': _r(bounceV),
        'nc': _r(netClear),
        'mh': _r(maxH),
        'tu': trajU.map((e) => _r(e)).toList(),
        'th': trajH.map((e) => _r(e)).toList(),
        'fb': feedback,
        'hit': hit,
      };

  factory Shot.fromJson(Map j) => Shot(
        id: j['id'] as String,
        seq: _i(j['q']),
        time: _i(j['t']),
        player: (j['p'] as String?) ?? '',
        session: (j['ss'] as String?) ?? '',
        mode: (j['m'] as String?) ?? 'open',
        target: _dn(j['tg']),
        speedKmh: _d(j['sp']),
        topspinRpm: _d(j['tp']),
        sidespinRpm: _d(j['sd']),
        gyroRpm: _d(j['gy']),
        totalRpm: _d(j['tt']),
        reliable: j['ok'] == true,
        counted: j['c'] == true,
        hasTable: j['ht'] == true,
        bounced: j['bo'] == true,
        inTable: j['it'] == true,
        crossedNet: j['cn'] == true,
        bounceU: _d(j['u']),
        bounceV: _d(j['v']),
        netClear: _d(j['nc']),
        maxH: _d(j['mh']),
        trajU: _dl(j['tu']),
        trajH: _dl(j['th']),
        feedback: (j['fb'] as String?) ?? '',
        hit: j['hit'] as bool?,
      );

  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(time);

  /// Toplam spin, saniyedeki devir (rps).
  double get spinRps => totalRpm / 60.0;

  /// Spin etkisi = spin(rps) / (hız(km/s) * 2.21). 1 = nötr, >1.4 spinli, <0.4 hızlı.
  double get spinEffect => speedKmh <= 0 ? 0.0 : spinRps / (speedKmh * 2.21);

  /// Güç = hız + spin'in km/s karşılığı (dönüşüm katsayısı varsayım: 2.21 rps = 1 km/s).
  double get power => speedKmh + spinRps / 2.21;

  String get effectLabel => spinEffect > 1.4 ? 'spinli' : (spinEffect < 0.4 ? 'hızlı' : 'nötr');

  /// Baskın spin türü. Üst/alt: topspin bileşeninin işareti (pozitif = üst spin).
  String get spinType {
    final a = topspinRpm.abs(), s = sidespinRpm.abs(), g = gyroRpm.abs();
    if (a >= s && a >= g) return topspinRpm >= 0 ? 'Üst spin' : 'Alt spin';
    if (s >= g) return 'Yan spin';
    return 'Gyro';
  }
}

class SessionRecord {
  final String id, player, mode, modeTitle;
  final double? target;
  final int start, end;
  final int points, shots, measured;
  final double? avgRps, maxRps, avgSpeed, spinStd;
  final String state; // 'ended' | 'aborted'
  const SessionRecord({
    required this.id,
    required this.player,
    required this.mode,
    required this.modeTitle,
    this.target,
    required this.start,
    required this.end,
    required this.points,
    required this.shots,
    required this.measured,
    this.avgRps,
    this.maxRps,
    this.avgSpeed,
    this.spinStd,
    this.state = 'ended',
  });
  Map<String, dynamic> toJson() => {
        'id': id,
        'p': player,
        'm': mode,
        'mt': modeTitle,
        'tg': target,
        'st': start,
        'en': end,
        'pt': points,
        'n': shots,
        'nm': measured,
        'ar': avgRps,
        'mr': maxRps,
        'as': avgSpeed,
        'sd': spinStd,
        'state': state,
      };
  factory SessionRecord.fromJson(Map j) => SessionRecord(
        id: j['id'] as String,
        player: (j['p'] as String?) ?? '',
        mode: (j['m'] as String?) ?? 'open',
        modeTitle: (j['mt'] as String?) ?? '',
        target: _dn(j['tg']),
        start: _i(j['st']),
        end: _i(j['en']),
        points: _i(j['pt']),
        shots: _i(j['n']),
        measured: _i(j['nm']),
        avgRps: _dn(j['ar']),
        maxRps: _dn(j['mr']),
        avgSpeed: _dn(j['as']),
        spinStd: _dn(j['sd']),
        state: (j['state'] as String?) ?? 'ended',
      );
  DateTime get startTime => DateTime.fromMillisecondsSinceEpoch(start);
}

class Note {
  final String id, player, session, text;
  final int time;
  const Note({required this.id, required this.player, required this.session, required this.text, required this.time});
  Map<String, dynamic> toJson() => {'id': id, 'p': player, 'ss': session, 'tx': text, 't': time};
  factory Note.fromJson(Map j) => Note(
      id: j['id'] as String,
      player: (j['p'] as String?) ?? '',
      session: (j['ss'] as String?) ?? '',
      text: (j['tx'] as String?) ?? '',
      time: _i(j['t']));
}
