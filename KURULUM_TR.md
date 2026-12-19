# Spin Ölçer: kurulum ve kullanım

## Hangi cihaz ne yapar

| Cihaz | Görev | Kurulum |
|---|---|---|
| iPhone (ör. 14 Pro Max) | **Ölçüm cihazı**: ağ direğinde durur, 240 fps kamerayla ölçer, tüm kaydı tutar | `SpinApp.ipa` (Sideloadly) |
| iPad / iPhone | Ekran cihazı | `SpinApp.ipa` |
| Android tablet / telefon | Ekran cihazı | `SpinApp.apk` |
| Windows laptop | Ekran cihazı | `SpinApp-Windows.zip`, ya da kurulumsuz tarayıcı ekranı |
| Herhangi bir tarayıcı | Canlı sonuç ekranı (yalnız gösterir) | Kurulum yok: telefondaki adresi aç |

Ölçüm yalnız iPhone'da yapılır. Android telefonların çoğu yüksek hızlı kamerayı yalnız video kaydına açıyor, kareleri uygulamaya saniyede 240 kare hızında vermiyor. Windows'taki web kameraları da 30–60 karede kalıyor.

## 1. Derleme (Codemagic)

1. GitHub'daki `spin-app` deposuna bu klasörün içeriğini yükle. `codemagic.yaml`, `ci/`, `app/`, `packages/`, `tests/` dosya ve klasörleri kökte olmalı.
2. Codemagic'te **Start new build** de ve iş akışını seç:
   - **iPhone / iPad (IPA)** → `SpinApp.ipa`
   - **Android (APK)** → `SpinApp.apk`
   - **Windows (zip)** → `SpinApp-Windows.zip`. Bu iş akışı Codemagic'in Windows makinesini kullanır. Ücretsiz planında Windows makinesi yoksa GitHub'daki **Actions › Android ve Windows** işini çalıştır. O iş `.github/workflows/build.yml` dosyasını kullanır. `.github` gizli bir klasör, sürükle-bırak ile yüklenmeyebilir. GitHub'da **Add file › Create new file** ile `.github/workflows/build.yml` adıyla oluşturup içeriği yapıştır.
3. Her derleme önce kodu `flutter analyze` ile denetler. Hata varsa dosya adı ve satır numarasıyla burada durur. O satırı bana gönderirsen düzeltirim.

## 2. Kurulum

**iPhone / iPad (Windows bilgisayardan, Xcode'suz)**
1. apple.com'dan iTunes ve iCloud'u kur (Microsoft Store sürümleri olmaz), sonra sideloadly.io'dan Sideloadly'i kur.
2. Cihazı USB ile bağla ve "Bu bilgisayara güven" de. `SpinApp.ipa` dosyasını Sideloadly'e sürükle, Apple ID'ni yaz ve Start'a bas.
3. Cihazda: **Ayarlar › Gizlilik ve Güvenlik › Geliştirici Modu**'nu aç. Sonra **Genel › VPN ve Aygıt Yönetimi**'nde Apple ID'ne **Güven** de.
4. İlk açılışta kamera ve **yerel ağ** iznine **İzin Ver** de. Yerel ağ izni olmadan cihazlar birbirini bulamaz.
5. Ücretsiz Apple ID ile uygulama 7 günde bir aynı yolla yeniden yüklenmeli. **Uygulamayı silme, üzerine yükle**: silinirse telefondaki geçmiş de silinir.

**Android**
1. `SpinApp.apk` dosyasını tablete at (e-posta, Drive ya da USB) ve dokun.
2. "Bilinmeyen kaynaklardan yükleme" uyarısında bu kaynağa izin ver ve yükle.

**Windows**
1. `SpinApp-Windows.zip` dosyasını bir klasöre aç ve `spin_app.exe`'yi çalıştır.
2. SmartScreen uyarısı çıkarsa **Ek bilgi › Yine de çalıştır** de.

## 3. Kullanım

**Ölçüm telefonu (iPhone)**: ilk açılışta **Ölçüm cihazı**'nı seç. Kurulum adımları sırayla zorunlu, bitmeden ölçüm başlamaz:
1. **Yerleştir:** Telefonu ağ direğine tak. Kameranın oyuncu yarısına mı, rakip yarısına mı baktığını seç. Masayı boşalt, kadrajdan çık, **Arka planı al**.
2. **Masa:** Sıradaki köşeye ya da çizgiye dokun. Parmağını kaydırırsan büyüteç açılır, tam yerine bırak. Görünmeyen noktayı **Atla**. Köşe 2, çizgi dokunuşu 1 bilgi sayılır; en az 7 bilgi gerekir. Ağ dibi çizgisine ya da ağdaki bir köşeye dokunmak sonucu en çok güçlendiren adım.
3. **Göz kontrolü:** Hesaplanan masa yeşil çizilir. Çizgiler gerçek çizgilerin üstünde değilse **Tekrar seç**. Uygulama tutarsız ya da belirsiz sonuçları kendisi reddeder ve nedenini yazar.
4. **Top:** Desenli topu görünen yarının ortasına koy ve **Topu ölç**. Yarıçap, desen kontrastı ve parlama kontrol edilir, hız düzeltme katsayısı hesaplanır. **Bitir** deyince topu masadan al. Top hâlâ görünüyorsa uygulama uyarır.
5. **Hazır:** Ekranda 4 haneli eşleşme kodu ve laptop adresi görünür. Telefon ekranı kilitlenmez, 30 sn dokunulmazsa parlaklık kısılır.

**Ekran cihazı (tablet, Android, Windows)**: ilk açılışta **Ekran cihazı**'nı seç. Uygulama aynı ağdaki ölçüm telefonunu arar. Bulamazsa telefonda yazan adresi (ör. `192.168.1.34`) elle gir. Telefondaki 4 haneli kodu girip **Bağlan**. Sonraki açılışlarda aynı telefona kendisi bağlanır.
- Mod ve sporcu seçimi, seansı başlatma ve bitirme tabletten yapılır, telefona dokunmak gerekmez.
- **Sporcular** simgesi takım listesini, sporcu performansını, seans dökümlerini, hedefleri ve antrenör notlarını açar.

**Laptop tarayıcısı**: telefonda yazan adresi aç (ör. `http://172.20.10.1:8080`) ve kodu gir. Sayfa canlı sonuçları gösterir; ayrıca CSV indirme, sesli okuma ve tam ekran seçenekleri var. Sesli okuma varsayılan olarak kapalı, böylece tabletle aynı anda konuşup yankı yapmaz.

## 4. Bağlantı

- **Aynı Wi-Fi:** Telefon ve ekran cihazı aynı ağda olmalı. Misafir ve kafe ağları cihazların birbirini görmesini çoğu zaman engeller. O durumda hotspot kullan.
- **Wi-Fi yoksa:** iPhone'da **Kişisel Erişim Noktası**'nı aç. Tablet ya da laptop bu ağa Wi-Fi ile katılır; Windows Bluetooth ile de katılabilir. Adres genelde `172.20.10.1:8080` olur.
- **iPhone ile iPad:** Ağ hiç olmadan da bağlanır; iOS Wi-Fi ya da Bluetooth'u kendisi seçer.
- **Bağlantı koparsa:** Telefon ölçmeye ve kaydetmeye devam eder. Ekran kendisi yeniden bağlanır, kaçan vuruşlar eksiksiz ve çiftlenmeden gelir.

## 5. Kayıt, geçmiş ve yedek

- **Asıl kayıt ölçüm telefonundadır.** Tablet her bağlantıda tüm geçmişin kopyasını alır, bağlantı yokken de geçmişi gösterebilir.
- **Dışa aktar:** CSV panoya kopyalanır ve `spin_*.csv` adıyla kaydedilir. Aynı anda `spin_yedek.json` adıyla tam yedek de çıkar. iPhone'da bu dosyalar **Dosyalar › Bu iPhone'da › Spin Ölçer**'de, Windows'ta Belgeler klasöründe olur.
- **Performans kuralları:**
  - Spin istatistiklerine yalnız güvenilir ölçümler girer.
  - Servis ve diğer vuruşlar ayrı değerlendirilir.
  - Bir dönemde 10'dan az vuruş varsa değer yerine "yetersiz veri" yazar.
  - Dönemler aynı uzunlukta ardışık pencerelerle karşılaştırılır.

## 6. Ölçüm kuralları

- 240 fps'te güvenilir ölçüm 65 rps'e (yaklaşık 3900 rpm) kadardır. Üstündeki ölçümler kaydedilir ama puanlanmaz ve oyunlarda hak harcamaz. Servis hedefi en fazla 65 rps seçilebilir.
- Kamera oynarsa ya da ışık değişirse uygulama bunu fark eder ve seansı duraklatır. Bu arada ölçülen vuruşlar puanlanmaz. Kalibrasyon yenilenince seans kaldığı yerden sürer.
- Seans sürerken sporcu değiştirilemez. Aynı anda iki seans açılamaz, eski bir ekrandaki "bitir" düğmesi yeni seansı kapatmaz.

## 7. Testler

`tests/run_tests.sh` C++ çekirdeği derleyip tüm testleri çalıştırır. Gerekenler: g++, python3, numpy.
- Bağlantı ve kullanım senaryoları: 18/18 geçiyor.
- Performans hesapları: 11/11 geçiyor.
- Masa kalibrasyonu: 360 farklı ağ direği yerleşiminin %95'inde tamamlanıyor. Kabul edilen her sonuç 5 cm içinde, yanlış kabul yok; kalan %5'te uygulama ek dokunuş istiyor.
- Top kalibrasyonu ve sağlam tespit: kol ve raket gibi büyük lekeler eleniyor.

## 8. Bilinen sınırlar

- Dart ve Swift kodu derleme ortamında ilk kez derlenecek. Hatalar `flutter analyze` adımında satır numarasıyla görünür.
- Gerçek ışıkta, gerçek topla saha denemesi henüz yapılmadı. İlk denemede kalibrasyon sonuçlarını ve birkaç ölçümü not edip bana gönderirsen ayarları buna göre yaparız.
- Spin 65 rps üstünde güvenilir değil (240 fps sınırı).
- Android'de ölçüm yok.
