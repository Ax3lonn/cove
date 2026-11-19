import AppKit
import SwiftUI
import Combine
import CoveDevices
import CoveControls
import CoveNotify
import CoveExtras
import Carbon.HIToolbox

/// Notch'un etrafındaki kenarlıksız, odak çalmayan panel.
final class NotchPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }
    /// Yalnız hızlı not yazılırken true: notch başka hiçbir durumda odak çalmaz
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

/// Kapalı ile açık arasındaki geçici "göz atma" durumları; olaylarla açılır, kendiliğinden kapanır.
enum NotchPeek: Equatable {
    /// Bluetooth cihazı bağlandı/ayrıldı: kanatlar genişler
    case device(DeviceEvent)
    /// Ses/parlaklık değişti: notch biraz aşağı uzar
    case hud(HUDEvent)
    /// Başka bir uygulamadan bildirim geldi: notch aşağı uzar, simge + gönderen + ilk satır
    case notification(MirroredNotification)
    /// Beyin'e hızlı not: notch aşağı uzar, tek satırlık yazı alanı
    case note
    /// Yeni ekran görüntüsü rafa eklendi: küçük resim + AirDrop / Sil. Fare üstündeyken kapanmaz, hover ile açılmaz.
    case screenshot(ScreenshotEvent)

    /// Görünümün kimliği: aynı kimlikte değer güncellenir, şekil yeniden canlandırılmaz
    var key: String {
        switch self {
        case .device(let e): return "device|\(e.device.id)|\(e.connected)|\(e.date.timeIntervalSince1970)"
        case .hud(let e): return "hud|\(e.kind.rawValue)"
        case .notification(let n): return "note|\(n.id)"
        case .note: return "quicknote"
        case .screenshot(let e): return "shot|\(e.id)"
        }
    }
    var isHUD: Bool { if case .hud = self { return true }; return false }
    var isNote: Bool { if case .note = self { return true }; return false }
    var isScreenshot: Bool { if case .screenshot = self { return true }; return false }
}

/// Notch ölçüleri ve açık/kapalı durumu.
@MainActor
final class NotchModel: ObservableObject {
    @Published var expanded = false
    /// Kapalıyken imleç tetik alanında: şekil hafifçe "nefes alır"
    @Published var hovering = false
    /// Açık notch'taki seçili sekme; uygulama açık kaldıkça hatırlanır
    @Published var tab: NotchTab = .home
    @Published var notchWidth: CGFloat = 185
    @Published var notchHeight: CGFloat = 32
    @Published var panelSize: String = "normal"
    /// Kapalı haldeki her bir kanadın genişliği (görünen içeriğe göre; boşsa 0)
    @Published var leftWingWidth: CGFloat = 0
    @Published var rightWingWidth: CGFloat = 0
    /// Şu an görünen kanat öğeleri (denetleyici hesaplar; yalnız değişince yayınlanır)
    @Published var leftItems: [String] = []
    @Published var rightItems: [String] = []
    /// Müzik canlı etkinliğinde sol kanattaki "Başlık · Sanatçı" kutusunun genişliği (yoksa 0)
    @Published var musicTitleWidth: CGFloat = 0
    @Published var musicArtistWidth: CGFloat = 0
    /// Geçici göz atma durumu (açık notch her zaman önceliklidir)
    @Published var peek: NotchPeek?
    /// Kamera/mikrofon noktası sayısı (0-2); sağ kanat bu kadar genişler
    @Published var privacyDots = 0
    /// Hızlı not taslağı ve açılıştaki son not sayısı (şekil yüksekliği)
    let noteDraft = QuickNoteDraft()
    @Published var noteRecentCount = 0
    /// Açık notch'taki kalem düğmesi
    var onQuickNote: () -> Void = {}
    /// Dosya sürüklemesi sürüyor: açık notch içeriği yerine Rafa bırak | AirDrop bölmeleri
    @Published var dragging = false
    /// Sürüklemenin üstünde olduğu bölme
    @Published var dropZone: ShelfDropZone?
    /// Raf döşemesinden dışarı sürükleme başladı (true) / bitti (false): notch o sürece kapanmasın
    var onShelfDrag: (Bool) -> Void = { _ in }
    /// Ekran görüntüsü göz atmasından dışarı sürükleme başladı/bitti
    var onPeekDrag: (Bool) -> Void = { _ in }
    /// Göz atmayı hemen kapat (AirDrop / Sil sonrası)
    var onDismissPeek: () -> Void = {}
    let battery = BatteryMonitor()
    /// Açık notch tonu ve son çalan parça
    let ambience = NotchAmbience()
    /// Tıklama modunda kapalı notch'a tıklanınca çağrılır
    var onTap: () -> Void = {}
    /// Pencere boyutu: en geniş açık boyut + yay taşması + gölge payı (üstte ortalı)
    let maxSize = CGSize(width: 1020, height: 440)

    // MARK: Kişiselleştirme (denetleyici ayarlardan yazar; yalnız değişince)
    /// Açık notch alt köşe yarıçapı (panel boyutuna göre ölçeklenmeden önce)
    @Published var cornerRadius: CGFloat = 36
    /// Açık notch omuz (üst iç kıvrım) yarıçapı
    @Published var shoulder: CGFloat = 14
    /// Kapalı kanat genişliği çarpanı
    @Published var wingScale: CGFloat = 1
    @Published var shadow = true
    @Published var fontRounded = false
    @Published var cardOpacity: Double = 0.10
    /// Ön plandaki uygulamanın kuralı: "minimal" | "export" | nil
    @Published var appMode: String?

    /// Omuz (üst iç kıvrım) yarıçapları; kapalı omuz açığın ≈ 8/14'ü (önizlemeyle aynı)
    var collapsedShoulder: CGFloat { (shoulder * 8 / 14).rounded() }
    var expandedShoulder: CGFloat { shoulder }
    /// Alt yarıçap çarpanı (36 = bugünkü görünüm)
    private var radiusK: CGFloat { cornerRadius / 36 }

    /// Açık notch ölçeği (yazılarla birlikte büyür)
    @Published var scale: CGFloat = 1.15
    var expandedSize: CGSize {
        let base: CGSize
        switch panelSize {
        case "compact": base = CGSize(width: 560, height: 230)
        case "wide": base = CGSize(width: 780, height: 276)
        default: base = CGSize(width: 660, height: 258)
        }
        // Yükseklik çentik payı (~38 pt) sabit kalır, geri kalanı ölçeklenir
        return CGSize(width: (base.width * scale).rounded(), height: (38 + (base.height - 38) * scale).rounded())
    }
    /// Kapalı şeklin toplam genişliği (omuzlar dahil; görünen gövde çentiği tam örter)
    /// İki kanat da büyük olanın genişliğinde: kamera ortada kalır
    var wingWidth: CGFloat { max(leftWingWidth, rightWingWidth) }
    var collapsedSize: CGSize {
        CGSize(width: notchWidth + wingWidth * 2 + collapsedShoulder * 2, height: notchHeight)
    }

    /// Cihaz bildiriminde her kanadın genişliği
    static let peekWing: CGFloat = 112
    /// Ses/parlaklık göstergesinin çentik altındaki şerit yüksekliği
    static let hudStrip: CGFloat = 28
    var devicePeekWing: CGFloat { max(wingWidth, Self.peekWing) }
    /// Göz atma durumundaki şekil boyutu; yoksa nil
    var peekSize: CGSize? {
        guard let peek else { return nil }
        switch peek {
        case .device:
            return CGSize(width: notchWidth + devicePeekWing * 2 + collapsedShoulder * 2, height: notchHeight)
        case .hud:
            return CGSize(width: max(300, collapsedSize.width), height: notchHeight + Self.hudStrip)
        case .notification:
            return CGSize(width: max(440, collapsedSize.width), height: notchHeight + 50)
        case .screenshot:
            return CGSize(width: max(440, collapsedSize.width), height: notchHeight + 58)
        case .note:
            return CGSize(width: max(460, collapsedSize.width),
                          height: notchHeight + 54 + CGFloat(min(2, noteRecentCount)) * 17)
        }
    }

    /// Şu anki şekil boyutu ve yarıçapları
    var shapeSize: CGSize {
        if expanded { return expandedSize }
        if let p = peekSize { return p }
        let c = collapsedSize
        return hovering ? CGSize(width: c.width * 1.06, height: c.height) : c
    }
    var topRadius: CGFloat { expanded ? expandedShoulder : collapsedShoulder }
    var bottomRadius: CGFloat {
        if expanded {
            switch panelSize {
            case "compact": return (cornerRadius * 0.85).rounded()
            case "wide": return (cornerRadius * 1.1).rounded()
            default: return cornerRadius
            }
        }
        if let peek {
            if case .notification = peek { return (22 * radiusK).rounded() }
            if case .note = peek { return (22 * radiusK).rounded() }
            if case .screenshot = peek { return (22 * radiusK).rounded() }
            return ((peek.isHUD ? 16 : 12) * radiusK).rounded()
        }
        return ((hovering ? 14 : 10) * radiusK).rounded()
    }
}

@MainActor
final class NotchController {
    private let state: AppState
    private let model = NotchModel()
    private var panel: NotchPanel?
    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var visibilityTimer: Timer?
    private var insideSince: Date?
    private var outsideSince: Date?
    private var observers: [Any] = []
    private var bag = Set<AnyCancellable>()
    private var hiddenForFullscreen = false
    private var hiddenForRule = false       // ön plandaki uygulamanın kuralı "hidden"
    private var isHidden: Bool { hiddenForFullscreen || hiddenForRule }
    private var pinnedUntil: Date?        // export otomatik açılması gibi geçici açık tutma
    private var pinnedByMenuBar = false   // menü çubuğu simgesiyle açıldı: imleç girince olağan kurallar
    private var peekTimer: Timer?           // yalnız bir göz atma görünürken kurulu
    private var noteHotKey: GlobalHotKey?
    private var noteKeyMonitor: Any?
    private var noteResignObserver: Any?
    private var notePreviousApp: NSRunningApplication?
    /// Not kapandıktan sonra imleç çıkana kadar üzerine gelince açılma yok
    private var suppressHoverOpen = false
    private var noteActive: Bool { model.peek?.isNote == true }

    // Dosya rafı sürüklemesi
    private let dragTracker = ShelfDragTracker()
    private let dropHandler = NotchDropHandler()
    private var dragInsideSince: Date?
    private var dragOutsideSince: Date?
    private var dragReleasedAt: Date?
    /// Notch'u sürükleme açtı (bitince geri kapanır)
    private var dragOpened = false
    /// Raf döşemesinden dışarı sürükleme sürüyor
    private var ownDragOut = false
    /// Ekran görüntüsü göz atmasından sürükleme sürüyor (göz atma kapanmaz)
    private var peekDragging = false

    private var settings: Settings { state.settings }

    init(state: AppState) { self.state = state }

    func show() {
        applySettings()
        rebuild()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild() } })

        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVisibility(delayed: true) }
            })
        }
        // Yedek: bildirim kaçarsa ya da pencere listesi geç güncellenirse takılı kalan durumu düzelt
        let safety = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshVisibility(delayed: false) }
        }
        RunLoop.main.add(safety, forMode: .common)
        visibilityTimer = safety

        // Fare konumunu saniyede 30 kez oku: olay gelmese de (ör. imleç ekranın üst kenarına
        // dayandığında) zamanlama tutarlı olsun. Yalnız konum okuma; maliyeti çok düşük.
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        settings.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.applySettings() }
            .store(in: &bag)

        // Export başlayınca kısa süre otomatik aç
        state.export.$job
            .map { $0 != nil }
            .removeDuplicates()
            .sink { [weak self] running in
                guard let self, running, self.settings.exportMode, self.settings.exportAutoExpand else { return }
                self.pinnedUntil = Date().addingTimeInterval(4)
                self.setExpanded(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in
                    MainActor.assumeIsolated { self?.pinnedUntil = nil }
                }
            }
            .store(in: &bag)

        // Tıklama modunda: kapalı notch'a tıklanınca aç
        model.onTap = { [weak self] in self?.setExpanded(true) }
        model.onQuickNote = { [weak self] in self?.openQuickNote() }
        model.noteDraft.submit = { [weak self] in self?.submitQuickNote() }
        model.onShelfDrag = { [weak self] began in self?.shelfDragOut(began) }
        model.onPeekDrag = { [weak self] began in self?.peekDrag(began) }
        model.onDismissPeek = { [weak self] in self?.dismissPeek() }
        dropHandler.accepts = { [weak self] in
            guard let self else { return false }
            return self.settings.shelfEnabled && self.model.dragging && !self.isHidden
        }
        dropHandler.zoneChanged = { [weak self] zone in
            guard let self, self.model.dropZone != zone else { return }
            self.model.dropZone = zone
        }
        dropHandler.perform = { [weak self] urls, zone in
            MainActor.assumeIsolated { self?.handleDrop(urls, zone) ?? false }
        }

        // Cihaz bağlandı/ayrıldı → kanatlar kısa süre genişler
        state.devices.$lastEvent
            .compactMap { $0 }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] e in MainActor.assumeIsolated { self?.handleDeviceEvent(e) } }
            .store(in: &bag)
        // Ses/parlaklık değişti → notch biraz aşağı uzar
        // Yeni ekran görüntüsü rafa eklendi → notch ~4 sn aşağı uzar (en sonuncusu görünür)
        state.screenshots.$latest
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] e in MainActor.assumeIsolated { self?.handleScreenshot(e) } }
            .store(in: &bag)
        // Bildirim geldi → notch kısa süre aşağı uzar
        state.notifications.$latest
            .compactMap { $0 }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in MainActor.assumeIsolated { self?.handleNotification(n) } }
            .store(in: &bag)
        state.controls.$lastHUD
            .compactMap { $0 }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] e in MainActor.assumeIsolated { self?.handleHUD(e) } }
            .store(in: &bag)

        // Kanat içeriği verilere bağlı (ör. hava verisi yokken hava gizli): servisler değişince
        // görünen öğeleri yeniden hesapla. Değer aynıysa model yayın yapmaz.
        model.battery.start()
        model.ambience.start(state: state, expanded: model.$expanded.eraseToAnyPublisher())
        let sources: [AnyPublisher<Void, Never>] = [
            state.system.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.nowPlaying.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.calendar.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.weather.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.export.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            model.battery.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.privacy.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.clipboard.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.notifications.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.shelf.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(sources)
            .debounce(for: .milliseconds(60), scheduler: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.updateWings() } }
            .store(in: &bag)
    }

    private func applySettings() {
        if model.panelSize != settings.panelSize { model.panelSize = settings.panelSize }
        if NotchScale.text != settings.notchScale { NotchScale.text = settings.notchScale }
        if model.scale != settings.notchScale { model.scale = settings.notchScale }
        let corner = CGFloat(min(48, max(20, settings.notchCornerRadius)))
        let shoulder = CGFloat(min(22, max(6, settings.notchShoulder)))
        let wingScale = CGFloat(min(1.4, max(0.7, settings.collapsedWingScale)))
        let card = min(0.20, max(0.04, settings.cardOpacity))
        let rounded = settings.fontDesign == "rounded"
        if model.cornerRadius != corner || model.shoulder != shoulder {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
                model.cornerRadius = corner
                model.shoulder = shoulder
            }
        }
        if model.wingScale != wingScale { model.wingScale = wingScale }
        if model.shadow != settings.notchShadow { model.shadow = settings.notchShadow }
        if model.cardOpacity != card { model.cardOpacity = card }
        if model.fontRounded != rounded { model.fontRounded = rounded }
        updateAppRule()
        updateWings()
        updateFullscreenVisibility()
        updateNoteHotKey()
        updateShelfDrag()
    }

    // MARK: Uygulama kuralları

    /// Ön plandaki uygulamanın kuralını uygula: "hidden" notch'u gizler, "minimal" kanatları boşaltıp
    /// üzerine gelince açılmayı kapatır, "export" export odağı. Kuralsız uygulamaya geçince geri döner.
    private func updateAppRule() {
        let rules = settings.appRules
        var rule: String?
        if !rules.isEmpty, let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            rule = rules[id]
        }
        let mode: String? = (rule == "minimal" || rule == "export") ? rule : nil
        let hide = rule == "hidden"
        if model.appMode != mode {
            model.appMode = mode
            updateWings()
        }
        if hide != hiddenForRule {
            hiddenForRule = hide
            applyVisibility()
        }
    }

    /// Space/uygulama değişiminde görünürlüğü yeniden değerlendir. Bildirim geldiği anda pencere listesi
    /// çoğu zaman hâlâ ESKİ Space'i gösterir (kök neden: bayrak yanlış kalıyordu); bu yüzden
    /// 0,3 sn ve 1 sn sonra tekrar bakılır.
    private func refreshVisibility(delayed: Bool) {
        updateAppRule()
        updateFullscreenVisibility()
        if !isHidden, let panel, !panel.isVisible || !panel.collectionBehavior.contains(.canJoinAllSpaces) {
            applyVisibility()
        }
        guard delayed else { return }
        for delay in [0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated { self?.refreshVisibility(delayed: false) }
            }
        }
    }

    private func applyVisibility() {
        if isHidden {
            if model.dragging { endDrag(collapse: false) }
            dismissPeek()
            if model.expanded { pinnedUntil = nil; setExpanded(false) }
            panel?.orderOut(nil)
        } else {
            panel?.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel?.orderFrontRegardless()
        }
    }

    // MARK: Kanatlar

    /// Görünen öğeleri ve kanat genişliklerini hesapla; yalnız değişeni yaz.
    private func updateWings() {
        let now = Date()
        let k = model.wingScale
        let battery = model.battery
        let exportActive = WingLayout.exportVisible(state: state, now: now)

        var left: [String]
        var right: [String]
        var titleWidth: CGFloat = 0
        var artistWidth: CGFloat = 0
        if exportActive {
            // Bağlama göre: export her şeyin önünde (solda yüzde, sağda kalan süre)
            left = ["ctxExport"]
            right = state.export.job?.remaining != nil ? ["ctxExportTime"] : WingLayout.contextRight(state, battery: battery)
        } else if WingLayout.musicLive(state) {
            // Canlı etkinlik: solda kapak, sağda ses dalgası
            // Ayar açıksa kapağın yanında kayan "Başlık · Sanatçı"
            if settings.musicTitleInNotch, let t = state.nowPlaying.track {
                left = ["artwork", "musicTitle"]
                titleWidth = WingLayout.musicTitleBox(t)
            } else {
                left = ["artwork"]
            }
            // Sağ kanat: sanatçı + ses dalgası (sol kanattaki şarkı adıyla dengeli dolar)
            if settings.musicTitleInNotch, let t = state.nowPlaying.track, WingLayout.musicArtistBox(t) > 0 {
                right = ["musicArtist", "music"]
                artistWidth = WingLayout.musicArtistBox(t)
            } else {
                right = ["music"]
            }
        } else {
            // Bağlama göre: her kanatta tek öğe (uyarı / saat; yeni pano / bildirim / hava / pil)
            left = WingLayout.contextLeft(state)
            right = WingLayout.contextRight(state, battery: battery)
        }

        switch model.appMode {
        case "minimal":
            // İnce notch: kanatlarda öğe yok
            left = []; right = []; titleWidth = 0; artistWidth = 0
        case "export":
            // Export odağı: iş sürüyorsa sağ kanatta export durumu önde
            if state.export.job != nil, !right.contains("export"), !left.contains("ctxExport") {
                if WingLayout.musicLive(state) { right = ["export"]; artistWidth = 0 }
                else { right = ["export"] + right }
            }
        default: break
        }

        let lw = WingLayout.wingWidth(left.filter { $0 != "musicTitle" },
                                      slot: titleWidth > 0 ? titleWidth : nil, scale: k)
        var rw = WingLayout.wingWidth(right.filter { $0 != "musicArtist" },
                                      slot: artistWidth > 0 ? artistWidth : nil, scale: k)
        // Kamera/mikrofon noktaları her modda sağ kanadın ucunda (minimal dahil)
        let dots = (state.privacy.cameraInUse ? 1 : 0) + (state.privacy.micInUse ? 1 : 0)
        if dots > 0 { rw += PrivacyDots.extraWidth(dots) }

        let spring = Animation.spring(response: 0.3, dampingFraction: 0.9)
        // Başlık girip çıkarken öğe değişimi de genişlikle aynı yayla akar
        let titleToggled = model.leftItems.contains("musicTitle") != left.contains("musicTitle")
        // Öğe değişimi 0,25 sn çapraz geçiş
        let itemAnim: Animation = titleToggled ? spring : .easeInOut(duration: 0.25)
        withAnimation(itemAnim) {
            if model.leftItems != left { model.leftItems = left }
            if model.rightItems != right { model.rightItems = right }
        }
        if model.privacyDots != dots { withAnimation(.easeInOut(duration: 0.25)) { model.privacyDots = dots } }
        if model.leftWingWidth != lw || model.rightWingWidth != rw || model.musicTitleWidth != titleWidth
            || model.musicArtistWidth != artistWidth {
            withAnimation(spring) {
                model.leftWingWidth = lw
                model.rightWingWidth = rw
                if model.musicTitleWidth != titleWidth { model.musicTitleWidth = titleWidth }
                if model.musicArtistWidth != artistWidth { model.musicArtistWidth = artistWidth }
            }
        }
    }

    /// Çentikli ekranı (yoksa ana ekranı) bul.
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    }

    private func rebuild() {
        guard let screen = targetScreen() else { return }
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            model.notchWidth = screen.frame.width - left.width - right.width
            model.notchHeight = screen.safeAreaInsets.top
        } else {
            // Çentiksiz ekran: menü çubuğu yüksekliğinde sanal bir hap
            model.notchWidth = 160
            model.notchHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        }
        let size = model.maxSize
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel == nil {
            let p = NotchPanel(frame: frame)
            let host = FirstMouseHostingView(rootView: NotchRootView(model: model, state: state))
            host.frame = NSRect(origin: .zero, size: frame.size)
            host.autoresizingMask = [.width, .height]
            host.sizingOptions = []   // pencere boyutunu biz yönetiyoruz; her güncellemede yeniden ölçmesin
            host.dropHandler = dropHandler
            p.contentView = host
            panel = p
        }
        panel?.setFrame(frame, display: true)
        if !isHidden { panel?.orderFrontRegardless() }
    }

    // MARK: Göz atma

    private func handleDeviceEvent(_ e: DeviceEvent) {
        guard settings.deviceBanner, !model.expanded, !isHidden,
              abs(Date().timeIntervalSince(e.date)) < 2 else { return }
        showPeek(.device(e), for: 3)
    }

    private func handleHUD(_ e: HUDEvent) {
        guard e.kind == .volume ? settings.hudVolume : settings.hudBrightness,
              !model.expanded, !isHidden,
              abs(Date().timeIntervalSince(e.date)) < 2 else { return }
        showPeek(.hud(e), for: 1.5)
    }

    /// cove://ac bağlantısı: notch'u birkaç saniye açık tutar (kısayol ve görsel test için)
    func openTemporarily(seconds: Double = 8) {
        pinnedUntil = Date().addingTimeInterval(seconds)
        setExpanded(true)
    }

    /// Menü çubuğu simgesi: açıksa kapatır; kapalıysa açar. İmleç hiç girmezse 6 sn sonra kapanır,
    /// girerse sabitleme kalkar ve çıkınca olağan kapanma gecikmesi uygulanır.
    func toggleFromMenuBar() {
        if model.expanded {
            pinnedUntil = nil; pinnedByMenuBar = false
            setExpanded(false)
        } else {
            guard !isHidden else { return }
            pinnedUntil = Date().addingTimeInterval(6); pinnedByMenuBar = true
            setExpanded(true)
        }
    }

    private func handleScreenshot(_ e: ScreenshotEvent) {
        guard settings.shelfEnabled, settings.screenshotsToShelf, !model.expanded, !isHidden else { return }
        showPeek(.screenshot(e), for: 4)
    }

    /// Göz atmadan dışarı sürükleme: bitene kadar göz atma kapanmaz, raf bırakma bölmeleri açılmaz.
    private func peekDrag(_ began: Bool) {
        peekDragging = began
        ownDragOut = began
        if !began { dragTracker.reset() }
    }

    private func handleNotification(_ n: MirroredNotification) {
        guard settings.notifyEnabled, !model.expanded, !isHidden,
              abs(Date().timeIntervalSince(n.date)) < 5 else { return }
        showPeek(.notification(n), for: max(2, settings.notifySeconds))
    }

    /// Göz atmayı göster ya da (aynı türdeyse) yalnız değerini güncelle; süreyi baştan başlat.
    private func showPeek(_ peek: NotchPeek, for seconds: Double) {
        if noteActive { return }   // yazı sürerken başka göz atma araya girmez
        if let current = model.peek, current.key == peek.key {
            model.peek = peek   // ardışık ses tuşları: şekil yerinde kalır, yalnız değer değişir
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { model.peek = peek }
        }
        schedulePeekDismiss(after: seconds)
    }

    private func schedulePeekDismiss(after seconds: Double) {
        peekTimer?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.peekTimerFired() }
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        peekTimer = t
    }

    private func peekTimerFired() {
        peekTimer = nil
        guard model.peek != nil, !model.expanded, !noteActive else { return }
        if peekDragging { schedulePeekDismiss(after: 0.5); return }
        // İmleç üzerindeyse kapatma; olağan açılma akışı devralır
        if insideSince != nil { schedulePeekDismiss(after: 0.5); return }
        dismissPeek()
    }

    private func dismissPeek() {
        peekTimer?.invalidate(); peekTimer = nil
        if noteActive { endQuickNote(restoreFocus: true); return }
        guard model.peek != nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.98)) {
            model.peek = nil
            model.hovering = false
        }
    }

    // MARK: Tam ekran

    /// Ön plandaki uygulama çentikli ekranda tam ekransa notch'u gizle.
    private func updateFullscreenVisibility() {
        guard let screen = targetScreen() else { return }
        var hide = false
        if settings.hideInFullscreen, let front = NSWorkspace.shared.frontmostApplication {
            let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
            // CG koordinatları: sol üst köşe orijin; ana ekran yüksekliğine göre çevir
            let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let cgScreen = CGRect(x: screen.frame.minX, y: primaryH - screen.frame.maxY,
                                  width: screen.frame.width, height: screen.frame.height)
            hide = list.contains { w in
                guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                      (w[kCGWindowLayer as String] as? Int) == 0,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
                let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
                return r.equalTo(cgScreen)
            }
            // Pencere ekranı kaplıyor olabilir (kenarlıksız/zoom pencere) ama menü çubuğu görünüyorsa
            // gerçek tam ekran değildir: gizleme.
            if hide {
                let menuBarShown = screen.visibleFrame.maxY < screen.frame.maxY - 1 || list.contains { w in
                    guard (w[kCGWindowLayer as String] as? Int) == 24,
                          let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
                    let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
                    return r.intersects(cgScreen) && r.minY < cgScreen.minY + 1
                }
                if menuBarShown { hide = false }
            }
        }
        guard hide != hiddenForFullscreen else { return }
        hiddenForFullscreen = hide
        applyVisibility()
    }

    // MARK: Fare

    private func rect(width: CGFloat, height: CGFloat, on screen: NSScreen, slack: CGFloat = 0) -> NSRect {
        NSRect(x: screen.frame.midX - width / 2 - slack, y: screen.frame.maxY - height - slack,
               width: width + slack * 2, height: height + slack)
    }

    /// Fare konumuna göre paneli tıklanabilir yap; açma/kapamayı bekleme süresine göre yap.
    /// Kapalıyken yalnız "tetik alanı" fareyi yakalar; geri kalan her yer alttaki menü çubuğuna geçer.
    private func tick() {
        guard let panel, !isHidden, let screen = panel.screen ?? targetScreen() else { return }
        let p = NSEvent.mouseLocation
        if handleFileDrag(panel: panel, screen: screen, at: p) { return }
        let inside: Bool
        if model.expanded {
            let s = model.expandedSize
            inside = rect(width: s.width, height: s.height, on: screen, slack: 8).contains(p)
        } else if let peek = model.peekSize {
            // Göz atma görünürken tetik alanı göz atma şeklinin tamamı
            var r = rect(width: peek.width, height: peek.height, on: screen, slack: 2)
            r.size.height += 1
            inside = r.contains(p)
        } else {
            // Tetik alanı = çizilen siyah şeklin tamamı (kanatlar + omuzlar; hover büyümesi dahil).
            // Yalnız kullanıcı "kanatlar geçirsin" seçtiyse donanım çentiğiyle sınırlı.
            let trigger = settings.wingsPassThrough
                ? CGSize(width: model.notchWidth, height: model.notchHeight)
                : model.shapeSize
            // Yanlarda ve altta 2 pt, üst kenarda 1 pt pay (imleç ekranın en tepesine dayandığında da sayılsın)
            var r = rect(width: trigger.width, height: trigger.height, on: screen, slack: 2)
            r.size.height += 1
            inside = r.contains(p)
        }
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        // Açılma beklenirken (tıklama modunda: üzerindeyken) şekil hafifçe büyür
        let holdPeek = noteActive || model.peek?.isScreenshot == true   // düğmeleri olan göz atmalar hover ile açılmaz
        let wantHover = !model.expanded && inside && !holdPeek
        if wantHover != model.hovering {
            withAnimation(NotchMotion.breathe) { model.hovering = wantHover }
        }

        let now = Date()
        if !inside { suppressHoverOpen = false }
        if inside { outsideSince = nil; if insideSince == nil { insideSince = now } }
        else { insideSince = nil; if outsideSince == nil { outsideSince = now } }

        if model.expanded {
            if inside, pinnedByMenuBar { pinnedUntil = nil; pinnedByMenuBar = false }
            if let until = pinnedUntil, until > now { return }   // export için geçici açık
            if let o = outsideSince, now.timeIntervalSince(o) >= settings.closeDelay { setExpanded(false) }
        } else if settings.openMode == "hover", model.appMode != "minimal", !holdPeek, !suppressHoverOpen,
                  let i = insideSince, now.timeIntervalSince(i) >= settings.openDelay {
            setExpanded(true)
        }
    }

    private func setExpanded(_ open: Bool) {
        guard open != model.expanded else { return }
        if open && settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let speed = settings.animationSpeed
        if open { peekTimer?.invalidate(); peekTimer = nil }
        if open, noteActive { endQuickNote(restoreFocus: true, animated: false) }
        // Export odağı: export sürüyorsa export bölümünün önde olduğu Ana düzende aç
        // Yasir: her açılışta Ana sekmeyle açılsın (son kalınan sekme hatırlanmasın)
        if open { model.tab = .home }
        withAnimation(open ? NotchMotion.expand(speed) : NotchMotion.collapse(speed)) {
            model.expanded = open
            model.hovering = false
            if open { model.peek = nil }   // açık notch göz atmaya üstün gelir
        }
        if !open { panel?.ignoresMouseEvents = true; pinnedByMenuBar = false }
        insideSince = nil; outsideSince = nil
    }

    // MARK: Dosya rafı sürüklemesi

    /// Raf açıksa global fare izleyicilerini kur, kapalıysa kaldır; kapanırken bölme ekranını bitir.
    private func updateShelfDrag() {
        if settings.shelfEnabled {
            if !dragTracker.isRunning { dragTracker.start() }
        } else {
            dragTracker.stop()
            if model.dragging { endDrag(collapse: true) }
            if model.tab == .shelf { model.tab = .home }
        }
    }

    /// Raf döşemesinden dışarı sürükleme: bitene kadar notch açık kalır.
    private func shelfDragOut(_ began: Bool) {
        if began {
            ownDragOut = true
            pinnedUntil = .distantFuture
        } else if ownDragOut {
            ownDragOut = false
            pinnedUntil = Date().addingTimeInterval(0.3)
            dragTracker.reset()
        }
    }

    /// Her 30 Hz adımında: başka uygulamadan dosya sürükleniyorsa yönet; true = olağan fare mantığı atlanır.
    private func handleFileDrag(panel: NotchPanel, screen: NSScreen, at p: NSPoint) -> Bool {
        let leftDown = NSEvent.pressedMouseButtons & 1 != 0
        if ownDragOut {
            // Dışarı sürükleme bitti ama geri çağrı gelmediyse takılı kalmasın
            if !leftDown { shelfDragOut(false) }
            return false
        }
        guard settings.shelfEnabled, dragTracker.filesInFlight, !noteActive else {
            if model.dragging { endDrag(collapse: true) }
            return false
        }
        let now = Date()
        // Bırakıldı ama bırakma bize gelmedi (başka yere bırakıldı/iptal): kısa bekleyip bitir
        if leftDown { dragReleasedAt = nil }
        else {
            if dragReleasedAt == nil { dragReleasedAt = now }
            if now.timeIntervalSince(dragReleasedAt ?? now) > 0.5 { endDrag(collapse: true); return false }
        }

        let r: NSRect
        if model.expanded {
            let s = model.expandedSize
            r = rect(width: s.width, height: s.height, on: screen, slack: 8)
        } else {
            let s = model.shapeSize
            r = rect(width: max(s.width, model.notchWidth + 80), height: s.height, on: screen, slack: 8)
        }
        let inside = r.contains(p)
        // Panel yalnız imleç üstündeyken sürüklemeyi alır; dışarıda alttaki pencerelere geçirir
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        if inside {
            dragOutsideSince = nil
            if dragInsideSince == nil { dragInsideSince = now }
            if !model.dragging, now.timeIntervalSince(dragInsideSince ?? now) >= 0.12 { beginDrag() }
            return true
        }
        dragInsideSince = nil
        guard model.dragging else { return false }
        if dragOutsideSince == nil { dragOutsideSince = now }
        if now.timeIntervalSince(dragOutsideSince ?? now) >= 0.35 { endDrag(collapse: true) }
        return true
    }

    private func beginDrag() {
        pinnedUntil = nil; pinnedByMenuBar = false
        if model.expanded {
            dragOpened = false
            withAnimation(.easeInOut(duration: 0.18)) { model.dragging = true; model.dropZone = nil }
        } else {
            dragOpened = true
            model.dragging = true; model.dropZone = nil
            setExpanded(true)
        }
    }

    /// Bölme ekranını bitir. `collapse`: notch'u sürükleme açtıysa geri kapat.
    private func endDrag(collapse: Bool) {
        if NSEvent.pressedMouseButtons & 1 != 0 { dragTracker.pause() } else { dragTracker.reset() }
        dragInsideSince = nil; dragOutsideSince = nil; dragReleasedAt = nil
        if model.dragging || model.dropZone != nil {
            withAnimation(.easeInOut(duration: 0.18)) { model.dragging = false; model.dropZone = nil }
        }
        guard dragOpened else { return }
        dragOpened = false
        if collapse && model.expanded {
            suppressHoverOpen = true   // imleç hâlâ üstündeyse hemen yeniden açılmasın
            setExpanded(false)
        }
    }

    /// Dosyalar bir bölmeye bırakıldı.
    private func handleDrop(_ urls: [URL], _ zone: ShelfDropZone) -> Bool {
        guard settings.shelfEnabled, model.dragging else { return false }
        switch zone {
        case .shelf:
            state.shelf.add(urls)
            dragOpened = false   // raf sekmesinde açık kalsın
            endDrag(collapse: false)
            withAnimation(NotchMotion.tab(settings.animationSpeed)) { model.tab = .shelf }
            pinnedUntil = Date().addingTimeInterval(3)
        case .airdrop:
            endDrag(collapse: true)
            ShelfActions.airDrop(urls)
        }
        return true
    }

    // MARK: Hızlı not

    /// ⌥N kısayolu ayar açıkken kayıtlı (Carbon; izin gerekmez)
    private func updateNoteHotKey() {
        if settings.quickNoteHotkey {
            if noteHotKey == nil {
                noteHotKey = GlobalHotKey(id: 1, keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(optionKey)) { [weak self] in
                    self?.toggleQuickNote()
                }
            }
            noteHotKey?.register()
        } else {
            noteHotKey?.unregister()
        }
    }

    private func toggleQuickNote() {
        if noteActive { endQuickNote(restoreFocus: true) } else { openQuickNote() }
    }

    /// Not göz atmasını aç: panel yalnız bu sürede anahtar pencere olabilir, uygulama öne gelir.
    func openQuickNote() {
        guard !isHidden, let panel else { return }
        if noteActive { model.noteDraft.focusToken &+= 1; return }
        peekTimer?.invalidate(); peekTimer = nil
        pinnedUntil = nil; pinnedByMenuBar = false
        let draft = model.noteDraft
        draft.text = ""; draft.saved = false; draft.error = nil
        state.quickNotes.loadToday()
        model.noteRecentCount = min(2, state.quickNotes.recent.count)

        let front = NSWorkspace.shared.frontmostApplication
        notePreviousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        let wasExpanded = model.expanded
        withAnimation(wasExpanded ? NotchMotion.collapse(settings.animationSpeed) : .spring(response: 0.35, dampingFraction: 0.8)) {
            model.expanded = false
            model.hovering = false
            model.peek = .note
        }
        insideSince = nil; outsideSince = nil
        panel.allowKey = true
        panel.ignoresMouseEvents = false
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        draft.focusToken &+= 1

        if noteKeyMonitor == nil {
            noteKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, self.noteActive, e.keyCode == UInt16(kVK_Escape) else { return e }
                self.endQuickNote(restoreFocus: true)
                return nil
            }
        }
        if noteResignObserver == nil {
            // Başka yere tıklandı: notu bırak (odak zaten oraya gitti)
            noteResignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.noteActive, !self.model.noteDraft.saved else { return }
                    self.endQuickNote(restoreFocus: false)
                }
            }
        }
    }

    private func submitQuickNote() {
        let draft = model.noteDraft
        guard noteActive, !draft.saved else { return }
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { endQuickNote(restoreFocus: true); return }
        if let err = state.quickNotes.add(text) {
            draft.error = err
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) { draft.saved = true; draft.error = nil }
        // Odağı hemen geri ver; onay 1 sn görünür, sonra notch kapanır
        releaseNoteFocus(restoreFocus: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.noteActive, self.model.noteDraft.saved else { return }
                self.endQuickNote(restoreFocus: false)
            }
        }
    }

    /// Notu kapat; odak ve "anahtar olamaz" davranışı geri gelir.
    private func endQuickNote(restoreFocus: Bool, animated: Bool = true) {
        releaseNoteFocus(restoreFocus: restoreFocus)
        guard noteActive else { return }
        suppressHoverOpen = true
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.98)) { model.peek = nil; model.hovering = false }
        } else {
            model.peek = nil; model.hovering = false
        }
        model.noteDraft.text = ""
    }

    private func releaseNoteFocus(restoreFocus: Bool) {
        if let m = noteKeyMonitor { NSEvent.removeMonitor(m); noteKeyMonitor = nil }
        if let o = noteResignObserver { NotificationCenter.default.removeObserver(o); noteResignObserver = nil }
        guard let panel else { return }
        let wasKey = panel.isKeyWindow
        panel.allowKey = false
        if restoreFocus, wasKey || NSApp.isActive {
            // Önceki uygulamaya dön; yoksa (ve kendi penceremiz açık değilse) etkinliği bırak.
            // NSApp.hide kullanılmaz: notch panelini de gizlerdi.
            if let app = notePreviousApp, !app.isTerminated { app.activate() }
            else if !otherAppWindowsVisible() { NSApp.deactivate() }
        }
        notePreviousApp = nil
        panel.orderFrontRegardless()
    }

    /// Ayarlar / temizlik gibi kendi pencerelerimizden biri açık mı (o zaman uygulamayı gizleme)
    private func otherAppWindowsVisible() -> Bool {
        NSApp.windows.contains { $0 !== panel && $0.isVisible && !($0 is NSPanel) }
    }
}
