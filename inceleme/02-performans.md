# Cove performans incelemesi (CPU, bellek, enerji)

Ölçüm tarihi: 2026-11-19 22:12-22:24. Süreç: PID 20198, çalışma süresi 6-12 dk, macOS 27.2.1. Kod değişikliği, derleme, yeniden başlatma yapılmadı. Ham sample çıktıları: `/private/tmp/claude-501/-Users-lavas-Documents-Beyin/ac52533d-5147-4539-b180-3862dcf8b428/scratchpad/sample1.txt` (5 sn), `.../sample2.txt` (15 sn).

**Önemli ölçüm koşulu:** Ölçüm sırasında "Cove · Kontrol paneli" penceresi (860x588) açıktı (CGWindowList: onscreen=1; sample'da `CPThemeTab.body` görünüyor) ve Chrome çalışıyordu. Panel kapalıyken sayılar daha düşük olacaktır. Bunu ayrıca ölçmedim (uygulamayı/paneli kapatmak yasaktı).

## 1. Ölçümler

| Ölçüm | Sonuç |
|---|---|
| Ortalama CPU (cputime farkı, ~70 sn) | 3,44 sn CPU / ~70 sn ≈ **%4,9** |
| `top -l` 5 sn aralıklı CPU | %4-7 (çoğu aralıkta 5-7) |
| `ps` anlık örnekler (4 sn) | %0,3-1,5 arası, sık sık %6-17 (ps değeri bozunumlu ortalama; sıçrama zamanlamasını göstermede güvenilmez) |
| 0,25-0,5 sn çözünürlüklü cputime farkı | **Her 5 sn'de bir** 0,15-0,25 sn CPU patlaması (22:22:31, :36, :41, :46, 23:01, :06, :11 ...) |
| Bağlam anahtarı (csw) | ≈ 225/sn |
| Idle wakeups (idlew) | ≈ 4/sn (1140 → 1390 / 60 sn) |
| RSS | 120-134 MB (dalgalanıyor; paylaşılan kütüphane sayfaları dahil) |
| Phys. footprint | **77 MB**, 11 dk boyunca sabit (22:18 ve 22:23 aynı 76,9-77,0 MB); tepe 85,4 MB |
| footprint kırılımı | Malloc Small 51 MB kirli (196 bölge), CoreUI Image Data 5,6 MB, CoreAnimation 3,5 MB, IOSurface 1,6 MB |
| Alt süreç | Ölçüm anlarında Cove'un çocuk süreci yoktu (system_profiler anlık gelip gidiyor) |
| `top` POWER sütunu | Bu macOS'ta CPU ile aynı değerleri veriyor (%5-7), ayrı bir enerji ölçüsü vermedi; `powermetrics` root gerektirdiği için kullanılmadı |

### sample 15 sn'nin ana iş parçacığı dağılımı (10.881 örnek)

- 9.903 örnek (%91) boşta (`mach_msg` bekleme).
- **688 örnek (%6,3)**: `NS_setFlushesWithDisplayLink` → `CA::Transaction::commit` → `NSDisplayCycleFlush`. Bunun 351'i `NSWindow._resetDragMargins` → `NSHostingView._regionForOpaqueDescendants` → `RBPathApply` / `CG::stroker::*` (SwiftUI yol çizgisi/stroke üzerinden "pencere sürükleme engeli" bölgesi hesabı); ek 169 örnek `NSAnimationContext.runAnimationGroup`. Yani her ekran güncellemesinde Kontrol paneli penceresinin tüm SwiftUI ağacı (ScrollView + çok sayıda şekil) için AppKit sürükleme bölgesini yeniden hesaplıyor.
- 61 örnek (%0,6) Timer geri çağrıları: `NotchController.tick` (30 Hz), `refreshVisibility` (3 sn), `DeviceMonitor.pollConnections`, `NotificationMirror` poll.
- 58 örnek: `NowPlayingService.refresh → runningApps → NSWorkspace.runningApplications` (ana iş parçacığında, her 1-3 sn).

### Diğer iş parçacıkları (15 sn)

- `cove.media.applescript` kuyruğu: **599 örnek AppleScript beklemesi** (`AESendMessage`; çoğu Chrome/Music/Spotify'ı bekleme). Kendi CPU'su düşük ama hedef uygulamayı (Chrome) sürekli uyandırıyor; enerji maliyeti Cove'un `top` satırında görünmeyen dolaylı maliyet.
- `BatteryReader.runProfiler` (system_profiler, 117 örnek bekleme; 2 dk'da bir), `SystemMonitor.readTopProcesses` (19 örnek, `proc_pid_rusage` + `proc_pidpath`, tüm PID'ler üzerinde), `SystemControls.refreshWiFi` (`CWFInterface.SSID` XPC, 13 örnek).

## 2. Sıçrama kaynağı

**Kesin gözlem:** 5 sn periyotlu patlama (0,15-0,25 sn CPU ≈ %30-50 anlık). Ayarda `refreshInterval = 5` (defaults) ve `PrivacyImpl` yedek zamanlayıcısı da 5 sn; ikisi aynı hizada.

**Yorum (sample ile örtüşüyor, tek tek izole edilmedi):** SystemMonitor her 5 sn'de `@Published` değerleri güncelliyor (CPU %1 eşiği, RAM/swap 50 MB eşiği; 3. tikte `readTopProcesses`, 15 sn'de bir). `CPThemeTab`, `Sparklines` ve diğer panel görünümleri `@ObservedObject var system` ile aboneliyor; açık Kontrol paneli yeniden çiziliyor ve her çizimde yukarıdaki `_resetDragMargins` maliyeti ödeniyor. Bu, %6,3'lük ana iş parçacığı yükünün (≈%4,5-5 CPU) ana kaynağı. Panel kapalıyken bu bileşen büyük olasılıkla ortadan kalkar; ama doğrulanmadı.

Ek sıçrama kaynakları (kod okumasından, ölçümle desteklenen):
- 15 sn'de bir `readTopProcesses` (yüzlerce PID için 2 sistem çağrısı + dize işlemleri).
- 2 dk'da bir `system_profiler` (pil yedeği; 8 sn'e kadar çocuk süreç).
- 10 sn'de bir Wi-Fi XPC + Bluetooth durumu. `BluetoothBackend.isPoweredOn`: Info.plist anahtarı yoksa veya izin yoksa **her 10 sn'de `system_profiler SPBluetoothDataType` çalıştırıyor**. Sample'da `isPoweredOn` kapanışı görüldü; ağır bir süreç ve 10 sn'de bir kalıcı enerji maliyeti. Hangi dalın çalıştığını doğrulamadım.
- `NotchController.refreshVisibility` her 3 sn'de `CGWindowListCopyWindowInfo` (WindowServer XPC) + `NSRunningApplication.processIdentifier` (LaunchServices XPC); sample'da bunlar ana iş parçacığında bekleme olarak görüldü.

## 3. Zamanlayıcı / yoklama tablosu

| # | Konum | Sıklık | İş | Gereklilik / değerlendirme |
|---|---|---|---|---|
| 1 | `NotchController.show` pollTimer (`tick`) | 30 Hz, sürekli | `NSEvent.mouseLocation`, dikdörtgen testi, `ignoresMouseEvents` | Orta. Fare konumu için global `NSEvent` monitörü + tracking area daha ucuz olur. 30 Hz sürekli uyanma = idle wakeup'ların ana kaynağı. Notch gizliyken (`isHidden`) hemen dönüyor, iyi. Açık/kapalı duruma göre hızı düşür (kapalı ve fare notch'a yakın değilken 5-10 Hz). |
| 2 | `NotchController` visibilityTimer | 3 sn | `refreshVisibility` → `CGWindowListCopyWindowInfo`, `frontmostApplication`, `appRules` | Yedek; olay tabanlı (Space/uygulama bildirimi) zaten var. 3 sn çok sık; 10-15 sn yeter. `hideInFullscreen` kapalıysa CG çağrısı atlanıyor, ama `NSWorkspace` çağrıları yine yapılıyor. |
| 3 | `NowPlayingService.pollTask` | Çalarken 1 sn, değilse 3 sn | `NSWorkspace.runningApplications` (ana iş parçacığı) + AppleScript (Spotify/Music/**Chrome tüm pencere/sekme taraması**) | **En pahalı dolaylı kalem.** Chrome çalıştığı sürece (video olmasa da) 3 sn'de bir tüm sekmelerin URL/başlık listesi AppleScript ile çekiliyor; Chrome'u uyandırıyor. Medya olayı dinlemek (MediaRemote/`DistributedNotificationCenter` `com.apple.Music.playerInfo`, Spotify `com.spotify.client.PlaybackStateChanged`) yoklamayı büyük oranda gereksiz kılar. Chrome için: yalnız Chrome öndeyken veya kullanıcı notch'u açtığında sor. |
| 4 | `SystemMonitor` timer | `refreshInterval` (ayar 5 sn, varsayılan 2 sn) | host_statistics, vm, sysctl; 3. tikte tüm PID'lerde `proc_pid_rusage`; 15. tikte disk | Gerek panel/notch sistem sekmesi görünürken. Görünür bir tüketici yokken (panel kapalı, notch kapalı, "sistem" kanatları yok) durdurulmalı. `topProcesses` yalnız ilgili sekme görünürken hesaplanmalı. |
| 5 | `DeviceMonitor` pollTimer | 2,5 sn | `IOBluetoothDevice.pairedDevices()` + `isConnected()` | Bağlantı olayları (`registerConnect`, `watchDisconnect`) zaten kayıtlı; yoklama yedek. 15-30 sn yeter. |
| 6 | `DeviceMonitor` batteryRefresh | 120 sn | HID okuma + gerekirse `system_profiler` (8 sn zaman aşımı) | Makul. Bağlı pil bilgisi olmayan cihaz yoksa atla; sistem uyku/ekran kapalıyken çalışma. |
| 7 | `SystemControls.startSlowPoll` | 10 sn | `refreshBluetooth` (olası `system_profiler`), `refreshWiFi` (CoreWLAN XPC) | Wi-Fi için `CWEventDelegate` (SSID/güç olayları), Bluetooth için olay/izin düzeltmesi (IOBluetooth yolu) kullan; yoksa 30-60 sn. |
| 8 | `SystemControls` brightness loop | 3 sn (tuş sonrası 3 sn boyunca 0,5 sn) | `DisplayServices` okuma, `cove.controls.io` kuyruğu | Gereksiz ölçüde sık; `DisplayServicesRegisterForBrightnessChangeNotifications` ya da zaten var olan tuş izleyici + dağıtık bildirimle olay tabanlı yap, 3 sn'lik döngüyü 15-30 sn'ye çek ya da kaldır. |
| 9 | `ClipboardHistory` | 0,75 sn (tolerans 0,15) | `NSPasteboard.changeCount` | Pano için olay yok, yoklama standart. Ucuz. `clipboardEnabled` kapalıysa durdurmak uygun. Görüntü `tiff` okuması yalnız değişimde. |
| 10 | `PrivacyImpl` fallbackTimer | 5 sn (tolerans 1) | CMIO + CoreAudio "çalışıyor mu" sorguları | CMIO/Audio için dinleyici zaten var (`AddPropertyListenerBlock`); cihaz başına `kAudioDevicePropertyDeviceIsRunningSomewhere` dinleyicisi eklenirse yoklama kalkar. Aksi halde 15-30 sn. 5 sn'lik SystemMonitor ile aynı hizada, sıçrama noktalarını bindiriyor. |
| 11 | `NotificationMirror` trustTimer | 10 sn | `AXIsProcessTrusted` + `NSRunningApplication.runningApplications(withBundleIdentifier:)` | Yedek; zaten `didLaunch/didTerminate` bildirimi var. İzin verilmişse ve bağlıysa timer'ı kaldır, yoksa 30-60 sn. |
| 12 | `NotificationMirror` pollTimer | 2 sn | `pollIfWindows` → AX pencere listesi (`NotifyAX.windows`) → pencere varsa `scan()` | AX bildirimleri (`kAXWindowCreated` vb.) kayıtlı; yoklama "bazı macOS sürümlerinde iletilmeyebilir" için emniyet ağı. AX IPC her 2 sn'de bildirim merkezi sürecini uyandırıyor. Gözlemle doğrulanıp 5-10 sn'ye çekilebilir. |
| 13 | `ExportEngine` DispatchSource | 2 sn, yalnız Adobe export hedefi varken | CPU örnekleme, AX ilerleme | İyi tasarlanmış: hedef yoksa iptal ediliyor. Değişiklik gerekmez. |
| 14 | `WeatherService` | 1800 sn | Ağ isteği | Sorun yok. |
| 15 | `CalendarService` | 300 sn + `EKEventStoreChanged` | EventKit sorgusu | Sorun yok; olay zaten var, 300 sn yedek gereksiz olabilir ama maliyeti ihmal edilebilir. |
| 16 | `BatteryMonitor` | 60 sn (tolerans 10) | `IOPSCopyPowerSourcesInfo` | Sorun yok; masaüstünde (pil yok) kuruluyor mu kontrol ediliyor, iyi. |
| 17 | `MinuteClock` | 60 sn (dakika başına hizalı) | Saat | Sorun yok. `TimelineView(.everyMinute)` ile aynı iş iki yerde; birleştirilebilir. |
| 18 | `TickClock` (Bildirim/Pano sekmeleri) | 30 sn, yalnız sekme görünürken | "x dk önce" yenilemesi | Sorun yok (`onDisappear` ile durduruluyor). |
| 19 | `ThemeTab` otomatik tema | 60 sn | Saat/güneş değerlendirmesi | Sorun yok; otomatik tema kapalıyken kurulmamalı. |
| 20 | `PanelHistory` timer | `interval` (SystemMonitor ile birlikte) | Sparkline örneği | Yalnız panel sekmesi görünürken (`onDisappear { history.stop() }` var, iyi). |
| 21 | `AppState` cleanerTimer | `cleanerScanHours`·3600 | Temizlik taraması | Varsayılan 0 ise kapalı; sorun yok. |
| 22 | `CleanerView` `TimelineView(.animation)` | Karede, yalnız `scanning` iken | Dönen halka | Tarama sırasında ana iş parçacığında kare başına yenileme. `CABasicAnimation` (LayerAnimations desenine uygun) ile değiştir. Kısa süreli. |
| 23 | `NotchController` cycleTimer | `cycleSeconds` (tolerans 0,2), yalnız ≥2 aday ve döngü modunda | Kanat döngüsü | Ayarda `wingCycle=1`; uygun. Yalnız genişletilmemişken çalışıyor. |
| 24 | `peekTimer`, `asyncAfter` zincirleri | Tek seferlik | Peek kapatma, vs. | Sorun yok. |

## 4. Bellek

- Phys. footprint 77 MB; 11 dk boyunca sabit (76,9 → 77,0 MB), tepe 85,4 MB. **Büyüyen önbellek gözlenmedi.**
- Malloc Small 51 MB kirli, 196 bölge; heap 293 bin düğüm (çoğu 16-160 bayt, SwiftUI/ObjC nesneleri). Büyük kalemi `AttributeGraph/SwiftUI` ağaçları (Kontrol paneli + notch) olarak düşünüyorum; kanıt: sayfa içi dökümde baskın boyut sınıfı 16/32/48/64/80/112/160 bayt.
- CoreUI Image Data 5,6 MB (SF Symbol/asset önbelleği), IOSurface 1,6 MB.
- Kod okuması: `ScriptRunner.cache` en çok 64 giriş, pano geçmişi `maxItems` (varsayılan 20, `trim`), bildirim geçmişi 20, `CoveLog` yalnız `debugLog` açıkken (şu an 0). Sınırsız büyüme riski olan: `CollapsedNotch.measured` (sabit anahtar kümesi), `PanelPreview.cache` (renk önbelleği); ikisi de küçük. `GlobalHotKey.actions` küçük.
- Panel açıkken görüntü RSS'i 120-134 MB; paylaşılan sistem kütüphaneleri dahil, gerçek ayak izi 77 MB.

## 5. Önerilen değişiklikler ve beklenen kazanç

Tahminler ölçülen ortalama %4,9 CPU üzerinden, kaba; doğrulanmadı.

1. **Görünür tüketici yokken SystemMonitor'ı durdur** (panel kapalı + notch kapalı/sistem göstergesi yok). `topProcesses` yalnız ilgili sekme görünürken hesaplansın. Kazanç: ölçülen 5 sn'lik patlamaların ve 15 sn'lik `readTopProcesses` işinin çoğu; ≈ **%1-3 CPU** (panel açıkken en fazla %4-5), panel kapalıyken daha düşük. Yüksek öncelik.
2. **Kontrol paneli yeniden çizim maliyeti:** `@ObservedObject var system` yerine yalnız gereken değeri okuyan küçük alt görünümler kullan (tüm `CPThemeTab` gövdesi her yayında değerlendiriliyor), `Equatable` sarmalayıcıyla eşik altı değişimlerde yeniden çizimi engelle. `_resetDragMargins` pahalı çünkü SwiftUI ağacı büyük/şekil dolu; panelde `.background(WindowDragGesture)` veya `titlebarAppearsTransparent`/`isMovableByWindowBackground` ayarlarını gözden geçirmek bu AppKit yolunu hafifletebilir (denenmeli). Kazanç: panel açıkken ≈ **%2-4 CPU**.
3. **NowPlaying:** (a) Chrome taramasını yalnız Chrome öndeyken veya kullanıcı notch'u açtığında yap; (b) Music/Spotify için dağıtık bildirimlerle olay tabanlı geç, yoklamayı 5-10 sn'ye çek; (c) `NSWorkspace.runningApplications`'ı her turda çağırma, `didLaunch/didTerminate` ile önbellekle (ana iş parçacığında 58 ms/15 sn). Kazanç: Cove'da küçük, **Chrome + Music/Spotify tarafında dolaylı enerji kazancı** (Apple Events her 1-3 sn'de hedef uygulamayı uyandırıyor).
4. **Notch fare yoklaması 30 Hz:** kapalı + fare notch'tan uzak iken düşük sıklık, ya da `NSEvent.addGlobalMonitorForEvents(.mouseMoved)` + tracking. Kazanç: idle wakeup'lar 30/sn'den ≈ 1-5/sn'ye iner; boşta pil açısından ölçülebilir fark (CPU'da ≈ %0,3-1).
5. **Yedek zamanlayıcıları seyrelt:** visibility 3 → 15 sn, DeviceMonitor.pollConnections 2,5 → 15-30 sn, trustTimer 10 → 60 sn, Privacy 5 → 20-30 sn (veya dinleyiciyle), brightness 3 → 15-30 sn, NotificationMirror poll 2 → 5-10 sn. Hepsini aynı saniyelere hizalama (şu an 5 sn'lik ikisi çakışıyor); `tolerance` ver (çoğunda 0). Kazanç: toplam ≈ **%0,3-1 CPU** ve wakeup sayısında belirgin düşüş.
6. **Bluetooth durumu:** `NSBluetoothAlwaysUsageDescription` mevcutsa ve izin varsa IOBluetooth yolu kullanılır; değilse her 10 sn'de `system_profiler` çalışıyor. İzin/anahtar durumunu doğrula; olay tabanlı hale getir ya da 60 sn'ye çek. Kazanç: sürekli `system_profiler` yükü kalkarsa **%0,5-1 eşdeğeri** (Cove dışı süreçte).
7. **CleanerView `TimelineView(.animation)`** → CA animasyonu. Kazanç: yalnız tarama sırasında, kare başına ana iş parçacığı işi.
8. **Doğrulama önerisi:** Panel kapalı hâlde 5 dk `cputime` farkı ve `sample` al; yukarıdaki kalemlerin etkisini ayrı ayrı ölçmek için `defaults write local.yasir.cove debugLog -bool true` açık olsun (zaten zamanlayıcı günlüğü yok; hızlı bir `os_signpost` eklemek ayrım yapmayı kolaylaştırır).

## 6. Sınırlamalar

- Yalnız Kontrol paneli açıkken ölçüm yapıldı; panel kapalı taban çizgisi ölçülmedi.
- `powermetrics`/Activity Monitor "Energy Impact" değeri alınamadı (root gerekir); enerji için CPU, bağlam anahtarı ve wakeup sayıları kullanıldı.
- Sıçramanın bileşen payları (SwiftUI çizimi vs. `readTopProcesses` vs. Privacy) sample + zamanlama örtüşmesiyle çıkarıldı, bileşen bazında izole edilmedi.
