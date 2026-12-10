import 'dart:math';
import 'models.dart';

class ShotFeedback {
  final String text;
  final int points;
  final bool? hit;
  const ShotFeedback(this.text, this.points, [this.hit]);
}

const double tableLength = 2.74, tableWidth = 1.525;

/// 3x2 ızgarada masa hücresi (0..5): sıra = satır*3 + sütun.
int cellOf(double u, double v) {
  final col = (u / (tableLength / 3)).floor().clamp(0, 2);
  final row = (v / (tableWidth / 2)).floor().clamp(0, 1);
  return row * 3 + col;
}

abstract class Mode {
  String get id;
  String get title;
  String get description;
  int get totalShots => 0; // 0 = sınırsız
  bool get needsTable => false;
  int? get targetCell => null;
  String hint(int index) => '';
  ShotFeedback evaluate(Shot s, int index);
}

class OpenPlay extends Mode {
  @override
  String get id => 'open';
  @override
  String get title => 'Serbest oyun';
  @override
  String get description => 'Her vuruşun hızı, spini, spin etkisi ve gücü. Puan yok.';
  @override
  ShotFeedback evaluate(Shot s, int index) => ShotFeedback('${s.spinType} · ${s.effectLabel}', 0);
}

class ServeTraining extends Mode {
  final double targetRps;
  ServeTraining(this.targetRps);
  @override
  String get id => 'serve';
  @override
  String get title => 'Servis antrenmanı';
  @override
  String get description => 'Hedef spin: ${targetRps.round()} rps. Her servis hedefe ulaştı mı gösterilir.';
  @override
  String hint(int index) => 'Hedef: en az ${targetRps.round()} rps';
  @override
  ShotFeedback evaluate(Shot s, int index) {
    final hit = s.spinRps >= targetRps;
    return ShotFeedback(hit ? '✔ Hedefe ulaştı' : '✖ Hedefin altında (${s.spinRps.round()} rps)', hit ? 1 : 0, hit);
  }
}

class SkillTest extends Mode {
  @override
  String get id => 'skill';
  @override
  String get title => 'Beceri testi';
  @override
  String get description => '10 vuruş. Puan = her vuruşun gücü. Ortalama ve tutarlılık kaydedilir.';
  @override
  int get totalShots => 10;
  @override
  ShotFeedback evaluate(Shot s, int index) => ShotFeedback('Güç ${s.power.round()}', s.power.round());
}

class SpinHunt extends Mode {
  @override
  String get id => 'spinhunt';
  @override
  String get title => 'Oyun: Spin avı';
  @override
  String get description => '10 vuruş. Puan = saniyedeki devir. En yüksek toplamı yakala.';
  @override
  int get totalShots => 10;
  @override
  ShotFeedback evaluate(Shot s, int index) => ShotFeedback('${s.spinRps.round()} rps', s.spinRps.round());
}

class Variation extends Mode {
  @override
  String get id => 'variation';
  @override
  String get title => 'Oyun: Varyasyon';
  @override
  String get description => '10 vuruş. Tek sıra: spinli (etki > 1.4). Çift sıra: hızlı (etki < 0.4). Doğru = 1 puan.';
  @override
  int get totalShots => 10;
  @override
  String hint(int index) => index % 2 == 0 ? 'Şimdi: SPİNLİ vur' : 'Şimdi: HIZLI vur';
  @override
  ShotFeedback evaluate(Shot s, int index) {
    final wantSpin = index % 2 == 0;
    final hit = wantSpin ? s.spinEffect > 1.4 : s.spinEffect < 0.4;
    return ShotFeedback(hit ? '✔ Doğru (${s.effectLabel})' : '✖ Yanlış (${s.effectLabel})', hit ? 1 : 0, hit);
  }
}

class Accuracy extends Mode {
  int _cell = Random().nextInt(6);
  @override
  String get id => 'accuracy';
  @override
  String get title => 'Oyun: İsabet';
  @override
  String get description => '10 vuruş. Işıklı hücreye düşür (masa kalibrasyonu gerekir). İsabet = 1 puan.';
  @override
  int get totalShots => 10;
  @override
  bool get needsTable => true;
  @override
  int? get targetCell => _cell;
  @override
  String hint(int index) => 'Işıklı hücreye düşür';
  @override
  ShotFeedback evaluate(Shot s, int index) {
    ShotFeedback fb;
    if (!s.hasTable) {
      fb = const ShotFeedback('Masa kalibre değil', 0);
    } else if (!s.bounced) {
      fb = const ShotFeedback('Sekme yakalanmadı', 0, false);
    } else {
      final hit = s.inTable && cellOf(s.bounceU, s.bounceV) == _cell;
      fb = ShotFeedback(hit ? '✔ İsabet' : '✖ Iskaladı', hit ? 1 : 0, hit);
    }
    _cell = Random().nextInt(6);
    return fb;
  }
}
