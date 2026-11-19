# Cove · UX ve arayüz denetimi (yalnız kod okuma)

Kapsam: `Sources/Cove/{Notch,MenuBar,Panel,App/Settings.swift}` ve `Sources/CoveCleaner/CleanerView.swift`. Uygulama çalıştırılmadı; bulgular koddan çıkarıldı. Yollar `Sources/` köküne göre.

## 0. Özet

- Toplam **82 `@Published` ayar** (Settings.swift). Bunların en az **12'si hiçbir şey yapmıyor ya da varsayılan modda etkisiz**; yaklaşık 10'u gereksiz ya da başka bir ayarla çakışıyor.
- En ciddi sorun: varsayılan kapalı mod "Bağlama göre", ama **Notch sekmesinde "Kapalıyken" grubunda klasik mod ayarlarının tamamı görünüyor** ve hiçbiri çalışmıyor. Yasir kanatları düzenleyip hiçbir değişiklik görmeyecek.
- Erişilebilirlik: notch ve panelde **hiç `accessibilityLabel` yok**, **Hareketi Azalt yalnız Temizlik penceresinde** uygulanıyor.
- Terim: "Notch / çentik", "Kontrol paneli / Ayarlar", "Temizlik / Temizlik penceresi / Temizliği aç / Temizle" karışık.
- Dil: büyük ölçüde temiz Türkçe; birkaç tutarsızlık, bir yazım sorunu ve "Export" karışıklığı var (aşağıda).

---

## 1. Etkisiz / ölü / çakışan ayarlar (en yüksek öncelik)

### 1.1 Bağlama göre modda etkisiz ayarlar (varsayılan mod bu)
`NotchController.swift:402-445` `updateWings()`: `context` doluyken `leftWing`, `rightWing`, `wingCycle`, `cycleItems`, `cycleSeconds` hiç okunmuyor (yalnız `else` dalı, satır 437+). `indicatorStyle` ve `showSparklines` yalnız klasik öğeleri (cpu/ram/battery) etkiliyor; bağlam öğeleri (`ctxRAM`, `ctxClip`…) sabit genişlikte (CollapsedNotch.swift:41-47).
- UI: `Panel/NotchTab.swift:44-77` bu ayarları mod ne olursa olsun gösteriyor; yalnız açıklama metni (satır 36-38) değişiyor.
- **Öneri:** `collapsedMode == "classic"` değilse `CPWingEditor` x2, Gösterge biçimi, Mini grafikler, Döngü modu, Döngü öğeleri, Değişme süresi satırlarını gizle (ya da `.disabled` + "Klasik modda geçerli" altyazısı). Arama dizinindeki (`Panel/PanelTabs.swift:91-93`) aynı girişleri de moda bağla; aksi halde arama etkisiz ayara atlatıyor.
- Klasik moda ait 8 ayar tek bir "Klasik kanat düzeni" alt grubuna toplanabilir; ya da klasik modu tamamen kaldır (bkz. §6).

### 1.2 Hiçbir yerde okunmayan ayarlar (ölü)
| Ayar | Kanıt | Not |
|---|---|---|
| `sections` ("Bölüm sırası") | Yalnız `NotchTab.swift:97` düzenliyor, `settings.sections` notch'ta hiç okunmuyor. `Settings.swift:342` Editör temasında bile atanıyor. | Panelde "Bölüm sırası" var, açık notch'a hiçbir etkisi yok. Düzenleyiciyi ve ayarı sil. |
| `showSwapDisk` ("Swap ve diski göster") | `FeatureTabs.swift:195`; başka okuma yok. | Sistem sekmesi bunu yok sayıyor (NotchTabs.swift:186-189 her zaman gösteriyor). Sil. |
| `showCleanerInFooter` ("Temizlenebilir alanı alt bilgide göster") | `FeatureTabs.swift:293`; `HomeChips` dahil hiçbir yerde okunmuyor. | Sil. |
| `menuBarStyle` | `Settings.swift:84-86` "artık kullanılmıyor" diyor. | Sil (+ migrasyonda anahtarı temizle). |
| `topProcessCount` ("Gösterilecek süreç") | Yalnız panel içi listeyi kısıyor (`FeatureTabs.swift:226`); notch Sistem sekmesi sabit `prefix(5)` (NotchTabs.swift:205). | Ya notch da bu sayıyı kullansın ya da ayarı sil; şimdiki hali "ayar yaptım, notch'ta değişmedi" izlenimi veriyor. |
| `SettingsView` | `Settings/SettingsView.swift` (39 satır) hiçbir yerden çağrılmıyor; eski Form penceresi. | Dosyayı sil. |

### 1.3 Kısmen etkisiz
- `showCPU` / `showRAM` ("CPU'yu göster", "RAM'i göster", `FeatureTabs.swift:193-194`): yalnız **klasik** kanatlarda (CollapsedNotch.swift:119-120). Ana sekme kartları `homeCards`'tan, Sistem sekmesi sabit. Başlık "Gösterim" bu yüzden yanıltıcı; ya sil ya "Klasik kanatlarda göster" de.
- `notchTint == "black"/"accent"` iken `idleTint` `.disabled` (ThemeTab.swift:143) ama neden olduğunu söyleyen altyazı yok. Satıra "Yalnız 'Kapaktan' rengiyle geçerli" alt metni ekle.
- `glowBreathing` ve `glowLine`: Yasir alt kenar ışığını reddetti (Settings.swift:223). Varsayılan kapalı ama iki ayar + migrasyon + `LayerGlowLine` hâlâ duruyor. Reddedilmiş özellik için 2 ayar fazla (bkz. §6).
- `panelSize` (Kompakt/Normal/Geniş) ile `notchScale` (%100-140) ve `collapsedWingScale`: üç ayrı "boyut" ayarı; Yasir hangisinin neyi büyüttüğünü kullanıcı dilinden anlayamaz. `panelSize` genişlik, `notchScale` yazı+yükseklik. Birleştirmek ya da altyazı eklemek lazım.

### 1.4 Çakışan / kafa karıştıran
- `wingsPassThrough` ("Yalnız çentiğin ortası açsın"): Notch/çentik terimi + etkisi mod'a göre belirsiz. Altyazı "Kanatlar tıklamayı alttaki menü çubuğuna geçirir" doğru ama ilk satır öğeyi tanımlamıyor. Öneri başlık: "Yalnız kamera çentiği açsın".
- `exportMode` (Sistem sekmesi) ile uygulama kuralı "Export" modu (`appRules`, Notch sekmesi): iki ayrı yerde "export" davranışı belirleniyor. Kullanıcı hangisinin geçerli olduğunu bilemez. Uygulama kuralı yalnız `exportMode` açıksa mı geçerli? Kodda `NotchRootView.swift:97` `exportFirst` `appMode == "export"` yeterli, `exportMode` kapalıyken de çalışabilir. Tutarsız.
- `exportAutoExpand` + `exportSuggestClose` + `exportFinishFlash` + `exportMode`: dört ayar; son üçü `exportMode` kapalıyken anlamsız ama `.disabled` değil. Alt ayarları `exportMode` kapalıyken soluklaştır.
- `Editör` teması export ayarlarını (`exportAutoExpand` vb.) değiştiriyor (Settings.swift:340-342) ama "tema = görünüm" olarak sunuluyor; tema `lookSnapshot`'ında bu ayarlar yok. Yani "Editör"i uygulayıp başka temaya geçince `exportAutoExpand` açık kalıyor (kullanıcı fark etmez). Ya tema yalnız görünüm olsun ya da açıkça "davranışı da değiştirir" desin (`CPThemeCatalog.presets` "Editör" açıklaması zaten bunu söylüyor ama diğer temalar geri almıyor).
- `Canlı` temasında `haptics = true` ataması (Settings.swift:343-344) pratikte hiçbir şeyi değiştirmiyor (varsayılan zaten true); yanıltıcı.
- Sistem sekmesinde **iki ayrı eşik** var (`ramWarn`, `cpuWarn`), ama notch Sistem sekmesi Swap için sabit 0,5 (NotchTabs.swift:188) ve Disk için 0,9 (satır 189; ThemeTab.swift:53 aynı) kullanıyor, bunlar ayarlanamıyor. Tutarsız: iki eşik ayarlanabilir, diğer ikisi sabit.

### 1.5 Ayar sayısı ve gruplama değerlendirmesi
- 8 sekme; en şişkini **Notch** (altı grup, ~28 satır) ve **Tema** (yedi grup). Notch sekmesine iki ilgisiz grup girmiş: "Pano ve hızlı not" (NotchTab.swift:79-88) ve "Uygulama kuralları". Pano/hızlı not notch'la ilgili değil; araç niteliğinde.
- "Bildirim" sekmesi içinde **Takvim** ve **Hava durumu** var (FeatureTabs.swift:85-106). Hava durumu bildirim değil. Sekme adı içeriği anlatmıyor.
- "Cihazlar" sekmesi içinde "Denetim sekmesi" ve "Notch göstergeleri" (ses/parlaklık HUD) var; HUD'un cihazla ilgisi yok, Denetim sekmesi ayrı bir notch sekmesi.
- "Sistem" sekmesi içinde **Export** grubu var (FeatureTabs.swift:230). Yasir (Premiere) için export en öne çıkan özellik; "Sistem" altında gömülü kalması keşfedilebilirliği düşürüyor.
- Önerilen yeniden gruplama (8 → 7 sekme):
  1. **Görünüm** (Tema + Renk + Yazı ve kartlar + Menü çubuğu simgesi + Panel arka planı)
  2. **Notch** (Açılma, Şekil, Kapalıyken, Açıkken, Uygulama kuralları)
  3. **Müzik**
  4. **Export** (Export grubu + Premiere bağlantılı izinler); ayrı sekme
  5. **Sistem** (Gösterim, eşikler, geçmiş, süreçler)
  6. **Bildirim ve cihazlar** (Bildirimler, Takvim, Hava, Bağlantı sesi, HUD, Denetim sekmesi)
  7. **Temizlik** + **Gelişmiş** (Gelişmiş'e Pano/Hızlı not)
  (Sekme sayısı sabit kalırsa en az "Bildirim" → "Bildirim ve takvim" yap, hava durumunu "Sistem" ya da "Notch"ın altına al.)

---

## 2. Metin ve dil bulguları

### 2.1 Tutarsız terimler
| Konu | Yerler | Öneri |
|---|---|---|
| **Notch / çentik** | "Yalnız çentiğin ortası açsın" (NotchTab.swift:19), `Settings.swift:43`; diğer her yerde "notch" ("notch'ta göster", sekme adı "Notch"). | Tek terim: **notch**. "Yalnız kamera çentiği açsın" ancak donanım bölgesi için ("çentik") kalabilir; bunu da altyazıda tanımla. |
| **Kontrol paneli / Ayarlar** | Pencere "Cove · Kontrol paneli" (AppDelegate.swift:72), menü "Kontrol paneli…" (MenuBarController.swift:262), denetim masası "Kontrol paneli" (MenuBarControlCenter.swift:444), ama notch düğmesi "Ayarlar" (NotchTabs.swift:58), arama "Ayarlarda ara" (ControlPanelView.swift:104), Panel içi "Kontrol paneli" grubu (ThemeTab.swift:183) başka bir şey (arka plan). | Pencere için tek ad: **Ayarlar** (macOS standardı, ⌘, ile eşleşir). "Kontrol paneli" grubunu "Pencere" yap. Not: ⌘, kısayolu menüde var ama menü kapalıyken çalışmıyor (bkz. §4). |
| **Temizlik / Temizle / Temizliği aç** | Sekme "Temizlik"; notch düğmesi "Temizliği aç" (NotchTabs.swift:264); panel "Temizlik penceresini aç" (FeatureTabs.swift:305); menü "Temizlik…"; pencere başlığı "Cove · Temizlik"; eylem düğmesi "Temizle" (CleanerView.swift:254); bildirim ve pano geçmişi düğmeleri de "Temizle" (NotificationsTab.swift:20, ClipboardTab.swift:24). | "Temizle" kelimesi üç farklı anlama geliyor: disk temizleme, bildirim geçmişini silme, pano geçmişini silme. Geçmiş silmeler için **"Geçmişi sil"** / **"Hepsini sil"**; disk için **"Çöp'e taşı"** (düğme bu işi yapıyor, alert başlığı "Çöp'e taşınsın mı?" zaten böyle). Pencere açma için hep "**Temizlik'i aç**" (ek: "Temizliği" doğru yazım, tutarlı kıl). |
| **Müzik (uygulama) / Müzik (sekme)** | `sourceMusic` satırı "Müzik" (FeatureTabs.swift:32) aynı sayfanın başlığıyla aynı ad; "Müzik izni gerekli" (NotchRootView.swift:508) hangisi? | Apple Music için **"Apple Müzik"** ya da "Müzik uygulaması" kullan (macOS Türkçe'de uygulamanın adı "Müzik" ama bağlamda belirsiz). |
| **Export (İng.) / dışa aktarma** | "Export modu", "Export başlayınca…", "Export bitince parlat" (Sistem sekmesi); tema dosyasında "Dışa aktar…" (ThemeTab.swift:96). Aynı kelime iki ayrı anlamda ("render" ve "dosyaya yaz"). | Yasir Premiere kullandığı için "export" doğal; ama "Tema dosyası → **Dışa aktar**" ile karışıyor. Tema için "Dosyaya kaydet…/Dosyadan yükle…" öner. |
| **Bildirim / Bildirimler** | Panel sekmesi "Bildirim", notch sekmesi "Bildirimler", grup "Bildirimler". | Çoğul tek biçim. |
| **Kapalı / kapalıyken** | "Kapalı notch" (picker adı), grup "Kapalıyken", önizleme modu "Kapalı"; sözlükte "kapalı" hem "notch kapalı" hem "ayar kapalı" demek (`Durum renkleri` altyazısı "Kapalıyken göstergeler yeşil…; kapalıysa tek renk" ThemeTab.swift:137 → aynı cümlede iki farklı "kapalı"!). | Notch durumu için "**Küçükken/Büyükken**" ya da "Kapalı notch / Açık notch" tutarlı; ayar durumu için "devre dışı". Bu cümleyi yeniden yaz: "Notch kapalıyken göstergeler durum rengini alır (yeşil/turuncu/kırmızı). Bu ayar kapalıysa hep tek renk." |
| **Zaman birimi** | `remainingText` "12 dk" (boşluklu, CollapsedNotch.swift:179); `eventText` "45dk"/"3sa" (boşluksuz, satır 187-188); bildirim göreli zaman "2 dk", "1 sa" (NotificationsTab.swift:133). Sayaç "sn" kullanılıyor. | Hepsini boşluklu ("45 dk", "3 sa") yap; ya da kapalı notch'ta yer için dar (NNdk) yazımı kasıtlıysa notch dışında boşluklu kalsın ve bunu bir yardımcıda topla. |
| **Çalan yok** | "Şu an çalan yok" (header, ControlPanelView.swift:362), "Çalan bir şey yok" (NotchRootView.swift:511, :328), "Şu an çalan bir şey yok." (MenuBarPopovers.swift:224, noktalı!), tile "Çalan: Yok" (ThemeTab.swift:55). | Tek cümle: **"Şu an çalan bir şey yok"** (noktasız). |
| **Bağlı cihaz yok** | MenuBarPopovers.swift:304 "Bağlı cihaz yok." (noktalı), panel "Bağlı cihaz yok" (noktasız). | Noktalama tutarlı: boş durumlarda nokta yok. |
| **Pil** | "Mac %78" (ControlsTab.swift:216) / "Bu Mac" (MenuBarPopovers.swift:289) / "Pil" (kart). | Tek ifade: "Bu Mac". |
| **Sessize alma** | `help` "Sessize al" / "Sesi aç" (doğru), ama panelde "Sessize alınan uygulamalar" (bildirim anlamı) ve "Sessiz" (ses durumu). Aynı kelime iki özellikte. | Bildirim için "**Bildirimi kapatılan uygulamalar**". |

### 2.2 Yazım ve ifade hataları / iyileştirmeler
- `NotchRootView.swift:509` "Sistem Ayarları › Gizlilik › Otomasyon › Cove" fakat panelde (FeatureTabs.swift:40) "Gizlilik ve Güvenlik" doğru adı. İkisi tutarsız; doğrusu **"Gizlilik ve Güvenlik"**. Aynı hata CleanerView.swift:468 (yazı doğru; link doğru) ama `NotchRootView:509` eksik.
- `FeatureTabs.swift:48` "…\"Apple Events'ten JavaScript'e izin ver\" seçeneğini aç." doğru. Aynı metin notch'ta (NotchRootView.swift:215, NotchTabs.swift:149) "Kontrol için Chrome: Görünüm › Geliştirici › Apple Events'ten JavaScript'e izin ver" olarak 9,5 pt yazıyla veriliyor: okunaksız boyut (bkz. §4) ve "Kontrol için" ifadesi anlaşılmıyor ("Kontroller için Chrome'da…" daha açık).
- `FeatureTabs.swift:77` "Uygulama adları, virgülle" → "Uygulama adlarını virgülle ayır".
- `NotchTab.swift:61` altyazı "Her yerden kısa not; Enter kaydeder, Esc vazgeçer. İzin gerekmez." Doğru ama "⌥N ile Beyin'e not" kullanıcı için **Beyin** kavramı yabancı olabilir (bu Yasir'in kişisel vault'u; uygulama paylaşılacaksa özel bir ad gömülmüş). Şimdilik kişisel araç olduğu için sorun değil; not düş.
- `FeatureTabs.swift:155` `CPRow("Bağlı cihaz yok", value: "")` boş değerli satır; bu bir boş durum, satır olarak değil `ContentUnavailable` tarzı soluk metin olmalı (Sistem sekmesindeki "Henüz veri yok" `.padding(.vertical, 8)` ile farklı biçimleniyor, satır 224).
- `CleanerView.swift:312` `case .partial: return "taşındı"` tek başına anlamsız ("12 öğe taşındı" gibi bir sayı olmadan altyazı); `case .success: "Çöp'e taşındı"` büyük harf, bir üstteki küçük harf "temizlenebilir/taranıyor…" ile tutarsız büyük-küçük harf. Altyazılar tek tipte küçük harf olsun.
- `CleanerView.swift:39-40` "\(items.count) öğe (…) Çöp'e taşınacak." "öğe(…)" parantezi ile "Bunların 3 tanesi \"kontrol et\" işaretli." düzgün. İyi.
- `Settings.swift:128` varsayılan şehir "İstanbul" sabit; Yasir için uygun ama başka kullanıcı için "Şehir" boş başlasa mantıklı olurdu (kişisel araçta sorun değil).
- `FeatureTabs.swift:99` Picker `[(false, "°C"), (true, "°F")]` ve `ThemeTab` "Birim" etiketi iyi.
- `PanelPreview.swift:60` "Ayar değiştikçe anında güncellenir; değerler canlı veriden gelir." İlk yarı gereksiz; sadece "Değerler canlı veriden gelir." yeter.
- Kısaltma "sa/dk/sn": "sn" Türkçe'de doğru ama "sa" yerine "sa." / "saat" daha okunur; kısa kalmak zorundaysa tutarlı olsun (yukarıda).
- "Zorunlu değil." (CleanerView.swift:468) çıplak cümle; "İzin vermesen de çalışır." daha doğal.
- ThemeTab "Kapaktan" teması adı ile `notchTint: "cover"` seçeneği "Kapaktan"; ikisi aynı kelime ama biri tema biri renk kaynağı. "Hazır tema: Kapaktan" seçip sonra "Açık notch rengi: Siyah" yapınca tema adı "Kapaktan · düzenlendi" olarak kalıyor (ControlPanelView.swift:355) ama içerik artık kapaktan değil. İsim "Kapak rengi" gibi sade bir isimle karışmasın; ya da `düzenlendi` etiketi görünür kalsın (zaten kalıyor, iyi).
- "Canlı" tema adı (vivid) ile "Canlı simgeler" (menü çubuğu) ve "Canlı önizleme" aynı sözcük üç farklı anlamda. Tema adı **"Parlak"** ya da "Zengin" olsa karışmaz.
- Arama sonucu "5 sonuç" / "Sonuç yok" iyi; ancak arama başlıkta "Ayarlarda ara" ve pencere adı "Kontrol paneli" (§2.1).

### 2.3 Arama dizini kayıpları (`Panel/PanelTabs.swift:79-118`)
Panelde olup aramada olmayanlar (arayınca "Sonuç yok"):
- **"Pano ve hızlı not"** grubu (hepsi: "Pano geçmişini tut", "⌥N ile Beyin'e not") ve **"Kapalı notch" (Bağlama göre/Klasik)** seçici.
- "Cihaz bağlanınca göster" var; "Odak kestirmesi" var; "**Uygulama kuralı**" için "Uygulama kuralı ekle" girişi var ama gerçek satır başlığı yok.
- "**Başlık bandı**" altyazıları aranamaz (normal).
- Sürüm çalışmasında dizin elle yazılmış: ayar eklenince/çıkınca unutuluyor; bu zaten oldu. `Sekmelerdeki bölüm başlıklarıyla birebir aynı olmalı` yorumu (satır 78) kırılgan: "Alt bilgi satırı" dizinde, satırın gerçek metni "Alt bilgi satırını göster" (NotchTab.swift:100) eşleşiyor (içerir), ama "Kanatlarda kapak ve ses dalgası" gibi başlıklar birebir aynı olmak zorunda. **Öneri:** dizini satırlardan üret (CPToggleRow/CPPickerRow kendini kaydetsin), elle liste tutma.

---

## 3. Sekmeler, boş durumlar, hata mesajları

### 3.1 Panel sekmeleri ve üst çubuk
- `ControlPanelView.swift:81-97`: 8 sekme + 168 pt arama aynı satırda; `minWidth: 860`'ta Türkçe sekme adları (`Gelişmiş`, `Bildirim`, `Cihazlar`) `.fixedSize()` olduğu için 8 x ~60 pt + arama + 78 pt boşluk sığar mı sınırda. Dinamik yazı boyutunda kırılma riski.
- Sekme düğmeleri yalnız `.help(tab.title)` taşıyor; VoiceOver için `accessibilityLabel` + `.accessibilityAddTraits(.isSelected)` yok.
- **Tek yönlü sekme sırası:** ⌘1-⌘8 / ⌃Tab yok; sekme geçişi yalnız fareyle.
- Arama: Enter ilk sonuca atlıyor ✓. Esc ile alan/sonuç kapanmıyor (`onExitCommand` yok); ok tuşlarıyla sonuçlar arasında gezinme yok. Sonuç listesi yalnız fareyle seçiliyor.
- Başlık bandı altyazıları iyi fikir. `notch` sekmesi bandı "üzerine gelince açılır · kanatlarda 1 öğe" (ControlPanelView.swift:358-360): **bağlama göre modda "kanatlarda N öğe" yanlış** (kanat listeleri kullanılmıyor). Moda göre "Bağlama göre kapalı notch" yaz.
- Bildirim sekmesi bandı "3 yeni" (satır 365): `unreadCount` mı yoksa panel sayacı (`notifCounter`) mı? Şu an `notifications.unreadCount`; `CPNotificationCounter` yalnız reset ediliyor ve başka yerde kullanılmıyor görünüyor (ölü kod). Doğrula; ölüyse sil.
- Başlık bandı Temizlik: "… güvenle temizlenebilir"; sekme "Temizlik" ile aynı satırda, tekrarsız ✓.

### 3.2 Önizleme
- Önizleme dört mod: Kapalı / Açık / Müzik / Bildirim. Eksik: **Cihaz bağlandı**, **Ses/Parlaklık HUD'u**, **Hızlı not** gözat'ları (ayarı bu önizlemelerle değişen `deviceBanner`, `hudVolume`, `hudBrightness`, `notifySeconds`). Cihazlar sekmesinde önizleme yok; kullanıcı 3 HUD ayarı için ne göreceğini bilmiyor.
- `PanelPreview.swift:399` önizleme sekme çubuğu sabit `["Ana","Müzik","Sistem","Bildirimler"]` fakat gerçek çubuk 7 sekme + Ayarlar + Not düğmesi. Önizleme gerçeği yansıtmıyor (özellikle `showControlTab` ve Pano).
- Önizleme sağ sütunda 45% genişlikte sabit; sekme değişince (örn. Müzik) önizleme modu kendiliğinden "Müzik"e geçmiyor. Sekmeye göre otomatik mod (Müzik sekmesi → Müzik önizlemesi, Bildirim sekmesi → Bildirim) tatlı bir iyileştirme.

### 3.3 Boş durumlar
| Yer | Şimdi | Sorun / öneri |
|---|---|---|
| Bildirimler (notch) | ikon + "Bildirim yok" (NotificationsTab.swift:28-29) | İzin yoksa (`needsAccessibilityPermission`) aynı boş durum gösteriliyor; kullanıcı neden boş olduğunu bilemez. İzin yoksa "Bildirimleri okumak için Erişilebilirlik izni gerekli · Ayarlar › Bildirim" yaz (Pano sekmesindeki "Pano geçmişi kapalı + yol" kalıbı iyi örnek, bunu uygula). |
| Pano | iyi: kapalı/boş ayrımı + yol (ClipboardTab.swift:31-33) | Yol "Ayarlar › Notch › Pano geçmişini tut" ✓ ama "Notch" sekmesinde gömülü; §1.5 ile Pano ayrı yere çıkarsa güncelle. |
| Müzik | "Çalan bir şey yok / Spotify, Müzik ya da YouTube'u başlat" ✓ | `showMusic` kapalıyken aynı mesaj çıkıyor (gerçek neden: Müzik gösterimi kapalı). |
| Temizlik (notch) | "Henüz tarama yok" (NotchTabs.swift:287) | Taramayı başlatan düğme yok; "Şimdi tara" ekle. |
| Sistem süreçleri | "Ölçülüyor…" ✓ (notch), "Henüz veri yok" (panel) | Aynı durum iki ifade; "Ölçülüyor…" tek. |
| Bağlı cihazlar (panel) | `CPRow("Bağlı cihaz yok", value: "")` | Boş satır; yardımcı metin: "Bluetooth cihazı bağlayınca burada görünür." |
| Hava durumu | `weather.current == nil` iken Ana sekme "Hava" kartı, kapalı notch öğesi sessizce kayboluyor (`isVisible` false) | Panel Hava bölümünde hata/yükleniyor durumu yok (şehir bulunamazsa ne olur?). `WeatherService` hata durumunu UI'a taşımıyor. "Şehir bulunamadı" mesajı ekle. |
| Takvim | "İzin gerekli" rozeti var ama **izin isteme/ayar açma düğmesi yok** (FeatureTabs.swift:87) | Müzik/Erişilebilirlik/Tam disk bölümlerinde var, takvimde yok. Düğme ekle. |
| Tema listesi (Kendi temam) | Tema yokken liste yok | "Henüz kayıtlı temanın yok" altyazısı. |

### 3.4 Hata mesajları ve geri bildirim
- Tema içe/dışa aktarma: sonuç metni `CPRow(subtitle:)` altında küçük gri yazı (ThemeTab.swift:94) → başarı ve hata (**"Dosya okunamadı"**, "Yazılamadı: …") aynı renk. Hata kırmızı/uyarı rengi olsun; ve mesaj hiç silinmiyor (sekme açıkken sonsuza dek kalıyor).
- `saveTheme`: aynı ad sessizce üzerine yazıyor (ThemeTab.swift:219); uyarı yok.
- `deleteCustomTheme` onaysız (ThemeTab.swift:86); "Tüm ayarları sıfırla" için onay var ama tek temayı silmek için yok. Çöp ikonu yan yana "Uygula" düğmesine çok yakın.
- "Varsayılana dön" (CPGroup.onReset) onaysız ve **hangi ayarları sıfırladığını söylemiyor**. Örn. Kapalıyken grubunun sıfırlaması `collapsedMode`, kanatlar, gösterge, mini grafikler, ışık vb. (NotchTab.swift:42-48) toplu geri alıyor. Geri al (⌘Z) yok. En azından 4 sn'lik "Sıfırlandı · Geri al" göstergesi.
- `resetAll`: "Cove'u yeniden başlat" diyor ama yeniden başlatma düğmesi yok (AdvancedTab, FeatureTabs.swift:371). "Şimdi yeniden başlat" ekle.
- Girişte başlat hatası: "Ayarlanamadı: …" ✓ ama `launchAtLogin` anahtarı hata sonrası gerçek duruma geri dönmüyor (Toggle ON kalıyor, kayıt başarısız). Hata durumunda `launchAtLogin.value = SMAppService.mainApp.status == .enabled`.
- `focusShortcutName` boş bırakılırsa (FeatureTabs.swift:149) bilgi kutusu "Cove Odak" gösteriyor ama gerçek ayar boş; Denetim sekmesinde Odak karosunun "Kestirme gerekli" (MenuBarControlCenter.swift:182) dediği durumla çelişiyor. Boşken ayar kendiliğinden varsayılan atansın ya da `placeholder: "Cove Odak"` kullan.
- Odak karosunun subtitle'ı notch'ta **"Kestirmeyi çalıştır"** (ControlsTab.swift:53), menü çubuğunda "Aç/kapat" / "Kestirme gerekli" (MenuBarControlCenter.swift:182): üç farklı ifade ve **durum gösterilmiyor** (`on: false` sabit): kullanıcı Odak'ın açık olup olmadığını göremiyor. Karo her zaman kapalı görünür; yanıltıcı. Odak durumu okunamıyorsa karo "anahtar" yerine "eylem" biçimine (ikonla ▶) dönüşmeli.
- Chrome ayarı: panelde durum çipi var; ama "YouTube (Chrome)" kaynağı kapalıyken de "Ayar gerekli" uyarısı görünüyor (`needsChromeJavaScriptSetting` `sourceYouTube` ile birleşik mi?). Kontrol et.
- Hızlı not: hata durumunda metin tek satır, `lineLimit(1)` ile kesilebilir (PeekViews.swift:284). "Not yazılamadı: …" kesilirse sebep görünmez.
- Cleaner: hata mesajları ("Son temizlikte N öğe atlandı: …") `failures.prefix(2).joined(separator: " ")` (CleanerView.swift:463): iki mesaj boşlukla birleşiyor, ayrıştırılamıyor. Satır sonu ya da ";" kullan.

---

## 4. Erişilebilirlik ve klavye

### 4.1 VoiceOver
- `Sources/Cove` içinde **sıfır `accessibilityLabel` / `accessibilityValue` / `accessibilityHidden`** (yalnız menü çubuğu simgesinde `accessibilityDescription: "Cove"`, MenuBarController.swift:113). Tüm ikon-only düğmeler (notch sekme çubuğu `IslandItem`, kanat düzenleyici ↑↓⊖, medya düğmeleri ⏮⏯⏭, bildirim ✕, pano ✕, renk daireleri, menü çubuğu simge seçici) VoiceOver'da etiketsiz.
  - `.help("…")` SwiftUI'de macOS'ta **tooltip** üretir; VoiceOver bunu çoğu zaman okumaz (ve fare olmadan görünmez). `IslandItem` (NotchTabs.swift:121), `CPTabButton` (ControlPanelView.swift:266), renk düğmeleri (ThemeTab.swift:131), `CPChipPicker` (PanelSupport.swift:548) yalnız `.help` taşıyor.
  - **Öneri:** her ikon düğmeye `.accessibilityLabel(...)`; seçili öğelere `.accessibilityAddTraits(.isSelected)`; menü çubuğu simge seçicideki 5 simge için **hiç ad yok** (ThemeTab.swift:161-171, `.help` bile yok) → "Altıgen ızgara, Işıltı, Dalga biçimi, Kare ızgara, Kapsül" gibi ad ver.
  - Vurgu rengi daireleri yalnız renkle ayrılıyor; `.help(a.label)` var ama seçili durum yalnız beyaz halka (renk körlüğü + VO için `accessibilityValue("seçili")`).
  - Yüzdeler, halkalar, `Bar`, `CapsuleSlider`, `CPMeter`: `accessibilityValue` yok; VoiceOver "CPU 42%" okuyamaz. Kart/halka bileşenlerine `.accessibilityElement(children: .ignore)` + `label/value` birleştir.
  - Kapalı notch'taki öğeler (saat, `ctxRAM` vb.) salt dekoratif; notch pencere paneli VoiceOver'a ekranda yüzen odaksız yüzey olarak görünüyor. En azından açık/kapalı durumunu bildiren tek bir `accessibilityLabel` ("Cove notch, RAM %91 uyarı").
- Durum yalnız renkle verilen yerler: yeşil/turuncu/kırmızı durum renkleri (`Palette.level`), kamera yeşil / mikrofon turuncu nokta (CollapsedNotch.swift:412-418; tooltip var ama VO/klavye yok), Temizlik "güvenli/kontrol et" etiketleri (metin var ✓).
- Kontrast: 9,5 pt (NotchRootView.swift:215, NotchTabs.swift:149), 10 pt, 10,5 pt gri (`Color.white.opacity(0.4)` pano ipucu ClipboardTab.swift:76) ve `Palette.dim` küçük yazılar koyu zeminde WCAG AA (4,5:1) sınırında ya da altında olabilir; özellikle `opacity(0.4)` ve `0.5` değerleri. Açık notch ölçeği `notchScale` (1,0-1,4) buna kısmen çare ama 1,0'da sorunlu.

### 4.2 Hareketi Azalt (Reduce Motion)
- `NSWorkspace.accessibilityDisplayShouldReduceMotion` / `\.accessibilityReduceMotion` yalnız **CleanerCleaningAnimation.swift**'te okunuyor (iyi). Notch tarafında **hiç yok**: yay animasyonları (`NotchMotion.expand/collapse/tab`, `.spring(response: 0.35, dampingFraction: 0.7)` peek, `matchedGeometryEffect` sekme seçimi, `TabFocus` bulanıklaşma geçişi `FocusPull(blur: 8…)`, nefes alan ışık `glowBreathing`, `LayerAnimations.swift`, `Sparklines`, müzik başlığı kayan yazı/marquee, kapak "nudge" sıçraması, `CleaningDrain`…) sistem ayarına bakmıyor.
- **Öneri:** tek bir yardımcı (`Motion.reduced`) oluştur; açıksa: sekme geçişi `.opacity`, genişleme/daralma kısa `easeInOut(0.12)`, bulanıklık/ölçek/zıplama yok, marquee durur (başlık kırpılır), `glowBreathing` ve ambient renk akışı durur. Ayrıca `animationSpeed` ayarıyla ("Yavaş/Normal/Hızlı") karıştırılmasın: ayara "Hareketi azalt (sistem)" satırı ekleyip sistem değerini miras al.
- Haptic: `haptics` ayarı var (NotchController.swift:724) ✓ ama yalnız açılışta; kapanışta yok (tutarlı).

### 4.3 Klavye
- Notch tamamen **fare odaklı**: Esc ile açık notch kapanmıyor (yalnız hızlı notta, NotchController.swift:790), Tab/ok ile sekme geçişi yok, açık notch panelinin `acceptsFirstResponder` durumu yok. Panel arka planda gezinti için klavye odağı alamıyor. En azından: ⌥N hızlı not var; **⌥ kısayolu ile notch aç/kapat** (şu an `cove://ac` ve menü çubuğu dışında yok) eklenebilir. `GlobalHotKey.swift` zaten var.
- Hızlı not: Enter kaydet / Esc vazgeç ✓, kısayol ⌥N sabit, **özelleştirilemiyor**, çakışma durumunda (başka uygulama ⌥N kullanıyorsa) hata yok. `quickNoteHotkey` yalnız açık/kapalı. (Bazı kullanıcı yerleşimlerinde ⌥N ˜ tuşu ("dead key") ürettiği için yazı yazarken sorun çıkarır; Türkçe Q klavyede ⌥N = "˜", Premiere'de de ⌥N kullanımı var.) **Önemli risk: Türkçe klavyede ⌥N özel karakter üretir** (tilde); global kısayol bunu yutar. Alternatif öner (örn. ⌃⌥N / ⌘⇧N) ve ayardan değiştirilebilir yap.
- Ayarlar penceresi: ⌘, yalnız menü çubuğu menüsü açıkken (MenuBarController.swift:262); uygulama `.accessory` olduğu için ana menüsü yok. ⌘W ile pencere kapatma, ⌘F ile aramaya odak, ⌘1-8 ile sekme yok. Pencere `NSWindow` olduğu için ⌘W standart; ⌘F eklenmeli. Sekme düğmeleri `Button` olduğu için Tab ile odaklanabiliyor ama odak halkası `.buttonStyle(.plain)` altında görünmüyor (odak görünürlüğü yok).
- Notch'ta tüm `Button` bileşenleri `NotchButtonStyle`; klavye odak göstergesi tanımlı değil.
- Temizlik penceresi: ⌘A/Boşluk/Delete yok; `Temizle` düğmesi `.disabled` iken neden pasif olduğu açıklanmıyor ("Önce öğe seç"). `.help` var (CleanerView.swift:260) ama pasifken de aynı metin.
- Bildirim peek'i: tıklayınca bildirimi açıyor (`state.notifications.open(n)` PeekViews.swift:123) ama klavye ya da Esc ile kapatma yok; süre dolana dek duruyor. Fareyle üstüne gelince süre durdurma var ✓ (NotchController.swift:617).

---

## 5. Notch akışı: kapalı → hover → açık → sekmeler → peek'ler

Akış kodda şöyle (NotchController.swift): kapalı → imleç tetik alanında (`inside`) → hover büyümesi (`hovering`, ×1,06) → `openDelay` sonra açılır (hover modu) ya da tıklamayla (click modu) → açıkken `closeDelay` kadar dışarıda kalınca kapanır → peek'ler (cihaz 3 sn, HUD 1,5 sn, bildirim `notifySeconds`, not) yalnız notch kapalıyken.

### Tutarlı olan
- Her açılışta Ana sekme (NotchController.swift:727-731): öngörülebilir ✓ (Yasir kararı).
- Açık notch peek'e üstün; hızlı not açıkken hover açılışı bastırılıyor (`noteActive`) ✓.
- Menü çubuğundan açılınca 6 sn sabitleme + imleç girince serbest bırakma ✓ iyi kenar durumu çözümü.
- Kamera/mikrofon noktası her modda en üstte ✓ (gizlilik).

### Tutarsız / kopuk olan
1. **Kapalı mod ↔ ayar uyumsuzluğu** (§1.1): akışın en görünür kısmı (kapalı notch) en fazla ayara sahip ve çoğu etkisiz.
2. **Öncelik zinciri belgelenmemiş:** export > müzik canlı etkinliği > uyarı (RAM/disk) > saat; sağ kanat: yeni pano > bildirim > hava > pil. Panelde "Bağlama göre: export, müzik, uyarılar, yeni pano/bildirim ya da saat ve hava" tek cümlelik (NotchTab.swift:38). Yasir "neden bu öğe görünüyor?" diye sorduğunda cevabı yok. Bir "Bağlama göre nasıl çalışır?" açıklama kutusu (öncelik sırasıyla) ya da önizlemede senaryo seçici ("Export sürüyor / Müzik çalıyor / RAM dolu / Boşta") ekle. Zaten Önizleme Kapalı modu canlı veriyle çalıştığı için senaryoları zorlayamıyor.
3. **Müzik canlı etkinliği ↔ bağlam modu:** `musicLiveActivity` kapalıyken müzik çalıyorsa bağlam modu müziği hiç göstermiyor (`musicLive` false → `context` dalı). Panel açıklaması "müzik" diyor ama ayar kapalıyken yok. Altyazı ekle. Ayrıca `musicTitleInNotch` yalnız `musicLive` içinde; `musicLiveActivity` kapalıyken `musicTitleInNotch` etkisiz (bağımlı satır `.disabled` olmalı).
4. **Hover vs. tıklama modu:** `openMode == "click"` iken kapalı notch hover'da büyüyor (`wantHover`), ama tıklayınca açılıyor; peek'lerde de tıklayınca açılıyor (PeekViews.swift:123). Hover modunda peek'e tıklama sessizce yok sayılıyor (bildirim peek'i hariç) ve hiçbir geri bildirim yok. Tutarlı davranış: peek'e tıklama her iki modda notch'u açsın.
5. **Peek süreleri ayarlanamıyor ya da tutarsız:** bildirim süresi ayarlı (2-10 sn), cihaz 3 sn ve HUD 1,5 sn sabit (kullanıcı "3 saniye" yazıyla bilgilendirilmiş, FeatureTabs.swift:134). Ya hepsi sabit ya da tek "Göz atma süresi" ayarı.
6. **Uygulama kuralı "Minimal"** hover açılışını tamamen kapatıyor (NotchController.swift:716) ama tıklamayla açma modunda ne olacağı belirsiz; ayrıca "Gizli" ve "Minimal" farkı arayüzde tanımlı değil (yalnız ad). Seçici altına her modun tek satır açıklamasını koy: Export = "İlerleme sağ kanatta öne çıkar", Minimal = "Kanatlar boş, hover açmaz", Gizli = "Notch hiç görünmez".
7. **Açık notch'ta sekme çubuğu 9 öğe:** Ana, Müzik, Sistem, Bildirimler, Pano | Denetim, Temizlik, Ayarlar, Not. Ayırıcıdan sonraki öğeler mantıksal olarak iki grup (sekme vs. eylem) ama aynı görsel kalıpta: "Ayarlar" ve "Beyin'e not" seçilemeyen eylem düğmeleri sekme gibi duruyor. Eylemleri sağa ayrı kapsülle ya da farklı ikon stiliyle ayır; `Temizlik` ise başka bir pencere açan "Temizliği aç" düğmesi içeriyor (sekme içinde yine yeni pencere açıyor): iki katman. Kavramsal olarak "Temizlik" sekmesi gereksiz; özet + bir düğme için 7 sekmeden biri harcanıyor (bkz. §6).
8. **Rozetler:** `badge(.notifications)` + `.clipboard` var; ama sekme seçilince sıfırlanma davranışı panelde (`notifCounter.reset`) ve notch'ta (`unreadCount` sekme açılınca okundu) farklı yerlerde yönetiliyor. Tek kaynak.
9. **Ana sekme alt satırı** (`HomeChips`, `showFooter`): içerik ve ayar adı "Alt bilgi satırı" (zaman/hava/bildirim/etkinlik) ile Sistem'in "alt bilgi" kullanımları (ölü `showCleanerInFooter`) karışık. Terim "Alt bilgi" → "Alt satır".
10. **Ana sekme `homeCards` limiti 4** (CPChipPicker `limit: 4`), kart sayısı <4 olunca `validHomeCards` pil/hava ile tamamlıyor (Settings.swift:254-259): kullanıcı 2 kart seçip kaydedince sonradan 4'e tamamlanıyor; yalnız migrasyonda çalışıyor, UI'da ise `homeCards` ve `StatGrid.fallback` ayrı. Seçimi boşaltınca ne olacağı belirsiz (`fallback`).
11. **Sekme çubuğu `matchedGeometryEffect`** seçili kapsül ve sekme içeriği `tabFocus` geçişi: iki farklı animasyon dili (kayma vs. bulanık odak). Kasıtlı olabilir; Hareketi Azalt için ikisi de kapatılmalı.
12. **Hızlı not peek'i** kapalı notch'u aşağı uzatıyor; fakat Esc `addLocalMonitor` yerel; uygulama aktif değilse (menü çubuğu uygulaması) çalışır mı? `noteKeyMonitor` yalnız Cove aktif iken tuşları görür; kodda `makeKey` ile çözülmüş görünüyor (kontrol edilmeli).

---

## 6. Kaldırılabilir / sadeleştirilebilir liste

**Doğrudan sil (etkisiz ya da ölü):**
1. `sections` + `CPOrderEditor` ("Bölüm sırası") (NotchTab.swift:97, 177-203; Settings.swift:74,235,342)
2. `showSwapDisk` ("Swap ve diski göster") (FeatureTabs.swift:195)
3. `showCleanerInFooter` ("Temizlenebilir alanı alt bilgide göster") (FeatureTabs.swift:293)
4. `menuBarStyle` (Settings.swift:84-86)
5. `Settings/SettingsView.swift` (eski pencere, çağrılmıyor)
6. `CPNotificationCounter` ve `notifCounter` (kullanılıp kullanılmadığı doğrulanmalı; yalnız reset)
7. `topProcessCount` ya da notch'a bağla
8. `haptics = true` ataması "Canlı" temasında (etkisiz)

**Karar verilip kaldırılabilecek (özellikle Yasir'in tercihleriyle çelişenler):**
9. `glowLine` + `glowBreathing` (reddedilen alt kenar ışığı; 2 ayar, migrasyon v6/v7, `LayerGlowLine`, temada anahtarlar). Kaldırınca `lookSnapshot` anahtarları da temizlenir.
10. **Klasik kapalı mod** (`collapsedMode == "classic"`) ve ona bağlı 8 ayar: `leftWing`, `rightWing`, `wingCycle`, `cycleItems`, `cycleSeconds`, `showSparklines` (yalnız klasikte), `indicatorStyle` (yalnız klasik + bağlam dışı), `showCPU`, `showRAM`. Yasir varsayılan olarak "bağlama göre"i seçti; klasik mod kullanılmıyorsa ~10 ayar, `CPWingEditor`, `CPChipPicker` döngü, `updateCycleTimer` ve ilgili dal sadeleşir. (Kaldırmadan önce Yasir'e sor.)
11. `showMusic` ile `showArtwork` + `showProgress` + `sourceX` ayrı gösterim anahtarları: "Çalan müziği göster" kapatılırsa diğerleri anlamsız; alt ayarlar `.disabled` olsun.
12. `deviceBanner` + `hudVolume` + `hudBrightness`: üç ayrı peek anahtarı yerine "Notch'ta göster" altında tek bölüm (yine ayrı satır olabilir ama "Göz atma" başlığı altında topla).

**Birleştir / yeniden adlandır:**
13. `panelSize` + `notchScale` → tek "Açık notch boyutu" (3 sabit boy: Kompakt / Normal / Geniş + ince ayar kaydırıcı gelişmiş altında).
14. `exportMode` + uygulama kuralı "Export" (§1.4).
15. `Bildirim` sekmesi → "Bildirim ve takvim"; hava durumu Sistem'e ya da Notch'a taşınsın.
16. "Pano ve hızlı not" Notch sekmesinden çıkıp Gelişmiş/Araçlar'a.
17. Temizlik sekmesi (panel) yalnız 2 grup ve 6 satır; "Sistem" ile birleşebilir ya da Gelişmiş'e girebilir. Notch "Temizlik" sekmesi de bir düğme + 6 kategori özeti; Ana sekmedeki bir kart (zaten `showFooter`/chips içinde) olarak sadeleştirilebilir, böylece notch 6 sekmeye iner.
18. "Hazır temalar" 5 adet: "Editör" yalnız yeşil vurgu + export ayarları, "Canlı" yalnız ölçek 1,25 + mor: ikisi neredeyse varsayılanın küçük farkı; tema olarak 3 adet yeter (Kapaktan, Minimal, Gece) ya da "Editör"ü "Premiere" gibi iş akışı temasına çevirip farkını belirgin yap.

**Eksik (eklenebilecek, küçük):**
- Peek önizlemeleri (cihaz/HUD/not) panel önizlemesinde.
- Takvim izin düğmesi.
- Ayarlar penceresinde ⌘F / ⌘1-8, Esc ile aramayı kapat.
- Esc ile açık notch'u kapatma ve global notch kısayolu.
- Tek tek "Varsayılana dön" sonrası geri al.
- `accessibilityLabel`'lar ve Hareketi Azalt desteği (en büyük açık, bkz. §4).
- Türkçe klavyede ⌥N çakışması (bkz. §4.3).

---

## 7. Öncelik sırası (öneri)

1. §1.1 Bağlama göre modda etkisiz ayarları gizle (en görünür tutarsızlık).
2. §1.2 Ölü ayarları sil (`sections`, `showSwapDisk`, `showCleanerInFooter`, `menuBarStyle`, `SettingsView`).
3. §4.2 Hareketi Azalt + §4.1 temel VoiceOver etiketleri (ikon düğmeler).
4. §2.1 Terim birliği (notch/çentik, Ayarlar/Kontrol paneli, Temizle→Geçmişi sil, zaman birimleri, Gizlilik ve Güvenlik).
5. §4.3 ⌥N ve Esc/klavye.
6. §3 boş durumlar ve hata mesajları (özellikle bildirim izni boş durumu, takvim izni düğmesi, tema hata rengi, yeniden başlat düğmesi).
7. §1.5 sekme yeniden gruplama ve §6 sadeleştirme (Yasir onayıyla).

Doğrulanmamış (çalıştırılmadı, koddan varsayım): Türkçe klavyede ⌥N davranışı, `notifCounter`'ın gerçekten ölü olması, `needsChromeJavaScriptSetting`'in `sourceYouTube` ile ilişkisi, 8 sekmenin 860 pt'de sığması, kontrast oranlarının gerçek değerleri.
