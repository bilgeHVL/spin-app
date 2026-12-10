import 'package:flutter/material.dart';
import 'modes.dart';
import 'players_page.dart';
import 'session_page.dart';
import 'state.dart';
import 'stats_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  void initState() {
    super.initState();
    AppState.I.addListener(_r);
  }

  @override
  void dispose() {
    AppState.I.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _open(Mode m) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionPage(mode: m)));
    if (mounted) setState(() {});
  }

  Future<void> _serve() async {
    var v = 60.0;
    final target = await showDialog<double>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
                  title: const Text('Hedef spin'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${v.round()} rps', style: const TextStyle(fontSize: 24)),
                    Slider(value: v, min: 20, max: 100, divisions: 80, onChanged: (x) => set(() => v = x)),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Vazgeç')),
                    TextButton(onPressed: () => Navigator.of(ctx).pop(v), child: const Text('Başla')),
                  ],
                )));
    if (target != null) await _open(ServeTraining(target));
  }

  Widget _card(String title, String desc, IconData icon, VoidCallback onTap) => Card(
      color: const Color(0xFF1A1A1A),
      child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(icon, color: Colors.amber, size: 30),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
                  Text(desc, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                ])),
              ]))));

  @override
  Widget build(BuildContext context) {
    final app = AppState.I;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('Spin Ölçer – ${app.current.name}'),
        actions: [
          IconButton(
              tooltip: app.voice ? 'Sesli sonuç açık' : 'Sesli sonuç kapalı',
              icon: Icon(app.voice ? Icons.volume_up : Icons.volume_off),
              onPressed: () => app.setVoice(!app.voice)),
          IconButton(
              tooltip: 'Oyuncular',
              icon: const Icon(Icons.people),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlayersPage()))),
          IconButton(
              tooltip: 'İstatistik',
              icon: const Icon(Icons.bar_chart),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StatsPage()))),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        _card('Serbest oyun', OpenPlay().description, Icons.sports_tennis, () => _open(OpenPlay())),
        _card('Servis antrenmanı', 'Hedef spin belirle, her servisi değerlendir.', Icons.flag, _serve),
        _card('Beceri testi', SkillTest().description, Icons.speed, () => _open(SkillTest())),
        _card('Oyun: Spin avı', SpinHunt().description, Icons.rotate_right, () => _open(SpinHunt())),
        _card('Oyun: Varyasyon', Variation().description, Icons.swap_horiz, () => _open(Variation())),
        _card('Oyun: İsabet', Accuracy().description, Icons.my_location, () => _open(Accuracy())),
      ]),
    );
  }
}
