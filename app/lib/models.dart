class Player {
  final String id;
  String name;
  Player(this.id, this.name);
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory Player.fromJson(Map<String, dynamic> j) => Player(j['id'] as String, j['name'] as String);
}

class Shot {
  final DateTime time;
  final String mode;
  final double speedKmh, topspinRpm, sidespinRpm, gyroRpm, totalRpm;
  final bool reliable, hasTable, bounced, inTable, crossedNet;
  final double bounceU, bounceV, netClear, maxH;

  const Shot({
    required this.time,
    required this.mode,
    required this.speedKmh,
    required this.topspinRpm,
    required this.sidespinRpm,
    required this.gyroRpm,
    required this.totalRpm,
    required this.reliable,
    required this.hasTable,
    required this.bounced,
    required this.inTable,
    required this.crossedNet,
    required this.bounceU,
    required this.bounceV,
    required this.netClear,
    required this.maxH,
  });

  factory Shot.fromEvent(Map m, String mode) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0.0;
    bool b(String k) => m[k] == true;
    return Shot(
      time: DateTime.now(),
      mode: mode,
      speedKmh: d('speedKmh'),
      topspinRpm: d('topspinRpm'),
      sidespinRpm: d('sidespinRpm'),
      gyroRpm: d('gyroRpm'),
      totalRpm: d('totalRpm'),
      reliable: b('reliable'),
      hasTable: b('hasTable'),
      bounced: b('bounced'),
      inTable: b('inTable'),
      crossedNet: b('crossedNet'),
      bounceU: d('bounceU'),
      bounceV: d('bounceV'),
      netClear: d('netClear'),
      maxH: d('maxH'),
    );
  }

  Map<String, dynamic> toJson() => {
        't': time.millisecondsSinceEpoch,
        'm': mode,
        'sp': speedKmh,
        'tp': topspinRpm,
        'sd': sidespinRpm,
        'gy': gyroRpm,
        'tt': totalRpm,
        'ok': reliable,
        'ht': hasTable,
        'bo': bounced,
        'it': inTable,
        'cn': crossedNet,
        'u': bounceU,
        'v': bounceV,
        'nc': netClear,
        'mh': maxH,
      };

  factory Shot.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0.0;
    bool b(String k) => j[k] == true;
    return Shot(
      time: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
      mode: (j['m'] as String?) ?? 'open',
      speedKmh: d('sp'),
      topspinRpm: d('tp'),
      sidespinRpm: d('sd'),
      gyroRpm: d('gy'),
      totalRpm: d('tt'),
      reliable: b('ok'),
      hasTable: b('ht'),
      bounced: b('bo'),
      inTable: b('it'),
      crossedNet: b('cn'),
      bounceU: d('u'),
      bounceV: d('v'),
      netClear: d('nc'),
      maxH: d('mh'),
    );
  }

  /// Toplam spin, saniyedeki devir (rps).
  double get spinRps => totalRpm / 60.0;

  /// Spin etkisi = spin(rps) / (hız(km/s) * 2.21). 1 = nötr, >1.4 spinli, <0.4 hızlı (Spinsight yardım sayfasındaki tanım).
  double get spinEffect => speedKmh <= 0 ? 0.0 : spinRps / (speedKmh * 2.21);

  /// Güç = hız + spin'in km/s karşılığı. Spinsight dönüştürme katsayısını yayınlamıyor; spin etkisindeki 2.21 rps/(km/s)
  /// oranı kullanıldı (varsayım).
  double get power => speedKmh + spinRps / 2.21;

  String get effectLabel => spinEffect > 1.4 ? 'Spinli' : (spinEffect < 0.4 ? 'Hızlı' : 'Nötr');

  String get spinType {
    final a = topspinRpm.abs(), s = sidespinRpm.abs(), g = gyroRpm.abs();
    if (a >= s && a >= g) return topspinRpm >= 0 ? 'Üst spin' : 'Alt spin';
    if (s >= g) return sidespinRpm >= 0 ? 'Yan spin ↺' : 'Yan spin ↻';
    return 'Gyro';
  }
}

class SessionRecord {
  final DateTime time;
  final String mode, modeTitle;
  final int points, shots;
  final double avgRps, maxRps, avgSpeed, spinStd;
  const SessionRecord({
    required this.time,
    required this.mode,
    required this.modeTitle,
    required this.points,
    required this.shots,
    required this.avgRps,
    required this.maxRps,
    required this.avgSpeed,
    required this.spinStd,
  });
  Map<String, dynamic> toJson() => {
        't': time.millisecondsSinceEpoch,
        'm': mode,
        'mt': modeTitle,
        'p': points,
        'n': shots,
        'ar': avgRps,
        'mr': maxRps,
        'as': avgSpeed,
        'sd': spinStd,
      };
  factory SessionRecord.fromJson(Map<String, dynamic> j) => SessionRecord(
        time: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        mode: j['m'] as String,
        modeTitle: j['mt'] as String,
        points: (j['p'] as num).toInt(),
        shots: (j['n'] as num).toInt(),
        avgRps: (j['ar'] as num).toDouble(),
        maxRps: (j['mr'] as num).toDouble(),
        avgSpeed: (j['as'] as num).toDouble(),
        spinStd: (j['sd'] as num).toDouble(),
      );
}
