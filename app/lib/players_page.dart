import 'package:flutter/material.dart';
import 'state.dart';

class PlayersPage extends StatefulWidget {
  const PlayersPage({super.key});
  @override
  State<PlayersPage> createState() => _PlayersPageState();
}

class _PlayersPageState extends State<PlayersPage> {
  Future<String?> _askName(String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(title),
              content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'İsim')),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Vazgeç')),
                TextButton(onPressed: () => Navigator.of(ctx).pop(c.text), child: const Text('Tamam')),
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.I;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Oyuncular')),
      floatingActionButton: FloatingActionButton(
          onPressed: () async {
            final n = await _askName('Yeni oyuncu', '');
            if (n != null) {
              await app.addPlayer(n);
              setState(() {});
            }
          },
          child: const Icon(Icons.add)),
      body: ListView(children: [
        for (final p in app.players)
          ListTile(
            leading: Icon(p.id == app.currentId ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: Colors.amber),
            title: Text(p.name, style: const TextStyle(color: Colors.white)),
            subtitle: Text('${app.shots(p.id).length} vuruş', style: const TextStyle(color: Colors.white54)),
            onTap: () async {
              await app.setCurrent(p.id);
              setState(() {});
            },
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  icon: const Icon(Icons.edit, color: Colors.white54),
                  onPressed: () async {
                    final n = await _askName('İsmi değiştir', p.name);
                    if (n != null && n.trim().isNotEmpty) {
                      await app.renamePlayer(p.id, n);
                      setState(() {});
                    }
                  }),
              if (app.players.length > 1)
                IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white54),
                    onPressed: () async {
                      await app.deletePlayer(p.id);
                      setState(() {});
                    }),
            ]),
          ),
      ]),
    );
  }
}
