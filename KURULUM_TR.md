# Windows'tan iPhone'a Kurulum (Xcode'suz)

## A) Bulutta derleme (bir kez kur)
1. github.com'da ücretsiz hesap aç → **New repository** → adı `spin-app`, **Private**.
2. Bu klasörün İÇİNDEKİLERİ (app, packages, .github) repoya yükle. En kolayı **GitHub Desktop**:
   repoyu klonla, dosyaları içine kopyala, *Commit* + *Push*.
   (Tarayıcıdan yüklersen `.github` klasörünün de gittiğinden emin ol.)
3. Repoda **Actions → ios-ipa → Run workflow**. ~10-15 dk sürer.
4. Bitince çalıştırmanın altındaki **SpinApp-ipa** dosyasını indir, zip'ten `SpinApp.ipa` çıkar.
   Kırmızı hata olursa log'daki hata satırlarını bana yapıştır, düzeltirim.

## B) Telefona yükleme (Sideloadly)
1. Windows'a **iTunes** ve **iCloud**'u Microsoft Store'dan DEĞİL, apple.com'dan indirilen sürümleriyle kur.
2. **Sideloadly**'yi (sideloadly.io) kur. iPhone'u USB ile bağla, "Bu bilgisayara güven".
3. Sideloadly'de `SpinApp.ipa`'yı sürükle, Apple ID'ni yaz, **Start**.
4. iPhone'da: Ayarlar → Gizlilik ve Güvenlik → **Geliştirici Modu** (aç, yeniden başlat).
5. Ayarlar → Genel → VPN ve Aygıt Yönetimi → Apple ID'ne **güven**.
6. Ücretsiz Apple ID ile uygulama **7 gün** çalışır; sonra aynı adımla yeniden yükle (veri kaybı yok).

## C) iPhone 14 Pro Max için kamera ayarları (otomatik)
- 1080p @ 240 fps (cihazın yavaş çekim modu). Stabilizasyon ve HDR kapalı, odak + beyaz dengesi "Arka planı al" ile kilitlenir.
- Pozlama 1/2000 sn. Görüntü karanlıksa **ISO** kaydırıcısını artır (gürültü artar), ya da ortamı aydınlat.
- Top yarıçapı en az ~15 px olmalı: telefonu topun geçeceği hattan yaklaşık 1-1,5 m uzağa koy (uygulama başlayınca gerçek px değerlerini yazar).
- Telefon yatay ve **kıpırdamaz** olmalı (tripod/klemp); titreşim ölçümü bozar.

## D) Kullanım
1. Telefonu yatay, file direğine sabitle; kamerayı masaya çevir. İyi aydınlatma şart (pozlama 1/2000 sn).
2. **Başlat** → izin ver. Ekranda "Kamera hazır: 240 fps" görmelisin.
3. Top yokken, hiçbir şey hareket etmezken **Arka planı al**.
4. Boyalı topla servis at. Sonuç ~1-2 sn içinde sağ panelde çıkar.

## E) Düşüş yeri ve yükseklik (yeni)
1. Telefonu sabitleyip masayı kadraja al. **Masa kalibrasyonu**'na bas; kameradan bir kare gelir.
2. Karedeki masa noktalarına sırayla dokun: A ucu = masanın bir kısa kenarı, "yakın" = kameraya yakın uzun kenar.
   Görünmeyen noktayı **Atla**. En az 4 nokta, ne kadar çok ve dağınık olursa o kadar doğru.
3. "Hata X px" 4'ün altındaysa kalibrasyon tamam. Yüksekse noktaları daha dikkatli seç.
4. Kalibrasyon bir kez yapılır; telefonu hareket ettirirsen yenile.
5. Sonuç panelinde: üstten masa şeması + düşüş noktası (cm), ağ üstü yükseklik, en yüksek nokta.
   Sekme kadrajda yakalanmazsa "Sekme yakalanmadı" yazar.

## F) Yeni özellikler
- **Ana ekran:** Serbest oyun, Servis antrenmanı (hedef spin), Beceri testi (10 vuruş), Oyunlar (Spin avı, Varyasyon, İsabet).
- **Ölçümler:** hız, spin (rps + rpm + tür), spin etkisi (1 = nötr, >1,4 spinli, <0,4 hızlı), güç, düşüş yeri, ağ üstü yükseklik.
  Güç formülündeki rps→km/s katsayısı Spinsight tarafından yayınlanmadığı için 2,21 rps = 1 km/s alındı (varsayım).
- **Oyuncular:** sağ üstteki kişiler simgesinden ekle/yeniden adlandır/sil; her oyuncunun verisi ayrı tutulur.
- **İstatistik:** ortalama/en yüksek değerler, son 40 vuruşun grafikleri, en iyi skorlar, son seanslar, CSV'yi panoya kopyala.
- **Sesli sonuç:** hoparlör simgesiyle aç/kapat (Türkçe seslendirir).
- Veriler yalnızca telefonda saklanır (internet gerekmez).
