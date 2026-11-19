# 04 · Rakipler ve Cove için fikirler

Tarih: 2026-11-19. Yöntem: yalnız web araştırması (hiçbir şey indirilmedi/kurulmadı, proje dosyasına dokunulmadı).

**Kanıt sınırı:** Reddit r/macapps ve GitHub issue sıralaması araçlarla alınamadı (issue sayfası boş döndü, Reddit sonuç vermedi). "Kullanıcı istekleri" bölümü yalnız basın/mağaza yorumları, ürün sayfaları ve Boring Notch roadmap'ine dayanır; kesin oy sayısı yok. Yasir'e ulaşılmadı.

**Lisans uyarısı:** Sapphire AGPL-3.0, Boring Notch ve Atoll GPL-3.0. Bunlardan kod alınmaz. Aşağıdakiler yalnız özellik fikridir; kendi kodunla sıfırdan yaz. NotchDrop MIT ama yine de kod kopyalamak önerilmez.

## 1. Rakip tablosu

| Rakip | Lisans/fiyat | Öne çıkanlar | Kaynak |
|---|---|---|---|
| NotchNook (lo.cafe) | Kapalı kaynak, ücretli (yaklaşık $3/ay ya da tek sefer, kaynaklar farklı) | Dosya tepsisi (en sevilen), medya + dalga formu, takvim, widget'lar, canlı aktiviteler, HUD, özel kısayollar. Planlanan: sürükleyerek zip/unzip. Şikayet: fiyat, kısa deneme, sık izin istemi, kaynak tüketimi | [BGR](https://www.bgr.com/tech/this-app-transforms-your-macbook-notch-into-a-useful-dynamic-island/), [MacStories](https://www.macstories.net/reviews/notchnook-and-mediamate-two-apps-to-add-a-dynamic-island-to-the-mac/), [AlternativeTo](https://alternativeto.net/software/notchnook/about) |
| Boring Notch | GPL-3.0, ücretsiz | Müzik + görselleştirici, takvim, dosya rafı + AirDrop, HUD yerine geçme, kamera aynası, şarj göstergesi, hover ile açılma. Roadmap: Bluetooth canlı aktivitesi, hava, hareket (gesture) özelleştirme, kilit ekranı widget'ları, eklenti sistemi, bildirimler (düşünülüyor) | [GitHub](https://github.com/TheBoredTeam/boring.notch) |
| Alcove | Kapalı, tek sefer ücret, 48 saat deneme | Canlı aktiviteler, bildirimler, kaydırma hareketleri, özel HUD, kilit ekranı, AirPods/pil. Eksik bulunan: dosya rafı/AirDrop (kullanıcı geri dönüşü) | [AlternativeTo](https://alternativeto.net/software/alcove/about), [ifun.de](https://www.ifun.de/alcove-bringt-das-dynamic-island-auf-den-mac-246561/) |
| DynamicLake Pro | Kapalı, ücretli | Mesaj bildirimleri (iMessage/WhatsApp/Telegram/Slack), hızlı yanıt, DynaDrop (toplu dosya dönüştürme), DynaClip (pano/dosya tepsisi), DynaSwitcher (uygulama değiştirici), DynaKeys (ses/parlaklık/klavye ışığı), sürükle-bırak eylemleri, Apple Music kuyruğu | [Barchart/PR](https://www.barchart.com/story/news/2131619/dynamiclake-19-brings-dynamic-island-to-macbook-with-drag-and-drop-actions-apple-music-queue-and-more), [MacRumors](https://forums.macrumors.com/threads/dynamic-island-notifications-drop-actions-and-file-manger-for-macos.2446094) |
| Sapphire (cshariq) | AGPL-3.0 | Göz molası (20-20-20), hava, takvim, kilit ekranı bilgisi, dosya rafı + AirDrop, **Snap Zones** (pencere yerleştirme), uygulama bazlı ses/EQ (beta), Bluetooth bağlanma bildirimi, Caffeinate, Android'den Nearby Share, Gemini Live ekran paylaşımı | [GitHub](https://github.com/cshariq/Sapphire) |
| MediaMate | Kapalı, ~$7.59 tek sefer | HUD yerine geçme (ses/parlaklık/klavye ışığı), iOS ve klasik tema, Now Playing HUD (notch içinde ya da baloncuk), **Odak filtresiyle HUD gizleme**, Shortcuts eylemleri | [Proje sayfası](https://wouter01.github.io/MediaMate), [Softpedia](https://mac.softpedia.com/get/Multimedia/MediaMate.shtml) |
| Atoll | GPL-3.0 | Canlı aktiviteler: medya, Odak, **ekran kaydı**, gizlilik göstergeleri, indirmeler (beta), şarj; kilit ekranı widget'ları (zamanlayıcı, Bluetooth, hava); CPU/GPU/RAM/ağ/disk; zamanlayıcı, **pano geçmişi, renk seçici**, takvim; hareketler | [GitHub](https://github.com/mvanhorn/Atoll) |
| NotchDrop | MIT, ücretsiz kurulum | Notch'a dosya bırak, doğrudan AirDrop, dosyalar varsayılan 1 gün tutulur, tek tıkla aç, ⌥+x ile sil | [GitHub](https://github.com/Lakr233/NotchDrop) |
| TopNotch | Ücretsiz küçük araç | Menü çubuğunu siyaha boyayıp notch'u gizler (tersi yön, Cove'a ilgisi az) | [Softpedia/arama sonucu](https://mac.softpedia.com/get/Multimedia/MediaMate.shtml) |

Yorumlardan çıkan tekrar eden istekler: (1) dosya rafı + AirDrop (Alcove'u bırakıp Boring Notch'a geçme gerekçesi), (2) düşük kaynak tüketimi, (3) makul fiyat/uzun deneme, (4) az izin istemi, (5) hareket/gesture, (6) mesaj bildirimlerine hızlı yanıt.

## 2. Cove'da eksik özellikler: puanlama

Puan: Fayda 1-5 (Yasir: video editörü + üniversite öğrencisi, M2 Air 16 GB, disk sık doluyor), Zorluk 1-5 (5 = en zor). "CLT" = Xcode'suz, yalnız Command Line Tools ve herkese açık API ile (swiftc/SwiftPM) yapılabilir mi.

| # | Özellik | Fayda | Zorluk | CLT/özel API notu | Kim yapıyor |
|---|---|---|---|---|---|
| 1 | **Dosya rafı (notch'a sürükle-bırak) + AirDrop paylaş** | 5 | 2 | Evet. NSDraggingDestination, NSSharingService(.sendViaAirDrop) herkese açık. Edit sırasında geçici proxy/ekran görüntüsü/PDF taşımak için çok kullanışlı. Dosya ömrü ayarı (1 gün gibi) | NotchNook, Boring Notch, Sapphire, NotchDrop, DynamicLake |
| 2 | **Pomodoro/odak zamanlayıcısı + geri sayım (canlı aktivite, kapalı notch'ta)** | 5 | 1 | Evet, saf Swift/Timer. Ders çalışma için; Odak modu entegrasyonu ile birlikte | Atoll (zamanlayıcı) |
| 3 | **Takvim/ders/etkinlik şeridi** (sıradaki etkinlik, geri sayım, "5 dk sonra ders") | 5 | 2 | Evet, EventKit herkese açık; takvim izni gerekir | NotchNook, Boring Notch, Sapphire, Atoll |
| 4 | **Ekran kaydı / kayıt göstergesi canlı aktivitesi** | 4 | 2 | Kısmen. Gizlilik noktası zaten var; ekran kaydı algısı için tam güvenilir herkese açık API yok (CGWindowList/ScreenCaptureKit çalışan süreç kontrolü kırılgan). Kamera/mik tarafı Cove'da var | Atoll |
| 5 | **Odak filtreli HUD gizleme** (Odak açıkken ses/parlaklık HUD'ı çıkmasın) | 3 | 2 | Odak durumunu okumak için herkese açık kesin API sınırlı (INFocusStatusCenter yalnız izinle "açık mı" bilgisini verir); Cove'un kendi Odak anahtarı varsa durumu zaten biliyor | MediaMate |
| 6 | **Pano geçmişi arama + resim/yer imi + sabitle** (Cove'da pano sekmesi var; renk seçici ve kalıcı sabitlenmiş öğeler ekle) | 3 | 2 | Evet, NSPasteboard polling; renk seçici için NSColorSampler herkese açık | Atoll, DynamicLake DynaClip |
| 7 | **Büyük dosya/proxy bulucu + "bu klasör diski şişiriyor" kartı** (Premiere medya önbelleği, After Effects önbelleği, Xcode DerivedData, Cache klasörleri taraması; Cove temizleyicisi Purge kuralları dışında rakiplerde yok) | 5 | 3 | Evet, FileManager + resourceValues; Full Disk Access gerekir. Rakiplerde karşılığı YOK, Cove'un ayırt edici gücü | Hiçbiri (fırsat) |
| 8 | **Göz molası / 20-20-20 + su/duruş hatırlatması** | 3 | 1 | Evet | Sapphire (göz molası) |
| 9 | **Hareketler (gesture):** iki parmak kaydırma ile sekme değiştirme, notch'ta kaydırarak ses/parlaklık, şarkı atlama | 3 | 3 | Evet; NSEvent scrollWheel/ghost tracking; yakalama izni (Accessibility) gerekir | Alcove, Boring Notch, Atoll |
| 10 | **Uygulama değiştirici / son kullanılan uygulamalar şeridi** | 3 | 3 | Evet; NSWorkspace.runningApplications. Cmd+Tab yerine geçmeyi hedeflemek riskli (giriş izleme) | DynamicLake |
| 11 | **Pencere yerleştirme (snap zones)** | 2 | 4 | AXUIElement ile Accessibility izni; Cove'un amacıyla uyumsuz, kapsam şişirir | Sapphire |
| 12 | **Mesaj bildirimleri + hızlı yanıt** (iMessage/WhatsApp/Telegram) | 4 | 5 | Hayır. Cove bildirimleri okumak için (Tam Disk Erişimi/özel DB yolu gerektiriyorsa) zaten kırılgan; yanıt vermek Accessibility script/özel API'ye düşer, güvenli yol yok | DynamicLake, Alcove |
| 13 | **Takvim/ders için "yaklaşan teslim" + hatırlatma (Reminders)** | 4 | 2 | Evet; EventKit Reminders | Boring Notch roadmap |
| 14 | **Şarj göstergesi canlı aktivitesi** (bağlanınca yüzde + tahmini süre, tam doluyken uyarı) | 3 | 1 | Evet; IOKit power sources (herkese açık). Cove'da pil kartı var, "şarj başladı" geçişi eksikse ekle | Boring Notch, Atoll |
| 15 | **Kamera aynası (hızlı kamera önizleme)** | 2 | 2 | Evet; AVCaptureSession, izin gerekir. Video editörü için nadir lazım | Boring Notch |
| 16 | **Ağ hızı kartı (yükleme/indirme), hata ayıklama için ping** | 3 | 2 | Evet; getifaddrs/NetworkInterface sayaçları | Atoll |
| 17 | **Sürükle-bırak eylemleri** (dosyayı bırakınca: zip, boyut küçült, WebP/MP4 dönüştür, ffmpeg kısayolu) | 4 | 3 | Evet; Process ile kullanıcının kurduğu araçlar (ffmpeg varsa), yoksa AVAssetExportSession. Editör için "ProRes'i H.264'e küçült" gerçek değer | DynamicLake DynaDrop, NotchNook (zip planı) |
| 18 | **Kilit ekranı widget'ı (müzik/zamanlayıcı)** | 2 | 5 | Hayır. Kilit ekranı penceresi için özel (SkyLight) API gerekir | Alcove, Atoll, Sapphire |
| 19 | **Uygulama bazlı ses/EQ** | 2 | 5 | Hayır. Çekirdek ses sürücüsü/özel API; kapsam dışı | Sapphire (beta) |
| 20 | **Shortcuts (Kısayollar) eylemleri / URL şeması** (Cove'u Kısayollar'dan tetikle) | 3 | 3 | Evet; App Intents (Xcode'suz zor), alternatif: `cove://` URL şeması CLT ile yapılır | MediaMate |
| 21 | **Eklenti sistemi** | 2 | 5 | Evet ama kapsam büyük; erken | Boring Notch (roadmap) |
| 22 | **Hava durumu (zaten var) + takvimle birleşik "bugün" kartı** | 2 | 1 | Cove'da hava var; yalnız birleştirme | Sapphire |

## 3. Öncelik sırası (fayda ÷ zorluk, kullanıcıya göre)

1. Dosya rafı + AirDrop (5/2) , en çok istenen ve iş akışına doğrudan uyuyor.
2. Pomodoro/zamanlayıcı canlı aktivitesi (5/1) , öğrenci için; ayrıca render beklerken kısa mola.
3. Takvim/ders/teslim şeridi + Hatırlatıcılar (5/2 ve 4/2).
4. Büyük dosya/proxy bulucu kartı (5/3) , rakiplerde yok, disk sorununa direkt çözüm.
5. Sürükle-bırak dönüştürme eylemleri (4/3).
6. Göz molası + şarj canlı aktivitesi (3/1) , ucuz kazanım.
7. Hareketler (3/3), pano geliştirmeleri (3/2).

Yapma/ertele: mesaj yanıtı, kilit ekranı, uygulama bazlı EQ (özel API), pencere yerleştirme, eklenti sistemi.

## 4. Notlar

- Cove'un rakip karşısındaki güçlü yanı: Premiere/Media Encoder export takibi ve disk temizleyici. Rakiplerde ikisi de yok; vurgula.
- Rakiplerin şikayet ettirdiği yerler (fiyat, izin sayısı, kaynak tüketimi) Cove'da yerel/kişisel kullanım için sorun değil; yine de her yeni özellik yeni izin istiyorsa (takvim, kamera, erişilebilirlik) izinleri tembel iste.
- Lisans: yalnız özellik fikri alındı, hiçbir rakip koduna bakılması gerekmez.
- Zorluk/CLT notları kendi tahminimdir, doğrulanmış prototip değildir; Ekran kaydı, Odak durumu ve bildirim okuma satırları özellikle belirsiz.
