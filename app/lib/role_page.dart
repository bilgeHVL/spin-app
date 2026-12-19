import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'bridge.dart';
import 'display_pages.dart';
import 'measure_page.dart';
import 'store.dart';
import 'theme.dart';

/// Ölçüm yalnız iPhone'da (240 fps kareler uygulamaya yalnız iOS'ta güvenilir ulaşıyor); ekran her platformda.
bool get canMeasure => Platform.isIOS;

Future<void> applyOrientation(String role) async {
  if (!(Platform.isIOS || Platform.isAndroid)) return;
  await SystemChrome.setPreferredOrientations(role == 'measure'
      ? [DeviceOrientation.landscapeRight] // kalibrasyon sırasında yön değişmesin
      : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
}

Widget homeFor(String role) => role == 'measure' && canMeasure ? const MeasurePage() : const DisplayHome();

Future<void> openRolePage(BuildContext context) =>
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const RolePage()), (_) => false);

class RolePage extends StatefulWidget {
  const RolePage({super.key});
  @override
  State<RolePage> createState() => _RolePageState();
}

class _RolePageState extends State<RolePage> {
  final name = TextEditingController(text: Settings.deviceName);

  @override
  void initState() {
    super.initState();
    if (name.text.isEmpty) _defaultName();
  }

  Future<void> _defaultName() async {
    String n;
    if (Platform.isIOS) {
      n = await Bridge.I.deviceName();
    } else {
      try {
        n = Platform.localHostname;
      } catch (_) {
        n = '';
      }
      if (n.isEmpty || n == 'localhost') n = Platform.isAndroid ? 'Android tablet' : 'Bilgisayar';
    }
    if (mounted && name.text.isEmpty) setState(() => name.text = n);
  }

  Future<void> _choose(String role) async {
    final n = name.text.trim();
    Settings.deviceName = n.isEmpty ? (role == 'measure' ? 'iPhone' : 'Ekran') : n;
    Settings.role = role;
    await applyOrientation(role);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => homeFor(role)), (_) => false);
  }

  Widget _card(String role, IconData icon, String title, String text, bool enabled) => Expanded(
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: InkWell(
            onTap: enabled ? () => _choose(role) : null,
            borderRadius: BorderRadius.circular(20),
            child: panel(
              border: role == 'measure' && enabled ? C.lime : C.line,
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: C.lime, size: 48),
                const SizedBox(height: 12),
                Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(text, style: tMuted),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 22, height: 22, decoration: const BoxDecoration(color: C.lime, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                const Text('SPIN ÖLÇER', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 2)),
              ]),
              const SizedBox(height: 18),
              const Text('Bu cihaz ne iş yapacak?', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              const Text('İki cihaza da aynı uygulama kurulur. Laptop için kurulum gerekmez: tarayıcı yeter. Seçim sonradan değişir.', style: tMuted),
              const SizedBox(height: 16),
              SizedBox(
                width: 420,
                child: TextField(controller: name, decoration: const InputDecoration(labelText: 'Bu cihazın adı', filled: true, fillColor: C.card)),
              ),
              const SizedBox(height: 18),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _card('measure', Icons.smartphone, 'Ölçüm cihazı',
                    canMeasure ? 'Ağ direğine takılan iPhone. 240 fps kamerayla hızı, spini ve düşüş yerini ölçer, kaydı tutar.' : 'Yalnız iPhone\'da: bu cihazın kamerası 240 fps kareleri uygulamaya vermiyor.',
                    canMeasure),
                const SizedBox(width: 16),
                _card('display', Icons.tablet_mac, 'Ekran cihazı',
                    'Tablet, telefon ya da bilgisayar (iOS, Android, Windows). Sonuçları canlı gösterir, sesli okur, seansı ve sporcuları yönetir.', true),
              ]),
            ]),
          ),
        ),
      );
}
