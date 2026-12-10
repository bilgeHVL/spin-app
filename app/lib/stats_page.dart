import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models.dart';
import 'state.dart';
import 'widgets.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  double _avg(List<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  double _max(List<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a > b ? a : b);

  Widget _chart(String title, List<double> v, Color c) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 4),
        SizedBox(height: 80, child: CustomPaint(size: Size.infinite, painter: LineChart(v, c))),
      ]));

  @override
  Widget build(BuildContext context) {
    final app = AppState.I;
    final shots = app.shots().where((s) => s.reliable).toList();
    final sessions = app.sessions().reversed.toList();
    final last = shots.length > 40 ? shots.sublist(shots.length - 40) : shots;
    final speeds = shots.map((s) => s.speedKmh).toList();
    final rps = shots.map((s) => s.spinRps).toList();
    final effects = shots.map((s) => s.spinEffect).toList();
    final powers = shots.map((s) => s.power).toList();

    final best = <String, SessionRecord>{};
    for (final s in sessions) {
      final b = best[s.mode];
      if (b == null || s.points > b.points) best[s.mode] = s;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('İstatistik – ${app.current.name}'),
        actions: [
          IconButton(
              icon: const Icon(Icons.copy),
              tooltip: 'CSV kopyala',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: app.exportCsv()));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV panoya kopyalandı')));
              }),
          IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Verileri sil',
              onPressed: () async {
                final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                          title: const Text('Bu oyuncunun tüm verileri silinsin mi?'),
                          actions: [
                            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Vazgeç')),
                            TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Sil')),
                          ],
                        ));
                if (ok == true) {
                  await app.clearShots();
                  if (context.mounted) Navigator.of(context).pop();
                }
              }),
        ],
      ),
      backgroundColor: Colors.black,
      body: shots.isEmpty
          ? const Center(child: Text('Henüz kayıtlı vuruş yok', style: TextStyle(color: Colors.white54)))
          : ListView(padding: const EdgeInsets.all(16), children: [
              Wrap(spacing: 24, runSpacing: 8, children: [
                _stat('Vuruş', '${shots.length}'),
                _stat('Ort. hız', '${_avg(speeds).toStringAsFixed(1)} km/s'),
                _stat('En yüksek hız', '${_max(speeds).toStringAsFixed(0)} km/s'),
                _stat('Ort. spin', '${_avg(rps).toStringAsFixed(1)} rps'),
                _stat('En yüksek spin', '${_max(rps).toStringAsFixed(0)} rps'),
                _stat('Ort. spin etkisi', _avg(effects).toStringAsFixed(2)),
                _stat('Ort. güç', _avg(powers).toStringAsFixed(0)),
                _stat('En yüksek güç', _max(powers).toStringAsFixed(0)),
              ]),
              const SizedBox(height: 16),
              _chart('Son ${last.length} vuruş – hız (km/s)', last.map((s) => s.speedKmh).toList(), Colors.lightBlueAccent),
              _chart('Son ${last.length} vuruş – spin (rps)', last.map((s) => s.spinRps).toList(), Colors.orangeAccent),
              _chart('Son ${last.length} vuruş – güç', last.map((s) => s.power).toList(), Colors.greenAccent),
              const Text('Sadece güvenilir spin ölçümleri sayılır.', style: TextStyle(color: Colors.white38, fontSize: 11)),
              const SizedBox(height: 16),
              if (best.isNotEmpty) ...[
                const Text('En iyi skorlar', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                for (final b in best.values)
                  ListTile(
                      dense: true,
                      title: Text(b.modeTitle, style: const TextStyle(color: Colors.white)),
                      trailing: Text('${b.points} puan', style: const TextStyle(color: Colors.amber))),
                const SizedBox(height: 12),
              ],
              if (sessions.isNotEmpty) ...[
                const Text('Son seanslar', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                for (final s in sessions.take(15))
                  ListTile(
                      dense: true,
                      title: Text('${s.modeTitle} · ${s.shots} vuruş', style: const TextStyle(color: Colors.white)),
                      subtitle: Text(
                          '${s.time.day}.${s.time.month}.${s.time.year} ${s.time.hour}:${s.time.minute.toString().padLeft(2, '0')}'
                          ' · ort ${s.avgRps.toStringAsFixed(0)} rps · ${s.avgSpeed.toStringAsFixed(0)} km/s',
                          style: const TextStyle(color: Colors.white54)),
                      trailing: Text('${s.points}', style: const TextStyle(color: Colors.amber, fontSize: 18))),
              ],
            ]),
    );
  }

  Widget _stat(String label, String value) => SizedBox(
      width: 130,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
      ]));
}
