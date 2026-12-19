import 'dart:io';
import 'package:flutter/material.dart';
import 'bridge.dart';
import 'role_page.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Settings.load();
  await Store.I.load();
  if (Platform.isIOS) Bridge.I.init(); // doğal katman (kamera, yakın bağlantı) yalnız iOS'ta
  final role = Settings.role;
  if (role.isNotEmpty) await applyOrientation(role);
  runApp(SpinApp(role: role));
}

class SpinApp extends StatelessWidget {
  final String role;
  const SpinApp({super.key, required this.role});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Spin Ölçer',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: role.isEmpty || (role == 'measure' && !canMeasure) ? const RolePage() : homeFor(role),
      );
}
