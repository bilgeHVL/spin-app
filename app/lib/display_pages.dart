import 'dart:math';
import 'package:flutter/material.dart';
import 'actions.dart';
import 'athletes.dart';
import 'client.dart';
import 'models.dart';
import 'modes.dart';
import 'painters.dart';
import 'role_page.dart';
import 'store.dart';
import 'theme.dart';

/// Ekran cihazı ana sayfası: bağlı değilse bağlanma ekranı, bağlıysa canlı ekran.
class DisplayHome extends StatefulWidget {
  const DisplayHome({super.key});
  @override
  State<DisplayHome> createState() => _DisplayHomeState();
}

class _DisplayHomeState extends State<DisplayHome> with WidgetsBindingObserver {
  DisplayClient get cl => DisplayClient.I;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cl.addListener(_r);
    Store.I.addListener(_r);
    cl.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cl.removeListener(_r);
    Store.I.removeListener(_r);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) cl.onResume();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final showLive = cl.state != null && (cl.conn == 'ok' || cl.conn == 'lost' || cl.conn == 'connecting');
    return Scaffold(backgroundColor: C.bg, body: SafeArea(child: showLive ? const LiveView() : const ConnectView()));
  }
}

// ---------------------------------------------------------------- bağlanma
class ConnectView extends StatefulWidget {
  const ConnectView({super.key});
  @override
  State<ConnectView> createState() => _ConnectViewState();
}

class _ConnectViewState extends State<ConnectView> {
  String? sel;
  String code = '';
  final addr = TextEditingController();
  DisplayClient get cl => DisplayClient.I;

  void _key(String k) => setState(() {
        if (k == '⌫') {
          if (code.isNotEmpty) code = code.substring(0, code.length - 1);
        } else if (code.length < 4) {
          code += k;
        }
      });

  void _connect() {
    PhoneEntry? e = sel == null ? null : cl.phones[sel];
    e ??= cl.manual(addr.text);
    if (e == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Listeden bir telefon seç ya da adresini yaz')));
      return;
    }
    cl.connectTo(e, code);
  }

  @override
  Widget build(BuildContext context) {
    final phones = cl.phones.values.toList();
    if (sel == null && phones.length == 1) sel = phones.first.key;
    final busy = cl.conn == 'connecting' || cl.conn == 'auth';
    return LayoutBuilder(builder: (ctx, cons) {
      final wide = cons.maxWidth > 820;
      final left = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ölçüm telefonunu bul', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text(
            'Telefon ve bu cihaz aynı Wi-Fi\'da ya da telefonun kişisel erişim noktasında (hotspot) olsun. iPhone–iPad arasında ağ olmadan da bağlanılır.',
            style: tMuted),
        const SizedBox(height: 12),
        if (wide) SizedBox(height: 300, width: 360, child: CustomPaint(painter: _Radar(phones.length, cl.scanning))),
        Row(children: [
          secondaryButton(cl.scanning ? 'Aranıyor…' : 'Yeniden ara', cl.scanning ? null : cl.scanLan, expand: false),
          const SizedBox(width: 10),
          if (cl.scanning) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.lime)),
        ]),
        const SizedBox(height: 8),
        TextButton(onPressed: () => openRolePage(context), child: const Text('Bu cihazın rolünü değiştir')),
        if (Store.I.players.isNotEmpty)
          TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AthletesPage())),
              child: const Text('Kayıtlı geçmişi aç (bağlantısız)')),
      ]);
      final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final p in phones)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              onTap: () => setState(() => sel = p.key),
              child: panel(
                  border: sel == p.key ? C.lime : null,
                  child: Row(children: [
                    const Icon(Icons.smartphone, color: C.lime, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      Text(p.kind == 'peer' ? 'Yakın bağlantı (Wi-Fi / Bluetooth)' : 'Wi-Fi · ${p.host}', style: const TextStyle(color: C.muted, fontSize: 13)),
                    ])),
                  ])),
            ),
          ),
        if (phones.isEmpty)
          const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Henüz telefon bulunmadı. Telefonda uygulama açık ve kalibrasyon ekranında olmalı; ya da adresi aşağıya yaz.', style: tMuted)),
        TextField(
          controller: addr,
          onTap: () => setState(() => sel = null),
          decoration: const InputDecoration(labelText: 'ya da telefonun adresi (ör. 192.168.1.34)', filled: true, fillColor: C.card),
        ),
        const SizedBox(height: 14),
        const Text('Telefonun ekranındaki 4 haneli kodu gir'),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < 4; i++)
            Container(
                width: 64,
                height: 76,
                margin: const EdgeInsets.only(right: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: i == code.length ? C.lime : C.line, width: 2)),
                child: Text(i < code.length ? code[i] : '', style: bigNum(44, color: C.lime))),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          width: 300,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.2,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final k in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '⌫'])
                k.isEmpty
                    ? const SizedBox()
                    : FilledButton(
                        onPressed: () => _key(k),
                        style: FilledButton.styleFrom(backgroundColor: C.card2, foregroundColor: C.text, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        child: Text(k, style: const TextStyle(fontSize: 22))),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (cl.conn == 'failed' || cl.conn == 'lost')
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(cl.reason, style: const TextStyle(color: C.orange))),
        SizedBox(width: 300, child: primaryButton(busy ? 'Bağlanıyor…' : 'Bağlan', code.length == 4 && !busy ? _connect : null)),
      ]);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 420, child: left), const SizedBox(width: 32), Expanded(child: right)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 20), right]),
      );
    });
  }
}

class _Radar extends CustomPainter {
  final int found;
  final bool scanning;
  _Radar(this.found, this.scanning);
  @override
  void paint(Canvas c, Size s) {
    final o = Offset(s.width / 2, s.height / 2);
    final ring = Paint()
      ..color = C.card2
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final r in [0.3, 0.6, 0.95]) {
      c.drawCircle(o, min(s.width, s.height) / 2 * r, ring);
    }
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: 26, height: 30), const Radius.circular(7)), Paint()..color = C.blue);
    for (var i = 0; i < found; i++) {
      final a = -pi / 3 + i * 1.3;
      final p = o + Offset(cos(a), sin(a)) * (min(s.width, s.height) * 0.32);
      c.drawCircle(p, 14, Paint()..color = C.lime);
      c.drawCircle(
          p,
          24,
          Paint()
            ..color = C.lime.withAlpha(110)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_Radar o) => o.found != found || o.scanning != scanning;
}

// ---------------------------------------------------------------- canlı ekran
class LiveView extends StatefulWidget {
  const LiveView({super.key});
  @override
  State<LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<LiveView> {
  DisplayClient get cl => DisplayClient.I;

  @override
  Widget build(BuildContext context) {
    final s = cl.session;
    final active = cl.sessionActive;
    final notice = DateTime.now().difference(cl.noticeAt).inSeconds < 8 ? cl.notice : '';
    return Column(children: [
      _topBar(s, active),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(children: [
          if (cl.conn == 'lost' || cl.conn == 'connecting')
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: statusBar('Bağlantı koptu · yeniden bağlanıyor (${max(1, cl.attempt)}. deneme)',
                    'Telefon ölçmeye ve kaydetmeye devam ediyor. Bağlantı gelince kaçan vuruşlar eksiksiz gelir.',
                    action: 'Şimdi dene', onAction: cl.retryNow, icon: Icons.wifi_off)),
          if (cl.conn == 'ok' && !cl.phoneReady)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: statusBar(active ? 'Kamera oynadı · seans duraklatıldı' : 'Telefon kalibrasyon bekliyor',
                    'Bu arada ölçülen vuruşlar puanlanmaz. Telefonda kalibrasyonu tamamla; seans kaldığı yerden sürer.',
                    icon: Icons.videocam_off_outlined)),
          if (notice.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: statusBar(notice, '', color: C.muted, icon: Icons.info_outline)),
        ]),
      ),
      Expanded(child: active ? _live(s!) : _modes()),
    ]);
  }

  Widget _topBar(Map? s, bool active) {
    final pid = active ? s!['player'] as String? : cl.state?['player'] as String?;
    final okColor = cl.conn == 'ok' ? C.lime : C.orange;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))),
      child: Row(children: [
        Container(width: 20, height: 20, decoration: const BoxDecoration(color: C.lime, shape: BoxShape.circle)),
        const SizedBox(width: 12),
        Flexible(
            child: Text(active ? s!['title'] as String : 'Ne çalışalım?',
                overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600))),
        const SizedBox(width: 12),
        Flexible(
            child: Text(
                '${pid == null ? '' : Store.I.playerName(pid)}${active && s!['target'] != null ? ' · hedef ${(s!['target'] as num).round()} rps' : ''}',
                overflow: TextOverflow.ellipsis,
                style: tMuted)),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: okColor, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(cl.conn == 'ok' ? '${cl.phoneName} · ${cl.transportLabel}' : 'bağlantı yok', style: const TextStyle(fontSize: 13)),
          ]),
        ),
        IconButton(
            tooltip: Settings.voice ? 'Sesli sonuç açık' : 'Sesli sonuç kapalı',
            onPressed: () => setState(() => Settings.voice = !Settings.voice),
            icon: Icon(Settings.voice ? Icons.volume_up : Icons.volume_off)),
        IconButton(
            tooltip: 'Sporcular ve geçmiş',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AthletesPage())),
            icon: const Icon(Icons.groups_outlined)),
        if (active)
          secondaryButton('Seansı bitir', () async {
            final r = await cl.cmd('stop', {'sessionId': s!['id']});
            if (mounted) showAck(context, r);
          }, expand: false),
        PopupMenuButton<String>(
          color: C.card,
          onSelected: (v) {
            if (v == 'disc') cl.disconnect();
            if (v == 'role') openRolePage(context);
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'disc', child: Text('Bağlantıyı kes, başka telefon seç')),
            PopupMenuItem(value: 'role', child: Text('Bu cihazın rolünü değiştir')),
          ],
        ),
      ]),
    );
  }

  // ---- mod seçimi (seans yokken)
  String mode = 'serve';
  double target = 50;

  Widget _modes() {
    final sum = cl.lastSummary;
    final players = Store.I.players;
    final cur = cl.state?['player'] as String?;
    const icons = {
      'serve': Icons.flag_outlined,
      'open': Icons.sports_tennis,
      'skill': Icons.speed,
      'spinhunt': Icons.star_outline,
      'variation': Icons.swap_horiz,
      'accuracy': Icons.my_location
    };
    String best(String m) {
      if (cur == null) return '';
      final ss = Store.I.sessionsOf(cur).where((s) => s.mode == m).toList();
      if (ss.isEmpty) return '';
      if (m == 'serve') return 'Son: ${ss.first.points}/${ss.first.shots} hedefte';
      if (m == 'open') return '${Store.I.shotsOf(cur).where((s) => s.mode == 'open').length} vuruş';
      final b = ss.reduce((a, b) => a.points >= b.points ? a : b);
      return 'Rekor ${b.points}';
    }

    return LayoutBuilder(builder: (ctx, cons) {
      final wide = cons.maxWidth > 900;
      final grid = GridView.count(
        crossAxisCount: wide ? 3 : 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: wide ? 1.5 : 1.7,
        children: [
          for (final id in modeIds)
            InkWell(
              onTap: () => setState(() => mode = id),
              borderRadius: BorderRadius.circular(18),
              child: panel(
                border: mode == id ? C.lime : null,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(icons[id], color: C.lime, size: 36),
                    const Spacer(),
                    if (best(id).isNotEmpty) pill(best(id), color: mode == id ? C.bg : C.muted, bg: mode == id ? C.lime : C.card2),
                  ]),
                  const Spacer(),
                  Text(modeTitle(id), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                  Text(modeById(id)!.description, style: tMuted, maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
        ],
      );
      final side = panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(modeTitle(mode).toUpperCase(), style: tLabel),
        const SizedBox(height: 8),
        if (mode == 'serve') ...[
          const Text('Hedef spin'),
          Text('${target.round()} rps', style: bigNum(64, color: C.lime)),
          Slider(value: target, min: 20, max: maxReliableRps, divisions: 45, onChanged: (v) => setState(() => target = v)),
          Text('Telefon 240 fps\'te ${maxReliableRps.round()} rps\'e kadar güvenilir ölçer. Üstündeki ölçümler kaydedilir ama puanlanmaz.',
              style: tMuted),
        ] else
          Text(modeById(mode)!.description, style: tMuted),
        const SizedBox(height: 16),
        primaryButton('Başlat', cl.connected && cl.phoneReady ? _start : null),
        if (!cl.phoneReady) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Telefonda kalibrasyon bitince başlatılabilir.', style: tMuted)),
      ]));
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (sum != null) ...[_summary(sum), const SizedBox(height: 16)],
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final p in players)
              ChoiceChip(
                  label: Text(p.name),
                  selected: p.id == cur,
                  onSelected: (_) async {
                    final r = await cl.cmd('player', {'id': p.id});
                    if (mounted) showAck(context, r);
                  }),
            ActionChip(
                label: const Text('+ Sporcu'),
                onPressed: () async {
                  final n = await askText(context, 'Yeni sporcu');
                  if (n == null || n.isEmpty) return;
                  final r = await cl.cmd('player_add', {'name': n});
                  if (mounted) showAck(context, r, '$n eklendi');
                }),
          ]),
          const SizedBox(height: 16),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: grid), const SizedBox(width: 16), SizedBox(width: 320, child: side)])
          else ...[
            grid,
            const SizedBox(height: 16),
            side
          ],
        ]),
      );
    });
  }

  Future<void> _start() async {
    final r = await cl.cmd('start', {'mode': mode, if (mode == 'serve') 'target': target.roundToDouble()});
    if (mounted) showAck(context, r);
  }

  Widget _summary(Map m) {
    final r = SessionRecord.fromJson(m);
    Widget st(String l, String v, String u) => panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: C.muted, fontSize: 13)),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(v, style: bigNum(36)),
            Text(' $u', style: const TextStyle(color: C.muted)),
          ]),
        ]));
    final prevBest = Store.I.sessionsOf(r.player).where((s) => s.mode == r.mode && s.id != r.id).fold<int?>(null, (b, s) => b == null || s.points > b ? s.points : b);
    final record = r.mode != 'open' && r.mode != 'serve' && (prevBest == null || r.points > prevBest);
    return panel(
        border: C.lime,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r.modeTitle.toUpperCase()} BİTTİ · ${Store.I.playerName(r.player).toUpperCase()} · ${r.shots} VURUŞ', style: tLabel),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(r.mode == 'serve' ? '${r.points}/${r.shots}' : '${r.points}', style: bigNum(84, color: C.lime)),
            const SizedBox(width: 12),
            if (record) pill('Yeni rekor', color: C.bg, bg: C.lime),
            if (prevBest != null && r.mode != 'serve' && r.mode != 'open') Padding(padding: const EdgeInsets.only(left: 8), child: Text('önceki en iyi $prevBest', style: tMuted)),
          ]),
          if (r.measured > r.shots)
            Text('${r.measured - r.shots} ölçüm sayılmadı (240 fps sınırı ya da güvenilmez ölçüm); hak yemedi.', style: tMuted),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            SizedBox(width: 200, child: st('En yüksek spin', fmt(r.maxRps), 'rps')),
            SizedBox(width: 200, child: st('Ortalama spin', fmt(r.avgRps), 'rps')),
            SizedBox(width: 200, child: st('Ortalama hız', fmt(r.avgSpeed), 'km/s')),
            SizedBox(width: 200, child: st('Tutarlılık', fmt(r.spinStd, 1), 'rps sapma')),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            secondaryButton('Tekrar oyna', cl.connected && cl.phoneReady
                ? () async {
                    final res = await cl.cmd('start', {'mode': r.mode, if (r.mode == 'serve') 'target': r.target ?? 50.0});
                    if (mounted) showAck(context, res);
                  }
                : null,
                expand: false),
            const SizedBox(width: 10),
            secondaryButton('Seans dökümü',
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionsPage(r.player))), expand: false),
            const SizedBox(width: 10),
            TextButton(onPressed: () => setState(() => cl.lastSummary = null), child: const Text('Kapat')),
          ]),
        ]));
  }

  // ---- canlı sonuç (seans sürerken)
  Widget _live(Map s) {
    final shot = cl.lastShot != null && cl.lastShot!.session == s['id'] ? cl.lastShot : null;
    final shots = cl.liveShots;
    final target = (s['target'] as num?)?.toDouble();
    final counted = (s['counted'] as num?)?.toInt() ?? 0, total = (s['total'] as num?)?.toInt() ?? 0;
    final hint = (s['hint'] as String?) ?? '';
    Color bannerColor = C.card2;
    if (shot != null) bannerColor = !shot.counted ? C.orange : (shot.hit == false ? C.orange : C.lime);
    final bannerText = shot == null ? (hint.isEmpty ? 'Vuruş bekleniyor' : hint) : shot.feedback;
    final maxC = shot == null ? 1.0 : [shot.topspinRpm.abs(), shot.sidespinRpm.abs(), shot.gyroRpm.abs(), 1.0].reduce(max);
    return LayoutBuilder(builder: (ctx, cons) {
      final wide = cons.maxWidth > 1000;
      final banner = Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(color: bannerColor, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Expanded(
              child: Text(bannerText.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: bannerColor == C.card2 ? C.text : C.bg))),
          Text('${s['points']} puan · ${total > 0 ? '$counted/$total' : '#$counted'}',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: bannerColor == C.card2 ? C.text : C.bg)),
        ]),
      );
      final dial = panel(
          child: SizedBox(
              height: 320,
              child: SpinDial(rps: shot?.spinRps, target: target, type: shot?.spinType ?? '', counted: shot?.counted ?? true)));
      final speed = panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          const SizedBox(width: 50, child: Text('Hız', style: tMuted)),
          Text(shot == null ? '—' : '${shot.speedKmh.round()}', style: bigNum(60)),
          const Text(' km/s', style: TextStyle(color: C.muted, fontSize: 16)),
          const Spacer(),
          const Text('0 – 120', style: tMuted),
        ]),
        const SizedBox(height: 10),
        SpeedBar(shot?.speedKmh),
      ]));
      final tiles = Row(children: [
        Expanded(
            child: panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Spin etkisi', style: tMuted),
          Text(shot == null ? '—' : shot.spinEffect.toStringAsFixed(2), style: bigNum(48)),
          Text(shot?.effectLabel ?? ' ', style: tMuted),
          Text('Güç ${shot == null ? '—' : shot.power.round()}', style: const TextStyle(fontSize: 13)),
        ]))),
        const SizedBox(width: 14),
        Expanded(
            child: panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Spin bileşenleri (rpm)', style: tMuted),
          const SizedBox(height: 6),
          componentBar((shot?.topspinRpm ?? 0) >= 0 ? 'üst' : 'alt', shot?.topspinRpm ?? 0, maxC, C.orange),
          componentBar('yan', shot?.sidespinRpm ?? 0, maxC, C.blue),
          componentBar('gyro', shot?.gyroRpm ?? 0, maxC, C.muted),
        ]))),
      ]);
      final rpsList = shots.where((x) => x.counted).map((x) => x.spinRps).toList();
      final last = rpsList.sublist(max(0, rpsList.length - 10));
      final bottom = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            flex: 14,
            child: panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Yandan yörünge', style: tMuted),
              SizedBox(height: 170, child: CustomPaint(painter: SideTrajectory(shot), size: Size.infinite)),
            ]))),
        const SizedBox(width: 14),
        Expanded(
            flex: 10,
            child: panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Düşüş yerleri · bu seans', style: tMuted),
              SizedBox(
                  height: 170,
                  child: CustomPaint(
                      painter: TableTop(shots,
                          half: ((cl.calib?['half'] as String?) ?? 'player'), targetCell: (s['cell'] as num?)?.toInt()),
                      size: Size.infinite)),
            ]))),
        const SizedBox(width: 14),
        Expanded(
            flex: 10,
            child: panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Son vuruşlar (rps)', style: tMuted),
              const SizedBox(height: 8),
              SizedBox(
                height: 162,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final v in last)
                    Expanded(
                        child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        Container(
                            height: (v / 100 * 130).clamp(4.0, 130.0).toDouble(),
                            decoration: BoxDecoration(
                                color: target != null && v >= target ? C.lime : const Color(0xFF33415A),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
                        const SizedBox(height: 4),
                        Text('${v.round()}', style: const TextStyle(fontSize: 11, color: C.muted)),
                      ]),
                    )),
                ]),
              ),
            ]))),
      ]);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          banner,
          const SizedBox(height: 14),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 380, child: dial),
              const SizedBox(width: 14),
              Expanded(child: Column(children: [speed, const SizedBox(height: 14), tiles])),
            ])
          else ...[
            dial,
            const SizedBox(height: 14),
            speed,
            const SizedBox(height: 14),
            tiles
          ],
          const SizedBox(height: 14),
          bottom,
        ]),
      );
    });
  }
}
