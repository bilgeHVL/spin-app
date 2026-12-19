import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';

/// Gece maçı skorbordu teması: koyu zemin, top rengi neon sarı-yeşil, masa mavisi.
class C {
  static const bg = Color(0xFF0A0E13);
  static const card = Color(0xFF121821);
  static const card2 = Color(0xFF1A2230);
  static const line = Color(0xFF263041);
  static const text = Color(0xFFF2F5F8);
  static const muted = Color(0xFF93A1B5);
  static const lime = Color(0xFFD4FF3A);
  static const blue = Color(0xFF3D7BFF);
  static const orange = Color(0xFFFF8A3D);
  static const table = Color(0xFF1F4FC9);
  static const warnBg = Color(0xFF1F1710);
}

ThemeData appTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  // Bileşen temaları (AppBarTheme, DialogTheme...) Flutter sürümleri arasında tür değiştirdiği için kullanılmıyor;
  // renkler doğrudan widget'larda veriliyor.
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    canvasColor: C.bg,
    colorScheme: base.colorScheme.copyWith(primary: C.lime, secondary: C.blue, surface: C.card, onPrimary: C.bg),
  );
}

/// Büyük dar rakamlar (Barlow Condensed yerine sistem fontu; yazı tipi indirmeden çalışsın).
TextStyle bigNum(double size, {Color color = C.text}) =>
    TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: color, height: 1.0, letterSpacing: -0.5,
        fontFeatures: const [FontFeature.tabularFigures()]);

const TextStyle tMuted = TextStyle(color: C.muted, fontSize: 13);
const TextStyle tLabel = TextStyle(color: C.muted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1);
const TextStyle tTitle = TextStyle(color: C.text, fontSize: 24, fontWeight: FontWeight.w600);

Widget panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14), Color color = C.card, Color? border}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
          color: color, borderRadius: BorderRadius.circular(18), border: border == null ? null : Border.all(color: border, width: 2)),
      child: child,
    );

Widget primaryButton(String label, VoidCallback? onTap, {bool expand = true}) {
  final b = FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
        backgroundColor: C.lime,
        foregroundColor: C.bg,
        disabledBackgroundColor: C.line,
        minimumSize: const Size(44, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
    child: Text(label),
  );
  return expand ? SizedBox(width: double.infinity, child: b) : b;
}

Widget secondaryButton(String label, VoidCallback? onTap, {bool expand = true}) {
  final b = FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
        backgroundColor: C.card2,
        foregroundColor: C.text,
        minimumSize: const Size(44, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 14)),
    child: Text(label),
  );
  return expand ? SizedBox(width: double.infinity, child: b) : b;
}

Widget pill(String text, {Color color = C.lime, Color bg = C.card}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: Border.all(color: C.line)),
      child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );

/// Durum şeridi (bağlantı, kamera, izin uyarıları).
Widget statusBar(String title, String sub, {Color color = C.orange, String? action, VoidCallback? onAction, IconData icon = Icons.info_outline}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
          color: color == C.lime ? C.card : C.warnBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: color)),
      child: Row(children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
          if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Color(0xFFC9D2DE), fontSize: 12)),
        ])),
        if (action != null) secondaryButton(action, onAction, expand: false),
      ]),
    );

Widget segmented<T>(List<(T, String)> items, T value, ValueChanged<T> onChanged) => Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final it in items)
          GestureDetector(
            onTap: () => onChanged(it.$1),
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: it.$1 == value ? C.lime : Colors.transparent, borderRadius: BorderRadius.circular(9)),
              child: Text(it.$2,
                  style: TextStyle(
                      color: it.$1 == value ? C.bg : C.text, fontSize: 13, fontWeight: it.$1 == value ? FontWeight.w600 : FontWeight.w400)),
            ),
          ),
      ]),
    );

String fmt(double? v, [int digits = 0]) => v == null || v.isNaN ? '—' : v.toStringAsFixed(digits);

String fmtDate(DateTime t) {
  const m = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
  final now = DateTime.now();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) return 'Bugün $hm';
  final y = now.subtract(const Duration(days: 1));
  if (t.year == y.year && t.month == y.month && t.day == y.day) return 'Dün $hm';
  return '${t.day} ${m[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'}';
}
