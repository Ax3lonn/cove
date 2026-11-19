import Foundation
import Combine

/// Tüm kullanıcı ayarları. Her değer UserDefaults'ta saklanır.
/// Seçenek listeleri (enum benzeri) String olarak tutulur; geçerli değerler yorumlarda.
@MainActor
final class Settings: ObservableObject {
    private static let d = UserDefaults.standard
    /// true iken `load` kayıtlı değerleri yok sayar (yalnız `Settings.defaults` örneğini kurarken)
    private static var ignoreStored = false
    private static func load<T>(_ key: String, _ def: T) -> T {
        if ignoreStored { return def }
        return (d.object(forKey: key) as? T) ?? def
    }
    private func save(_ key: String, _ value: Any) {
        guard self !== Settings._defaults else { return }
        Settings.d.set(value, forKey: key)
    }

    /// Tüm varsayılan değerleri taşıyan, kaydetmeyen örnek ("Varsayılana dön" ve temalar için)
    private static var _defaults: Settings?
    static var defaults: Settings {
        if let s = _defaults { return s }
        ignoreStored = true
        let s = Settings()
        ignoreStored = false
        _defaults = s
        return s
    }

    /// Tek bir ayarı varsayılanına döndürür.
    func reset<T>(_ kp: ReferenceWritableKeyPath<Settings, T>) {
        self[keyPath: kp] = Settings.defaults[keyPath: kp]
    }

    // MARK: Notch · açılma
    /// "hover" | "click"
    @Published var openMode: String = load("openMode", "hover") { didSet { save("openMode", openMode) } }
    @Published var openDelay: Double = load("openDelay", 0.05) { didSet { save("openDelay", openDelay) } }
    @Published var closeDelay: Double = load("closeDelay", 0.3) { didSet { save("closeDelay", closeDelay) } }
    /// "slow" | "normal" | "fast"
    @Published var animationSpeed: String = load("animationSpeed", "normal") { didSet { save("animationSpeed", animationSpeed) } }
    /// Açık: yalnız çentiğin ortası açar; kanatlar tıklamayı alttaki menü çubuğuna geçirir.
    @Published var wingsPassThrough: Bool = load("wingsPassThrough", true) { didSet { save("wingsPassThrough", wingsPassThrough) } }
    @Published var haptics: Bool = load("haptics", true) { didSet { save("haptics", haptics) } }
    @Published var hideInFullscreen: Bool = load("hideInFullscreen", true) { didSet { save("hideInFullscreen", hideInFullscreen) } }

    // MARK: Notch · kapalıyken
    /// Müzik çalarken kanatlar canlı etkinliğe döner: solda kapak, sağda ses dalgası
    @Published var musicLiveActivity: Bool = load("musicLiveActivity", true) { didSet { save("musicLiveActivity", musicLiveActivity) } }

    // MARK: Notch · açıkken
    /// "compact" | "normal" | "wide"
    @Published var panelSize: String = load("panelSize", "normal") { didSet { save("panelSize", panelSize) } }
    /// Açık notch boyutu (yazılar dahil): 1.0 – 1.4
    @Published var notchScale: Double = load("notchScale", 1.15) { didSet { save("notchScale", notchScale) } }
    @Published var showFooter: Bool = load("showFooter", true) { didSet { save("showFooter", showFooter) } }

    // MARK: Görünüm
    /// "green" | "purple" | "coral" | "blue" | "pink" | "amber" | "white"
    @Published var accent: String = load("accent", "purple") { didSet { save("accent", accent) } }
    /// Kapalı: durum renkleri yerine tek renk (sade görünüm)
    @Published var statusColors: Bool = load("statusColors", true) { didSet { save("statusColors", statusColors) } }
    /// Müzik çalarken kapalı notch'ta kapağın yanında şarkı adı
    @Published var musicTitleInNotch: Bool = load("musicTitleInNotch", true) { didSet { save("musicTitleInNotch", musicTitleInNotch) } }
    /// Cove simgesine sol tık notch'u açar/kapatır; kapalıysa denetim masasını gösterir
    @Published var menuIconOpensNotch: Bool = load("menuIconOpensNotch", false) { didSet { save("menuIconOpensNotch", menuIconOpensNotch) } }

    // MARK: Müzik
    @Published var showMusic: Bool = load("showMusic", true) { didSet { save("showMusic", showMusic) } }
    @Published var sourceSpotify: Bool = load("sourceSpotify", true) { didSet { save("sourceSpotify", sourceSpotify) } }
    @Published var sourceMusic: Bool = load("sourceMusic", true) { didSet { save("sourceMusic", sourceMusic) } }
    @Published var sourceYouTube: Bool = load("sourceYouTube", true) { didSet { save("sourceYouTube", sourceYouTube) } }
    @Published var showArtwork: Bool = load("showArtwork", true) { didSet { save("showArtwork", showArtwork) } }
    @Published var showProgress: Bool = load("showProgress", true) { didSet { save("showProgress", showProgress) } }

    // MARK: Sistem
    /// Saniye: 1 | 2 | 5
    @Published var refreshInterval: Double = load("refreshInterval", 2) { didSet { save("refreshInterval", refreshInterval) } }
    @Published var ramWarn: Double = load("ramWarn", 0.85) { didSet { save("ramWarn", ramWarn) } }
    @Published var cpuWarn: Double = load("cpuWarn", 0.90) { didSet { save("cpuWarn", cpuWarn) } }
    @Published var topProcessCount: Int = load("topProcessCount", 6) { didSet { save("topProcessCount", topProcessCount) } }

    // MARK: Export
    @Published var exportMode: Bool = load("exportMode", true) { didSet { save("exportMode", exportMode) } }
    @Published var exportAutoExpand: Bool = load("exportAutoExpand", false) { didSet { save("exportAutoExpand", exportAutoExpand) } }
    @Published var exportSuggestClose: Bool = load("exportSuggestClose", true) { didSet { save("exportSuggestClose", exportSuggestClose) } }
    @Published var exportFinishFlash: Bool = load("exportFinishFlash", true) { didSet { save("exportFinishFlash", exportFinishFlash) } }

    // MARK: Temizlik
    /// Saat: 0 = otomatik tarama kapalı
    @Published var cleanerScanHours: Double = load("cleanerScanHours", 1) { didSet { save("cleanerScanHours", cleanerScanHours) } }

    // MARK: Takvim ve hava
    @Published var showCalendar: Bool = load("showCalendar", true) { didSet { save("showCalendar", showCalendar) } }
    @Published var showWeather: Bool = load("showWeather", true) { didSet { save("showWeather", showWeather) } }
    @Published var city: String = load("city", "İstanbul") { didSet { save("city", city) } }
    @Published var fahrenheit: Bool = load("fahrenheit", false) { didSet { save("fahrenheit", fahrenheit) } }

    // MARK: Cihazlar ve denetim
    @Published var deviceSounds: Bool = load("deviceSounds", true) { didSet { save("deviceSounds", deviceSounds) } }
    /// "Cove" (yerleşik kısa ton) ya da sistem sesi adı: "Glass" "Pop" "Tink" "Purr" "Hero"...
    @Published var deviceSoundName: String = load("deviceSoundName", "Cove") { didSet { save("deviceSoundName", deviceSoundName) } }
    /// Cihaz bağlanınca notch kısa süre göstersin
    @Published var deviceBanner: Bool = load("deviceBanner", true) { didSet { save("deviceBanner", deviceBanner) } }
    @Published var hudVolume: Bool = load("hudVolume", true) { didSet { save("hudVolume", hudVolume) } }
    @Published var hudBrightness: Bool = load("hudBrightness", true) { didSet { save("hudBrightness", hudBrightness) } }
    @Published var showControlTab: Bool = load("showControlTab", true) { didSet { save("showControlTab", showControlTab) } }
    /// Odak düğmesinin çalıştıracağı Kestirmeler kısayolunun adı
    @Published var focusShortcutName: String = load("focusShortcutName", "Cove Odak") { didSet { save("focusShortcutName", focusShortcutName) } }

    // MARK: Renk ve bildirim
    /// Açık notch rengi: "cover" (çalan şarkının kapağından) | "accent" (sabit vurgu rengi) | "black"
    @Published var notchTint: String = load("notchTint", "cover") { didSet { save("notchTint", notchTint) } }
    /// Müzik yokken: "timeOfDay" (günün saatine göre) | "accent"
    @Published var idleTint: String = load("idleTint", "timeOfDay") { didSet { save("idleTint", idleTint) } }
    @Published var notifyEnabled: Bool = load("notifyEnabled", true) { didSet { save("notifyEnabled", notifyEnabled) } }
    @Published var notifySeconds: Double = load("notifySeconds", 4) { didSet { save("notifySeconds", notifySeconds) } }
    /// Bildirimi gösterilmeyecek uygulama adları
    @Published var notifyMuted: [String] = load("notifyMuted", []) { didSet { save("notifyMuted", notifyMuted) } }

    // MARK: Kişiselleştirme (varsayılanlar bugünkü görünüm; notch'a bağlanması ayrı adım)
    /// Açık notch alt köşe yarıçapı: 20 – 48
    @Published var notchCornerRadius: Double = load("notchCornerRadius", 36) { didSet { save("notchCornerRadius", notchCornerRadius) } }
    /// Omuz (üst iç kıvrım) yarıçapı: 6 – 22
    @Published var notchShoulder: Double = load("notchShoulder", 14) { didSet { save("notchShoulder", notchShoulder) } }
    /// Kapalı kanat genişliği çarpanı: 0,7 – 1,4
    @Published var collapsedWingScale: Double = load("collapsedWingScale", 1.0) { didSet { save("collapsedWingScale", collapsedWingScale) } }
    @Published var notchShadow: Bool = load("notchShadow", true) { didSet { save("notchShadow", notchShadow) } }
    /// "default" | "rounded"
    @Published var fontDesign: String = load("fontDesign", "default") { didSet { save("fontDesign", fontDesign) } }
    /// Açık notch kart dolgusu (beyaz opaklığı): 0,04 – 0,20
    @Published var cardOpacity: Double = load("cardOpacity", 0.10) { didSet { save("cardOpacity", cardOpacity) } }
    /// Ana sekme kartları: "cpu" "ram" "disk" "diskmap" "swap" "battery" "weather"
    @Published var homeCards: [String] = load("homeCards", ["cpu", "ram", "diskmap", "battery"]) { didSet { save("homeCards", homeCards) } }
    /// "circle.hexagongrid" | "sparkles" | "waveform" | "square.grid.2x2" | "capsule.portrait"
    @Published var menuBarIcon: String = load("menuBarIcon", "circle.hexagongrid") { didSet { save("menuBarIcon", menuBarIcon) } }
    /// Kontrol paneli arka planı: "glass" | "dark" | "wallpaper"
    @Published var panelBackground: String = load("panelBackground", "glass") { didSet { save("panelBackground", panelBackground) } }
    /// Uygulama kuralları: paket kimliği → notch modu ("export" | "minimal" | "hidden")
    @Published var appRules: [String: String] = load("appRules", [:]) { didSet { save("appRules", appRules) } }

    // MARK: Temalar
    /// Son uygulanan tema: hazır tema kimliği ("cover" "minimal" "editor" "night" "vivid") ya da "custom:<ad>"
    @Published var activeTheme: String = load("activeTheme", "cover") { didSet { save("activeTheme", activeTheme) } }
    /// Kendi temaların: JSON metni, { ad: { görünüm anahtarları } }
    @Published var customThemesJSON: String = load("customThemes", "{}") { didSet { save("customThemes", customThemesJSON) } }
    /// Saate göre tema: 07:00'de gündüz, 20:00'de gece teması
    @Published var autoTheme: Bool = load("autoTheme", false) { didSet { save("autoTheme", autoTheme) } }
    @Published var dayTheme: String = load("dayTheme", "cover") { didSet { save("dayTheme", dayTheme) } }
    @Published var nightTheme: String = load("nightTheme", "night") { didSet { save("nightTheme", nightTheme) } }

    // MARK: Pano, hızlı not
    /// Pano geçmişini tut
    @Published var clipboardEnabled: Bool = load("clipboardEnabled", true) { didSet { save("clipboardEnabled", clipboardEnabled) } }
    /// ⌥N ile Beyin'e hızlı not
    @Published var quickNoteHotkey: Bool = load("quickNoteHotkey", true) { didSet { save("quickNoteHotkey", quickNoteHotkey) } }

    // MARK: Dosya rafı
    /// Notch'a dosya sürükleyince raf + AirDrop bölmeleri, Raf sekmesi ve kanat öğesi
    @Published var shelfEnabled: Bool = load("shelfEnabled", true) { didSet { save("shelfEnabled", shelfEnabled) } }

    /// Yeni ekran görüntüleri Resimler › Ekran Görüntüleri'ne taşınır, rafa eklenir ve notch'ta bildirilir (shelfEnabled kapalıyken etkisiz)
    @Published var screenshotsToShelf: Bool = load("screenshotsToShelf", true) { didSet { save("screenshotsToShelf", screenshotsToShelf) } }

    // MARK: Gelişmiş
    @Published var debugLog: Bool = load("debugLog", false) { didSet { save("debugLog", debugLog) } }

    /// Sürüm geçişleri. Kaldırılan ayarların anahtarları v10'da UserDefaults'tan silinir.
    func migrate() {
        let v = Settings.d.integer(forKey: "settingsVersion")
        if v < 8 {
            // Kota özelliği kaldırıldı: kayıtlı temalardaki bilinmeyen ana sekme kartları atılır
            homeCards = Settings.validHomeCards(homeCards)
            var themes = customThemes
            for (name, look) in themes {
                guard let cards = look["homeCards"] as? [String] else { continue }
                var l = look
                l["homeCards"] = Settings.validHomeCards(cards)
                themes[name] = l
            }
            customThemes = themes
            Settings.d.set(8, forKey: "settingsVersion")
        }
        if Settings.d.integer(forKey: "settingsVersion") < 10 {
            // v10 sadeleştirme: ölü ayarlar, klasik kapalı notch, menü çubuğu canlı simgeleri ve alt kenar ışığı kalktı
            for key in Settings.removedKeys { Settings.d.removeObject(forKey: key) }
            for item in ["cpu", "ram", "music", "battery"] {
                Settings.d.removeObject(forKey: "NSStatusItem Preferred Position cove.live.\(item)")
                Settings.d.removeObject(forKey: "NSStatusItem Visible cove.live.\(item)")
            }
            var themes = customThemes
            for (name, look) in themes {
                themes[name] = look.filter { !Settings.removedKeys.contains($0.key) }
            }
            customThemes = themes
            Settings.d.set(10, forKey: "settingsVersion")
        }
        if Settings.d.integer(forKey: "settingsVersion") < 11 {
            // v11: yeni "Disk" haritası kartı. Yalnız eski varsayılan düzen ("disk" = yalnız boş alan) yenisine geçer;
            // kullanıcının kendi seçimi aynen kalır.
            if homeCards == ["cpu", "ram", "disk", "battery"] { homeCards = ["cpu", "ram", "diskmap", "battery"] }
            Settings.d.set(11, forKey: "settingsVersion")
        }
    }

    /// v10'da kaldırılan ayar anahtarları (göçte UserDefaults'tan ve kayıtlı temalardan temizlenir)
    private static let removedKeys: Set<String> = [
        "leftWing", "rightWing", "wingCycle", "cycleItems", "cycleSeconds", "indicatorStyle", "showSparklines",
        "showCPU", "showRAM", "collapsedMode", "glowLine", "glowBreathing", "sections", "showSwapDisk",
        "showCleanerInFooter", "menuBarStyle", "liveItems", "liveMusicWhenPaused",
    ]

    /// Ana sekme kartlarından bilinmeyenleri atar; 4'ten azsa pil / hava ile tamamlar.
    static func validHomeCards(_ cards: [String]) -> [String] {
        let known = Set(CPWingItem.homeCards)
        var out = cards.filter(known.contains)
        for fill in ["battery", "weather"] where out.count < 4 && !out.contains(fill) { out.append(fill) }
        return out
    }

    func resetAll() {
        if let id = Bundle.main.bundleIdentifier { Settings.d.removePersistentDomain(forName: id) }
    }

    // MARK: - Görünüm anlık görüntüsü ve temalar

    /// Temaya giren (görünümle ilgili) ayarlar. JSON'a yazılabilir değerler.
    func lookSnapshot() -> [String: Any] {
        [
            "accent": accent, "notchTint": notchTint, "idleTint": idleTint,
            "statusColors": statusColors,
            "notchScale": notchScale, "panelSize": panelSize,
            "notchCornerRadius": notchCornerRadius, "notchShoulder": notchShoulder,
            "collapsedWingScale": collapsedWingScale, "notchShadow": notchShadow,
            "fontDesign": fontDesign, "cardOpacity": cardOpacity, "homeCards": homeCards,
            "menuBarIcon": menuBarIcon, "panelBackground": panelBackground,
            "musicLiveActivity": musicLiveActivity,
        ]
    }

    /// Anlık görüntüdeki bilinen anahtarları uygular; eksik ya da hatalı türdekiler atlanır.
    func applyLook(_ d: [String: Any]) {
        func str(_ k: String) -> String? { d[k] as? String }
        func num(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        func bool(_ k: String) -> Bool? {
            guard let n = d[k] as? NSNumber else { return nil }
            return n.boolValue
        }
        if let v = str("accent") { accent = v }
        if let v = str("notchTint") { notchTint = v }
        if let v = str("idleTint") { idleTint = v }
        if let v = bool("statusColors") { statusColors = v }
        if let v = num("notchScale") { notchScale = min(1.4, max(1.0, v)) }
        if let v = str("panelSize") { panelSize = v }
        if let v = num("notchCornerRadius") { notchCornerRadius = min(48, max(20, v)) }
        if let v = num("notchShoulder") { notchShoulder = min(22, max(6, v)) }
        if let v = num("collapsedWingScale") { collapsedWingScale = min(1.4, max(0.7, v)) }
        if let v = bool("notchShadow") { notchShadow = v }
        if let v = str("fontDesign") { fontDesign = v }
        if let v = num("cardOpacity") { cardOpacity = min(0.20, max(0.04, v)) }
        if let v = d["homeCards"] as? [String] { homeCards = v }
        if let v = str("menuBarIcon") { menuBarIcon = v }
        if let v = str("panelBackground") { panelBackground = v }
        if let v = bool("musicLiveActivity") { musicLiveActivity = v }
    }

    static let presetIDs = ["cover", "minimal", "editor", "night", "vivid"]

    /// Hazır temanın görünüm değerleri: varsayılan görünümün üstüne tema farkları.
    static func presetLook(_ id: String) -> [String: Any] {
        var l = defaults.lookSnapshot()
        switch id {
        case "minimal":
            l["notchTint"] = "black"; l["notchShadow"] = false
            l["collapsedWingScale"] = 0.8; l["statusColors"] = false; l["accent"] = "white"
        case "editor":
            l["accent"] = "green"
        case "night":
            l["accent"] = "amber"; l["notchTint"] = "accent"; l["idleTint"] = "accent"
            l["cardOpacity"] = 0.06; l["fontDesign"] = "rounded"
        case "vivid":
            l["accent"] = "purple"; l["notchTint"] = "cover"; l["notchScale"] = 1.25
        default: // "cover" (Kapaktan)
            l["notchTint"] = "cover"; l["idleTint"] = "timeOfDay"
            l["panelBackground"] = "glass"
        }
        return l
    }

    /// Hazır temayı uygular (görünüm + temaya özgü davranış ayarları).
    func applyPreset(_ id: String) {
        applyLook(Settings.presetLook(id))
        switch id {
        case "editor":
            exportMode = true; exportAutoExpand = true; exportSuggestClose = true
        default: break
        }
        activeTheme = id
    }

    /// Kendi temaların (ad → görünüm).
    var customThemes: [String: [String: Any]] {
        get {
            guard let data = customThemesJSON.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
            return obj.compactMapValues { $0 as? [String: Any] }
        }
        set {
            if let data = try? JSONSerialization.data(withJSONObject: newValue, options: [.sortedKeys]),
               let s = String(data: data, encoding: .utf8) { customThemesJSON = s }
        }
    }

    func saveCustomTheme(named name: String) {
        var all = customThemes
        all[name] = lookSnapshot()
        customThemes = all
        activeTheme = "custom:" + name
    }

    func deleteCustomTheme(named name: String) {
        var all = customThemes
        all[name] = nil
        customThemes = all
    }

    /// Kimliği verilen temayı uygular: hazır tema ya da "custom:<ad>". Bulunamazsa false.
    @discardableResult
    func applyTheme(_ id: String) -> Bool {
        if Settings.presetIDs.contains(id) { applyPreset(id); return true }
        if id.hasPrefix("custom:") {
            let name = String(id.dropFirst(7))
            guard let look = customThemes[name] else { return false }
            applyLook(look)
            activeTheme = id
            return true
        }
        return false
    }

    /// Şu anki görünüm, kimliği verilen temanın görünümüyle aynı mı
    func lookMatches(_ id: String) -> Bool {
        let target: [String: Any]?
        if Settings.presetIDs.contains(id) { target = Settings.presetLook(id) }
        else if id.hasPrefix("custom:") { target = customThemes[String(id.dropFirst(7))] }
        else { target = nil }
        guard let target else { return false }
        let now = lookSnapshot()
        return target.allSatisfy { k, v in
            guard let cur = now[k] else { return true }
            return (cur as AnyObject).isEqual(v)
        }
    }
}
