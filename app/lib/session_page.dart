import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'bridge.dart';
import 'models.dart';
import 'modes.dart';
import 'state.dart';
import 'widgets.dart';

class SessionPage extends StatefulWidget {
  final Mode mode;
  const SessionPage({super.key, required this.mode});
  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  StreamSubscription<Map>? _sub;
  final List<Shot> shots = [];
  ShotFeedback? fb;
  String status = 'Kamera başlatılıyor…';
  bool tableOk = false;
  double iso = 0.6;
  int points = 0;
  bool finished = false;

  @override
  void initState() {
    super.initState();
    _sub = Bridge.I.stream.listen(_onEvent);
    _startCamera();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _startCamera() async {
    try {
      await Bridge.I.start();
      if (mounted) setState(() => status = 'Arka planı al (top yokken)');
    } catch (e) {
      if (mounted) setState(() => status = 'Hata: $e');
    }
  }

  void _onEvent(Map m) {
    if (!mounted) return;
    final type = m['type'];
    if (type == 'snapshot') {
      _openCalibration(m['jpeg'] as Uint8List, (m['w'] as num).toInt(), (m['h'] as num).toInt());
      return;
    }
    if (type == 'result' && m['ok'] == true) {
      _onShot(Shot.fromEvent(m, widget.mode.id));
      return;
    }
    setState(() => status = (m['message'] as String?) ?? '');
  }

  void _onShot(Shot s) {
    if (finished) return;
    final f = widget.mode.evaluate(s, shots.length);
    setState(() {
      shots.add(s);
      fb = f;
      points += f.points;
      status = widget.mode.totalShots > 0 ? 'Vuruş ${shots.length}/${widget.mode.totalShots}' : 'Vuruş ${shots.length}';
    });
    AppState.I.addShot(s);
    if (AppState.I.voice) {
      var t = 'Hız ${s.speedKmh.round()}, spin ${s.spinRps.round()}';
      if (f.hit != null) t += f.hit! ? ', tamam' : ', olmadı';
      Bridge.I.speak(t);
    }
    if (widget.mode.totalShots > 0 && shots.length >= widget.mode.totalShots) _finish();
  }

  Future<void> _openCalibration(Uint8List jpg, int w, int h) async {
    final res = await Navigator.of(context)
        .push<Map<String, List<double>>>(MaterialPageRoute(builder: (_) => CalibrationPage(jpeg: jpg, imgW: w, imgH: h)));
    if (res == null) return;
    try {
      final r = await Bridge.I.call('setTable', {'img': res['img'], 'tab': res['tab']}) as Map;
      final rms = (r['rms'] as num).toDouble();
      if (!mounted) return;
      setState(() {
        tableOk = r['ok'] == true && rms < 4;
        status = r['ok'] != true
            ? 'Masa hesaplanamadı, noktaları tekrar seç'
            : (rms < 4
                ? 'Masa kalibre edildi (hata ${rms.toStringAsFixed(1)} px)'
                : 'Masa noktaları tutarsız (hata ${rms.toStringAsFixed(1)} px). Tekrar dene');
      });
    } catch (e) {
      if (mounted) setState(() => status = 'Hata: $e');
    }
  }

  Future<void> _finish() async {
    if (finished || shots.isEmpty) {
      if (shots.isEmpty && mounted) Navigator.of(context).pop();
      return;
    }
    finished = true;
    final rps = shots.map((s) => s.spinRps).toList();
    final avg = rps.reduce((a, b) => a + b) / rps.length;
    var varSum = 0.0;
    for (final r in rps) {
      varSum += (r - avg) * (r - avg);
    }
    final std = sqrt(varSum / rps.length);
    final mx = rps.reduce(max);
    final avgSpeed = shots.map((s) => s.speedKmh).reduce((a, b) => a + b) / shots.length;
    final rec = SessionRecord(
        time: DateTime.now(),
        mode: widget.mode.id,
        modeTitle: widget.mode.title,
        points: points,
        shots: shots.length,
        avgRps: avg,
        maxRps: mx,
        avgSpeed: avgSpeed,
        spinStd: std);
    await AppState.I.addSession(rec);
    if (!mounted) return;
    await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(widget.mode.title),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Puan: $points  (${shots.length} vuruş)'),
                Text('Ortalama spin: ${avg.toStringAsFixed(1)} rps'),
                Text('En yüksek spin: ${mx.toStringAsFixed(1)} rps'),
                Text('Ortalama hız: ${avgSpeed.toStringAsFixed(1)} km/s'),
                Text('Spin tutarlılığı (sapma): ${std.toStringAsFixed(1)} rps'),
              ]),
              actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tamam'))],
            ));
    if (mounted) Navigator.of(context).pop();
  }

  Widget _shotCard(Shot s) {
    final f = fb;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (f != null)
        Text(f.text,
            style: TextStyle(
                color: f.hit == null ? Colors.white : (f.hit! ? Colors.greenAccent : Colors.orangeAccent),
                fontSize: 17,
                fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      metric('Hız', '${s.speedKmh.round()} km/s'),
      metric('Spin', '${s.spinRps.round()} rps', sub: '${s.totalRpm.round()} rpm · ${s.spinType}'),
      metric('Spin etkisi', s.spinEffect.toStringAsFixed(2), sub: s.effectLabel),
      metric('Güç', '${s.power.round()}', sub: 'km/s eşdeğeri'),
      Text('üst/alt ${s.topspinRpm.round()} · yan ${s.sidespinRpm.round()} · gyro ${s.gyroRpm.round()} rpm',
          style: const TextStyle(color: Colors.white38, fontSize: 11)),
      if (!s.reliable) const Text('⚠ Spin güvenilmez', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
      if (s.hasTable) ...[
        const Divider(color: Colors.white24, height: 20),
        SizedBox(height: 80, child: CustomPaint(painter: MiniTable(s.bounced ? s.bounceU : null, s.bounceV, widget.mode.targetCell))),
        if (s.bounced) metric('Düşüş', '${(s.bounceU * 100).round()} / ${(s.bounceV * 100).round()} cm', sub: s.inTable ? null : 'Masa dışı'),
        if (s.crossedNet) metric('Ağ üstü', '${(s.netClear * 100).round()} cm'),
        metric('En yüksek', '${(s.maxH * 100).round()} cm'),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final last = shots.isEmpty ? null : shots.last;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Row(children: [
        Expanded(
            flex: 3,
            child: Stack(children: [
              Positioned.fill(
                  child: Platform.isIOS
                      ? const UiKitView(viewType: 'spin/preview')
                      : const Center(child: Text('Yalnızca iOS', style: TextStyle(color: Colors.white)))),
              Positioned(
                  top: 8,
                  left: 8,
                  child: SafeArea(
                      child: IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () => shots.isEmpty ? Navigator.of(context).pop() : _finish()))),
              if (mode.hint(shots.length).isNotEmpty)
                Positioned(
                    top: 16,
                    left: 70,
                    right: 16,
                    child: SafeArea(
                        child: Text(mode.hint(shots.length),
                            style: const TextStyle(color: Colors.yellowAccent, fontSize: 22, fontWeight: FontWeight.bold)))),
            ])),
        Container(
          width: 320,
          color: const Color(0xFF111111),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(mode.title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                Text(AppState.I.current.name, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                const SizedBox(height: 6),
                Text(status, style: const TextStyle(color: Colors.amber, fontSize: 13)),
                if (mode.totalShots > 0 || mode.id == 'serve')
                  Text(mode.totalShots > 0 ? 'Puan: $points' : 'Hedefe ulaşan: $points / ${shots.length}',
                      style: const TextStyle(color: Colors.white, fontSize: 15)),
                if (mode.needsTable && !tableOk)
                  const Text('Bu mod için masa kalibrasyonu gerekli', style: TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                const SizedBox(height: 8),
                ElevatedButton(onPressed: () => Bridge.I.call('captureBackground'), child: const Text('Arka planı al (top yokken)')),
                ElevatedButton(onPressed: () => Bridge.I.call('snapshot'), child: Text(tableOk ? 'Masa kalibrasyonu ✔ (yenile)' : 'Masa kalibrasyonu')),
                Row(children: [
                  const Text('ISO', style: TextStyle(color: Colors.white70)),
                  Expanded(
                      child: Slider(
                          value: iso,
                          onChanged: (v) {
                            setState(() => iso = v);
                            Bridge.I.call('setIso', v);
                          })),
                ]),
                ElevatedButton(onPressed: _finish, child: Text(shots.isEmpty ? 'Çık' : 'Seansı bitir')),
                const Divider(color: Colors.white24, height: 24),
                if (last == null) const Text('Henüz vuruş yok', style: TextStyle(color: Colors.white54)) else _shotCard(last),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
