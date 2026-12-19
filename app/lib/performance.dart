import 'dart:math';
import 'models.dart';

/// Sporcu performans değerlendirmesi (prototype/performance.py ile birebir; orada testli).
/// - Spin istatistiklerine yalnız güvenilir ölçümler girer.
/// - Servis ve diğer vuruşlar karışmaz.
/// - Dönem karşılaştırması aynı uzunlukta ardışık iki pencereyle.
/// - Bir pencerede 10'dan az uygun vuruş varsa değer gösterilmez (null = "yetersiz veri").
const int minShots = 10;

enum Kind { all, serve, stroke }

class Metrics {
  final int shots, reliable;
  final bool enough;
  final double? avgSpin, p90Spin, maxSpin, avgSpeed, spinSd, serveHit;
  const Metrics(
      {required this.shots,
      required this.reliable,
      required this.enough,
      this.avgSpin,
      this.p90Spin,
      this.maxSpin,
      this.avgSpeed,
      this.spinSd,
      this.serveHit});
}

double? _mean(List<double> x) => x.isEmpty ? null : x.reduce((a, b) => a + b) / x.length;

double? _std(List<double> x) {
  if (x.length < 2) return null;
  final m = _mean(x)!;
  return sqrt(x.map((v) => (v - m) * (v - m)).reduce((a, b) => a + b) / (x.length - 1));
}

double? _pct(List<double> x, double q) {
  if (x.isEmpty) return null;
  final s = [...x]..sort();
  final k = (s.length - 1) * q;
  final f = k.floor(), c = k.ceil();
  return f == c ? s[f] : s[f] + (s[c] - s[f]) * (k - f);
}

List<Shot> window(List<Shot> shots, String player, DateTime start, DateTime end, [Kind kind = Kind.all]) {
  final a = start.millisecondsSinceEpoch, b = end.millisecondsSinceEpoch;
  return shots.where((s) {
    if (s.player != player || s.time < a || s.time >= b) return false;
    if (kind == Kind.serve) return s.mode == 'serve';
    if (kind == Kind.stroke) return s.mode != 'serve';
    return true;
  }).toList();
}

Metrics metrics(List<Shot> rows) {
  final spin = rows.where((s) => s.reliable).map((s) => s.spinRps).toList();
  final speed = rows.where((s) => s.speedKmh > 0).map((s) => s.speedKmh).toList();
  final serves = rows.where((s) => s.mode == 'serve' && s.reliable && s.target != null).toList();
  final enough = spin.length >= minShots;
  return Metrics(
    shots: rows.length,
    reliable: spin.length,
    enough: enough,
    avgSpin: enough ? _mean(spin) : null,
    p90Spin: enough ? _pct(spin, 0.9) : null,
    maxSpin: spin.isEmpty ? null : spin.reduce(max),
    avgSpeed: speed.length >= minShots ? _mean(speed) : null,
    spinSd: enough ? _std(spin) : null,
    serveHit: serves.length >= minShots ? serves.where((s) => s.spinRps >= s.target!).length / serves.length : null,
  );
}

class Comparison {
  final Metrics cur, prev;
  const Comparison(this.cur, this.prev);
  double? _d(double? a, double? b) => a == null || b == null ? null : a - b;
  double? get dAvgSpin => _d(cur.avgSpin, prev.avgSpin);
  double? get dP90 => _d(cur.p90Spin, prev.p90Spin);
  double? get dSpeed => _d(cur.avgSpeed, prev.avgSpeed);
  double? get dSd => _d(cur.spinSd, prev.spinSd);
  double? get dHit => _d(cur.serveHit, prev.serveHit);
}

Comparison compare(List<Shot> shots, String player, DateTime now, int days, [Kind kind = Kind.all]) {
  final d = Duration(days: days);
  return Comparison(metrics(window(shots, player, now.subtract(d), now, kind)),
      metrics(window(shots, player, now.subtract(d * 2), now.subtract(d), kind)));
}

/// Haftalık eğilim (eskiden yeniye): her hafta (ortalama, üst %10); yetersiz haftada null.
List<(double?, double?)> weekly(List<Shot> shots, String player, DateTime now, int weeks, [Kind kind = Kind.all]) {
  final out = <(double?, double?)>[];
  for (var w = weeks; w >= 1; w--) {
    final m = metrics(window(shots, player, now.subtract(Duration(days: 7 * w)), now.subtract(Duration(days: 7 * (w - 1))), kind));
    out.add((m.avgSpin, m.p90Spin));
  }
  return out;
}

class Records {
  final Shot? maxSpin, maxSpeed;
  const Records(this.maxSpin, this.maxSpeed);
}

Records records(List<Shot> shots, String player) {
  Shot? bs, bf;
  for (final s in shots) {
    if (s.player != player) continue;
    if (s.reliable && (bs == null || s.spinRps > bs.spinRps)) bs = s;
    if (bf == null || s.speedKmh > bf.speedKmh) bf = s;
  }
  return Records(bs, bf);
}

/// Spin türü dağılımı (güvenilir vuruşlar): tür -> adet.
Map<String, int> spinTypes(List<Shot> rows) {
  final m = <String, int>{};
  for (final s in rows.where((s) => s.reliable)) {
    m[s.spinType] = (m[s.spinType] ?? 0) + 1;
  }
  return m;
}

/// Hedefe ulaşma tahmini: son 4 haftanın eğimiyle kaç hafta (ulaşılmıyorsa null).
int? weeksToGoal(List<(double?, double?)> wk, double goal) {
  final pts = <(int, double)>[];
  for (var i = 0; i < wk.length; i++) {
    final v = wk[i].$1;
    if (v != null) pts.add((i, v));
  }
  if (pts.length < 3) return null;
  final last = pts.sublist(max(0, pts.length - 4));
  final n = last.length;
  final mx = last.map((p) => p.$1).reduce((a, b) => a + b) / n, my = last.map((p) => p.$2).reduce((a, b) => a + b) / n;
  var sxy = 0.0, sxx = 0.0;
  for (final p in last) {
    sxy += (p.$1 - mx) * (p.$2 - my);
    sxx += (p.$1 - mx) * (p.$1 - mx);
  }
  if (sxx == 0) return null;
  final slope = sxy / sxx;
  final cur = last.last.$2;
  if (cur >= goal) return 0;
  if (slope <= 0.05) return null;
  return ((goal - cur) / slope).ceil();
}
