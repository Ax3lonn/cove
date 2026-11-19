import AppKit
import SwiftUI
import Combine
import CoveSystem
import CoveMedia

/// Cove simgesi: sol tık denetim masasını açar (ayarda "notch'u açsın" seçiliyse notch'u açıp kapatır),
/// sağ tık yerel menü.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let state: AppState
    private let toggleNotch: () -> Void
    private var settings: Settings { state.settings }

    private var mainItem: NSStatusItem?

    private var popover: NSPopover?
    private var lastClose: Date?
    private let popoverShown = CurrentValueSubject<Bool, Never>(false)

    let ambience = NotchAmbience()
    private var bag = Set<AnyCancellable>()

    init(state: AppState, toggleNotch: @escaping () -> Void) {
        self.state = state
        self.toggleNotch = toggleNotch
    }

    func show() {
        ambience.start(state: state, expanded: popoverShown.eraseToAnyPublisher())
        buildMainItem()

        // Cove simgesi ayardan; değişince yerinde güncellenir
        settings.$menuBarIcon
            .removeDuplicates()
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] name in
                guard let self, let b = self.mainItem?.button else { return }
                b.image = Self.mainImage(name)
            }
            .store(in: &bag)
    }

    // MARK: Simgeyi kur

    /// Ana simge: ayardaki SF Symbol; geçersizse varsayılan
    private static func mainImage(_ name: String) -> NSImage? {
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Cove")
            ?? NSImage(systemSymbolName: "circle.hexagongrid", accessibilityDescription: "Cove")
        img?.isTemplate = true
        return img
    }

    private func buildMainItem() {
        // Konum macOS'un hatırladığı eski değerden gelmesin
        let d = UserDefaults.standard
        d.removeObject(forKey: "NSStatusItem Preferred Position cove.main")
        d.removeObject(forKey: "NSStatusItem Visible cove.main")

        let main = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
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
        togglePopover(from: sender)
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

    private func togglePopover(from sender: NSStatusBarButton) {
        // Geçici pencere fareye basılınca kapandı; aynı simgeye bırakılan tık yeniden açmasın
        if let last = lastClose, Date().timeIntervalSince(last) < 0.4 {
            lastClose = nil
            return
        }
        if let p = popover, p.isShown {
            closePopover(animated: true)
            return
        }
        showPopover(from: sender)
    }

    // MARK: Açılır pencere

    private func showPopover(from button: NSStatusBarButton) {
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        p.appearance = NSAppearance(named: .vibrantDark)
        p.delegate = self
        // Kişiselleştirme: yazı tipi tasarımı ve kart dolgusu notch'la aynı
        let styled = controlCenter()
            .fontDesign(settings.fontDesign == "rounded" ? .rounded : nil)
            .environment(\.notchCardOpacity, min(0.20, max(0.04, settings.cardOpacity)))
        let host = NSHostingController(rootView: styled)
        host.sizingOptions = [.preferredContentSize]
        p.contentViewController = host
        popover = p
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

    private func closePopover(animated: Bool) {
        guard let p = popover else { return }
        if animated { p.performClose(nil) } else { p.close() }
        popover = nil
        popoverShown.send(false)
    }

    func popoverWillClose(_ notification: Notification) {
        // Yalnız dışarı tıklamayla kapanışta (bizim kapatmamızda popover önce nil olur)
        guard let p = notification.object as? NSPopover, p === popover else { return }
        lastClose = Date()
    }

    func popoverDidClose(_ notification: Notification) {
        // Dışarı tıklanınca kapandı: içeriği bırak ki gizli görünümler servisleri dinlemesin
        guard let p = notification.object as? NSPopover else { return }
        p.contentViewController = nil
        if p === popover {
            popover = nil
            popoverShown.send(false)
        }
    }
}
