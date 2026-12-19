import 'dart:convert';

/// Ölçüm telefonu <-> ekran cihazları protokolü (prototype/protocol_model.py ile aynı kurallar; orada 18 senaryo testli).
///
/// Telefon -> ekran:  hello{proto,name,needCode} · auth_ok{} · auth_fail{reason} · state{...} · shot{...}
///                    session_end{summary} · ack{cmdId,ok,reason} · history{shots,sessions,notes,players,more} · notice{message}
/// Ekran -> telefon:  auth{code,proto,name} · cmd{cmdId,c,...} · sync{since}
///
/// Kurallar: telefon tek otoritedir; kodsuz istemciye veri gitmez; komutlar cmdId ile bir kez uygulanır;
/// seans komutları sessionId taşır; geç bağlanan ekran tam durumu (state) alır; geçmiş seq ile kesintisiz eşitlenir.
const int protoVersion = 1;
const int httpPort = 8080;
const String appTag = 'spin-olcer';

String enc(Map<String, dynamic> m) => jsonEncode(m);

Map? dec(String s) {
  try {
    final v = jsonDecode(s);
    return v is Map ? v : null;
  } catch (_) {
    return null;
  }
}

String calibMessage(int code, double rms) {
  switch (code) {
    case 1:
      return 'Tamam';
    case 0:
      return 'Yetersiz dokunuş. En az 7 bilgi gerekli: her köşe 2, her çizgi dokunuşu 1 sayılır.';
    case -1:
      return 'Dokunuşlar birbiriyle uyuşmuyor (hata ${rms.toStringAsFixed(0)} px). Bir nokta yanlış yere ya da yanlış çizgiye konmuş olabilir.';
    case -2:
      return 'Dokunuşlar masayı kesin belirlemiyor. Ağ dibi çizgisine ya da ağdaki bir köşeye de dokun.';
    case -3:
      return 'Kamera konumu mantıksız çıktı. Kameranın baktığı yarı seçimini ve çizgi adlarını kontrol et.';
  }
  return 'Kalibrasyon hesaplanamadı ($code)';
}
