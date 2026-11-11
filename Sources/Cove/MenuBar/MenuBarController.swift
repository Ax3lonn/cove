import AppKit
import SwiftUI
import Combine
import CoveSystem
import CoveMedia

/// Menü çubuğundaki canlı simge türleri.
enum LiveItem: String, CaseIterable {
    case cpu, ram, music, battery

    var label: String {
        switch self {
        case .cpu: return "CPU"
        case .ram: return "RAM"
        case .music: return "Müzik"
        case .battery: return "Pil"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .ram: return "memorychip"
        case .music: return "music.note"
        case .battery: return "battery.75"
        }
    }

    var detail: String {
        switch self {
        case .cpu: return "İşlemci kullanımı yüzdesi"
        case .ram: return "Bellek kullanımı yüzdesi"
        case .music: return "Çalan şarkının adı"
        case .battery: return "Mac'in pil yüzdesi"
        }
    }
}

/// Cove simgesi: sol tık denetim masasını açar (ayarda "notch'u açsın" seçiliyse notch'u açıp kapatır),
/// sağ tık yerel menü. Canlı simgeler (varsayılan kapalı): her biri ayrı NSStatusItem; tıklayınca notch kartı dilinde küçük bir açılır pencere.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let state: AppState
    private let toggleNotch: () -> Void
    private var settings: Settings { state.settings }

    private var mainItem: NSStatusItem?
    private var liveItems: [LiveItem: NSStatusItem] = [:]
    private var builtOrder: [LiveItem]?
    private var lastSpec: [LiveItem: Spec] = [:]
    private var imageCache: [String: NSImage] = [:]

    private enum PopoverKind: Equatable {
        case live(LiveItem)
        case center
    }

    private var popover: NSPopover?
    private var popoverKind: PopoverKind?
    private var lastClose: (kind: PopoverKind, date: Date)?
    private let popoverShown = CurrentValueSubject<Bool, Never>(false)

    let battery = BatteryMonitor()
    let ambience = NotchAmbience()
    private var bag = Set<AnyCancellable>()

    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    init(state: AppState, toggleNotch: @escaping () -> Void) {
        self.state = state
        self.toggleNotch = toggleNotch
    }

    func show() {
        ambience.start(state: state, expanded: popoverShown.eraseToAnyPublisher())
        rebuildItems()

        // Ayarlardaki simge listesi değişince öğeleri baştan kur (sıra korunur)
        settings.$liveItems
            .removeDuplicates()
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildItems() }
            .store(in: &bag)

        // Cove simgesi ayardan; değişince yerinde güncellenir
        settings.$menuBarIcon
            .removeDuplicates()
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] name in
                guard let self, let b = self.mainItem?.button else { return }
                b.image = Self.mainImage(name)
            }
            .store(in: &bag)

        // Veriler: tek akışta birleştir, 500 ms sessizlik bekle, en çok 2 sn'de bir uygula
        let sources: [AnyPublisher<Void, Never>] = [
            state.system.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            state.nowPlaying.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            battery.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            settings.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(sources)
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .throttle(for: .seconds(2), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] in self?.refresh() }
            .store(in: &bag)
    }

    // MARK: Öğeleri kur

    /// Ana simge: ayardaki SF Symbol; geçersizse varsayılan
    private static func mainImage(_ name: String) -> NSImage? {
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Cove")
            ?? NSImage(systemSymbolName: "circle.hexagongrid", accessibilityDescription: "Cove")
        img?.isTemplate = true
        return img
    }

    private var wanted: [LiveItem] {
        var seen = Set<LiveItem>()
        return settings.liveItems.compactMap(LiveItem.init(rawValue:)).filter { seen.insert($0).inserted }
    }

    /// Cove simgesi ve canlı simgeler birlikte (yan yana) kurulur. Yeni öğe en sola eklendiği için
    /// önce ana simge, sonra canlı simgeler sondan başa kurulur: listedeki ilk öğe en solda durur.
    private func rebuildItems() {
        let order = wanted
        guard order != builtOrder else { refresh(); return }
        builtOrder = order
        closePopover(animated: false)

        let bar = NSStatusBar.system
        if let mainItem { bar.removeStatusItem(mainItem) }
        for item in liveItems.values { bar.removeStatusItem(item) }
        liveItems.removeAll()
        lastSpec.removeAll()

        // Sıra ayarlardan gelsin: macOS'un hatırladığı eski konumları temizle
        let d = UserDefaults.standard
        for name in ["cove.main"] + LiveItem.allCases.map({ "cove.live.\($0.rawValue)" }) {
            d.removeObject(forKey: "NSStatusItem Preferred Position \(name)")
            d.removeObject(forKey: "NSStatusItem Visible \(name)")
        }

        let main = bar.statusItem(withLength: NSStatusItem.squareLength)
        main.autosaveName = "cove.main"
        if let b = main.button {
            b.image = Self.mainImage(settings.menuBarIcon)
            b.target = self
            b.action = #selector(mainClicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.toolTip = "Cove"
        }
        main.isVisible = true
        mainItem = main

        for kind in order.reversed() {
            let item = bar.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "cove.live.\(kind.rawValue)"
            if let b = item.button {
                b.target = self
                b.action = #selector(liveClicked(_:))
                b.font = Self.font
                b.imagePosition = .imageLeading
                b.imageHugsTitle = true
                b.toolTip = kind.label
            }
            item.isVisible = false   // ilk değer gelince görünür olur
            liveItems[kind] = item
        }
        if order.contains(.battery) { battery.start() }
        refresh()
    }

    // MARK: Güncelle

    private struct Spec: Equatable {
        var symbol: String
        var text: String
        var tint: NSColor?        // simge + yazı (şablon simge)
        var symbolColor: NSColor? // yalnız simge (şablon değil)
        var visible: Bool
    }

    private func refresh() {
        for (kind, item) in liveItems {
            let spec = makeSpec(kind)
            guard spec != lastSpec[kind] else { continue }
            lastSpec[kind] = spec
            apply(spec, to: item)
        }
    }

    private func makeSpec(_ kind: LiveItem) -> Spec {
        switch kind {
        case .cpu:
            let f = state.system.cpuFraction
            return Spec(symbol: "cpu", text: "\(Int((f * 100).rounded()))", tint: levelTint(f, warnAt: settings.cpuWarn), symbolColor: nil, visible: true)
        case .ram:
            let f = state.system.memoryFraction
            return Spec(symbol: "memorychip", text: "\(Int((f * 100).rounded()))", tint: levelTint(f, warnAt: settings.ramWarn), symbolColor: nil, visible: true)
        case .music:
            guard settings.showMusic, let t = state.nowPlaying.track, settings.allows(t),
                  t.isPlaying || settings.liveMusicWhenPaused, !t.title.isEmpty else {
                return Spec(symbol: "music.note", text: "", tint: nil, symbolColor: nil, visible: false)
            }
            let title = t.title.count > 16 ? String(t.title.prefix(15)).trimmingCharacters(in: .whitespaces) + "…" : t.title
            return Spec(symbol: t.isPlaying ? "music.note" : "pause.fill", text: title, tint: nil, symbolColor: nil, visible: true)
        case .battery:
            guard let p = battery.percent else {
                return Spec(symbol: "battery.0", text: "", tint: nil, symbolColor: nil, visible: false)
            }
            let low = !battery.isCharging && p <= 20 && settings.statusColors
            return Spec(symbol: battery.symbol, text: "\(p)",
                        tint: low ? NSColor(p <= 10 ? Palette.crit : Palette.warn) : nil, symbolColor: nil, visible: true)
        }
    }

    private func levelTint(_ f: Double, warnAt: Double) -> NSColor? {
        guard settings.statusColors else { return nil }
        if f >= warnAt { return NSColor(Palette.crit) }
        if f >= warnAt - 0.15 { return NSColor(Palette.warn) }
        return nil
    }

    private func apply(_ spec: Spec, to item: NSStatusItem) {
        if item.isVisible != spec.visible { item.isVisible = spec.visible }
        guard spec.visible, let b = item.button else { return }
        b.image = image(spec.symbol, color: spec.symbolColor)
        b.title = spec.text.isEmpty ? "" : " " + spec.text
        b.contentTintColor = spec.tint
    }

    /// Menü çubuğu boyunda (13 pt, orta kalınlık) SF Symbol; renk verilmezse şablon (açık/koyu uyumlu).
    private func image(_ name: String, color: NSColor?) -> NSImage? {
        let key = "\(name)|\(color?.description ?? "t")"
        if let c = imageCache[key] { return c }
        var config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        if let color { config = config.applying(NSImage.SymbolConfiguration(paletteColors: [color])) }
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        img.isTemplate = color == nil
        imageCache[key] = img
        return img
    }

    // MARK: Tıklamalar

    @objc private func mainClicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        let wantsMenu = e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true
        if wantsMenu || settings.menuIconOpensNotch {
            closePopover(animated: false)
            if wantsMenu { showMenu() } else { toggleNotch() }
            return
        }
        togglePopover(.center, from: sender)
    }

    private func showMenu() {
        guard let mainItem else { return }
        let menu = NSMenu()
        let panel = NSMenuItem(title: "Kontrol paneli…", action: #selector(openPanel), keyEquivalent: ",")
        let cleaner = NSMenuItem(title: "Temizlik…", action: #selector(openCleaner), keyEquivalent: "")
        let quit = NSMenuItem(title: "Cove'dan çık", action: #selector(quit), keyEquivalent: "q")
        for i in [panel, cleaner, quit] { i.target = self }
        menu.addItem(panel)
        menu.addItem(cleaner)
        menu.addItem(.separator())
        menu.addItem(quit)
        mainItem.menu = menu
        mainItem.button?.performClick(nil)
        mainItem.menu = nil
    }

    @objc private func openPanel() { state.openSettings() }
    @objc private func openCleaner() { state.openCleaner() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func liveClicked(_ sender: NSStatusBarButton) {
        guard let kind = liveItems.first(where: { $0.value.button === sender })?.key else { return }
        togglePopover(.live(kind), from: sender)
    }

    private func togglePopover(_ kind: PopoverKind, from sender: NSStatusBarButton) {
        // Geçici pencere fareye basılınca kapandı; aynı simgeye bırakılan tık yeniden açmasın
        if let last = lastClose, last.kind == kind, Date().timeIntervalSince(last.date) < 0.4 {
            lastClose = nil
            return
        }
        if let p = popover, p.isShown {
            let same = popoverKind == kind
            closePopover(animated: same)
            if same { return }
        }
        showPopover(kind, from: sender)
    }

    // MARK: Açılır pencere

    private func showPopover(_ kind: PopoverKind, from button: NSStatusBarButton) {
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        p.appearance = NSAppearance(named: .vibrantDark)
        p.delegate = self
        let close: () -> Void = { [weak self] in self?.closePopover(animated: true) }
        let root: AnyView
        switch kind {
        case .live(let item): root = AnyView(content(for: item, close: close))
        case .center: root = AnyView(controlCenter())
        }
        // Kişiselleştirme: yazı tipi tasarımı ve kart dolgusu notch'la aynı
        let styled = AnyView(root
            .fontDesign(settings.fontDesign == "rounded" ? .rounded : nil)
            .environment(\.notchCardOpacity, min(0.20, max(0.04, settings.cardOpacity))))
        let host = NSHostingController(rootView: styled)
        host.sizingOptions = [.preferredContentSize]
        p.contentViewController = host
        popover = p
        popoverKind = kind
        popoverShown.send(true)
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        p.contentViewController?.view.window?.makeKey()
    }

    /// Denetim masası; pencere açan eylemler önce pencereyi kapatır.
    private func controlCenter() -> some View {
        let actions = MBControlCenterActions(
            toggleNotch: { [weak self] in self?.closePopover(animated: false); self?.toggleNotch() },
            openCleaner: { [weak self] in self?.closePopover(animated: false); self?.state.openCleaner() },
            openSettings: { [weak self] in self?.closePopover(animated: false); self?.state.openSettings() },
            quit: { NSApp.terminate(nil) })
        return MBControlCenterView(state: state, ambience: ambience, actions: actions)
    }

    @ViewBuilder
    private func content(for kind: LiveItem, close: @escaping () -> Void) -> some View {
        switch kind {
        case .cpu, .ram:
            MBSystemView(system: state.system, settings: settings, ambience: ambience, close: close)
        case .music:
            MBMusicView(player: state.nowPlaying, controls: state.controls, settings: settings, ambience: ambience)
        case .battery:
            MBBatteryView(battery: battery, devices: state.devices, ambience: ambience)
        }
    }

    private func closePopover(animated: Bool) {
        guard let p = popover else { return }
        if animated { p.performClose(nil) } else { p.close() }
        popover = nil
        popoverKind = nil
        popoverShown.send(false)
    }

    func popoverWillClose(_ notification: Notification) {
        // Yalnız dışarı tıklamayla kapanışta (bizim kapatmamızda popover önce nil olur)
        guard let p = notification.object as? NSPopover, p === popover, let k = popoverKind else { return }
        lastClose = (k, Date())
    }

    func popoverDidClose(_ notification: Notification) {
        // Dışarı tıklanınca kapandı: içeriği bırak ki gizli görünümler servisleri dinlemesin
        guard let p = notification.object as? NSPopover else { return }
        p.contentViewController = nil
        if p === popover {
            popover = nil
            popoverKind = nil
            popoverShown.send(false)
        }
    }
}
