import 'package:flutter/material.dart';
import 'client.dart';
import 'hub.dart';
import 'models.dart';
import 'store.dart';
import 'theme.dart';

/// Komutu doğru yere gönder: ölçüm telefonunda doğrudan otoriteye, ekran cihazında telefona.
/// Kurallar her iki yolda aynı (Hub.command).
Future<Map> sendCmd(String c, [Map<String, dynamic> args = const {}]) async {
  if (Settings.role == 'measure') {
    return Hub.I.command('local', {'t': 'cmd', 'cmdId': newId('l'), 'c': c, ...args});
  }
  return DisplayClient.I.cmd(c, args);
}

/// Komut sonucunu göster; başarılıysa true.
bool showAck(BuildContext context, Map r, [String okText = '']) {
  final ok = r['ok'] == true;
  final text = ok ? okText : (r['reason'] as String? ?? 'Olmadı');
  if (text.isNotEmpty && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(text, style: TextStyle(color: ok ? C.bg : C.text)), backgroundColor: ok ? C.lime : C.warnBg, duration: const Duration(seconds: 3)));
  }
  return ok;
}

Future<String?> askText(BuildContext context, String title, {String initial = '', String hint = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
            backgroundColor: C.card,
            title: Text(title),
            content: TextField(
                controller: c, autofocus: true, maxLines: hint.isEmpty ? 1 : 4, decoration: InputDecoration(hintText: hint)),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Vazgeç')),
              TextButton(onPressed: () => Navigator.of(ctx).pop(c.text.trim()), child: const Text('Tamam')),
            ],
          ));
}
