import 'dart:math';
import 'models.dart';

class ShotFeedback {
  final String text;
  final int points;
  final bool? hit;
  const ShotFeedback(this.text, this.points, [this.hit]);
}

/// Kameranın gördüğü yarı: 'player' = u 0..1.37, 'opponent' = u 1.37..2.74.
double halfStart(String half) => half == 'opponent' ? netU : 0.0;

/// Görünen yarıda 3x2 hücre (0..5): sıra = satır*3 + sütun; yarı dışı/masa dışı: -1.
int cellOf(double u, double v, String half) {
  final u0 = halfStart(half);
  if (u < u0 || u > u0 + netU || v < 0 || v > tableWidth) return -1;
  final col = ((u - u0) / (netU / 3)).floor().clamp(0, 2).toInt();
  final row = (v / (tableWidth / 2)).floor().clamp(0, 1).toInt();
  return row * 3 + col;
}

abstract class Mode {
  String get id;
  String get title;
  String get description;
  int get totalShots => 0; // 0 = sınırsız
  bool get needsTable => false;
  double? get target => null;
  int? get targetCell => null;
  String hint(int index) => '';

  /// Yalnız sayılan (güvenilir) vuruşlar için çağrılır. index: 0'dan başlayan sayılan vuruş sırası.
  ShotFeedback evaluate(Shot s, int index, String half);

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'total': totalShots, 'target': target, 'cell': targetCell};
}

class OpenPlay extends Mode {
  @override
  String get id => 'open';
  @override
  String get title => 'Serbest oyun';
  @override
  String get description => 'Puan yok. Her vuruş ölçülür ve kaydedilir.';
  @override
  ShotFeedback evaluate(Shot s, int index, String half) => ShotFeedback('${s.spinType} · ${s.effectLabel}', 0);
}

class ServeTraining extends Mode {
  final double targetRps;
  ServeTraining(double t) : targetRps = t.clamp(20.0, maxReliableRps).toDouble();
  @override
  String get id => 'serve';
  @override
  String get title => 'Servis antrenmanı';
  @override
  String get description => 'Hedef spini belirle, her servis değerlendirilir.';
  @override
  double? get target => targetRps;
  @override
  String hint(int index) => 'Hedef: en az ${targetRps.round()} rps';
  @override
  ShotFeedback evaluate(Shot s, int index, String half) {
    final hit = s.spinRps >= targetRps;
    return ShotFeedback(hit ? 'Hedefe ulaştı · ${s.spinRps.round()} rps' : 'Hedefin altında · ${s.spinRps.round()} rps', hit ? 1 : 0, hit);
  }
}

class SkillTest extends Mode {
  @override
  String get id => 'skill';
  @override
  String get title => 'Beceri testi';
  @override
  String get description => '10 vuruş, puan = güç. Ortalama ve tutarlılık.';
  @override
  int get totalShots => 10;
  @override
  ShotFeedback evaluate(Shot s, int index, String half) => ShotFeedback('Güç ${s.power.round()}', s.power.round());
}

class SpinHunt extends Mode {
  @override
  String get id => 'spinhunt';
  @override
  String get title => 'Spin avı';
  @override
  String get description => '10 vuruş, puan = saniyedeki devir.';
  @override
  int get totalShots => 10;
  @override
  ShotFeedback evaluate(Shot s, int index, String half) => ShotFeedback('${s.spinRps.round()} rps', s.spinRps.round());
}

class Variation extends Mode {
  @override
  String get id => 'variation';
  @override
  String get title => 'Varyasyon';
  @override
  String get description => 'Sırayla spinli ve hızlı vur. Doğru = 1 puan.';
  @override
  int get totalShots => 10;
  @override
  String hint(int index) => index % 2 == 0 ? 'Şimdi: SPİNLİ vur' : 'Şimdi: HIZLI vur';
  @override
  ShotFeedback evaluate(Shot s, int index, String half) {
    final wantSpin = index % 2 == 0;
    final hit = wantSpin ? s.spinEffect > 1.4 : s.spinEffect < 0.4;
    return ShotFeedback(hit ? 'Doğru · ${s.effectLabel}' : 'Yanlış · ${s.effectLabel}', hit ? 1 : 0, hit);
  }
}

class Accuracy extends Mode {
  final Random _r = Random();
  late int _cell = _r.nextInt(6);
  @override
  String get id => 'accuracy';
  @override
  String get title => 'İsabet';
  @override
  String get description => 'Işıklı bölgeye düşür. Hedef yalnız kameranın gördüğü yarıda.';
  @override
  int get totalShots => 10;
  @override
  bool get needsTable => true;
  @override
  int? get targetCell => _cell;
  @override
  String hint(int index) => 'Işıklı bölgeye düşür';
  @override
  ShotFeedback evaluate(Shot s, int index, String half) {
    ShotFeedback fb;
    if (!s.hasTable) {
      fb = const ShotFeedback('Masa kalibre değil', 0, false);
    } else if (!s.bounced) {
      fb = const ShotFeedback('Sekme görülmedi', 0, false);
    } else {
      final c = cellOf(s.bounceU, s.bounceV, half);
      final hit = s.inTable && c == _cell;
      fb = ShotFeedback(hit ? 'İsabet' : (c < 0 ? 'Görünen yarının dışına düştü' : 'Iskaladı'), hit ? 1 : 0, hit);
    }
    var n = _r.nextInt(5);
    if (n >= _cell) n++; // aynı hücre art arda gelmesin
    _cell = n;
    return fb;
  }
}

const modeIds = ['serve', 'open', 'skill', 'spinhunt', 'variation', 'accuracy'];

Mode? modeById(String id, {double? target}) {
  switch (id) {
    case 'open':
      return OpenPlay();
    case 'serve':
      return ServeTraining(target ?? 60);
    case 'skill':
      return SkillTest();
    case 'spinhunt':
      return SpinHunt();
    case 'variation':
      return Variation();
    case 'accuracy':
      return Accuracy();
  }
  return null;
}

String modeTitle(String id) => modeById(id)?.title ?? id;
