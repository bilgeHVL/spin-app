import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'actions.dart';
import 'models.dart';
import 'modes.dart';
import 'painters.dart';
import 'performance.dart';
import 'store.dart';
import 'theme.dart';

String _delta(double? d, {int digits = 1, String unit = ''}) {
  if (d == null) return '';
  final s = d >= 0 ? '+' : '−';
  return '$s${d.abs().toStringAsFixed(digits)}$unit';
}

Widget _avatar(Player p, {double size = 36}) {
  const colors = [C.lime, C.blue, C.orange, Color(0xFFC084FC), Color(0xFF5EEAD4)];
  final col = colors[p.id.hashCode.abs() % colors.length];
  return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: col, shape: BoxShape.circle),
      child: Text(p.initial, style: TextStyle(color: C.bg, fontWeight: FontWeight.w700, fontSize: size * 0.4)));
}

Future<void> exportCsv(BuildContext context, [String? pid]) async {
  final csv = Store.I.exportCsv(pid);
  final f = await Store.I.writeExport(pid == null ? 'spin_gecmis.csv' : 'spin_${Store.I.playerName(pid).replaceAll(' ', '_')}.csv', '\uFEFF$csv');
  await Store.I.writeExport('spin_yedek.json', Store.I.exportJson());
  await Clipboard.setData(ClipboardData(text: csv));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: C.card2,
        content: Text('CSV panoya kopyalandı ve kaydedildi: ${f.path.split('/').last} (Dosyalar › Spin Ölçer). Tam yedek: spin_yedek.json')));
  }
}

/// Takım listesi: dönem ortalamaları, önceki döneme göre fark, eğilim, öne çıkanlar.
class AthletesPage extends StatefulWidget {
  const AthletesPage({super.key});
  @override
  State<AthletesPage> createState() => _AthletesPageState();
}

class _AthletesPageState extends State<AthletesPage> {
  int days = 30;
  @override
  void initState() {
    super.initState();
    Store.I.addListener(_r);
  }

  @override
  void dispose() {
    Store.I.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _add() async {
    final name = await askText(context, 'Yeni sporcu');
    if (name == null || name.isEmpty || !mounted) return;
    final r = await sendCmd('player_add', {'name': name});
    if (mounted) showAck(context, r, '$name eklendi');
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final shots = Store.I.shots;
    final rows = <(Player, Comparison, List<double?>, SessionRecord?)>[];
    for (final p in Store.I.players) {
      final cmp = compare(shots, p.id, now, days);
      final wk = weekly(shots, p.id, now, 7).map((w) => w.$1).toList();
      final ss = Store.I.sessionsOf(p.id);
      rows.add((p, cmp, wk, ss.isEmpty ? null : ss.first));
    }
    // öne çıkanlar
    (Player, double)? improved;
    final attention = <String>[];
    for (final r in rows) {
      final d = r.$2.dAvgSpin;
      if (d != null && d > 0 && (improved == null || d > improved.$2)) improved = (r.$1, d);
      final last = r.$4;
      if (last == null || now.difference(last.startTime).inDays >= 14) {
        attention.add(last == null ? '${r.$1.name} henüz ölçüm yapmadı.' : '${r.$1.name} ${now.difference(last.startTime).inDays} gündür ölçüm yapmadı.');
      }
      final w = r.$3.whereType<double>().toList();
      if (w.length >= 3 && w[w.length - 1] < w[w.length - 2] && w[w.length - 2] < w[w.length - 3]) {
        attention.add('${r.$1.name}: ortalama spin 3 haftadır düşüyor.');
      }
    }
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        title: const Text('Sporcular'),
        actions: [
          IconButton(tooltip: 'Sporcu ekle', onPressed: _add, icon: const Icon(Icons.person_add_alt)),
          IconButton(tooltip: 'Dışa aktar / yedekle', onPressed: () => exportCsv(context), icon: const Icon(Icons.ios_share)),
        ],
      ),
      body: LayoutBuilder(builder: (ctx, cons) {
        final wide = cons.maxWidth > 1000;
        final table = _table(rows, cons.maxWidth > 760);
        final side = _highlights(improved, attention);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                  child: Text('Spin yalnız güvenilir ölçümlerden. Fark: önceki $days güne göre. 10\'dan az vuruşta değer gösterilmez.',
                      style: tMuted)),
              segmented<int>([(7, '7 gün'), (30, '30 gün'), (90, '90 gün')], days, (v) => setState(() => days = v)),
            ]),
            const SizedBox(height: 12),
            if (wide)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: table),
                const SizedBox(width: 16),
                SizedBox(width: 280, child: side),
              ])
            else ...[
              table,
              const SizedBox(height: 12),
              side
            ],
          ]),
        );
      }),
    );
  }

  Widget _table(List<(Player, Comparison, List<double?>, SessionRecord?)> rows, bool full) {
    TableRow header() => TableRow(decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))), children: [
          for (final h in ['SPORCU', 'ORT. SPİN', 'ÜST %10', 'HIZ', 'SERVİS HEDEF', if (full) 'SAPMA', if (full) 'EĞİLİM'])
            Padding(padding: const EdgeInsets.all(10), child: Text(h, style: tLabel, textAlign: h == 'SPORCU' ? TextAlign.left : TextAlign.right)),
        ]);
    Widget cell(String t, {Color color = C.text, double size = 14}) =>
        Padding(padding: const EdgeInsets.all(10), child: Text(t, textAlign: TextAlign.right, style: TextStyle(fontSize: size, color: color)));
    return panel(
      padding: EdgeInsets.zero,
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2.4)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          header(),
          for (final r in rows)
            TableRow(children: [
              InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AthletePage(r.$1.id))),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    _avatar(r.$1),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.$1.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text('${r.$1.hand} el · son: ${r.$4 == null ? '—' : fmtDate(r.$4!.startTime)}', style: const TextStyle(fontSize: 12, color: C.muted)),
                    ])),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(fmt(r.$2.cur.avgSpin, 1), style: bigNum(22)),
                  const SizedBox(width: 6),
                  Text(_delta(r.$2.dAvgSpin),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: (r.$2.dAvgSpin ?? 0) >= 0 ? C.lime : C.orange)),
                ]),
              ),
              cell(fmt(r.$2.cur.p90Spin)),
              cell(fmt(r.$2.cur.avgSpeed)),
              cell(r.$2.cur.serveHit == null ? '—' : '%${(r.$2.cur.serveHit! * 100).round()}'),
              if (full) cell(fmt(r.$2.cur.spinSd, 1)),
              if (full)
                Padding(
                    padding: const EdgeInsets.all(10),
                    child: r.$3.whereType<double>().length < 2
                        ? const Text('yetersiz veri', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: C.muted))
                        : SizedBox(height: 28, child: CustomPaint(painter: Sparkline(r.$3, (r.$2.dAvgSpin ?? 0) >= 0 ? C.lime : C.orange)))),
            ]),
        ],
      ),
    );
  }

  Widget _highlights((Player, double)? improved, List<String> attention) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('ÖNE ÇIKANLAR', style: tLabel),
        const SizedBox(height: 8),
        if (improved != null)
          panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('EN ÇOK GELİŞEN', style: TextStyle(color: C.lime, fontSize: 12, fontWeight: FontWeight.w600)),
            Text(improved.$1.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            Text('+${improved.$2.toStringAsFixed(1)} rps', style: bigNum(34, color: C.lime)),
            Text('ortalama spin, önceki $days güne göre', style: const TextStyle(fontSize: 12, color: C.muted)),
          ])),
        const SizedBox(height: 10),
        if (attention.isNotEmpty)
          panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('DİKKAT', style: TextStyle(color: C.orange, fontSize: 12, fontWeight: FontWeight.w600)),
            for (final a in attention.take(5)) Padding(padding: const EdgeInsets.only(top: 4), child: Text(a, style: const TextStyle(fontSize: 13))),
          ])),
        if (improved == null && attention.isEmpty) const Text('Karşılaştırma için iki dönemde de en az 10 güvenilir vuruş gerekir.', style: tMuted),
      ]);
}

/// Tek sporcunun performansı: KPI + fark, 12 haftalık eğilim, hedef, rekorlar, düşüş haritası, spin türleri, notlar.
class AthletePage extends StatefulWidget {
  final String playerId;
  const AthletePage(this.playerId, {super.key});
  @override
  State<AthletePage> createState() => _AthletePageState();
}

class _AthletePageState extends State<AthletePage> {
  Kind kind = Kind.serve;
  int days = 30;

  @override
  void initState() {
    super.initState();
    Store.I.addListener(_r);
  }

  @override
  void dispose() {
    Store.I.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _note() async {
    final t = await askText(context, 'Antrenör notu', hint: 'Gözlem, hedef, düzeltme…');
    if (t == null || t.isEmpty || !mounted) return;
    final r = await sendCmd('note_add', {'id': newId('n'), 'player': widget.playerId, 'text': t});
    if (mounted) showAck(context, r, 'Not eklendi');
  }

  Future<void> _goal(Player p) async {
    var g = p.goalRps ?? 55.0;
    var weeks = 6;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
                  backgroundColor: C.card,
                  title: const Text('Hedef: ortalama servis spini'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${g.round()} rps', style: bigNum(40, color: C.lime)),
                    Slider(value: g, min: 20, max: maxReliableRps, divisions: 45, onChanged: (v) => set(() => g = v)),
                    Text('$weeks hafta içinde'),
                    Slider(value: weeks.toDouble(), min: 1, max: 26, divisions: 25, onChanged: (v) => set(() => weeks = v.round())),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
                    TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Kaydet')),
                  ],
                )));
    if (ok != true || !mounted) return;
    final r = await sendCmd('player_edit', {
      'id': p.id,
      'goalRps': g.roundToDouble(),
      'goalDate': DateTime.now().add(Duration(days: 7 * weeks)).millisecondsSinceEpoch,
    });
    if (mounted) showAck(context, r, 'Hedef kaydedildi');
  }

  Future<void> _edit(Player p) async {
    final name = await askText(context, 'Sporcu adı', initial: p.name);
    if (name == null || !mounted) return;
    final hand = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(backgroundColor: C.card, title: const Text('Kullandığı el'), children: [
              SimpleDialogOption(onPressed: () => Navigator.of(ctx).pop('Sağ'), child: const Text('Sağ')),
              SimpleDialogOption(onPressed: () => Navigator.of(ctx).pop('Sol'), child: const Text('Sol')),
            ]));
    if (!mounted) return;
    final r = await sendCmd('player_edit', {'id': p.id, 'name': name.isEmpty ? p.name : name, 'hand': hand ?? p.hand});
    if (mounted) showAck(context, r, 'Kaydedildi');
  }

  @override
  Widget build(BuildContext context) {
    final p = Store.I.player(widget.playerId);
    if (p == null) return const Scaffold(body: Center(child: Text('Sporcu bulunamadı')));
    final now = DateTime.now();
    final all = Store.I.shotsOf(p.id);
    final cmp = compare(all, p.id, now, days, kind);
    final wk = weekly(all, p.id, now, 12, kind);
    final rec = records(all, p.id);
    final inPeriod = window(all, p.id, now.subtract(Duration(days: days)), now, kind);
    final types = spinTypes(inPeriod);
    final notes = Store.I.notesOf(p.id);
    final sessions = Store.I.sessionsOf(p.id);
    final goalW = p.goalRps == null ? null : weeksToGoal(weekly(all, p.id, now, 12, Kind.serve), p.goalRps!);
    final curServe = compare(all, p.id, now, 30, Kind.serve).cur.avgSpin;

    Widget kpi(String label, String value, String unit, String delta, bool good) => panel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12, color: C.muted)),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: bigNum(34)),
            Text(' $unit', style: const TextStyle(color: C.muted, fontSize: 13)),
          ]),
          Text(delta.isEmpty ? ' ' : delta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: good ? C.lime : C.orange)),
        ]));
    final kindName = kind == Kind.serve ? 'servis' : (kind == Kind.stroke ? 'vuruş' : 'tüm');
    final c = cmp.cur;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        titleSpacing: 0,
        title: Row(children: [
          _avatar(p, size: 38),
          const SizedBox(width: 10),
          Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            Text('${p.hand} el · ${all.length} vuruş · ${sessions.length} seans', style: const TextStyle(fontSize: 12, color: C.muted)),
          ])),
        ]),
        actions: [
          IconButton(tooltip: 'Düzenle', onPressed: () => _edit(p), icon: const Icon(Icons.edit_outlined)),
          IconButton(tooltip: 'Hedef', onPressed: () => _goal(p), icon: const Icon(Icons.flag_outlined)),
          IconButton(tooltip: 'Not ekle', onPressed: _note, icon: const Icon(Icons.note_add_outlined)),
          IconButton(
              tooltip: 'Seanslar',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionsPage(p.id))),
              icon: const Icon(Icons.history)),
          IconButton(tooltip: 'Dışa aktar', onPressed: () => exportCsv(context, p.id), icon: const Icon(Icons.ios_share)),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            segmented<Kind>([(Kind.serve, 'Servis'), (Kind.stroke, 'Vuruş'), (Kind.all, 'Tümü')], kind, (v) => setState(() => kind = v)),
            segmented<int>([(7, '7 g'), (30, '30 g'), (90, '90 g')], days, (v) => setState(() => days = v)),
            Text('${c.reliable} güvenilir $kindName ölçümü (${c.shots} toplam)', style: tMuted),
          ]),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (ctx, cons) {
            final n = cons.maxWidth > 900 ? 5 : (cons.maxWidth > 600 ? 3 : 2);
            final w = (cons.maxWidth - 12 * (n - 1)) / n;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final k in [
                kpi('Ortalama spin', fmt(c.avgSpin, 1), 'rps', _delta(cmp.dAvgSpin), (cmp.dAvgSpin ?? 0) >= 0),
                kpi('En iyiler (üst %10)', fmt(c.p90Spin), 'rps', _delta(cmp.dP90), (cmp.dP90 ?? 0) >= 0),
                if (kind != Kind.stroke)
                  kpi('Hedefe ulaşan servis', c.serveHit == null ? '—' : '%${(c.serveHit! * 100).round()}', '',
                      cmp.dHit == null ? '' : '${_delta(cmp.dHit! * 100, digits: 0)} puan', (cmp.dHit ?? 0) >= 0),
                kpi('Tutarlılık (sapma)', fmt(c.spinSd, 1), 'rps', cmp.dSd == null ? '' : (cmp.dSd! <= 0 ? '${cmp.dSd!.abs().toStringAsFixed(1)} daha tutarlı' : '${cmp.dSd!.toStringAsFixed(1)} daha dağınık'),
                    (cmp.dSd ?? 0) <= 0),
                kpi('Ortalama hız', fmt(c.avgSpeed), 'km/s', _delta(cmp.dSpeed), (cmp.dSpeed ?? 0) >= 0),
              ])
                SizedBox(width: w, child: k),
            ]);
          }),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (ctx, cons) {
            final chart = panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('12 haftalık $kindName spini', style: tMuted),
                const Spacer(),
                const Text('● ortalama  ', style: TextStyle(color: C.lime, fontSize: 12)),
                const Text('● üst %10', style: TextStyle(color: C.blue, fontSize: 12)),
              ]),
              const SizedBox(height: 6),
              SizedBox(height: 220, child: CustomPaint(painter: TrendChart(wk, goal: kind == Kind.stroke ? null : p.goalRps), size: Size.infinite)),
            ]));
            final right = Column(children: [
              panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('HEDEF', style: tLabel),
                const SizedBox(height: 4),
                if (p.goalRps == null)
                  const Text('Hedef yok. Bayrak simgesiyle servis spini hedefi koy.', style: tMuted)
                else ...[
                  Text('Ortalama servis spini ${p.goalRps!.round()} rps${p.goalDate == null ? '' : ' · ${fmtDate(DateTime.fromMillisecondsSinceEpoch(p.goalDate!))}'}'),
                  const SizedBox(height: 6),
                  ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                          value: curServe == null ? 0.0 : (curServe / p.goalRps!).clamp(0.0, 1.0).toDouble(),
                          minHeight: 10,
                          color: C.lime,
                          backgroundColor: C.line)),
                  const SizedBox(height: 4),
                  Text(
                      curServe == null
                          ? 'Son 30 günde yeterli servis ölçümü yok.'
                          : '${curServe.toStringAsFixed(1)} / ${p.goalRps!.round()}${goalW == null ? ' · şu gidişle ulaşılmıyor' : (goalW == 0 ? ' · ulaşıldı' : ' · bu gidişle yaklaşık $goalW hafta')}',
                      style: const TextStyle(fontSize: 12, color: C.muted)),
                ],
              ])),
              const SizedBox(height: 12),
              panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('REKORLAR', style: tLabel),
                const SizedBox(height: 4),
                _rec('En yüksek spin', rec.maxSpin == null ? '—' : '${rec.maxSpin!.spinRps.round()} rps · ${fmtDate(rec.maxSpin!.dateTime)}'),
                _rec('En hızlı vuruş', rec.maxSpeed == null ? '—' : '${rec.maxSpeed!.speedKmh.round()} km/s · ${fmtDate(rec.maxSpeed!.dateTime)}'),
                for (final m in ['spinhunt', 'skill', 'variation', 'accuracy'])
                  if (sessions.any((s) => s.mode == m))
                    _rec(modeTitle(m), () {
                      final b = sessions.where((s) => s.mode == m).reduce((a, b) => a.points >= b.points ? a : b);
                      return '${b.points} puan · ${fmtDate(b.startTime)}';
                    }()),
              ])),
            ]);
            return cons.maxWidth > 900
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: chart), const SizedBox(width: 12), SizedBox(width: 340, child: right)])
                : Column(children: [chart, const SizedBox(height: 12), right]);
          }),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [
            SizedBox(
                width: 320,
                child: panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Düşüş yerleri · son $days gün', style: tMuted),
                  const SizedBox(height: 6),
                  SizedBox(height: 150, child: CustomPaint(painter: TableTop(inPeriod.where((s) => s.bounced).toList()), size: Size.infinite)),
                ]))),
            SizedBox(
                width: 300,
                child: panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Spin türü dağılımı', style: tMuted),
                  const SizedBox(height: 8),
                  if (types.isEmpty) const Text('Veri yok', style: tMuted),
                  for (final e in types.entries)
                    componentBar(e.key.split(' ').first, e.value.toDouble(), types.values.fold(0, (a, b) => a + b).toDouble(),
                        e.key.startsWith('Alt') ? C.orange : (e.key.startsWith('Yan') ? C.blue : C.muted)),
                ]))),
            ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 300, maxWidth: 560),
                child: panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [const Text('Antrenör notları', style: tMuted), const Spacer(), TextButton(onPressed: _note, child: const Text('Not ekle'))]),
                  if (notes.isEmpty) const Text('Henüz not yok.', style: tMuted),
                  for (final n in notes.take(6))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                            '${fmtDate(DateTime.fromMillisecondsSinceEpoch(n.time))}${n.session.isEmpty ? '' : ' · ${Store.I.session(n.session)?.modeTitle ?? 'seans'}'}',
                            style: const TextStyle(fontSize: 12, color: C.muted)),
                        Text(n.text, style: const TextStyle(fontSize: 14)),
                      ]),
                    ),
                ]))),
          ]),
        ]),
      ),
    );
  }

  Widget _rec(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [Expanded(child: Text(a, style: const TextStyle(fontSize: 14))), Text(b, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))]));
}

/// Seans geçmişi ve seçili seansın vuruş vuruş dökümü.
class SessionsPage extends StatefulWidget {
  final String playerId;
  const SessionsPage(this.playerId, {super.key});
  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  String filter = 'all';
  String? selected;
  @override
  void initState() {
    super.initState();
    Store.I.addListener(_r);
  }

  @override
  void dispose() {
    Store.I.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    var list = Store.I.sessionsOf(widget.playerId);
    if (filter == 'serve') list = list.where((s) => s.mode == 'serve').toList();
    if (filter == 'games') list = list.where((s) => ['skill', 'spinhunt', 'variation', 'accuracy'].contains(s.mode)).toList();
    if (filter == 'open') list = list.where((s) => s.mode == 'open').toList();
    final sel = list.where((s) => s.id == selected).firstOrNull ?? list.firstOrNull;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(backgroundColor: C.bg, title: Text('Seanslar · ${Store.I.playerName(widget.playerId)}')),
      body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 300,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in [('all', 'Tümü'), ('serve', 'Servis'), ('games', 'Oyunlar'), ('open', 'Serbest')])
                ChoiceChip(label: Text(f.$2), selected: filter == f.$1, onSelected: (_) => setState(() => filter = f.$1)),
            ]),
            const SizedBox(height: 8),
            if (list.isEmpty) const Text('Seans yok', style: tMuted),
            for (final s in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () => setState(() => selected = s.id),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: sel?.id == s.id ? C.card2 : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: sel?.id == s.id ? C.lime : C.line, width: sel?.id == s.id ? 2 : 1)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(fmtDate(s.startTime), style: const TextStyle(fontSize: 12, color: C.muted)),
                        const Spacer(),
                        Text('${s.shots} vuruş${s.state == 'aborted' ? ' · yarım kaldı' : ''}', style: const TextStyle(fontSize: 12, color: C.muted)),
                      ]),
                      Row(children: [
                        Expanded(child: Text(s.modeTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                        Text(_scoreText(s), style: const TextStyle(color: C.lime)),
                      ]),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        const VerticalDivider(width: 1, color: C.line),
        Expanded(child: sel == null ? const Center(child: Text('Seans seç', style: tMuted)) : _detail(sel)),
      ]),
    );
  }

  String _scoreText(SessionRecord s) {
    if (s.mode == 'serve') return '${s.points}/${s.shots} hedefte';
    if (s.mode == 'open') return s.avgRps == null ? '—' : 'ort. ${s.avgRps!.round()} rps';
    if (s.mode == 'variation' || s.mode == 'accuracy') return '${s.points}/${s.shots}';
    return '${s.points} puan';
  }

  Widget _detail(SessionRecord s) {
    final shots = Store.I.shotsOfSession(s.id);
    final notes = Store.I.notesOf(s.player).where((n) => n.session == s.id).toList();
    final skipped = shots.where((x) => !x.counted).length;
    TableRow head() => TableRow(decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))), children: [
          for (final h in ['#', 'SAAT', 'SPİN', 'TÜR', 'HIZ', 'ETKİ', 'DÜŞÜŞ', 'DURUM']) Padding(padding: const EdgeInsets.all(8), child: Text(h, style: tLabel)),
        ]);
    Widget c(String t, {Color color = C.text, FontWeight w = FontWeight.w400}) =>
        Padding(padding: const EdgeInsets.all(8), child: Text(t, style: TextStyle(fontSize: 13, color: color, fontWeight: w)));
    String landing(Shot x) {
      if (!x.bounced) return '—';
      final half = x.bounceU < netU ? 'player' : 'opponent';
      final c = cellOf(x.bounceU, x.bounceV, half);
      if (!x.inTable || c < 0) return 'masa dışı';
      // ağa uzaklık: oyuncu yarısında 2. sütun ağa en yakın, rakip yarısında 0. sütun
      final col = c % 3, row = c ~/ 3;
      final depth = half == 'player' ? ['derin', 'orta', 'kısa'][col] : ['kısa', 'orta', 'derin'][col];
      return '$depth · ${row == 0 ? 'yakın' : 'uzak'} kenar';
    }

    final avg = s.avgRps, spd = s.avgSpeed;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${fmtDate(s.startTime)} · ${((s.end - s.start) / 60000).round()} dk', style: tMuted),
          Text('${s.modeTitle} · ${_scoreText(s)}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
        ])),
        secondaryButton(
            'Not ekle',
            () async {
              final t = await askText(context, 'Seans notu', hint: 'Bu seansla ilgili gözlem');
              if (t == null || t.isEmpty || !mounted) return;
              final r = await sendCmd('note_add', {'id': newId('n'), 'player': s.player, 'session': s.id, 'text': t});
              if (mounted) showAck(context, r, 'Not eklendi');
            },
            expand: false),
      ]),
      const SizedBox(height: 6),
      Text(
          '${shots.length} ölçüm, ${shots.length - skipped}\'i sayıldı.${skipped > 0 ? ' Sayılmayanlar kayıtta durur ama puana ve ortalamaya girmez (240 fps sınırı ya da güvenilmez ölçüm).' : ''}',
          style: tMuted),
      for (final n in notes) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Not: ${n.text}', style: const TextStyle(color: C.lime))),
      const SizedBox(height: 10),
      panel(
        padding: EdgeInsets.zero,
        child: Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {0: FixedColumnWidth(40), 7: FlexColumnWidth(2.2)},
          children: [
            head(),
            for (var i = 0; i < shots.length; i++)
              TableRow(children: [
                c('${i + 1}', color: C.muted),
                c('${shots[i].dateTime.hour.toString().padLeft(2, '0')}:${shots[i].dateTime.minute.toString().padLeft(2, '0')}:${shots[i].dateTime.second.toString().padLeft(2, '0')}'),
                c(shots[i].spinRps.round().toString(), color: shots[i].counted ? C.text : C.orange, w: FontWeight.w600),
                c(shots[i].spinType.split(' ').first.toLowerCase()),
                c(shots[i].speedKmh.round().toString()),
                c(shots[i].spinEffect.toStringAsFixed(2)),
                c(landing(shots[i])),
                c(shots[i].counted ? 'sayıldı · ${shots[i].feedback}' : 'sayılmadı', color: shots[i].counted ? C.lime : C.orange),
              ]),
            TableRow(decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line))), children: [
              c(''),
              c('Ortalama', w: FontWeight.w600),
              c(avg == null ? '—' : avg.toStringAsFixed(1), color: C.lime, w: FontWeight.w600),
              c(''),
              c(spd == null ? '—' : spd.toStringAsFixed(1), w: FontWeight.w600),
              c(''),
              c(''),
              c('yalnız sayılanlar', color: C.muted),
            ]),
          ],
        ),
      ),
    ]);
  }
}
