# Cove: güvenlik ve gizlilik denetimi

Kapsam: `Sources/**`, `Resources/Info.plist`, `scripts/*`, `git ls-files` ile izlenen dosyalar ve git geçmişi. Yöntem: salt okuma, statik inceleme. Kod değiştirilmedi, derleme ve uygulama başlatma yapılmadı. Bir kez `~/Library/Logs/Cove` altındaki mevcut günlük dosyalarına bakıldı (yalnız biçim ve sızıntı kanıtı için).

Önem ölçeği: Yüksek / Orta / Düşük / Bilgi. Kritik veya Yüksek bulgu yok. En önemli konular: B-01, B-02, B-03, B-04.

## Özet

| Kod | Bulgu | Önem |
|---|---|---|
| B-01 | Kapatılan özellikler veri toplamayı durdurmuyor (müzik kaynakları, hava, takvim, bildirim) | Orta |
| B-02 | Chrome'da JS, URL'de "youtube.com/watch" geçen herhangi bir sekmede çalışıyor; sayfa kontrollü kapak URL'i indiriliyor | Orta |
| B-03 | Bildirim içeriği: süresiz bellekte, kilitte temizlenmiyor, ekran paylaşımına açık | Orta |
| B-04 | Günlükler: hata satırları `debugLog` kapalıyken de yazılıyor; `debugLog` açıkken içerik sızıyor; döndürme yok | Orta |
| B-05 | Pano geçmişi: hariç tutma eksik, kilitte temizlenmiyor, boyut sınırı yok | Orta |
| B-06 | İmza zinciri: sertifika anahtarı `codesign`'a açık, hardened runtime yok, parola komut satırında | Orta |
| B-07 | `CleanerGuard` kara liste mantığında; büyük/küçük harf duyarlı | Orta-Düşük |
| B-08 | Çöp'e taşıma: kontrol ile `trashItem` arasında yarış (TOCTOU), sonuç URL'si saklanmıyor | Düşük |
| B-09 | Premiere plist yolu güvenilir kabul ediliyor | Düşük |
| B-10 | AppleScript kaçışı bugün güvenli ama kırılgan | Düşük |
| B-11 | Yetki yoğunlaşması: Erişilebilirlik + Otomasyon (System Events, Chrome, Spotify, Müzik) | Düşük-Orta |
| B-12 | Özel API (DisplayServices) | Düşük |
| B-13 | Takvim tam erişimi her açılışta isteniyor | Düşük |
| B-14 | Chrome sorgusu tüm sekmelerin URL ve başlığını okuyor | Düşük |
| B-15 | `cove://` URL şeması | Bilgi |
| B-16 | Hızlı not: sembolik bağ ve kasa yazımı | Düşük |
| B-17 | `shortcuts run` adı ayardan geliyor | Düşük |
| B-18 | Depo: sır yok; `.gitignore` zayıf, kişisel ad var | Bilgi |
| B-19 | Artıklar kategorisi gerçek veri içerebilir | Düşük |

## Olumlu bulgular (doğrulandı)

- **Kalıcı silme yolu yok.** `Sources` içinde `removeItem`, `unlink`, `rm`, `removeFile`, `moveItem`, `recycle` araması sonuçsuz. Tek silme benzeri çağrı `FileManager.trashItem` (`CleanerSafety.swift:141`). Boş Çöp, `NSAppleScript` veya `osascript` ile "Çöp'ü boşalt" yok. `rm -rf` yalnız betiklerde ve sabit yollarda (`build-app.sh:7,24,26`, `imza-kur.sh:26`, `simge-uret.sh:14`).
- **Çöp'e taşıma korumaları çalışıyor.** `trashRefusal` (`CleanerSafety.swift:108-126`) şunları yapıyor: `.info` reddi, ev klasörü dışı reddi, korunan yol ve paket uzantısı reddi, kök klasör reddi, ara dizinlerde sembolik bağ reddi. Seçim yalnız tarama sonucundaki öğelerden geliyor (`CleanerView.swift:158-160`) ve onay penceresi var (`CleanerView.swift:32`). "Kontrol et" ve "Bilgi" öğeleri önceden seçilmiyor (`CleanerEngine.swift:128-129`).
- **Sembolik bağlar tarama sırasında izlenmiyor.** `allocatedSize` (`CleanerScanner.swift:56`), `children` (`:84`), `scannable` (`:100`) ve `scanLarge` (`:515`) bağları atlıyor. `FileManager.enumerator` varsayılan olarak bağları izlemiyor.
- **Ağ.** Giden çağrılar yalnız `api.open-meteo.com` ve `geocoding-api.open-meteo.com` (`WeatherService.swift:44,56`, https) ile kapak resmi indirme (`NowPlaying.swift:444`). Telemetri, analitik veya başka sunucu yok. `Info.plist` içinde ATS istisnası yok, yani düz HTTP varsayılan olarak engelli. Open-Meteo'ya giden veri: şehir adı (geocoding) ve enlem/boylam (hava). IP adresi doğal olarak görünür. Konum izni kullanılmıyor, şehir ayardan geliyor.
- **Notlar ve pano diske yazılmıyor** (pano yalnız bellekte: `Extras.swift:39`; bildirim geçmişi yalnız bellekte: `NotificationMirror.swift:26`). Tek içerik yazımı hızlı not.
- **`Info.plist` izin metinleri** kullanılan izinlerle uyumlu (Bluetooth, Apple Events, Takvim). Kamera ve mikrofon için izin anahtarı yok. Bu doğru, çünkü `PrivacyImpl.swift` yalnız `IsRunningSomewhere` özelliğini okuyor, yakalama yok. Erişilebilirlik için plist anahtarı yoktur, sistem istemi kullanılıyor.
- **Kamera/mikrofon izleme** yalnız "çalışıyor mu" bilgisini ve ön plandaki uygulama adını yayımlıyor (`PrivacyImpl.swift:35-44`). Veri toplamıyor.
- **Depoda sır yok.** `git ls-files` ve tüm geçmiş (3 commit) tarandı. Yalnız kaynak, `Info.plist`, simge dosyaları ve 4 betik var. `token/secret/password/BEGIN PRIVATE/ghp_/sk-/AKIA` taramasında gerçek sır çıkmadı (eşleşenler `token` değişken adları). `build/` ve `.build/` izlenmiyor.
- **Süreç çağrıları kabuksuz.** `ProcessRunner` ve `BatteryReader` argüman dizisi kullanıyor, kabuk yok. Çalıştırılan yollar sabit: `/usr/bin/osascript`, `/usr/bin/shortcuts`, `/usr/sbin/system_profiler`.

---

## B-01 Kapatılan özellikler veri toplamayı durdurmuyor (Orta)

**Bulgu.** Ayar anahtarları çoğunlukla yalnız arayüzde filtre görevi görüyor, servisler her koşulda çalışıyor.
- Spotify, Müzik ve YouTube anahtarları (`sourceSpotify/sourceMusic/sourceYouTube`) yalnız `NotchRootView.swift:29-31` içinde görüntüyü süzüyor. `NowPlayingService` ayarı hiç görmüyor. Kapalı olsa bile her 1-3 sn Spotify, Müzik ve Chrome'a AppleScript gidiyor ve Chrome sekmelerinde JS çalışıyor (`NowPlaying.swift:97-104,229-252`).
- `showWeather` kapalıyken bile hava servisi başlıyor ve 30 dakikada bir Open-Meteo'ya gidiyor (`AppState.swift:42`, `WeatherService.swift:18-25`).
- `showCalendar` kapalıyken bile açılışta takvim izni isteniyor ve etkinlikler okunuyor (`AppState.swift:41`, `CalendarService.swift:22`).
- `notifyEnabled` kapalıyken bile Erişilebilirlik ağacı okunuyor. Bildirim metni ayrıştırılıyor ve `enabled` kontrolü ancak okuma bittikten sonra yapılıyor (`NotificationMirror.swift:119-128,233-261`, `AppState.swift:46,59`).
- `clipboardEnabled` kapatılınca yeni kayıt duruyor (`ClipboardImpl.swift:40`) ama mevcut geçmiş silinmiyor (`AppState.swift:60`).

**Öneri.** Her servise `isActive` ekle ve `applySettings` içinde `start/stop` yap. Kapalı kaynakta sorgu yapma, kapalı bildirimde AX gözlemcisini sök. Pano kapanınca `clear()` çağır. Özellik kapalıysa izin istemini de tetikleme.

## B-02 Chrome'da JS: URL eşleşmesi gevşek, kapak URL'i sayfadan geliyor (Orta)

**Bulgu.**
- `NowPlaying.swift:301`: `u contains "youtube.com/watch"` tüm URL üzerinde alt dizgi eşleşmesi. `https://baska-site.example/?r=youtube.com/watch` veya yol içinde geçen bir dizge bu sekmeyi seçer. Cove o sayfada `execute ... javascript` çalıştırır (`:307`), ayrıca kontrol düğmeleri `play()/pause()/click()/history.back()` çalıştırır (`:256-259,396-403`).
- JS, sayfanın kendi dünyasında çalışıyor. Sayfa `navigator.mediaSession`, `JSON.stringify` ve `document.title` değerlerini taklit edebilir. Dönen `artwork` değeri doğrulanmadan `URLSession.shared.data(from:)` ile indiriliyor (`NowPlaying.swift:439-446`). Yalnız `scheme.hasPrefix("http")` kontrolü var. Sonuç: kötü niyetli bir sekme Cove'a istediği https adresine istek attırabilir. Bu, "ağ yalnız Open-Meteo" ilkesini bozar (IP sızması, izleme pikseli). Dönen görsel de `NSImage(data:)` ile çözülüyor.
- Chrome'da "Apple Events'ten JavaScript'e izin ver" ayarı Chrome içinde genel bir güvenlik zayıflatmasıdır: Otomasyon izni olan her süreç tüm sekmelerde (oturum açık hesaplar dahil) JS çalıştırabilir. Kullanıcıya bu bedel anlatılmıyor (`Info.plist` metni yalnız şarkı ve karanlık modu söylüyor).

**Öneri.**
1. URL'yi `URL(string:)` ile ayrıştırıp `host` değerini sıkı eşle (`www.youtube.com`, `music.youtube.com`, `youtube.com`) ve şemanın `https` olmasını iste. AppleScript tarafında `starts with "https://www.youtube.com/watch"` gibi baştan eşleşme kullan.
2. Kapak URL'sini yalnız `https` ve izinli konaklar (`i.ytimg.com`, `i.scdn.co`, `*.googleusercontent.com`) için indir. Yanıt boyutunu sınırla.
3. Ayar panelinde Chrome JS ayarının riskini bir cümleyle açıkla. YouTube kaynağı kapalıyken Chrome'a hiç dokunma (B-01).

## B-03 Bildirim içeriği: süre sınırı yok, kilitte temizlenmiyor, paylaşıma açık (Orta)

**Bulgu.**
- `NotifyAX.collect` bildirim merkezi penceresindeki tüm `AXStaticText/AXTextArea` değerlerini okuyor (`NotifyAX.swift:114-118`). Bu, tek kullanımlık kodlar, banka bildirimleri ve özel mesajları da kapsar. Sessize alınan uygulamalar da okunuyor, filtre sonradan uygulanıyor (`NotificationMirror.swift:267-268`).
- `latest` (`:25`) ve `history` (en çok 20, `:27,109-115`) hiç sona ermiyor. Ekran kilitlenince, uyku veya ekran koruyucuda temizlenmiyor. Tüm kaynakta `screenIsLocked/willSleep/screensDidSleep` aranmadı: bulunamadı.
- Notch paneli `sharingType` ayarlamıyor (aranan: `sharingType`, sonuç yok). Ekran paylaşımı veya kaydında bildirim ve pano metni görünür.
- Bellek içi olması iyi: diske yazılmıyor ve günlük "yalnız yapı" (`NotifySupport.swift:49-67`).

**Öneri.** `history` için TTL (örn. 10-15 dk) ve kilit, uyku, ekran koruyucuda `clearHistory()`. Notch penceresinde `sharingType = .none`. İsteğe bağlı "içeriği gizle (yalnız uygulama adı)" modu. Sessize alınan uygulamayı okumadan önce ele (AX'ten uygulama adı çıkarılabiliyorsa). 6 haneli kod örüntüsünü maskeleme seçeneği.

## B-04 Günlük dosyaları (Orta)

**Bulgu.**
1. `CoveLog.write(..., error: true)` `debugLog` kapalıyken de yazıyor (`CoveLog.swift:14`). AppleScript hata iletisi olduğu gibi kaydediliyor (`NowPlaying.swift:24`). Hata metni uygulamanın ürettiği içeriği (parça, pencere/sekme adı) taşıyabilir. Mevcut dosyada Chrome hataları var (`window id "N" alınamıyor` gibi), şimdilik içerik yok ama garanti de yok.
2. `debugLog` açıkken içerik sızıyor:
   - `NowPlaying.swift:215`: `out.prefix(12)` yanıtın ilk 12 karakterini yazıyor. Yanıt `durum + ayraç + parça adı` biçiminde, yani parça adının ilk 4-6 karakteri günlüğe giriyor. Mevcut `~/Library/Logs/Cove/media.log` içinde `Spotify yanıt: playingPROT…`, `playingAria…`, `pausedKICKB…` gibi satırlar var (doğrulandı). `NotifyLog` ve `CoveLog` "yalnız yapı" diyor, ama bu satır bu ilkeyi bozuyor.
   - `AXProgressProbe.swift:144-155`: pencere başlığının ilk 40 karakteri `export.log` içine yazılıyor. Premiere ana pencere başlığı proje yolu. Mevcut dosyada `/Volumes/Yasir_CAN/Sosyanom - yeşilay/Pr` var (doğrulandı): disk adı ve müşteri/proje klasörü sızıyor.
3. Döndürme ve boyut sınırı yok. `media.log` şu an 3460 satır, 217 KB ve her çalışmada büyüyor (`CoveLog.swift:20-23`).
4. Günlük dosyaları 0644 oluşuyor (`-rw-r--r--`). `~/Library/Logs` dizini 0700 olduğu için pratikte yalnız kullanıcı okur. Yine de açıkça 0600 verilmeli.
5. Üç farklı günlükçü kodu var (`CoveLog`, `NotifyLog`, `AXProgressProbe` içindeki satır içi yazım), tutarsız. `export.log` yazımı dizini oluşturmuyor ve hata yutuyor.

**Öneri.** Tek günlükçü (`CoveLog`), tek kapı: yalnız sabit ve sayısal alanlar. İçerik taşıyabilecek her dizeyi (`prefix(12)`, `title.prefix(40)`, AppleScript `msg`) günlükten çıkar veya hash/uzunlukla değiştir. Hata iletisini yazarken kodu yaz, metni yazma. 256 KB üstünde döndür (`.1` yedeği), dosyaları 0600 aç. "Hata ayıklama" anahtarına "içerik taşıyabilir" uyarısı ekle. Mevcut üç günlük dosyası kullanıcıya silinmesi için hatırlatılabilir (silme bu denetimde yapılmadı).

## B-05 Pano geçmişi (Orta)

**Bulgu.** (`ClipboardImpl.swift`)
- Hariç tutma: `org.nspasteboard.ConcealedType`, `TransientType`, `AutoGeneratedType` ve `com.agilebits.onepassword*` önekleri atlanıyor (`:12-16,42`). Bu, nspasteboard.org standardını izleyen yöneticileri (1Password, Bitwarden, KeePassXC, macOS Parolalar) kapsar. Eksikler:
  - Kaynak uygulama kara listesi yok (Anahtar Zinciri Erişimi, Parolalar, 1Password, Bitwarden, KeePassXC, Dashlane, LastPass). İşaretçi koymayan uygulamalar içerik olarak kaydedilir. Kaynak uygulama `frontmostApplication` ile 0,75 sn gecikmeyle alınıyor (`:44`), yani güvenilir bir sinyal değil ama kara liste için en iyi çaba olarak kullanılabilir.
  - `x-kde-passwordManagerHint` gibi ek işaretçiler yok.
  - İçerik sezgisi yok (token, uzun rastgele dize, 6 haneli kod).
- Süre ve kilit: geçmiş (en çok 20) süresiz tutuluyor; ekran kilidi veya uykuda temizlenmiyor, yalnız uygulama çıkışında kayboluyor. Yalnız bellek içi olması iyi.
- Boyut sınırı yok: `payloads` içinde `.text(String)` ve `.image(Data, ...)` tam boyutta tutuluyor (`:5-10,86-89`). 20 büyük görsel veya çok büyük metin belleği şişirebilir ve notch'ta metnin ilk 2 satırı gösteriliyor (`ClipboardTab.swift:141`).
- Pano geçmişi tarayıcı pano erişim denetimlerine duyarlı: yeni macOS sürümlerinde (15.4 sonrası) arka planda panoyu yoklayan uygulamalar için erişim bildirimi/kısıtlama getiriliyor. Uyumluluk riski olarak izlenmeli.

**Öneri.** Kaynak uygulama kara listesi ekle (varsayılan açık). Metin için 10-50 KB, görsel için örn. 20 MB sınırı koy. Kilit/uyku/ekran koruyucuda geçmişi temizle veya "şu süreden eski öğeleri sil" (örn. 30 dk). Panoyu kapatınca geçmişi sil (B-01).
## B-06 İmza zinciri (Orta)

**Bulgu.** (`scripts/imza-kur.sh`, `scripts/build-app.sh`)
- `security import ... -T /usr/bin/codesign` (`imza-kur.sh:25`): özel anahtar `codesign` aracına istem olmadan açılıyor. Aynı kullanıcı hesabında çalışan herhangi bir süreç `codesign` ile bu sertifikayla, aynı tanımlayıcıyla (`local.yasir.cove`) bir ikili imzalayabilir ve TCC'nin Cove'a verdiği Erişilebilirlik ve Otomasyon izinlerini devralabilir. Yerel kod çalıştırma zaten ciddi bir ön koşul ama etkisi geniştir (B-11).
- P12 parolası `cove` komut satırında (`:23-25`, `ps` ile görünür) ve sabit. Özel anahtar `mktemp` dizininde düz dosya olarak duruyor; `set -e` nedeniyle betik arada hata verirse `rm -rf "$TMP"` (`:26`) çalışmaz, anahtar `/var/folders` altında kalır.
- Sertifika 10 yıl geçerli (`-days 3650`, `:22`). Güven ayarı (trust) yapılmıyor ve bu doğru. Ama ad-hoc yedeği (`build-app.sh:16`) her derlemede kimlik değiştiriyor ve izinleri düşürüyor (zaten belgelenmiş).
- Hardened runtime (`--options runtime`) kullanılmıyor, zaman damgası yok, entitlements yok (`build-app.sh:14,16`). Hardened runtime olmayan uygulamada `DYLD_INSERT_LIBRARIES` ile başka bir kitaplık enjekte edilebilir ve enjekte edilen kod Cove'un AX/Otomasyon izinlerini kullanır. `--deep` artık önerilmiyor.
- `build-app.sh:22`: `pkill -f "Cove.app/Contents/MacOS/Cove"` desen kaba, başka süreçle eşleşebilir. `/Applications/Cove.app` kullanıcıya ait olarak kuruluyor (`ditto`), yani yönetici olmayan bir süreç ikiliyi değiştirebilir.

**Öneri.** Anahtarı ayrı bir keychain'e koy veya `-T` kullanma (her imzada istem çıksın). P12 için rastgele parola üret ve komut satırına yazma (`-passout stdin`/dosya). `trap 'rm -rf "$TMP"' EXIT` ekle. `codesign --force --options runtime --timestamp=none --sign ...` ile hardened runtime aç (gerekli entitlement: Apple Events için `com.apple.security.automation.apple-events`). Mümkünse Apple Development veya Developer ID sertifikasına geç. `pkill` için tam yol eşle (`pkill -x Cove`).

## B-07 `CleanerGuard`: kara liste ve büyük/küçük harf (Orta-Düşük)

**Bulgu.** (`CleanerSafety.swift`)
- `trashRefusal` son kapı ama kara liste mantığında: ev klasörü içinde `protectedRelativePaths` dışında kalan her yol (`~/Documents/...` Beyin dışı, `~/Desktop/...`, `~/Library/Application Support/<herhangi bir uygulama>`, `~/.aws`, `~/.config`, `~/.kube`, `~/.docker`, `~/.zsh_history`, `Library/Application Support/1Password`) geçer. Bugün tarayıcı yalnız belirli aday yolları üretiyor, yani doğrudan bir istismar yok. Ama `CleanerEngine.moveToTrash` herkese açık ve `CleanItem` herkese açık init ile kurulabiliyor (`CleanerEngine.swift:9-19,154`). Tarama sonucuna ait olup olmadığı doğrulanmıyor.
- `isProtected` yol karşılaştırmaları büyük/küçük harf duyarlı (`:85-88`). APFS varsayılan olarak harf duyarsız. `/Users/x/documents/beyin/...` biçiminde bir yol `isInsideHome` içinde "ev içi" sayılır ama `Documents/Beyin` korumasını atlar. Bugün bu girdi `Premiere` plist'inden gelebilir (B-09).
- Korunan listede şunlar yok: `Library/Application Support/Google/Chrome`, `Library/Application Support/1Password`, `.aws`, `.config`, `.kube`, `.docker`, `Library/Preferences/ByHost` vb. (tarayıcı bunlara dokunmuyor, derinlemesine savunma açısından eksik).
- `isInsideHome` içindeki `!path.contains("/../")` (`:78`) kozmetik: `standardizedFileURL` `..` bileşenlerini zaten çözüyor, pratik açık yok.
- Ev klasörü ve `Library` zincirinde sembolik bağ kontrolü `trashRefusal` içinde var (`:117-121`), güvenli. Son bileşen sembolik bağsa `trashItem` bağı taşır, hedefi değil (doğru davranış).

**Öneri.** (1) Kontrolü kara listeden izin listesine çevir: `trashRefusal` yalnız bilinen köklerin altına izin versin (`Library/Caches`, `Library/Application Support/<bilinen>`, `Library/Developer`, `.npm`, `.cache`, `.gradle`, `.bun`, `Downloads/Movies/Desktop` için yalnız `large` kategorisi, `Library/Containers` yalnız `leftovers`). (2) `CleanItem` için kategori kimliği taşı ve `moveToTrash` yalnız `engine.categories` içindeki öğeleri kabul etsin. (3) Karşılaştırmaları `lowercased()` ve `precomposedStringWithCanonicalMapping` ile yap. (4) Korunan listeye `.aws`, `.config`, `.kube`, `.docker`, `.gitconfig`, `Library/Application Support/1Password`, `Library/Application Support/Google/Chrome`, `Library/Application Support/Firefox/Profiles` ekle. (5) `moveToTrash` sonucunda `resultingItemURL` değerini kaydet ve "geri al" imkânı sun.

## B-08 TOCTOU ve geri alma (Düşük)

**Bulgu.** `trashRefusal` kontrolü ile `trashItem` (`CleanerSafety.swift:122-141`) arasında yarış penceresi var. Aynı kullanıcı hesabında çalışan bir süreç, kontrol sonrası bir üst dizini sembolik bağla değiştirebilir. `trashItem(at:resultingItemURL: nil)` Çöp'te yeni konumu saklamıyor. Hata durumunda "taşınamadı (\(error.localizedDescription))" kullanıcıya ham sistem iletisi gösteriyor (yol ayrıntısı sızabilir, kullanıcıya zaten ait).

**Öneri.** Aynı kullanıcıya ait saldırgan modelinde etki sınırlı, ama yine de: dosya tanımlayıcısıyla (`openat`, `O_NOFOLLOW`) doğrulama yapıp `trashItem` öncesi `url.resolvingSymlinksInPath()` ile yeniden kontrol et. `resultingItemURL` ile "Geri koy" listesi tut.

## B-09 Premiere plist yolu (Düşük)

**Bulgu.** `CleanerScanner.swift:372-384` `com.Adobe.Common*.plist` dosyasından `FolderPath`/`DatabasePath` okuyor ve `.safe` (Premiere kapalıyken) olarak önerilecek bir yola dönüştürüyor. Göreli yol, `~` veya farklı harf büyüklüğü yazılabilir (B-07). Sonuna `"Media Cache Files"`/`"Media Cache"` ekleniyor, bu şiddeti sınırlıyor: yalnız bu adda var olan klasör taşınır.

**Öneri.** Yolu `standardizedFileURL` ve `resolvingSymlinksInPath` ile normalleştir, mutlaka mutlak olmasını iste ve ev dışı ise zaten `.info` olarak işaretleniyor (iyi). İçine bakıp Adobe medya önbelleği desenine uyup uymadığını (`.cfa`, `.pek`, `.mcdb`) kontrol et.

## B-10 AppleScript kaçışı (Düşük)

**Bulgu.** Betiklere enjekte edilen tüm değerler bugün güvenli:
- `bundleID` sabit (`NowPlaying.swift:46-48,119,143,181-183,449`).
- `seek` değeri `Double` ve `max(0, …)` ile sınırlı (`:115,119`).
- Chrome pencere/sekme kimlikleri `Int` (`:400-401`).
- JS dizgeleri sabit; `asLiteral` yalnız `\` ve `"` kaçırıyor (`:272-274`), satır sonu, `\r`, tab kaçırmıyor. `jsState` içindeki `\n` elle boşluğa çevriliyor (`:270`), `\r` yok. Bugün tüm girdiler sabit olduğu için çalışıyor.
- Kullanıcıdan veya sayfadan gelen hiçbir dize (şarkı adı, sekme başlığı) betik kaynağına eklenmiyor. Doğru.

Kırılganlık: ileride kullanıcı metni (ör. arama, çalma listesi adı) eklenirse `asLiteral` yetersizdir, enjeksiyon olur. Ayrıca `seek` için `NaN/inf` değerler `\(...)` ile betiğe girerse derleme hatası verir (`max(0, .nan)` sonucu 0 olduğu için fiilen sorun yok).

**Öneri.** Tek bir `AppleScriptEscape` yardımcısı (`\\`, `\"`, `\n`, `\r`, `\t`) ve parametreleri betiğe `on run argv` ile geçir (`NSAppleScript` yerine `NSAppleEventDescriptor` parametreleri). Birim testi ekle (tırnak, ters bölü, satır sonu içeren girdi).

## B-11 Yetki yoğunlaşması (Düşük-Orta)

**Bulgu.** Cove aynı anda şunları taşıyor: Erişilebilirlik (bildirim merkezi ve Adobe pencerelerini okuma), Otomasyon (Spotify, Müzik, Chrome, **System Events**), Takvim tam erişimi, Bluetooth. Karanlık mod için `osascript` ile "System Events" otomasyonu isteniyor (`Controls.swift:341-343`). `System Events` izni, Erişilebilirlik ile birleşince tüm uygulamalara tuş ve tıklama gönderme yeteneği demek. Cove için yalnız karanlık modu değiştirmek bu kadar büyük bir yüzeye değmez. Bu, B-06 ile birleşince riski büyütür.

**Öneri.** Karanlık mod için System Events yerine daha dar bir yol kullan: Kestirmeler (`shortcuts run`, zaten odak için kullanılıyor) veya `defaults`/AppleScript'siz bir seçenek. System Events kaldırılabilirse Otomasyon yüzeyi daralır. Panelde "Cove'un sahip olduğu izinler" özeti göster.

## B-12 Özel API: DisplayServices (Düşük)

**Bulgu.** `BrightnessBackend.swift:16-29`: `/System/Library/PrivateFrameworks/DisplayServices.framework` `dlopen`/`dlsym` ile yükleniyor. Yol SIP korumalı ve sabit olduğu için kitaplık kaçırma riski yok. Riskler: (1) Belgelenmemiş imza varsayımı (`CGDirectDisplayID, Float` → `Int32`), macOS değişirse tanımsız davranış veya çökme. (2) App Store ve notarization uyumluluğu açısından özel API kullanımı. (3) `DistributedNotificationCenter` ile `com.apple.BezelServices.*` gözlemi (`Controls.swift:226-229`) güvenilmez, yalnız okuma. Sembol yoksa özellik kapanıyor (`isAvailable`, `loadError`), bu iyi. Genel `systemDefined` izleyici (`Controls.swift:207`) medya ve parlaklık tuşlarını sistem genelinde gözlüyor ama yalnız tuş kodunu (2/3) kullanıyor, saklamıyor.

**Öneri.** Kişisel kullanım için kabul edilebilir. Dağıtım düşünülürse `DisplayServices` yerine `CoreDisplay`/`IODisplay` alternatifleri veya özelliği isteğe bağlı yap. Dönüş değerlerini doğrula (zaten yapılıyor: `0...1` sıkıştırma).

## B-13 Takvim tam erişimi (Düşük)

**Bulgu.** `CalendarService.swift:22` `requestFullAccessToEvents()` ve `Info.plist` içinde `NSCalendarsFullAccessUsageDescription`. Yalnız okuma gerekiyor ama macOS 14+ okuma için ayrı bir salt-okur API vermiyor (yazma-yalnız seçeneği var, okuma yok), yani tam erişim kaçınılmaz. Etkinlik başlıkları (özel olabilir) notch'ta gösteriliyor ve ekran paylaşımında görünür (B-03). İzin açılışta, `showCalendar` kapalıyken bile isteniyor (B-01).

**Öneri.** İzni yalnız özellik açılınca iste. Başlığı gizleme seçeneği ekle.

## B-14 Chrome sorgusu tüm sekmeleri okuyor (Düşük)

**Bulgu.** `NowPlaying.swift:295-298`: her yoklamada (1-3 sn) her pencerenin her sekmesinin `URL`, `id` ve `title` değerleri AppleScript ile çekiliyor, ardından YouTube sekmeleri süzülüyor. Başka sekmelerin URL ve başlıkları (banka, mesaj, özel arama) Cove sürecine ve Apple Event yanıtına giriyor, saklanmıyor ve günlüğe yazılmıyor (hata iletisi hariç, bkz. B-04).

**Öneri.** Mümkünse `whose URL starts with "https://www.youtube.com/watch"` gibi süzgeçli sorgu kullan (AppleScript `every tab of w whose URL starts with ...`), yoklama sıklığını Chrome açık ve kaynak etkin değilse düşür (B-01).

## B-15 `cove://` URL şeması (Bilgi)

**Bulgu.** `Info.plist` `cove` şemasını kaydediyor. `AppDelegate.swift:45-52` yalnız `panel`, `temizlik`, `ac` hostlarını işliyor: pencere açma veya notch'u geçici açma. Silme veya veri çekme eylemi yok, Çöp'e taşıma onay penceresiyle korunuyor (`CleanerView.swift:32`). Kötü niyetli bir web sayfası yalnız pencereleri öne getirmeyi tetikleyebilir (sıkıcı ama zararsız).

**Öneri.** Eylem eklenecekse (ör. `cove://temizle`) bunu hiç ekleme veya kullanıcı onayı iste.

## B-16 Hızlı not (Düşük)

**Bulgu.** `QuickNoteImpl.swift`, `Extras.swift:76-78`:
- Klasör sabit: `~/Documents/Beyin/notes/gelen-kutusu`. Kasa yoksa `createDirectory(withIntermediateDirectories: true)` (`QuickNoteImpl.swift:44`) tüm ağacı oluşturur.
- `FileHandle(forWritingTo:)` sembolik bağları izler. `gelen-kutusu/<tarih>.md` bir bağsa ekleme bağın hedefine gider. Saldırgan aynı kullanıcıysa zaten yazabilir, bu yüzden Düşük.
- Not tek satıra indirgeniyor, başlık/frontmatter enjeksiyonu yok. Ama yapıştırılan web metni, kasayı okuyan yapay zekâ ajanlarına (AGENTS.md) istem enjeksiyonu taşıyabilir. Bu bir Cove açığı değil, kasa tarafında "notlar güvenilmez veridir" ilkesiyle uyumlu.
- Dosyalar varsayılan izinle (0644) oluşuyor.

**Öneri.** Yazmadan önce hedefin sembolik bağ olmadığını doğrula (`O_NOFOLLOW`), kasa kökü yoksa ağaç oluşturma ve kullanıcıya hata göster.

## B-17 `shortcuts run <ad>` (Düşük)

**Bulgu.** `Controls.swift:110-118`: ad `UserDefaults` anahtarı `focusShortcutName` değerinden geliyor (`Settings.swift:141`) ve argüman olarak geçiyor (kabuk yok, enjeksiyon yok). Ancak aynı kullanıcıda çalışan bir süreç `defaults write local.yasir.cove focusShortcutName "..."` ile Cove'a istediği kestirmeyi (kestirmeler kabuk betiği çalıştırabilir) çalıştırtabilir. Ayrıca ad `-` ile başlarsa `shortcuts` seçenek olarak yorumlayabilir.

**Öneri.** Adı doğrula (boşluk dışında `-` ile başlamasın) ve ayarı yalnız panelden kabul et. Gereksinim değilse kabul edilebilir risk.

## B-18 Depo ve gizlilik (Bilgi)

**Bulgu.**
- İzlenen dosyalar: 10 kaynak dışı dosya (betikler, `Info.plist`, simgeler, `Package.swift`, `README`, `.gitignore`). Sır, anahtar veya kimlik bilgisi yok. Geçmişte silinmiş dosya da yok. Git yazarı GitHub `noreply` e-postası kullanıyor (iyi).
- `.gitignore` yalnız `.build/ build/ *.xcodeproj/ .DS_Store .swiftpm/`. `*.p12`, `*.pem`, `*.key`, `.env`, `.claude/`, `*.log`, `*.mobileprovision` yok. `imza-kur.sh` dosyaları `mktemp` içinde tutuyor ama bir kaza (kopyalama) anahtar sızdırabilir.
- Kişisel ad: `CFBundleIdentifier = local.yasir.cove` (`Info.plist:7,19`), kod yorumlarında "Yasir" adı (git geçmişinde) ve `Ax3lonn` GitHub kullanıcı adı. Depo gizliyse sorun değil. Kullanıcı "depo gizli" dedi, bu denetimde doğrulanmadı (ağ çağrısı yapılmadı). Açılırsa paket kimliği kullanıcının adını taşır ve değiştirilirse TCC izinleri sıfırlanır.
- Git geçmişinde `/Volumes/...` gibi gerçek yol yok, yalnız örnek yorum (`AdobeLogReaders.swift:175`: `/Users/.../Out.mp4`).

**Öneri.** `.gitignore` içine gizli dosya desenlerini ekle. Depoyu açmadan önce bundle ID ve yorumlardaki adı gözden geçir.

## B-19 Artıklar kategorisi (Düşük)

**Bulgu.** `CleanerScanner.swift:604-650`: `~/Library/Application Support` ve (Tam Disk Erişimi varken) `Containers` altındaki, yüklü uygulamayla eşleşmeyen klasörler "artık" olarak listeleniyor, `.review` ve önceden seçili değil. İşaretli uyarı iyi (`:613`). Riskler: harici diskte, `/Volumes` altında veya derinlik 4'ten (`:560`) fazla iç içe kurulu uygulamaların verisi "kaldırılmış" görünür. Bu kullanıcı verisi olabilir (ör. başka disketeki uygulamanın belgeleri, oyun kayıtları). Çöp'e taşınır, geri alınabilir.

**Öneri.** `/Volumes/*/Applications` ve `Setapp` yollarını kurulu uygulama taramasına ekle. Her öğede son değiştirilme tarihini göster. Yalnız "bayat" (örn. 90 gün erişilmemiş) klasörleri öner.

---

## Önerilen öncelik sırası

1. B-04 günlükleri düzelt (içerik sızıntısı, döndürme, 0600). Küçük iş, yüksek getiri.
2. B-02 Chrome URL'sini sıkı ayrıştır, kapak URL'ini izinli konaklarla sınırla.
3. B-01 kapalı özellikleri gerçekten durdur.
4. B-03 ve B-05 TTL, kilitte temizleme, `sharingType = .none`, pano kara listesi ve boyut sınırı.
5. B-06 imza anahtarı ve hardened runtime.
6. B-07 `CleanerGuard`'ı izin listesine çevir.
7. Kalan düşük maddeler.

## Sınırlar ve doğrulanmayanlar

- Statik inceleme; uygulama çalıştırılmadı. macOS'un `trashItem` davranışı (Çöp olmayan birimde hata verip kalıcı silmemesi) Apple belgelerine ve bilinen davranışa dayanıyor, denenmedi.
- Pano erişim bildirimi konusu (macOS 15.4+) hedef macOS sürümünde denenmedi, uyumluluk riski olarak not edildi.
- GitHub deposunun gerçekten gizli olduğu doğrulanmadı (ağ çağrısı yapılmadı).
- `SettingsView.swift`, `MenuBar*`, tema ve animasyon dosyaları yalnız grep ile tarandı (yazma, ağ, süreç çağrısı yok).
