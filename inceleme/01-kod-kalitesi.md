# Cove: kod kalitesi incelemesi (hata, çökme riski, ölü kod, fazlalık)

Tarih: 2026-11-19. Yöntem: yalnız okuma. Derleme, çalıştırma ve git işlemi yapılmadı.
Kapsam: 9 modülün tamamına göz atıldı. Satır satır okunanlar: CoveSystem, CoveMedia, CoveDevices, CoveControls, CoveExtras, CoveNotify, CoveExport, CoveCleaner (Safety, Engine, Scanner), Cove/App, NotchController, MenuBarController, Settings. Hızlı tarananlar (grep ve parça okuma): NotchRootView, CollapsedNotch, PeekViews, NotchTabs, ControlsTab, Panel/* (PanelPreview, ThemeTab, PanelSupport, FeatureTabs), MenuBarControlCenter, MenuBarPopovers, CleanerView, CleanerCleaningAnimation. Bu hızlı taranan dosyalarda satır satır mantık hatası aramadım; bulgu çıkmadı ama "temiz" demek için erken.

Genel izlenim: kod düzenli. Force unwrap ve `try!` yok denecek kadar az. Kalanlar sabit regex'ler ve guard'lı `paths.last!`. Çökme riski taşıyan tek somut yer CPU sayaç çıkarması (Y1). Para, veri kaybı ya da güvenlik açısından kritik bulgu yok. Temizleyicinin güvenlik katmanı (CleanerGuard) sağlam: ev dışı, korunan yol, sembolik bağ ve kök klasör kontrolü her taşımadan hemen önce yapılıyor.

---

## YÜKSEK

### Y1. CPU tik sayacı taşınca çökme (UInt64 çıkarma)
- Dosya: `Sources/CoveSystem/SystemMonitor.swift:61-72` (`readCPU`)
- Sorun: `host_cpu_load_info.cpu_ticks` 32 bitlik sayaçlar. Kod bunları UInt64'e çevirip `now.user - p.user` gibi çıkarıyor. Sayaç taşıp başa dönerse `now < p` olur ve Swift taşma tuzağıyla uygulamayı çökertir. Sayaçlar tüm çekirdeklerin toplamı olduğundan (çok çekirdekli Mac'te saniyede ~1000 idle tik) taşma, uyanık geçen yaklaşık 50 günde bir görülebilir. Cove "hep açık" bir uygulama; olasılık düşük ama çökme sessiz ve tekrarlı olur (açılışta `prevTicks` sıfırlanır, 50 gün sonra yine).
- Düzeltme: UInt32 değerlerle `&-` (taşan çıkarma) kullan: `let d = { (a: UInt32, b: UInt32) in UInt64(a &- b) }`. `prevTicks`'i UInt32 tut.

### Y2. Premiere/AME açıkken her 2 sn'de tam Erişilebilirlik ağacı taraması
- Dosya: `Sources/CoveExport/AXProgressProbe.swift:52-64` (`scan` → `fullScan`), `Sources/CoveExport/ExportEngine.swift:130-146` (tick/evaluate)
- Sorun: Hızlı yol yalnız `progressElement` doluyken (aktif export) çalışıyor. Export yokken Premiere ya da AME açık olduğu sürece her tick'te (2 sn) `fullScan` çalışıyor: bütçe 4000 düğüm, derinlik 45, her düğüm için `AXUIElementCopyMultipleAttributeValues` (süreçler arası IPC). Premiere'in arayüzü büyük olduğundan bütçe büyük olasılıkla doluyor. Bu, kullanıcının asıl çalıştığı uygulamaya (Premiere) saniyede binlerce AX isteği demek; editör donması ve Cove'un kendi CPU'su için en büyük şüpheli. Dosyadaki yorum "tam tarama ~20 sn'de bir" diyor ama bu yalnız başarılı iş sırasında geçerli. Ölçmedim, koddan çıkarım.
- Düzeltme: iş yokken (`st.job == nil`, `cpuActive == false`, `appLog.encodingActive == false`) tam taramayı 10-15 sn'de bire düşür; CPU ya da log sinyali yükselince hemen tara. İkincisi: AX taramasını yalnız AME/Premiere ön plandayken ya da CPU eşiği aşılınca yap.

---

## ORTA

### O1. Yeniden tarama kullanıcı seçimini sıfırlıyor (saatlik otomatik tarama dahil)
- Dosya: `Sources/CoveCleaner/CleanerEngine.swift:119-131` (`apply`), tetikleyici `Sources/Cove/App/AppState.swift:73-80`
- Sorun: `apply` önce kategorinin eski URL'lerini seçimden çıkarıyor, sonra tüm `.safe` öğeleri yeniden seçiyor. Kullanıcı bir güvenli öğenin işaretini kaldırdıysa ya da bir "kontrol et" öğesini seçtiyse, her yeniden taramada bu geri alınıyor. Varsayılan `cleanerScanHours = 1` olduğundan temizlik penceresi açıkken saatlik arka plan taraması seçimi sessizce değiştirir; kullanıcı "Çöp'e taşı"ya basarken farklı bir seçimle karşılaşabilir.
- Düzeltme: yalnız yeni görülen URL'leri ekle (eski kümeyle fark al), kullanıcının seçimini koru; kaybolan URL'leri çıkar. Otomatik taramada pencere açıksa seçime hiç dokunma.

### O2. Çöp'e taşıdıktan sonraki yeniden tarama sessizce atlanabiliyor
- Dosya: `Sources/CoveCleaner/CleanerEngine.swift:80` (`guard !isScanning`), `:171-173` (`moveToTrash` → `rescan`)
- Sorun: Arka planda bir tarama sürerken kullanıcı taşırsa `rescan` hemen dönüyor. Taşınan öğeler listede kalır (artık yok), toplam bayt yanlış görünür; tekrar seçilirse "artık yok" hatası döner.
- Düzeltme: devam eden taramayı bekle ya da taşınan URL'leri `categories`'ten hemen çıkar; ardından taramayı kuyruğa al.

### O3. `SettingsView.swift` ölü dosya
- Dosya: `Sources/Cove/Settings/SettingsView.swift` (39 satır)
- Sorun: `SettingsView` hiçbir yerde kullanılmıyor (AppDelegate `ControlPanelView` açıyor). İçindeki "Girişte başlat" anahtarı `Panel/FeatureTabs.swift:326-355` içinde yinelenmiş. Eski `showCPU/showRAM/showMusic/exportMode/ramWarn` sade arayüzünün kalıntısı.
- Düzeltme: dosyayı ve boş `Settings` klasörünü sil. Derlemeyi etkilemez.

### O4. Etkisiz ayar anahtarları (arayüzde var, kod okumuyor)
- `showSwapDisk`: `Sources/Cove/App/Settings.swift:111`, anahtar `Panel/FeatureTabs.swift:195` ("Swap ve diski göster"). Notch'ta hiçbir yerde okunmuyor; kapatınca hiçbir şey olmuyor.
- `showCleanerInFooter`: `Settings.swift:123`, anahtar `FeatureTabs.swift:293` ("Temizlenebilir alanı alt bilgide göster"). Okunmuyor, etkisiz.
- `menuBarStyle`: `Settings.swift:86`. Hiçbir yerde kullanılmıyor (yorumu "uyumluluk için duruyor").
- Düzeltme: iki anahtarı ya gerçekten bağla ya da arayüzden ve Settings'ten kaldır; `menuBarStyle`'ı sil. Kullanıcıya çalışmayan anahtar göstermek güven kırıyor.

### O5. Menü çubuğu denetleyicisi kendi BatteryMonitor ve NotchAmbience kopyasını kuruyor
- Dosya: `Sources/Cove/MenuBar/MenuBarController.swift:41-42, 56`
- Sorun: `NotchModel` zaten bir `BatteryMonitor` ve `NotchAmbience` taşıyor (`NotchController.swift:91-93`). MenuBarController ikincilerini üretip `ambience.start` ile hep çalıştırıyor: kapak renk çıkarımı (24x24 çizim) ve `nowPlaying`/`settings` abonelikleri iki kez; pil için ikinci bir 60 sn zamanlayıcı. Ambience yalnız popover açıkken gerekli.
- Düzeltme: ikisini `AppState`'te tek örnek olarak tut ve paylaş; popover görünürken `start`.

### O6. Müzik yoklaması ağır ve tek kuyrukta takılabilir
- Dosya: `Sources/CoveMedia/NowPlaying.swift:97-104` (döngü), `:281-330` (Chrome sorgusu), `:5-47` (ScriptRunner)
- Sorunlar:
  1. Müzik çalarken her 1 sn'de AppleScript çalışıyor; YouTube açıksa Chrome'daki tüm pencerelerin tüm sekmelerinin URL/başlık listesi (`URL of every tab`) her saniye isteniyor. Çok sekmede hem Chrome'u hem Cove'u yoruyor. Boştayken 3 sn.
  2. Tüm betikler tek seri kuyrukta. Bir Chrome çağrısı takılırsa (AppleEvent varsayılan zaman aşımı 2 dk) Spotify/Music güncellemeleri ve kontrolleri de o süre donar.
  3. Aynı yoklama DistributedNotification ile tetiklenebilirken (Spotify/Music için bildirim zaten var) 1 sn döngü yedek olarak kalmış.
- Düzeltme: betiklere `with timeout of 5 seconds` ekle; Chrome sorgusunu YouTube çalmıyorken 5-10 sn'e seyrelt; çalarken yalnız bilinen sekmeyi (`chromeTarget`) sorgula, tam taramayı ara sıra yap.

### O7. Bildirim aynası ana iş parçacığında AX çağrıları yapıyor
- Dosya: `Sources/CoveNotify/NotificationMirror.swift:172, 209-215`, `Sources/CoveNotify/NotifySupport.swift:7-50`
- Sorunlar:
  1. Bağlıyken her 2 sn'de ana thread'de `NotifyAX.windows(of:)`; banner varsa `scanBanners` (200 düğüme kadar AX çağrısı, her biri en çok 0,3 sn zaman aşımı). NotificationCenter yanıt vermezse ana thread (dolayısıyla notch animasyonları) saniyelerce takılabilir.
  2. `AppNameResolver.loadIndex` ilk bildirimde ana thread'de /Applications altındaki en çok 1500 paketi `Bundle(path:)` ile açıyor; ilk bildirimde takılma. `count > 1500` kontrolü yalnız iç döngüyü kırıyor (dış döngü sürer).
- Düzeltme: AX taramasını arka kuyruğa al, sonucu ana thread'e ver; dizini açılışta arka planda önceden kur ya da `Task.detached` ile yap.

### O8. Mini grafik (Sparkline) zamana göre değil, değişime göre
- Dosya: `Sources/Cove/Notch/Sparklines.swift:23-37`, kaynak `Sources/CoveSystem/SystemMonitor.swift:45-46`
- Sorun: `SparkHistory`, `cpuFraction` her yayınlandığında nokta ekliyor ama `SystemMonitor` yalnız değer ≥%1 değişince yayınlıyor. Yorum "son ≈60 sn" diyor; gerçekte düz CPU'da 30 nokta saatleri kapsayabilir, hareketli CPU'da birkaç saniyeyi. Grafiğin x ekseni zaman değil.
- Düzeltme: `SparkHistory` kendi sabit aralıklı örneklemesini yapsın (örn. 2 sn'de bir mevcut değeri iterek) ya da `CPHistory`'yi (zaten zamanlı) paylaşsın; ikisi yinelenmiş.

### O9. Pano geçmişi bellek ve gizlilik
- Dosya: `Sources/CoveExtras/ClipboardImpl.swift:78-92, 55-63`, `Sources/Cove/App/AppState.swift:52`
- Sorunlar: (1) Her görsel için tam PNG/TIFF verisi `payloads`'ta tutuluyor, 20 öğeye kadar; ekran görüntüleri onlarca MB olabilir, yani yüzlerce MB bellek. (2) `enabled = false` yapılınca (ayar kapatılınca) yeni kayıt duruyor ama mevcut geçmiş ve payload'lar bellekte kalıyor. (3) Görsel çözümleme (`NSImage(data:)` + küçültme) ana thread'deki 0,75 sn yoklamada yapılıyor.
- Düzeltme: payload için bayt üst sınırı (örn. 8 MB, aşan görselde yalnız önizleme tut ve geri yazma desteklenmesin); `enabled` kapanınca `clear()`; görsel işlemeyi arka plana al.

### O10. Bluetooth yoklaması ana thread'de; system_profiler sık çalışıyor olabilir
- Dosya: `Sources/CoveDevices/DeviceMonitor.swift:75, 105-107, 199-212`, `Sources/CoveDevices/BatteryReader.swift:36-46, 80-90`
- Sorunlar: `IOBluetoothDevice.pairedDevices()` ve `isConnected()` ana thread'de her 2,5 sn'de çağrılıyor (eşli cihaz çoksa gözle görülür takılma yapabilir). HID'den pil okunamayan her bağlı cihaz (hoparlör, bazı kulaklıklar) için `system_profiler SPBluetoothDataType -json` her 2 dk'da çalışıyor (saniyeler süren ağır süreç) ve her bağlanma olayında `refreshBatteries` yeni tetikliyor.
- Düzeltme: yoklamayı cihaz yokken seyrelt, `pairedDevices` taramasını arka thread'e taşı ya da `IOBluetoothDevice.register(forConnectNotifications:)`'a güvenip yoklamayı 10 sn yap; profiler'ı yalnız bağlanma sonrası ve cihaz pil bildirmiyorsa 10 dk'da bir çalıştır, başarısızlıkta geri çekil.

### O11. Takvim izni sonradan verilirse çalışmıyor
- Dosya: `Sources/CoveMedia/CalendarService.swift:17-31`
- Sorun: `start()` izni bir kez istiyor; reddedilmişse ya da kullanıcı sonradan Sistem Ayarları'ndan verirse gözlemci ve zamanlayıcı hiç kurulmuyor. Panel "İzin yok" gösterir ama izin verilince yeniden denenmez (uygulama yeniden başlatılana kadar). Ayrıca etkinlik 5 dk'da bir yenilendiğinden bitmiş toplantı en çok 5 dk "şimdi" görünebilir.
- Düzeltme: `EKEventStore.authorizationStatus` değişimini ya da panelden "Yeniden dene" düğmesini yakala; zamanlayıcıyı izinden bağımsız kur ve izin gelince `refresh` et; yenilemeyi etkinlik bitiş/başlangıç anına göre planla.

### O12. Menü çubuğu simge konumu her açılışta sıfırlanıyor
- Dosya: `Sources/Cove/MenuBar/MenuBarController.swift:139-143` (`rebuildItems`, `show()` içinden de çağrılır)
- Sorun: `NSStatusItem Preferred Position` ve `Visible` anahtarlarını her kurulumda siliyor. Kullanıcı ⌘ ile sürükleyip yerini değiştirse ya da gizlese bile her açılışta varsayılan yere döner / geri gelir.
- Düzeltme: temizliği yalnız `liveItems` sırası değişince yap; ana simgenin konumuna dokunma.

---

## DÜŞÜK

- **D1. `Int(inf/NaN)` savunmasızlığı.** `Sources/Cove/Notch/Components.swift:226` (`mmss`) ve `:106-111` (`trDuration`) `Int(...)` ile çeviriyor; sonsuz/NaN gelirse çöker. Şu anki girdiler süzülmüş (Chrome süresi `isFinite` kontrollü, kalan süre 48 saatle sınırlı) ama çağıran yeni yerler eklenirse riskli. `guard value.isFinite` ekle.
- **D2. `ProcessRunner` boru kilitlenmesi riski.** `Sources/CoveControls/Helpers.swift:13-30`: stdout sonuna kadar okunuyor, ardından stderr. Süreç önce 64 KB'tan fazla stderr yazarsa kilitlenir. `system_profiler`, `shortcuts`, `osascript` için pratikte olası değil ama iki borunun eşzamanlı okunması (ya da stderr'in `/dev/null`'a verilmesi) güvenli.
- **D3. Zamanlayıcılar varsayılan run loop kipinde.** `SystemMonitor.swift:34`, `WeatherService.swift:19`, `AppState.swift:77`, `PanelHistory.swift:26`, `ThemeTab.swift:447` `Timer.scheduledTimer` kullanıyor (yalnız `.default`). Menü/popover izlenirken (event tracking) çalışmaz; CPU/RAM sayıları açık popover içinde donar. Diğer zamanlayıcılar `.common`'a eklenmiş; tutarlı yap.
- **D4. Kullanılmayan kod.** `NotchController.swift:188` `monitors`; `GlobalHotKey.swift:17` `isRegistered`; `CollapsedNotch.swift:88` `marqueeFade`; `ControlsTab.swift:205` `DeviceBatteryRow` (bütün yapı); `PanelSupport.swift:170` `CPBarChart` (bütün yapı); `DeviceMonitor.swift:62` `previewSound`; `Settings.menuBarStyle`. Ayrıca `SystemMonitor.stop`, `ClipboardHistory.stop`, `DeviceMonitor.stop`, `SystemControls.stop`, `ExportMonitorService.stop` hiç çağrılmıyor (`applicationWillTerminate` yok). Pratik zarar yok (süreç ölünce OS temizliyor, `IOPMAssertion` dahil) ama ya sil ya da çıkışta çağır.
- **D5. Yinelenen yardımcılar.**
  - `TickClock` (`NotificationsTab.swift:149`) ile `MinuteClock` (`NotchRootView.swift:251`): ikisi de görünürken çalışan saat.
  - `SendThrottle` (`ControlsTab.swift:151`) ile `CCThrottle` (`MenuBarControlCenter.swift:285`): birebir aynı.
  - Kapsül kaydırıcı hem notch'ta (`CapsuleSlider`) hem menü kontrol merkezinde ayrı yazılmış.
  - Bayt biçimleyiciler: `ByteFormat.gb` (CoveSystem), `CleanerFormat.bytes`, `CleanerPalette.size`.
  - Günlük yazıcılar üç tane: `CoveLog` (CoveMedia), `NotifyLog` (CoveNotify), `AXProgressProbe.swift:144-152` içindeki satır içi yazım. Hiçbirinde dosya boyutu sınırı/dönüş yok; hata ayıklama açık kalırsa log sınırsız büyür. `AXProgressProbe` kayıt klasörünü oluşturmuyor (`CoveLog` oluşturur), klasör yoksa yazım sessizce kaybolur.
  - `ProcessRunner` (Controls) ile `BatteryReader.runProfiler` (Devices): iki ayrı `Process` + `Pipe` sarmalayıcı.
  - Kanat genişliği/döngü mantığı hem `NotchController.updateWings` hem `PanelPreview.swift:160-190` içinde ayrı hesaplanıyor; biri değişince önizleme sapar.
- **D6. Göç/varsayılan tutarsızlığı.** `Settings.swift:60` `wingsPassThrough` varsayılanı `true` ama `migrate()` (`:200-201`) sürüm 0'dan başlayan yeni kurulumda onu `false` yapıyor. "Varsayılana dön" (true) ile taze kurulum (false) farklı sonuç veriyor. `resetAll()` yalnız UserDefaults'u siliyor, bellekteki değerler sürüyor (uyarı metni var ama kullanıcı sonra tek bir ayarı değiştirince eski değerler karışık kalır).
- **D7. Pencere kapanış politikası.** `AppDelegate.swift:116-120`: tüm pencereler kapanınca `.accessory`'ye geçiyor; ama başka bir pencere küçültülmüşse (`isVisible == false`) hesaba katılmıyor, küçültülmüş pencere Dock'tan erişilemez kalır.
- **D8. ⌥N genel kısayolu.** `NotchController.swift:748`: ⌥N birçok klavye düzeninde ölü tuş (~ / ñ). Genel kısayol bunu sistem çapında çalıyor. Kayıt başarısızlığı da (başka uygulama aynı kısayolu tutuyorsa) sessiz geçiliyor (`GlobalHotKey.register`). Tuş birleşimini ayarlanabilir yap ya da ⌥⇧N/⌃⌥N gibi çakışmasız bir varsayılan seç.
- **D9. Tema içe aktarma doğrulaması.** `ThemeTab.swift:404-428` + `Settings.applyLook` (`Settings.swift:283-306`): sayılar sınırlanıyor ama `homeCards`, `panelSize`, `accent`, `notchTint` gibi liste/metin değerleri doğrulanmıyor. Hatalı dosya boş kart satırı ya da bilinmeyen değer üretebilir (çökmez, varsayılana düşer). `Settings.validHomeCards` zaten var; içe aktarmada çağır.
- **D10. Hava durumu.** `AppState.swift:62-65` + `WeatherService.swift`: şehir alanına her tuş vuruşunda (300 ms debounce sonrası) ağ isteği ve `UserDefaults` geocode önbelleğinin üzerine yazılması; geçersiz şehir yazılırsa eski şehrin havası görünmeye devam eder. Ağ yok/hata durumunda 30 dk bekleniyor (yeniden deneme yok). `URLSession` istekleri zaman aşımı ve HTTP durum kontrolü olmadan.
- **D11. Export otomatik açılma bayrağı.** `NotchController.swift:254-259`: 4,1 sn sonra `pinnedUntil = nil` yapıyor; bu arada menü simgesi ya da `cove://ac` ile başka bir sabitleme kurulduysa onu da siliyor (kısa süreli açılma kapanır).
- **D12. ChimePlayer ses yönlendirmesi.** `ChimePlayer.swift`: `AVAudioEngineConfigurationChange` dinlenmiyor; Bluetooth kulaklık bağlanınca (tam bu sesin çalındığı an) çıkış değişir, motor durabilir. `isRunning` kontrolü sonraki çalışta kurtarıyor ama ilk çalma kaybolabilir. Kısaca: bağlanma sesi, kulaklık bağlandığı anda ilk seferde çalmayabilir (emin değilim).
- **D13. Test yok.** `Tests/` klasörü yok. En az `CleanerGuard` (korunan yollar, sembolik bağ, ev dışı), `AdobeLogReaders` ayrıştırıcıları, `NotifyAX.parse`, `ProgressEstimator` ve `Settings.applyLook/migrate` saf mantık; hızlı birim testle korunmaya değer. Özellikle CleanerGuard kullanıcı verisini koruyan tek duvar.
- **D14. Özel yollar koda gömülü.** `CleanerSafety.swift:21` (`Documents/Beyin` koruması) ve `Extras.swift:70` (`QuickNoteStore` varsayılan klasörü `Documents/Beyin/notes/gelen-kutusu`). Kişisel uygulama için kabul edilebilir ama ayardan okunsa (ya da korunan klasörler listesi ayrı bir dosyada olsa) paylaşılabilir hale gelir.

---

## "FAZLA": getirisinden karmaşık özellikler ve ayarlar

Bunlar silinmesi gereken hatalar değil; Yasir'in karar vereceği sadeleştirme adayları. Ayarlar ~95 anahtar (`Settings.swift`).

1. **Klasik kapalı notch kipi.** Varsayılan `collapsedMode = "context"` (v9 göçü zorluyor). "Klasik" için tüm bunlar duruyor: `leftWing`, `rightWing`, `wingCycle`, `cycleItems`, `cycleSeconds`, `indicatorStyle`, `wingsPassThrough`, `showSparklines`, `showCPU/showRAM`, `NotchController.swift:435-445, 462-518` (döngü zamanlayıcısı, yuva genişliği), `CPOrderEditor`, `PanelPreview.swift:160-190`. Kullanılmıyorsa en büyük tek sadeleştirme (yaklaşık 12 ayar + 200-300 satır).
2. **Menü çubuğu canlı simgeler.** `liveItems` göçle `[]` yapılmış (v8: "yalnız Cove simgesi"). Hâlâ var: 4 ayrı `NSStatusItem`, `MenuBarPopovers.swift` (324 satır), `CPLiveItemsEditor`, `liveMusicWhenPaused`, `menuIconOpensNotch`, ek `BatteryMonitor`/`NotchAmbience` kopyaları (O5). Varsayılan kapalı ve karar "notch ana yüz" ise silinebilir.
3. **İki yerde aynı denetimler.** Notch'taki "Denetim" sekmesi (`ControlsTab`) ile menü simgesi kontrol merkezi (`MenuBarControlCenter.swift`, 484 satır) ses, parlaklık, Wi-Fi, Bluetooth, karanlık mod, Odak'ı iki ayrı arayüzde sunuyor (iki kaydırıcı, iki daraltıcı, iki hata satırı). Birini seç.
4. **Tema sistemi.** 5 hazır tema + özel tema + JSON içe/dışa aktarma + saate göre otomatik tema (`CPThemeScheduler`) + gündüz/gece seçimi + `ThemeTab` (477 satır) + canlı önizleme paneli (`PanelPreview` 534 satır, notch'u ayrıca yeniden çiziyor). Tek kullanıcılı bir uygulamada getirisi düşük; önizleme özellikle bakım yükü (D5'teki mantık kopyası).
5. **Görünüm ince ayarları.** `notchCornerRadius`, `notchShoulder`, `collapsedWingScale`, `cardOpacity`, `animationSpeed`, `glowLine`, `glowBreathing`, `haptics`, `fontDesign`, `notchShadow`, `panelBackground`: her biri kontrol panelinde bir kaydırıcı/anahtar ve tema anlık görüntüsünde bir anahtar. Çoğu kimse tarafından değiştirilmez.
6. **Temizlik tarafı.** Varsayılan saatlik tam tarama (`cleanerScanHours = 1`): Downloads/Movies/Desktop'ta 1 GB üstü dosya aramak, yüklü uygulama dizini çıkarmak, tüm önbellek boyutlarını ölçmek, saatte bir disk G/Ç'si. "Kaldırılmış uygulama artıkları" tahmine dayalı (`isOrphan`) ve harici diskten çalışan uygulamalarda yanlış pozitif verir (yalnız `.review`, taşıma kullanıcıya bağlı). "Apple Intelligence modelleri" kategorisi salt bilgi ve çoğu durumda 0 bayt; eylem alınamayan bir kart (`scanAppleIntelligence`). Günde birkaç kez ya da elle taramak yeterli olabilir.
7. **Bildirim aynası.** Erişilebilirlik ağacını okuyarak banner çıkarmak (≈550 satır: `NotifyAX`, `NotificationMirror`, `NotifySupport`) macOS sürümleriyle kırılgan ve izin gerektiriyor (O7). Zaten karar verilmiş bir özellik; sadece bakım maliyeti not edilsin.
8. **Hızlı not + pano geçmişi + gizlilik noktaları + hava + takvim + cihaz sesi**: her biri küçük ama ayrı modül/ayar; hepsi birlikte "notch her şeyi yapsın" yönünde. Silinmesini önermiyorum; yalnız yeni özellik eklenmeden önce kullanım ölçülsün.

---

## Emin olmadıklarım

- **NSAppleScript arka kuyrukta.** `NowPlaying.swift:5-47` betikleri ana olmayan seri kuyrukta çalıştırıyor. Apple dokümantasyonu NSAppleScript'in ana thread dışı kullanımı konusunda uyarıyor; uygulama şu an çalışıyor ama belirli macOS sürümlerinde nadir çökme olasılığını dışlayamam.
- **Y1 taşma süresi.** Tik hızı ve çekirdek sayısına göre 50 gün yaklaşık; kesin süreyi ölçmedim.
- **Y2 gerçek maliyet.** Koddan çıkarım; AX taramasının Premiere ya da Cove üzerindeki CPU etkisini Instruments ile ölçmedim.
- **D12.** Bağlanma sesinin kulaklık bağlandığı anda ilk çalmada kaybolup kaybolmadığını çalıştırıp doğrulamadım.
- **Hızlı taranan UI dosyaları.** `PanelPreview`, `ThemeTab`, `PanelSupport`, `MenuBarControlCenter`, `MenuBarPopovers`, `CleanerView`, `PeekViews`, `NotchTabs` için yalnız grep ve seçili bölümler okundu. İçlerinde ayrı mantık hatası olabilir.
