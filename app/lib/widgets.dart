import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'modes.dart';

class Landmark {
  final String name;
  final double u, v;
  const Landmark(this.name, this.u, this.v);
}

const landmarks = [
  Landmark('A ucu – yakın köşe', 0, 0),
  Landmark('Ağ – yakın kenar', 1.37, 0),
  Landmark('B ucu – yakın köşe', 2.74, 0),
  Landmark('B ucu – uzak köşe', 2.74, 1.525),
  Landmark('Ağ – uzak kenar', 1.37, 1.525),
  Landmark('A ucu – uzak köşe', 0, 1.525),
  Landmark('A ucu – orta (orta çizgi)', 0, 0.7625),
  Landmark('B ucu – orta (orta çizgi)', 2.74, 0.7625),
];

Widget metric(String label, String value, {String? sub, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 14)),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(value, style: TextStyle(color: color ?? Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          if (sub != null) Text(sub, style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
      ]),
    );

/// Üstten görünüm masa: ağ çizgisi, hedef hücre (varsa) ve düşüş noktası.
class MiniTable extends CustomPainter {
  final double? u;
  final double v;
  final int? targetCell;
  MiniTable(this.u, this.v, [this.targetCell]);

  @override
  void paint(Canvas c, Size s) {
    final sx = s.width / tableLength, sy = s.height / tableWidth;
    final k = sx < sy ? sx : sy;
    final w = tableLength * k, h = tableWidth * k;
    final o = Offset((s.width - w) / 2, (s.height - h) / 2);
    c.drawRect(Rect.fromLTWH(o.dx, o.dy, w, h), Paint()..color = const Color(0xFF1B5E8A));
    if (targetCell != null) {
      final col = targetCell! % 3, row = targetCell! ~/ 3;
      c.drawRect(Rect.fromLTWH(o.dx + col * w / 3, o.dy + row * h / 2, w / 3, h / 2),
          Paint()..color = Colors.yellowAccent.withOpacity(0.45));
    }
    c.drawRect(
        Rect.fromLTWH(o.dx, o.dy, w, h),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    c.drawLine(Offset(o.dx + w / 2, o.dy - 4), Offset(o.dx + w / 2, o.dy + h + 4),
        Paint()
          ..color = Colors.white70
          ..strokeWidth = 2);
    c.drawLine(Offset(o.dx, o.dy + h / 2), Offset(o.dx + w, o.dy + h / 2), Paint()..color = Colors.white24);
    if (u != null) {
      final p = Offset(o.dx + (u! / tableLength) * w, o.dy + (v / tableWidth) * h);
      final inside = u! >= 0 && u! <= tableLength && v >= 0 && v <= tableWidth;
      c.drawCircle(p, 6, Paint()..color = inside ? Colors.orangeAccent : Colors.redAccent);
    }
  }

  @override
  bool shouldRepaint(MiniTable o) => o.u != u || o.v != v || o.targetCell != targetCell;
}

/// Basit çizgi grafik.
class LineChart extends CustomPainter {
  final List<double> values;
  final Color color;
  LineChart(this.values, this.color);

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Rect.fromLTWH(0, 0, s.width, s.height), Paint()..color = const Color(0xFF1A1A1A));
    if (values.length < 2) return;
    var lo = values.reduce((a, b) => a < b ? a : b), hi = values.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1e-6) hi = lo + 1;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = 6 + (s.width - 12) * i / (values.length - 1);
      final y = s.height - 6 - (s.height - 12) * (values[i] - lo) / (hi - lo);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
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
  bool shouldRepaint(LineChart o) => o.values != values;
}

/// Kameradan alınan karede masa noktalarına dokunarak kalibrasyon.
class CalibrationPage extends StatefulWidget {
  final Uint8List jpeg;
  final int imgW, imgH;
  const CalibrationPage({super.key, required this.jpeg, required this.imgW, required this.imgH});
  @override
  State<CalibrationPage> createState() => _CalibrationPageState();
}

class _CalibrationPageState extends State<CalibrationPage> {
  int step = 0;
  final Map<int, Offset> picked = {};
  Size? box;

  double get _scale {
    final a = box!.width / widget.imgW, b = box!.height / widget.imgH;
    return a < b ? a : b;
  }

  Offset get _origin => Offset((box!.width - widget.imgW * _scale) / 2, (box!.height - widget.imgH * _scale) / 2);

  void _tap(Offset p) {
    if (box == null || step >= landmarks.length) return;
    final img = (p - _origin) / _scale;
    if (img.dx < 0 || img.dy < 0 || img.dx > widget.imgW || img.dy > widget.imgH) return;
    setState(() {
      picked[step] = img;
      step++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final done = step >= landmarks.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Row(children: [
          Expanded(child: LayoutBuilder(builder: (ctx, cons) {
            box = Size(cons.maxWidth, cons.maxHeight);
            return GestureDetector(
              onTapDown: (d) => _tap(d.localPosition),
              child: Stack(children: [
                Positioned.fill(child: Image.memory(widget.jpeg, fit: BoxFit.contain, gaplessPlayback: true)),
                for (final e in picked.entries)
                  Positioned(
                      left: _origin.dx + e.value.dx * _scale - 9,
                      top: _origin.dy + e.value.dy * _scale - 9,
                      child: Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.redAccent.withOpacity(0.85)),
                          child: Text('${e.key + 1}', style: const TextStyle(color: Colors.white, fontSize: 11)))),
              ]),
            );
          })),
          Container(
            width: 280,
            color: const Color(0xFF111111),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Masa kalibrasyonu', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Görünen masa noktalarına sırayla dokun. En az 4 nokta gerekir. Görünmeyen noktayı "Atla" ile geç.',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 12),
              Text(done ? 'Hepsi bitti' : '${step + 1}/8: ${landmarks[step].name}',
                  style: const TextStyle(color: Colors.amber, fontSize: 15)),
              const SizedBox(height: 4),
              const Text('"A ucu" masanın bir kısa kenarı, "yakın" kameraya yakın uzun kenar.',
                  style: TextStyle(color: Colors.white38, fontSize: 11)),
              const Spacer(),
              ElevatedButton(onPressed: done ? null : () => setState(() => step++), child: const Text('Atla')),
              ElevatedButton(
                  onPressed: picked.isEmpty
                      ? null
                      : () => setState(() {
                            final k = picked.keys.reduce((a, b) => a > b ? a : b);
                            picked.remove(k);
                            step = k;
                          }),
                  child: const Text('Son noktayı sil')),
              ElevatedButton(
                  onPressed: picked.length >= 4
                      ? () {
                          final keys = picked.keys.toList()..sort();
                          final img = <double>[];
                          final tab = <double>[];
                          for (final k in keys) {
                            img.add(picked[k]!.dx);
                            img.add(picked[k]!.dy);
                            tab.add(landmarks[k].u);
                            tab.add(landmarks[k].v);
                          }
                          Navigator.of(context).pop(<String, List<double>>{'img': img, 'tab': tab});
                        }
                      : null,
                  child: Text('Kaydet (${picked.length} nokta)')),
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('İptal')),
            ]),
          ),
        ]),
      ),
    );
  }
}
