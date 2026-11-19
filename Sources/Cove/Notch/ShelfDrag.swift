import AppKit
import SwiftUI

// MARK: - Sürükleme algısı

/// Başka uygulamalarda başlayan dosya sürüklemesini algılar: global fare olayları (izin gerekmez)
/// + sürükleme panosunun değişim sayısı. Pano içeriği (yollar) yalnız bırakınca okunur.
@MainActor
final class ShelfDragTracker {
    /// Şu an başka bir uygulamada dosya sürükleniyor
    private(set) var filesInFlight = false
    private let board = NSPasteboard(name: .drag)
    private var baseline = 0
    private var monitors: [Any] = []

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        baseline = board.changeCount
        let handlers: [(NSEvent.EventTypeMask, @MainActor (ShelfDragTracker) -> Void)] = [
            (.leftMouseDown, { $0.reset() }),
            (.leftMouseDragged, { $0.checkDrag() }),
            (.leftMouseUp, { $0.reset() }),
        ]
        for (mask, work) in handlers {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
                MainActor.assumeIsolated { if let self { work(self) } }
            }) { monitors.append(m) }
        }
    }

    func stop() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        filesInFlight = false
    }

    /// Sürükleme bitti/iptal: bayrağı indir, taban değişim sayısını güncelle.
    func reset() {
        filesInFlight = false
        baseline = board.changeCount
    }

    /// Sürükleme sürerken bölmeden çıkıldı: bayrağı indir ama taban değişmesin; imleç geri dönerse yeniden algılanır.
    func pause() { filesInFlight = false }

    private func checkDrag() {
        guard !filesInFlight, board.changeCount != baseline else { return }
        if board.types?.contains(.fileURL) == true { filesInFlight = true }
    }
}

// MARK: - Bırakma hedefi

/// Notch içerik görünümünün bırakma geri çağrıları (denetleyici doldurur).
final class NotchDropHandler {
    /// Şu an bırakma kabul ediliyor mu (bölme ekranı açıkken)
    var accepts: () -> Bool = { false }
    var zoneChanged: (ShelfDropZone?) -> Void = { _ in }
    var perform: ([URL], ShelfDropZone) -> Bool = { _, _ in false }
}

/// Odakta olmayan panelde ilk tıklama da düğmelere gitsin; Finder'dan sürüklenen dosyalar bölmelere bırakılabilsin.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var dropHandler: NotchDropHandler? {
        didSet {
            if dropHandler != nil { registerForDraggedTypes([.fileURL]) } else { unregisterDraggedTypes() }
        }
    }

    private func zone(_ info: NSDraggingInfo) -> ShelfDropZone {
        convert(info.draggingLocation, from: nil).x < bounds.midX ? .shelf : .airdrop
    }

    private func operation(_ info: NSDraggingInfo) -> NSDragOperation {
        // Kendi döşememizden başlayan sürükleme geri kabul edilmez
        guard let h = dropHandler, h.accepts(), info.draggingSource == nil else { return [] }
        // Asla .move döndürülmez: kaynak dosya taşınıp silinmesin
        let m = info.draggingSourceOperationMask
        if m.contains(.generic) { return .generic }
        if m.contains(.copy) { return .copy }
        if m.contains(.link) { return .link }
        return []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let op = operation(sender)
        if !op.isEmpty { dropHandler?.zoneChanged(zone(sender)) }
        return op
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let op = operation(sender)
        dropHandler?.zoneChanged(op.isEmpty ? nil : zone(sender))
        return op
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        dropHandler?.zoneChanged(nil)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let h = dropHandler, !operation(sender).isEmpty else { return false }
        let urls = (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { return false }
        return h.perform(urls, zone(sender))
    }
}

// MARK: - Eylemler

/// Raf eylemleri. Hiçbiri dosyayı silmez, taşımaz ya da kopyalamaz.
@MainActor
enum ShelfActions {
    static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    static func reveal(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: urls) else {
            NSSound.beep(); return
        }
        NSApp.activate()
        s.perform(withItems: urls)
    }

    /// Paylaşım menüsü; `anchor` yoksa notch panelinde imlecin olduğu yerde açılır.
    static func share(_ urls: [URL], anchor: NSView? = nil) {
        guard !urls.isEmpty else { return }
        let view: NSView
        let rect: NSRect
        if let anchor {
            view = anchor; rect = anchor.bounds
        } else if let content = NSApp.windows.first(where: { $0 is NotchPanel })?.contentView {
            view = content
            let p = content.convert(content.window?.convertPoint(fromScreen: NSEvent.mouseLocation) ?? .zero, from: nil)
            rect = NSRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2)
        } else { return }
        NSApp.activate()
        NSSharingServicePicker(items: urls).show(relativeTo: rect, of: view, preferredEdge: .minY)
    }
}
