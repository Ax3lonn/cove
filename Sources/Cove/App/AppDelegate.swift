import AppKit
import SwiftUI
import CoveCleaner

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var notch: NotchController?
    private var menuBar: MenuBarController?
    private var cleanerWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var closeObserver: Any?
    private var cleanerCloseObserver: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.openCleaner = { [weak self] in self?.showCleaner() }
        state.openSettings = { [weak self] in self?.showSettings() }
        state.start()
        CPThemeScheduler.shared.start(settings: state.settings)

        notch = NotchController(state: state)
        notch?.show()
        menuBar = MenuBarController(state: state, toggleNotch: { [weak self] in self?.notch?.toggleFromMenuBar() })
        menuBar?.show()

        // Simgesine tıklanarak açıldıysa kontrol panelini göster; girişte (oturum açılışında) sessiz başla
        if !Self.launchedAsLoginItem() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showSettings() }
        }
    }

    /// Cove zaten çalışırken Dock/Launchpad/Finder'dan simgesine tıklanınca kontrol paneli açılır.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    /// Oturum açılışında giriş öğesi olarak mı başlatıldı?
    private static func launchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// cove://panel ve cove://temizlik bağlantıları (Spotlight/Kestirmeler/terminal için)
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "cove" {
            switch url.host {
            case "temizlik", "cleaner": showCleaner()
            case "ac", "open": notch?.openTemporarily()
            default: showSettings()
            }
        }
    }

    private func showCleaner() {
        if cleanerWindow == nil {
            cleanerWindow = makeWindow(title: "Cove · Temizlik", view: CleanerView(engine: state.cleaner), size: NSSize(width: 860, height: 560))
            cleanerWindow?.contentMinSize = NSSize(width: 760, height: 500)
            cleanerWindow?.isMovableByWindowBackground = true
            // Koyu degrade başlık çubuğunun altına uzansın
            cleanerWindow?.styleMask.insert(.fullSizeContentView)
            cleanerWindow?.titlebarAppearsTransparent = true
            cleanerWindow?.titleVisibility = .hidden
            cleanerWindow?.appearance = NSAppearance(named: .darkAqua)
            cleanerWindow?.backgroundColor = NSColor(red: 0x17 / 255, green: 0x16 / 255, blue: 0x1c / 255, alpha: 1)
            // Pencere kapanınca disk haritası taraması iptal edilir.
            cleanerCloseObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: cleanerWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.state.cleaner.diskMap.cancel() }
            }
        }
        present(cleanerWindow)
        // Disk haritası yalnız pencere açılınca (yeterince yeni sonuç yoksa) taranır; elle "Yenile" de var.
        state.cleaner.diskMap.windowOpened()
    }

    private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "Cove · Kontrol paneli", view: ControlPanelView(state: state), size: NSSize(width: 980, height: 660))
            settingsWindow?.contentMinSize = NSSize(width: 860, height: 560)
            settingsWindow?.isMovableByWindowBackground = true
            // Koyu panel başlık çubuğunun altına uzansın (Sistem Ayarları gibi)
            settingsWindow?.styleMask.insert(.fullSizeContentView)
            settingsWindow?.titlebarAppearsTransparent = true
            settingsWindow?.titleVisibility = .hidden
            settingsWindow?.appearance = NSAppearance(named: .darkAqua)
            settingsWindow?.isOpaque = false
            settingsWindow?.backgroundColor = .clear   // cam efekti için
        }
        present(settingsWindow)
    }

    private func makeWindow(title: String, view: some View, size: NSSize) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = title
        w.contentViewController = NSHostingController(rootView: view)
        w.isReleasedWhenClosed = false
        // Dock'suz uygulamada pencere başka bir Space'te kalmasın: her açılışta aktif Space'e gelsin
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        w.center()
        return w
    }

    /// Cove Dock'ta görünmeyen bir uygulama; pencere açarken geçici olarak normal uygulamaya geçer ki
    /// macOS pencereyi öne getirsin. Pencere farenin olduğu ekranda ortalanır.
    private func present(_ w: NSWindow?) {
        guard let w else { return }
        NSApp.setActivationPolicy(.regular)
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            if !w.isVisible || !vf.intersects(w.frame) {
                w.setFrameOrigin(NSPoint(x: vf.midX - w.frame.width / 2, y: vf.midY - w.frame.height / 2))
            }
        }
        if w.isMiniaturized { w.deminiaturize(nil) }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        if closeObserver == nil {
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let closing = note.object as? NSWindow else { return }
                    let others = [self.cleanerWindow, self.settingsWindow].compactMap { $0 }.filter { $0 !== closing && $0.isVisible }
                    if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
                }
            }
        }
    }
}
