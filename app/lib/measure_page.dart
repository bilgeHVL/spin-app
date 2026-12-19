import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'actions.dart';
import 'athletes.dart';
import 'bridge.dart';
import 'hub.dart';
import 'models.dart';
import 'modes.dart';
import 'protocol.dart';
import 'role_page.dart';
import 'store.dart';
import 'theme.dart';
import 'web.dart';

enum SetupStep { place, table, verify, ball, ready }

/// Masa kalibrasyonunda dokunulacak hedef: köşe (1 dokunuş) ya da çizgi (2 dokunuş).
class TapTarget {
  final String name;
  final bool line;
  final int kind; // çizgi: 0 = u sabit, 1 = v sabit
  final double u, v, c;
  const TapTarget.corner(this.name, this.u, this.v)
      : line = false,
        kind = 0,
        c = 0;
  const TapTarget.line(this.name, this.kind, this.c)
      : line = true,
        u = 0,
        v = 0;
  int get taps => line ? 2 : 1;
}

List<TapTarget> targetsFor(String half) {
  final ue = half == 'opponent' ? tableLength : 0.0;
  return [
    TapTarget.corner('Uç – yakın köşe', ue, 0),
    TapTarget.corner('Uç – orta çizgi ucu', ue, tableWidth / 2),
    TapTarget.corner('Uç – uzak köşe', ue, tableWidth),
    const TapTarget.corner('Ağ – uzak kenar', netU, tableWidth),
    const TapTarget.corner('Ağ – orta çizgi', netU, tableWidth / 2),
    const TapTarget.corner('Ağ – yakın kenar', netU, 0),
    TapTarget.line('Uç çizgisi', 0, ue),
    const TapTarget.line('Uzak kenar', 1, tableWidth),
    const TapTarget.line('Orta çizgi', 1, tableWidth / 2),
    const TapTarget.line('Ağ dibi', 0, netU),
    const TapTarget.line('Yakın kenar', 1, 0),
  ];
}

class Tap {
  final int target;
  final Offset p; // ham kare koordinatı (px)
  const Tap(this.target, this.p);
}

class MeasurePage extends StatefulWidget {
  const MeasurePage({super.key});
  @override
  State<MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends State<MeasurePage> with WidgetsBindingObserver {
  SetupStep step = SetupStep.place;
  String camError = '';
  Map camInfo = {};
  double iso = Settings.iso;
  bool busy = false;
  String msg = '';
  // kalibrasyon karesi
  ui.Image? frame;
  int fw = 1920, fh = 1080;
  bool flip = false;
  final List<Tap> taps = [];
  int cursor = 0;
  Offset? drag; // ekran koordinatı (büyüteç)
  Map? solved;
  Map? ball;
  Timer? _dimTimer;
  bool dimmed = false;

  Hub get hub => Hub.I;
  List<TapTarget> get targets => targetsFor(hub.calib.half);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    hub.addListener(_r);
    Bridge.I.keepAwake(true);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    hub.removeListener(_r);
    _dimTimer?.cancel();
    Bridge.I.keepAwake(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      hub.onResume();
      WebServer.I.restart();
      if (step == SetupStep.ready && !hub.calib.valid) setState(() => msg = 'Uygulama arka plana gitti; kamera oynadıysa kalibrasyonu yenile.');
    }
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _boot() async {
    try {
      final info = await Bridge.I.call<Map>('start');
      camInfo = info ?? {};
      await Bridge.I.call('setIso', iso);
    } on PlatformException catch (e) {
      camError = e.message ?? 'Kamera açılamadı';
    }
    await hub.start();
    await WebServer.I.start();
    if (mounted) setState(() {});
  }

  double get focal => (camInfo['focal'] as num?)?.toDouble() ?? 1400;
  int get fps => (camInfo['fps'] as num?)?.round() ?? 0;

  // ------------------------------------------------------------ adımlar
  Future<void> _takeBackground() async {
    setState(() {
      busy = true;
      msg = '';
    });
    try {
      hub.beginRecalibration();
      await Bridge.I.call('clearTable');
      await Bridge.I.call('captureBackground');
      await _snapshot();
      _loadLastTaps();
      setState(() => step = SetupStep.table);
    } on PlatformException catch (e) {
      setState(() => msg = e.message ?? 'Arka plan alınamadı');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _snapshot() async {
    final r = await Bridge.I.call<Map>('snapshot');
    if (r == null) throw PlatformException(code: 'img', message: 'Kare alınamadı');
    final bytes = (r['jpeg'] as Uint8List);
    fw = (r['w'] as num).toInt();
    fh = (r['h'] as num).toInt();
    flip = r['flip'] == true;
    final c = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, c.complete);
    frame = await c.future;
  }

  /// Önceki kalibrasyonun dokunuşları: telefon oynamadıysa aynı yerlere düşer; kullanıcı yine de görerek onaylar.
  void _loadLastTaps() {
    taps.clear();
    cursor = 0;
    try {
      final j = jsonDecode(Settings.lastTaps);
      if (j is Map && j['half'] == hub.calib.half && j['w'] == fw) {
        for (final t in (j['taps'] as List)) {
          final l = (t as List).map((e) => (e as num).toDouble()).toList();
          taps.add(Tap(l[0].toInt(), Offset(l[1], l[2])));
        }
        cursor = targets.length;
        msg = 'Önceki kalibrasyon noktaları yüklendi. Doğru yerlerdeyse "Hesapla"ya bas, değilse "Temizle".';
      }
    } catch (_) {}
  }

  int tapsOf(int t) => taps.where((x) => x.target == t).length;
  int get info => taps.fold(0, (n, t) => n + (targets[t.target].line ? 1 : 2));

  void _advance() {
    while (cursor < targets.length && tapsOf(cursor) >= targets[cursor].taps) {
      cursor++;
    }
  }

  void _addTap(Offset raw) {
    if (cursor >= targets.length) return;
    setState(() {
      taps.add(Tap(cursor, raw));
      _advance();
      msg = '';
    });
  }

  void _skip() => setState(() {
        if (cursor < targets.length) cursor++;
        _advance();
      });

  void _undo() => setState(() {
        if (taps.isEmpty) return;
        final t = taps.removeLast();
        cursor = t.target;
      });

  void _clear() => setState(() {
        taps.clear();
        cursor = 0;
        msg = '';
      });

  Future<void> _solve() async {
    final pts = <double>[], tab = <double>[], lines = <double>[], kinds = <int>[], lc = <double>[];
    for (final t in taps) {
      final g = targets[t.target];
      if (g.line) {
        lines.addAll([t.p.dx, t.p.dy]);
        kinds.add(g.kind);
        lc.add(g.c);
      } else {
        pts.addAll([t.p.dx, t.p.dy]);
        tab.addAll([g.u, g.v]);
      }
    }
    setState(() => busy = true);
    try {
      final r = await Bridge.I.call<Map>('solveTable', {
        'points': pts,
        'pointsTab': tab,
        'lines': lines,
        'lineKinds': kinds,
        'lineC': lc,
        'half': hub.calib.half == 'opponent' ? 1 : 0,
      });
      final code = (r?['code'] as num?)?.toInt() ?? -9;
      final rms = (r?['rms'] as num?)?.toDouble() ?? 0;
      if (code == 1) {
        setState(() {
          solved = r;
          step = SetupStep.verify;
          msg = '';
        });
      } else {
        setState(() => msg = calibMessage(code, rms));
      }
    } on PlatformException catch (e) {
      setState(() => msg = e.message ?? 'Hesaplanamadı');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirmTable() async {
    final ok = await Bridge.I.call<bool>('confirmTable') ?? false;
    if (!ok) {
      setState(() => msg = 'Masa kaydedilemedi, tekrar hesapla');
      return;
    }
    Settings.lastTaps = jsonEncode({
      'half': hub.calib.half,
      'w': fw,
      'taps': [
        for (final t in taps) [t.target, t.p.dx, t.p.dy]
      ]
    });
    setState(() {
      step = SetupStep.ball;
      ball = null;
      msg = '';
    });
  }

  bool get ballOk {
    final b = ball;
    if (b == null || b['ok'] != true) return false;
    final r = (b['r'] as num).toDouble(), sc = (b['scale'] as num?)?.toDouble();
    final contrast = (b['p90'] as num).toDouble() - (b['p10'] as num).toDouble(), sat = (b['sat'] as num).toDouble();
    return sc != null && sc >= 0.8 && sc <= 1.25 && r >= 10 && contrast >= 60 && sat < 0.15;
  }

  String ballProblem() {
    final b = ball;
    if (b == null) return '';
    if (b['ok'] != true) return b['message'] as String? ?? 'Top bulunamadı';
    final r = (b['r'] as num).toDouble(), sc = (b['scale'] as num?)?.toDouble();
    final contrast = (b['p90'] as num).toDouble() - (b['p10'] as num).toDouble(), sat = (b['sat'] as num).toDouble();
    if (sc == null) return 'Top masanın üstünde görünmüyor. Topu görünen yarının ortasına koy.';
    if (sc < 0.8 || sc > 1.25) return 'Top beklenenden ${sc < 1 ? 'büyük' : 'küçük'} görünüyor (%${((sc - 1).abs() * 100).round()}). Masada mı? Gölge ya da ikinci bir nesne olabilir.';
    if (r < 10) return 'Top çok küçük görünüyor (${r.round()} px). Telefonu masaya yaklaştır.';
    if (contrast < 60) return 'Desen seçilemiyor. Işığı artır ya da ISO\'yu yükselt.';
    if (sat >= 0.15) return 'Top parlıyor (patlamış piksel). ISO\'yu düşür.';
    return '';
  }

  Future<void> _measureBall() async {
    setState(() => busy = true);
    try {
      ball = await Bridge.I.call<Map>('measureBall');
    } on PlatformException catch (e) {
      ball = {'ok': false, 'message': e.message};
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _finishBall() async {
    final b = ball!;
    final removed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              backgroundColor: C.card,
              title: const Text('Topu masadan al'),
              content: const Text('Top masada kalırsa her kare "hareket" sayılır. Topu al ve kadrajdan çekil.'),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
                TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Aldım')),
              ],
            ));
    if (removed != true) return;
    setState(() => busy = true);
    try {
      final again = await Bridge.I.call<Map>('measureBall');
      if (again?['ok'] == true) {
        setState(() => msg = 'Görüntüde hâlâ top ya da başka bir nesne var. Masayı boşalt, tekrar "Bitir"e bas.');
        return;
      }
      await Bridge.I.call('setBall', {'r': (b['r'] as num).toDouble(), 'scale': (b['scale'] as num).toDouble()});
      final cam = (solved?['cam'] as List?)?.map((e) => (e as num).toDouble()).toList() ?? [0, 0, 0, 0];
      hub.setCalibrated(
          rms: (solved?['rms'] as num?)?.toDouble() ?? 0,
          camH: cam.length > 2 ? cam[2] : 0,
          ballR: (b['r'] as num).toDouble(),
          ballScale: (b['scale'] as num).toDouble());
      setState(() {
        step = SetupStep.ready;
        msg = '';
      });
      _armDim();
    } on PlatformException catch (e) {
      setState(() => msg = e.message ?? 'Olmadı');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _recalibrate() async {
    if (hub.session != null && hub.session!.state != 'ended') {
      final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                backgroundColor: C.card,
                title: const Text('Kalibrasyonu yenile'),
                content: const Text('Seans duraklatılır; kalibrasyon bitince kaldığı yerden sürer.'),
                actions: [
                  TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
                  TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Devam')),
                ],
              ));
      if (go != true) return;
    }
    _wake();
    hub.beginRecalibration();
    setState(() {
      step = SetupStep.place;
      msg = '';
    });
  }

  // ------------------------------------------------------------ ekran karartma (hazırken)
  void _armDim() {
    _dimTimer?.cancel();
    if (step != SetupStep.ready) return;
    _dimTimer = Timer(const Duration(seconds: 30), () {
      if (step == SetupStep.ready) {
        Bridge.I.call('dim', true);
        dimmed = true;
      }
    });
  }

  void _wake() {
    if (dimmed) {
      Bridge.I.call('dim', false);
      dimmed = false;
    }
    _armDim();
  }

  // ------------------------------------------------------------ çizim yardımcıları
  late Size _box;
  double get _k => min(_box.width / fw, _box.height / fh);
  Offset get _o => Offset((_box.width - fw * _k) / 2, (_box.height - fh * _k) / 2);
  Offset rawToScreen(Offset r) {
    final p = flip ? Offset(fw - r.dx, fh - r.dy) : r;
    return _o + p * _k;
  }

  Offset? screenToRaw(Offset s) {
    final p = (s - _o) / _k;
    if (p.dx < 0 || p.dy < 0 || p.dx > fw || p.dy > fh) return null;
    return flip ? Offset(fw - p.dx, fh - p.dy) : p;
  }

  // ------------------------------------------------------------ arayüz
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _wake(),
      child: Scaffold(
        backgroundColor: C.bg,
        body: Row(children: [
          Expanded(child: _cameraArea()),
          Container(
            width: 300,
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: C.line))),
            child: SafeArea(left: false, child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: _panel())),
          ),
        ]),
      ),
    );
  }

  Widget _cameraArea() {
    final showFrame = (step == SetupStep.table || step == SetupStep.verify) && frame != null;
    return LayoutBuilder(builder: (ctx, cons) {
      _box = Size(cons.maxWidth, cons.maxHeight);
      return Stack(children: [
        Positioned.fill(
            child: Platform.isIOS
                ? const UiKitView(viewType: 'spin/preview')
                : const Center(child: Text('Ölçüm yalnız iPhone\'da', style: tMuted))),
        if (showFrame)
          Positioned.fill(
            child: GestureDetector(
              onPanDown: step == SetupStep.table ? (d) => setState(() => drag = d.localPosition) : null,
              onPanUpdate: step == SetupStep.table ? (d) => setState(() => drag = d.localPosition) : null,
              onPanEnd: step == SetupStep.table
                  ? (_) {
                      final d = drag;
                      setState(() => drag = null);
                      final raw = d == null ? null : screenToRaw(d);
                      if (raw != null) _addTap(raw);
                    }
                  : null,
              onPanCancel: () => setState(() => drag = null),
              child: CustomPaint(painter: _FramePainter(this), size: Size.infinite),
            ),
          ),
        Positioned(left: 12, top: 12, child: SafeArea(child: _topPill())),
        if (step == SetupStep.ready && hub.lastShot != null) Positioned(left: 12, bottom: 12, child: SafeArea(child: _lastShotCard())),
      ]);
    });
  }

  Widget _topPill() {
    if (camError.isNotEmpty) return pill(camError, color: C.orange);
    switch (step) {
      case SetupStep.place:
        return Row(children: [
          pill(fps > 0 ? '$fps fps' : 'kamera açılıyor…'),
          const SizedBox(width: 6),
          pill('1080p', color: C.text),
        ]);
      case SetupStep.table:
        return pill(cursor < targets.length ? 'Şimdi: ${targets[cursor].name}' : 'Hepsi tamam', color: C.orange);
      case SetupStep.verify:
        return pill('Yeşil çizgiler gerçek çizgilerin üstünde mi?', color: C.text);
      case SetupStep.ball:
        return pill('Topu görünen yarının ortasına koy', color: C.text);
      case SetupStep.ready:
        final s = hub.session;
        if (!hub.calib.valid) return pill('Ölçüm duraklatıldı: kalibrasyon gerekli', color: C.orange);
        if (s != null && s.state != 'ended') return pill('${s.mode.title} · ${s.counted}${s.mode.totalShots > 0 ? '/${s.mode.totalShots}' : ''} vuruş');
        return pill('Ölçüme hazır · mod seçilmedi');
    }
  }

  Widget _lastShotCard() {
    final s = hub.lastShot!;
    return panel(
        color: C.bg.withAlpha(230),
        border: C.line,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _mini('son vuruş', '${s.speedKmh.round()}', 'km/s', C.text),
          const SizedBox(width: 16),
          _mini('spin', '${s.spinRps.round()}', 'rps', s.counted ? C.lime : C.orange),
          const SizedBox(width: 16),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(s.feedback, style: tMuted)),
        ]));
  }

  Widget _mini(String l, String v, String u, Color col) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(l, style: const TextStyle(color: C.muted, fontSize: 11)),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(v, style: bigNum(24, color: col)),
          Text(' $u', style: const TextStyle(color: C.muted, fontSize: 12)),
        ]),
      ]);

  Widget _stepper() {
    const names = ['Yerleştir', 'Masa', 'Top', 'Hazır'];
    final idx = switch (step) { SetupStep.place => 0, SetupStep.table || SetupStep.verify => 1, SetupStep.ball => 2, SetupStep.ready => 3 };
    return Row(children: [
      for (var i = 0; i < 4; i++) ...[
        Column(children: [
          Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < idx ? C.lime : (i == idx ? C.bg : C.card2),
                  border: Border.all(color: i <= idx ? C.lime : C.line, width: 2)),
              child: i < idx
                  ? const Icon(Icons.check, size: 14, color: C.bg)
                  : Text('${i + 1}', style: TextStyle(fontSize: 12, color: i == idx ? C.lime : C.muted))),
          const SizedBox(height: 2),
          Text(names[i], style: TextStyle(fontSize: 11, color: i == idx ? C.text : C.muted)),
        ]),
        if (i < 3) Expanded(child: Container(height: 2, margin: const EdgeInsets.only(bottom: 16), color: i < idx ? C.lime : C.line)),
      ]
    ]);
  }

  Widget _msg() => msg.isEmpty
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(top: 6), child: Text(msg, style: const TextStyle(color: C.orange, fontSize: 12)));

  Widget _panel() {
    switch (step) {
      case SetupStep.place:
        return _placePanel();
      case SetupStep.table:
        return _tablePanel();
      case SetupStep.verify:
        return _verifyPanel();
      case SetupStep.ball:
        return _ballPanel();
      case SetupStep.ready:
        return _readyPanel();
    }
  }

  Widget _placePanel() {
    final r1 = (focal * 0.02 / 1.0).round(), r15 = (focal * 0.02 / 1.5).round(), r2 = (focal * 0.02 / 2.0).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepper(),
      const SizedBox(height: 8),
      const Text('Telefonu yerleştir', style: tTitle),
      const SizedBox(height: 4),
      const Text('Ağ direğine tak. Kamera masanın bir yarısını ve uç çizgisini görsün.', style: tMuted),
      const SizedBox(height: 10),
      const Text('KAMERA HANGİ YARIYA BAKIYOR?', style: tLabel),
      const SizedBox(height: 4),
      segmented<String>([('player', 'Oyuncu yarısı'), ('opponent', 'Rakip yarısı')], hub.calib.half, (v) {
        hub.setHalf(v);
        setState(() {});
      }),
      const SizedBox(height: 10),
      Row(children: [
        const Text('ISO', style: tMuted),
        Expanded(
            child: Slider(
                value: iso,
                onChanged: (v) => setState(() => iso = v),
                onChangeEnd: (v) {
                  Settings.iso = v;
                  Bridge.I.call('setIso', v);
                })),
        const Text('1/2000 s', style: TextStyle(fontSize: 12)),
      ]),
      Text('Top görünüşü: 1 m\'de $r1 px · 1,5 m\'de $r15 px · 2 m\'de $r2 px. En az 15 px iyi.', style: tMuted),
      const SizedBox(height: 8),
      const Text('Sonra masayı boşalt ve kadrajdan çekil: arka plan, odak ve renk bu anda sabitlenir.', style: tMuted),
      _msg(),
      const SizedBox(height: 12),
      primaryButton(busy ? 'Bekle…' : 'Arka planı al ve devam et', busy || camError.isNotEmpty || fps == 0 ? null : _takeBackground),
      const SizedBox(height: 8),
      if (hub.calib.ready || Store.I.sessions.isNotEmpty)
        secondaryButton('Sporcular ve geçmiş', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AthletesPage()))),
      TextButton(onPressed: () => openRolePage(context), child: const Text('Bu cihazın rolünü değiştir')),
    ]);
  }

  Widget _tablePanel() {
    final tg = targets;
    Widget row(int i) {
      final t = tg[i];
      final n = tapsOf(i);
      final cur = i == cursor;
      final skipped = i < cursor && n < t.taps && n == 0;
      final dots = Row(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 0; k < t.taps; k++)
          Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: k < n ? (t.line ? C.blue : C.lime) : Colors.transparent,
                  border: Border.all(color: k < n ? Colors.transparent : (cur ? C.orange : C.line), width: 2))),
      ]);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(t.name,
                  style: TextStyle(fontSize: 12, color: cur ? C.orange : (n > 0 ? C.text : C.muted), fontWeight: cur ? FontWeight.w600 : FontWeight.w400))),
          skipped ? const Text('atlandı', style: TextStyle(fontSize: 11, color: C.muted)) : dots,
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepper(),
      const SizedBox(height: 8),
      const Text('Masa kalibrasyonu', style: tTitle),
      const SizedBox(height: 2),
      const Text('Sıradaki noktaya dokun; parmağını kaydırıp büyüteçle tam yerine bırak. Görünmeyeni "Atla".', style: tMuted),
      const SizedBox(height: 8),
      panel(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Text('KÖŞELER', style: tLabel),
              const Spacer(),
              Text(info >= 7 ? 'hesap için yeterli' : 'bilgi $info/7', style: TextStyle(fontSize: 11, color: info >= 7 ? C.lime : C.muted)),
            ]),
            for (var i = 0; i < tg.length; i++) ...[
              if (i == 6) const Padding(padding: EdgeInsets.only(top: 4), child: Text('ÇİZGİLER · İKİŞER DOKUNUŞ', style: tLabel)),
              row(i),
            ],
          ])),
      _msg(),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: secondaryButton('Atla', cursor < tg.length ? _skip : null)),
        const SizedBox(width: 6),
        Expanded(child: secondaryButton('Geri al', taps.isEmpty ? null : _undo)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: secondaryButton('Temizle', taps.isEmpty ? null : _clear)),
        const SizedBox(width: 6),
        Expanded(child: primaryButton(busy ? '…' : 'Hesapla', info >= 7 && !busy ? _solve : null)),
      ]),
      const SizedBox(height: 6),
      TextButton(onPressed: () => setState(() => step = SetupStep.place), child: const Text('Geri: yerleştir')),
    ]);
  }

  Widget _verifyPanel() {
    final s = solved!;
    final cam = ((s['cam'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList();
    final rms = (s['rms'] as num).toDouble();
    String where = '';
    if (cam.length >= 3) {
      final du = ((cam[0] - netU) * 100).abs().round(), out = (-cam[1] * 100).round(), h = (cam[2] * 100).round();
      where = 'Kamera ağdan $du cm, masa kenarından $out cm dışarıda, $h cm yukarıda.';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepper(),
      const SizedBox(height: 8),
      const Text('Göz kontrolü', style: tTitle),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: panel(child: _mini('uyum hatası', rms.toStringAsFixed(1), 'px', rms < 2.5 ? C.lime : C.orange))),
        const SizedBox(width: 8),
        Expanded(child: panel(child: _mini('kamera yüksekliği', cam.length > 2 ? '${(cam[2] * 100).round()}' : '—', 'cm', C.text))),
      ]),
      const SizedBox(height: 8),
      Text(where, style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 6),
      const Text('Hesaplanan masa yeşil çizildi. Çizgiler gerçek çizgilerin tam üstünde değilse "Tekrar seç".', style: tMuted),
      _msg(),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: secondaryButton('Tekrar seç', () => setState(() => step = SetupStep.table))),
        const SizedBox(width: 6),
        Expanded(child: primaryButton('Doğru, devam', _confirmTable)),
      ]),
    ]);
  }

  Widget _ballPanel() {
    final b = ball;
    final ok = ballOk, problem = ballProblem();
    Widget meter(String l, String v, double frac) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Text(l, style: tMuted)), Text(v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))]),
            const SizedBox(height: 3),
            ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: frac.clamp(0.0, 1.0).toDouble(), minHeight: 5, color: C.lime, backgroundColor: C.line)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepper(),
      const SizedBox(height: 8),
      const Text('Top kalibrasyonu', style: tTitle),
      const SizedBox(height: 4),
      const Text('Desenli topu görünen yarının ortasına bırak, kadrajdan çekil ve ölç.', style: tMuted),
      const SizedBox(height: 8),
      if (b != null && b['ok'] == true)
        panel(
            child: Column(children: [
          meter('Yarıçap${b['rExp'] != null ? ' · beklenen ${(b['rExp'] as num).toStringAsFixed(1)}' : ''}', '${(b['r'] as num).round()} px',
              (b['r'] as num).toDouble() / 25),
          meter('Desen kontrastı', ((b['p90'] as num) - (b['p10'] as num)) >= 60 ? 'iyi' : 'zayıf',
              ((b['p90'] as num) - (b['p10'] as num)).toDouble() / 200),
          meter('Parlama', '%${((b['sat'] as num) * 100).round()}', (b['sat'] as num).toDouble() / 0.15),
          if (b['scale'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                const Expanded(child: Text('Hız düzeltme katsayısı', style: tMuted)),
                Text('×${(b['scale'] as num).toStringAsFixed(2)}', style: bigNum(20, color: ok ? C.lime : C.orange)),
              ]),
            ),
        ])),
      if (problem.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(problem, style: const TextStyle(color: C.orange, fontSize: 12))),
      _msg(),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: secondaryButton(b == null ? 'Topu ölç' : 'Tekrar ölç', busy ? null : _measureBall)),
        const SizedBox(width: 6),
        Expanded(child: primaryButton('Bitir', ok && !busy ? _finishBall : null)),
      ]),
      TextButton(onPressed: () => setState(() => step = SetupStep.table), child: const Text('Geri: masa')),
    ]);
  }

  Widget _readyPanel() {
    final LiveSession? s = hub.session != null && hub.session!.state != 'ended' ? hub.session : null;
    final code = Settings.code;
    final shown = hub.clients.values.where((c) => c.auth && c.transport != 'local').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!hub.calib.valid) ...[
        statusBar('Ölçüm duraklatıldı', hub.status, action: 'Yenile', onAction: _recalibrate, icon: Icons.videocam_off_outlined),
        const SizedBox(height: 8),
      ],
      const Text('EŞLEŞME KODU', style: tLabel),
      const SizedBox(height: 4),
      Row(children: [
        for (final d in code.split(''))
          Expanded(
              child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.line)),
                  child: Text(d, style: bigNum(30, color: C.lime)))),
      ]),
      const SizedBox(height: 10),
      const Text('BAĞLI EKRANLAR', style: tLabel),
      const SizedBox(height: 4),
      panel(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: shown.isEmpty
              ? const Text('Henüz yok. Tablette uygulamayı aç ya da laptopta adresi yaz.', style: tMuted)
              : Column(children: [
                  for (final c in shown)
                    Row(children: [
                      Expanded(child: Text(c.name, style: const TextStyle(fontSize: 12))),
                      Text(c.transport == 'peer' ? 'yakın bağlantı' : 'Wi-Fi', style: const TextStyle(fontSize: 12, color: C.lime)),
                    ]),
                ])),
      const SizedBox(height: 6),
      for (final a in WebServer.I.addresses) Text('Tarayıcı / uygulama: $a', style: const TextStyle(fontSize: 12, color: C.muted)),
      const SizedBox(height: 8),
      Row(children: [
        const Text('Sporcu', style: tMuted),
        const Spacer(),
        Text(Store.I.playerName(s?.player ?? hub.currentPlayer), style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
      if (s != null)
        Row(children: [
          const Text('Seans', style: tMuted),
          const Spacer(),
          Text('${s.mode.title} · ${s.counted}${s.mode.totalShots > 0 ? '/${s.mode.totalShots}' : ''} · ${s.points} puan',
              style: const TextStyle(color: C.lime, fontSize: 12)),
        ]),
      if (hub.status.isNotEmpty && hub.calib.valid) Padding(padding: const EdgeInsets.only(top: 4), child: Text(hub.status, style: tMuted)),
      const SizedBox(height: 10),
      if (s != null)
        primaryButton('Seansı bitir', () => sendCmd('stop', {'sessionId': s.id}).then((r) => showAck(context, r)))
      else
        primaryButton('Mod seç', hub.calib.ready ? () => _pickMode(context) : null),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: secondaryButton('Kalibrasyon', _recalibrate)),
        const SizedBox(width: 6),
        Expanded(child: secondaryButton('Sporcular', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AthletesPage())))),
      ]),
      const SizedBox(height: 4),
      const Text('Ekran kilitlenmez; 30 sn dokunulmazsa parlaklık kısılır, ölçüm sürer.', style: TextStyle(fontSize: 11, color: C.muted)),
    ]);
  }

  Future<void> _pickMode(BuildContext context) async {
    var mode = 'serve';
    var target = 50.0;
    var player = hub.currentPlayer;
    final go = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: C.card,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final p in Store.I.players)
                          ChoiceChip(label: Text(p.name), selected: player == p.id, onSelected: (_) => set(() => player = p.id)),
                      ]),
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final id in modeIds) ChoiceChip(label: Text(modeTitle(id)), selected: mode == id, onSelected: (_) => set(() => mode = id)),
                      ]),
                      if (mode == 'serve')
                        Row(children: [
                          Text('Hedef ${target.round()} rps'),
                          Expanded(
                              child: Slider(value: target, min: 20, max: maxReliableRps, divisions: 45, onChanged: (v) => set(() => target = v))),
                        ]),
                      primaryButton('Başlat', () => Navigator.of(ctx).pop(true)),
                    ]),
                  ),
                )));
    if (go != true) return;
    if (player != hub.currentPlayer) {
      final r = await sendCmd('player', {'id': player});
      if (!mounted || !showAck(this.context, r)) return;
    }
    final r = await sendCmd('start', {'mode': mode, if (mode == 'serve') 'target': target.roundToDouble()});
    if (mounted) showAck(this.context, r);
  }
}

class _FramePainter extends CustomPainter {
  final _MeasurePageState s;
  _FramePainter(this.s);
  @override
  void paint(Canvas c, Size size) {
    final img = s.frame;
    if (img == null) return;
    void drawImage() {
      c.save();
      c.translate(s._o.dx, s._o.dy);
      c.scale(s._k);
      if (s.flip) {
        c.translate(s.fw.toDouble(), s.fh.toDouble());
        c.rotate(pi);
      }
      c.drawImage(img, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
      c.restore();
    }

    c.drawRect(Offset.zero & size, Paint()..color = C.bg);
    drawImage();
    if (s.step == SetupStep.table) {
      for (final t in s.taps) {
        final g = s.targets[t.target];
        final p = s.rawToScreen(t.p);
        c.drawCircle(p, 7, Paint()..color = g.line ? C.blue : C.lime);
        c.drawCircle(
            p,
            7,
            Paint()
              ..color = C.bg
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }
      final d = s.drag;
      if (d != null) {
        // büyüteç: parmağın 90 px üstünde, 3 kat
        final l = Offset(d.dx, max(60, d.dy - 90));
        c.save();
        c.clipPath(Path()..addOval(Rect.fromCircle(center: l, radius: 55)));
        c.translate(l.dx, l.dy);
        c.scale(3);
        c.translate(-d.dx, -d.dy);
        drawImage();
        c.restore();
        final ring = Paint()
          ..color = C.orange
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3;
        c.drawCircle(l, 55, ring);
        c.drawLine(l - const Offset(14, 0), l + const Offset(14, 0), ring..strokeWidth = 1.5);
        c.drawLine(l - const Offset(0, 14), l + const Offset(0, 14), ring);
      }
    } else if (s.step == SetupStep.verify && s.solved != null) {
      final pts = ((s.solved!['lines'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList();
      final paint = Paint()
        ..color = C.lime
        ..strokeWidth = 2.5;
      for (var i = 0; i + 3 < pts.length; i += 4) {
        if (pts[i] < -1e5 || pts[i + 2] < -1e5) continue; // kameranın arkasında kalan uç
        final a = s.rawToScreen(Offset(pts[i], pts[i + 1])), b = s.rawToScreen(Offset(pts[i + 2], pts[i + 3]));
        c.drawLine(a, b, i == 28 ? (Paint()..color = C.lime.withAlpha(140)..strokeWidth = 1.5) : paint);
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter o) => true;
}
