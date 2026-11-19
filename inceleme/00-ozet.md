# Cove inceleme özeti (2026-11-19)

Beş inceleme raporu birleşimi: 01 kod kalitesi, 02 performans, 03 arayüz/kullanım, 04 rakipler ve fikirler, 05 güvenlik/gizlilik. Ayrıntılar ilgili dosyalarda; burada yalnız öncelik sırası var. İşaretli maddeler (✓) ana oturumda koddan ayrıca doğrulandı.

## 1. Hatalar (önce bunlar)
1. ✓ CPU sayacı taşması → Cove çöker (SystemMonitor.swift:70; bilgisayar ~50 gün kapanmadan açık kalırsa). Tek satır düzeltme (`&-`).
2. Premiere/Media Encoder açıkken export olmasa bile her 2 sn'de büyük bir Erişilebilirlik taraması (AXProgressProbe.swift:64). Premiere'i ve Cove'u yorar; editörlük için önemli.
3. Temizlikte saatlik otomatik tarama kullanıcının seçimini sıfırlıyor; temizlikten sonraki yeniden tarama, başka tarama sürerken atlanabiliyor (CleanerEngine.swift:119-131).
4. Kapatılan özellikler arka planda veri toplamaya devam ediyor (müzik kaynakları, hava, takvim, bildirim): hem gizlilik hem pil.

## 2. Performans
- Kontrol paneli açıkken her 5 sn'de tüm panel yeniden çiziliyor (ortalama ~%5 CPU). Görünür bir şey yokken sistem izlemeyi seyreltmek gerekir.
- Chrome sekmelerini her 1-3 sn'de AppleScript ile taramak pahalı; olay tabanlı ya da seyrek olmalı.
- Bellek iyi: 77 MB, büyüme yok.

## 3. Fazla olanlar (sadeleştirme)
- 82 ayar var, en az 12'si etkisiz: ✓ `sections`, `showSwapDisk`, `showCleanerInFooter` yalnız panelde duruyor, hiçbir şeyi değiştirmiyor; `menuBarStyle` ölü; `SettingsView.swift` ölü dosya.
- "Bağlama göre" modda klasik moda ait ayarlar (kanatlar, döngü, gösterge biçimi, mini grafik) çalışmıyor ama panelde görünüyor.
- Varsayılan kapalı canlı menü simgeleri ve klasik mod: bakımı yük; gizlenebilir ya da kaldırılabilir.

## 4. Eksikler
- Erişilebilirlik: VoiceOver etiketleri yok; Hareketi Azalt yalnız temizlikte; Esc ile kapatma yok.
- ⌥N Türkçe klavyede başka bir karakter üretebilir; kısayol çakışabilir (doğrulanmadı).
- Takvim izni isteme düğmesi yok; boş durumlar zayıf; terim tutarsızlıkları (notch/çentik, Kontrol paneli/Ayarlar, "Temizle").
- Günlük dosyaları döndürülmüyor; hata satırları hata ayıklama kapalıyken de yazılıyor (içerik yok, yalnız hata mesajları).

## 5. Eklenebilecekler (rakiplerden)
1. Dosya rafı + AirDrop (notch'a sürükle-bırak) — rakiplerin en sevilen özelliği, Xcode'suz yapılabilir.
2. Odak/Pomodoro zamanlayıcısı (kapalı notch'ta geri sayım).
3. Takvim + Hatırlatıcılar şeridi (ders, teslim tarihi geri sayımı).
4. Büyük dosya / proxy / önbellek bulucu kartı (disk sorununa doğrudan çözüm; rakiplerde yok).
5. Sürükle-bırak dönüştürme (zip, ProRes → H.264 küçültme).
Ucuz ekler: göz molası (20-20-20), şarj animasyonu. Ertelenmeli: mesaja yanıt, kilit ekranı, uygulama bazlı EQ (özel API ister).

## Güvenlik özeti
Kritik/yüksek bulgu yok. Kalıcı silme yolu yok (yalnız Çöp). Ağ yalnız Open-Meteo ve kapak resmi. Depoda sır yok.
