import 'dart:math';
import 'package:flutter/material.dart';
import 'models.dart';
import 'modes.dart';
import 'theme.dart';

/// Spin göstergesi: 0–100 rps yay, hedef çizgisi, ortada top ve spin yönü oku.
class SpinDial extends StatelessWidget {
  final double? rps;
  final double? target;
  final String type;
  final bool counted;
  const SpinDial({super.key, this.rps, this.target, this.type = '', this.counted = true});
  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: _DialPainter(rps, target, type, counted),
      child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 40),
        Text(rps == null ? '—' : '${rps!.round()}', style: bigNum(72, color: counted ? C.text : C.orange)),
        Text(rps == null ? 'rps' : 'rps · ${(rps! * 60).round()} rpm', style: tMuted),
        const SizedBox(height: 6),
        Text(type.toUpperCase(), style: const TextStyle(color: C.orange, fontSize: 14, fontWeight: FontWeight.w600)),
      ])));
}

class _DialPainter extends CustomPainter {
  final double? rps, target;
  final String type;
  final bool counted;
  _DialPainter(this.rps, this.target, this.type, this.counted);
  static const a0 = 0.75 * pi, sweep = 1.5 * pi, maxV = 100.0;
  @override
  void paint(Canvas c, Size s) {
    final r = min(s.width, s.height) / 2 - 16;
    final o = Offset(s.width / 2, s.height / 2);
    final rect = Rect.fromCircle(center: o, radius: r);
    final bg = Paint()
      ..color = C.card2
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18
      ..strokeCap = StrokeCap.round;
    c.drawArc(rect, a0, sweep, false, bg);
    // güvenilir sınırın üstü (65–100): soluk turuncu bölge
    c.drawArc(rect, a0 + sweep * maxReliableRps / maxV, sweep * (1 - maxReliableRps / maxV), false,
        Paint()
          ..color = C.orange.withAlpha(60)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18);
    if (rps != null) {
      c.drawArc(rect, a0, sweep * (rps!.clamp(0, maxV) / maxV), false, bg..color = counted ? C.lime : C.orange);
    }
    if (target != null) {
      final a = a0 + sweep * (target!.clamp(0, maxV) / maxV);
      c.drawLine(o + Offset(cos(a), sin(a)) * (r - 16), o + Offset(cos(a), sin(a)) * (r + 14),
          Paint()
            ..color = C.text
            ..strokeWidth = 3);
    }
    // top ve spin yönü
    final bc = o + Offset(0, -r * 0.38);
    final br = r * 0.16;
    c.drawCircle(bc, br, Paint()..color = const Color(0xFFF4F6F8));
    final dark = Paint()..color = const Color(0xFF111111);
    c.drawArc(Rect.fromCircle(center: bc, radius: br), -pi / 2, pi / 2, true, dark);
    c.drawArc(Rect.fromCircle(center: bc, radius: br), pi / 2, pi / 2, true, dark);
    if (type.isNotEmpty && rps != null) {
      final ar = br + 10;
      final top = type.startsWith('Üst');
      final p = Paint()
        ..color = C.orange
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      if (type.startsWith('Yan')) {
        c.drawArc(Rect.fromCircle(center: bc, radius: ar), pi * 0.15, pi * 0.7, false, p);
      } else {
        // üst spin: ok topun üstünden ileri (saat yönü); alt spin: ters
        c.drawArc(Rect.fromCircle(center: bc, radius: ar), top ? -pi * 0.9 : pi * 0.6, pi * 0.6, false, p);
        final tipA = top ? -pi * 0.3 : pi * 1.2;
        final tip = bc + Offset(cos(tipA), sin(tipA)) * ar;
        c.drawCircle(tip, 3.5, Paint()..color = C.orange);
      }
    }
  }

  @override
  bool shouldRepaint(_DialPainter o) => o.rps != rps || o.target != target || o.type != type || o.counted != counted;
}

/// Bölmeli hız çubuğu (0–120 km/s).
class SpeedBar extends StatelessWidget {
  final double? kmh;
  const SpeedBar(this.kmh, {super.key});
  @override
  Widget build(BuildContext context) {
    final on = kmh == null ? 0 : (kmh!.clamp(0, 120) / 120 * 30).round();
    return Row(children: [
      for (var i = 0; i < 30; i++)
        Expanded(
            child: Container(
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: i < on ? C.blue : C.card2, borderRadius: BorderRadius.circular(3)))),
    ]);
  }
}

/// Yandan yörünge: masa çizgisi, ağ, top izi (u, h), sekme noktası, ağ üstü yükseklik.
class SideTrajectory extends CustomPainter {
  final Shot? shot;
  SideTrajectory(this.shot);
  @override
  void paint(Canvas c, Size s) {
    const hMax = 0.6;
    double x(double u) => 10 + (s.width - 20) * (u / tableLength);
    double y(double h) => s.height - 24 - (s.height - 40) * (h.clamp(-0.05, hMax) / hMax);
    c.drawLine(Offset(x(0), y(0)), Offset(x(tableLength), y(0)),
        Paint()
          ..color = C.blue
          ..strokeWidth = 6);
    c.drawLine(Offset(x(netU), y(0)), Offset(x(netU), y(0.1525)),
        Paint()
          ..color = C.text
          ..strokeWidth = 3);
    final sh = shot;
    if (sh == null || sh.trajU.length < 2) return;
    final dot = Paint()..color = C.lime;
    for (var i = 0; i < sh.trajU.length && i < sh.trajH.length; i++) {
      c.drawCircle(Offset(x(sh.trajU[i]), y(sh.trajH[i])), 3, dot);
    }
    if (sh.bounced) c.drawCircle(Offset(x(sh.bounceU), y(0.02)), 7, dot);
    if (sh.crossedNet) {
      final tp = TextPainter(
          text: TextSpan(text: 'ağ üstü ${(sh.netClear * 100).round()} cm', style: const TextStyle(color: C.orange, fontSize: 13)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(c, Offset(x(netU) + 8, y(0.1525) - 30));
    }
  }

  @override
  bool shouldRepaint(SideTrajectory o) => o.shot?.id != shot?.id;
}

/// Masa üstten: görünen yarı vurgulu, hedef hücre, düşüş noktaları (son vuruş belirgin).
class TableTop extends CustomPainter {
  final List<Shot> shots;
  final String half;
  final int? targetCell;
  final bool halfOnly;
  TableTop(this.shots, {this.half = 'player', this.targetCell, this.halfOnly = false});
  @override
  void paint(Canvas c, Size s) {
    final uLen = halfOnly ? netU : tableLength;
    final u0 = halfOnly ? halfStart(half) : 0.0;
    final k = min((s.width - 8) / uLen, (s.height - 8) / tableWidth);
    final w = uLen * k, h = tableWidth * k;
    final o = Offset((s.width - w) / 2, (s.height - h) / 2);
    Offset p(double u, double v) => o + Offset((u - u0) * k, v * k);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy, w, h), Paint()..color = C.table);
    if (!halfOnly) {
      final hs = halfStart(half);
      c.drawRect(Rect.fromPoints(p(hs, 0), p(hs + netU, tableWidth)), Paint()..color = Colors.white.withAlpha(18));
    }
    if (targetCell != null && targetCell! >= 0) {
      final col = targetCell! % 3, row = targetCell! ~/ 3;
      final us = halfStart(half) + col * netU / 3;
      c.drawRect(Rect.fromPoints(p(us, row * tableWidth / 2), p(us + netU / 3, (row + 1) * tableWidth / 2)),
          Paint()..color = C.lime.withAlpha(150));
    }
    final line = Paint()
      ..color = C.text
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    c.drawRect(Rect.fromLTWH(o.dx, o.dy, w, h), line);
    c.drawLine(p(u0, tableWidth / 2), p(u0 + uLen, tableWidth / 2), line..strokeWidth = 0.8);
    if (!halfOnly || half == 'player') {
      final nx = p(netU, 0).dx;
      c.drawLine(Offset(nx, o.dy - 4), Offset(nx, o.dy + h + 4),
          Paint()
            ..color = C.text
            ..strokeWidth = 3);
    }
    for (var i = 0; i < shots.length; i++) {
      final sh = shots[i];
      if (!sh.bounced) continue;
      final last = i == shots.length - 1;
      final inside = sh.inTable;
      c.drawCircle(p(sh.bounceU, sh.bounceV), last ? 7 : 5,
          Paint()..color = (inside ? C.lime : C.orange).withAlpha(last ? 255 : 110));
    }
  }

  @override
  bool shouldRepaint(TableTop o) => true;
}

/// Eğilim grafiği: haftalık ortalama (kesintili), üst %10, hedef çizgisi.
class TrendChart extends CustomPainter {
  final List<(double?, double?)> weeks;
  final double? goal;
  TrendChart(this.weeks, {this.goal});
  @override
  void paint(Canvas c, Size s) {
    final vals = [for (final w in weeks) ...[w.$1, w.$2]].whereType<double>().toList();
    if (goal != null) vals.add(goal!);
    final grid = Paint()..color = C.line;
    if (vals.isEmpty || weeks.length < 2) {
      final tp = TextPainter(text: const TextSpan(text: 'Henüz yeterli veri yok (haftada en az 10 güvenilir vuruş)', style: tMuted), textDirection: TextDirection.ltr)
        ..layout(maxWidth: s.width);
      tp.paint(c, Offset(0, s.height / 2 - 10));
      return;
    }
    var lo = vals.reduce(min) - 3, hi = vals.reduce(max) + 3;
    if (hi - lo < 6) hi = lo + 6;
    const left = 34.0;
    double x(int i) => left + (s.width - left - 8) * i / (weeks.length - 1);
    double y(double v) => 8 + (s.height - 30) * (hi - v) / (hi - lo);
    for (var k = 0; k < 3; k++) {
      final v = lo + (hi - lo) * (k + 0.5) / 3;
      c.drawLine(Offset(left, y(v)), Offset(s.width - 8, y(v)), grid);
      final tp = TextPainter(text: TextSpan(text: v.round().toString(), style: const TextStyle(color: C.muted, fontSize: 11)), textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(c, Offset(0, y(v) - 7));
    }
    if (goal != null) {
      final gy = y(goal!);
      for (var xx = left; xx < s.width - 8; xx += 11) {
        c.drawLine(Offset(xx, gy), Offset(min(xx + 6, s.width - 8), gy),
            Paint()
              ..color = C.text
              ..strokeWidth = 1.5);
      }
    }
    void series(double? Function((double?, double?)) f, Color col, double wdt, bool dots) {
      Path? path;
      final paint = Paint()
        ..color = col
        ..style = PaintingStyle.stroke
        ..strokeWidth = wdt
        ..strokeJoin = StrokeJoin.round;
      for (var i = 0; i < weeks.length; i++) {
        final v = f(weeks[i]);
        if (v == null) {
          if (path != null) c.drawPath(path, paint);
          path = null;
          // ölçüm olmayan hafta: gri sütun
          c.drawRect(Rect.fromCenter(center: Offset(x(i), s.height / 2 - 10), width: 14, height: s.height - 30), Paint()..color = C.card2);
          continue;
        }
        final pt = Offset(x(i), y(v));
        if (path == null) {
          path = Path()..moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
        if (dots) c.drawCircle(pt, 4, Paint()..color = col);
      }
      if (path != null) c.drawPath(path, paint);
    }

    series((w) => w.$2, C.blue, 2, false);
    series((w) => w.$1, C.lime, 3, true);
  }

  @override
  bool shouldRepaint(TrendChart o) => true;
}

class Sparkline extends CustomPainter {
  final List<double?> v;
  final Color color;
  Sparkline(this.v, this.color);
  @override
  void paint(Canvas c, Size s) {
    final xs = v.whereType<double>().toList();
    if (xs.length < 2) return;
    final lo = xs.reduce(min), hi = xs.reduce(max);
    final path = Path();
    var started = false;
    for (var i = 0; i < v.length; i++) {
      final val = v[i];
      if (val == null) continue;
      final pt = Offset(2 + (s.width - 4) * i / max(1, v.length - 1), s.height - 3 - (s.height - 6) * (val - lo) / max(1e-6, hi - lo));
      if (!started) {
        path.moveTo(pt.dx, pt.dy);
        started = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    c.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(Sparkline o) => true;
}

Widget componentBar(String label, double rpm, double maxRpm, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 44, child: Text(label, style: tMuted)),
        Expanded(
            child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                    value: maxRpm <= 0 ? 0.0 : (rpm.abs() / maxRpm).clamp(0.0, 1.0).toDouble(), minHeight: 8, color: color, backgroundColor: C.line))),
        SizedBox(width: 52, child: Text('${rpm.abs().round()}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
      ]),
    );
