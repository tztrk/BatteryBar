# BatteryBar

Hangi uygulamanın o anda ne kadar pil harcadığını gösteren macOS menü çubuğu uygulaması.
macOS 13 veya üstü gerekir. Root yetkisi istemez.

## Kurulum

Xcode ya da Command Line Tools (`xcode-select --install`) kurulu olmalı.

```bash
bash build.sh --install
```

Yalnızca derlemek için `bash build.sh`; sonuç `dist/BatteryBar.app` olur.

## Sayılar nereden geliyor?

- **Uygulama gücü:** çekirdeğin süreç başına enerji sayacı (`proc_pid_rusage`, `ri_energy_nj`).
  Yardımcı süreçler ve Safari sekmeleri ait oldukları uygulamada toplanır. Yalnızca işlemci enerjisidir.
- **Toplam:** pil akımı × gerilim, aralık boyunca ortalama; adaptördeyken Mac'in bildirdiği sistem yükü (`AppleSmartBattery`).
  macOS bu değeri uygulama değerlerinden daha seyrek yenileyebilir.
- **Ekran, GPU ve sistem:** toplamdan uygulamalar çıkınca kalan. Root süreçleri de buradadır.
- **saatte %:** bu güç sürerse pilin bir saatte biteceği oran.

Intel Mac'lerde enerji sayacı yoktur; uygulama değerleri CPU süresinden kaba bir tahmindir.

## Görünümler

- **Son 30 sn:** son aralığın ortalaması. Ekran yalnızca aralık dolunca (ve panel açılınca) yenilenir.
  Aralık ve listelenen uygulama sayısı Ayarlar menüsünden değişir.
- **Şarjdan çıkalı:** fiş çekildiğinden beri harcanan toplam enerji. Şarja takılınca son dönem ekranda
  kalır, yeniden çıkarılınca sıfırlanır. BatteryBar kapalıyken harcanan enerji sayılmaz; uygulama kapanırsa
  dönem baştan başlar.

## Alt döküm ve sağ tık

Birden çok süreci olan uygulamaya tıklayınca süreçleri görevleriyle açılır (web sayfası, uzantı, GPU, ağ…).
Sağ tık menüsünde "Uygulamaya git", Safari ve Chromium tabanlı tarayıcılarda ayrıca "Açık sekmeler…" bulunur.

### Sekme adları (Chrome, Edge, Brave, Vivaldi)

Tarayıcılar hangi sürecin hangi sekme olduğunu bildirmez. BatteryBar bunu tarayıcının kendi Görev Yöneticisi
penceresinden okur: tarayıcının alt dökümündeki "Sekme adlarını göster…" bağlantısı izni ister ve pencereyi açar.

- Pencere açık kalmalı ve İşlem kimliği sütunu görünmeli; kapanınca adların yerine PID görünür.
- Pencere yalnızca Türkçe ve İngilizce arayüzde tanınır.
- Erişilebilirlik izni her yeni derlemeden sonra yeniden verilmelidir (uygulama yerel imzalı).
- Safari desteklenmez; benzer bir penceresi yok.

Arka planda en fazla 10 saniyede bir ölçüm toplanır.

## Testler

`swift test` (tam Xcode gerekir).
