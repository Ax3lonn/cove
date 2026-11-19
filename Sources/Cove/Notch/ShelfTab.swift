import SwiftUI
import AppKit
import QuickLookThumbnailing

// MARK: - Raf sekmesi

/// "Raf" sekmesi: 4 sütunlu döşeme ızgarası, altta toplu düğmeler ve not satırı.
struct ShelfTab: View {
    @ObservedObject var shelf: ShelfStore
    let model: NotchModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 6) {
            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray").font(.system(size: 22 * NotchScale.text))
                    Text("Dosyaları buraya sürükle").font(.system(size: 12 * NotchScale.text))
                }
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(shelf.items) { item in
                            ShelfTile(item: item, info: shelf.info[item.id], shelf: shelf, model: model)
                                .transition(.opacity)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
            buttons
            Text("Raftan Premiere'e, Finder'a ya da mesaja sürükle · çift tık açar · 1 gün sonra raftan düşer")
                .font(.system(size: 10 * NotchScale.text))
                .foregroundStyle(Color.white.opacity(0.42))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { shelf.refresh() }
    }

    private var urls: [URL] { shelf.items.map(\.url) }

    private var buttons: some View {
        HStack(spacing: 2) {
            button("Hepsini AirDrop", "wave.3.right.circle.fill") { ShelfActions.airDrop(urls) }
            button("Paylaş", "square.and.arrow.up") { ShelfActions.share(urls) }
            button("Finder'da göster", "folder") { ShelfActions.reveal(urls) }
            Spacer(minLength: 0)
            button("Rafı boşalt", "xmark.bin") {
                withAnimation(.easeOut(duration: 0.2)) { shelf.clear() }
            }
        }
        .disabled(shelf.items.isEmpty)
        .opacity(shelf.items.isEmpty ? 0.4 : 1)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11 * NotchScale.text, weight: .medium))
                .lineLimit(1)
        }
        .buttonStyle(NotchButtonStyle(padding: 4))
    }
}

// MARK: - Döşeme

private struct ShelfTile: View {
    let item: ShelfItem
    let info: ShelfFileInfo?
    let shelf: ShelfStore
    let model: NotchModel
    @StateObject private var thumb = Box<NSImage?>(nil)
    @StateObject private var hover = Box(false)

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if let img = thumb.value {
                    Image(nsImage: img).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: info?.isDirectory == true ? "folder.fill" : "doc.fill")
                        .font(.system(size: 18 * NotchScale.text))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent)
                    .font(.system(size: 11.5 * NotchScale.text, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Text(info?.sizeText ?? " ")
                    .font(.system(size: 10 * NotchScale.text))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 38)
        .notchCard(padding: 8, radius: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(hover.value ? 0.28 : 0), lineWidth: 1)
        )
        .overlay {
            ShelfTileInteraction(
                url: item.url,
                onOpen: { ShelfActions.open(item.url) },
                onHover: { h in withAnimation(.easeOut(duration: 0.12)) { hover.value = h } },
                onDrag: { began in model.onShelfDrag(began) },
                menu: { view in menu(anchor: view) })
        }
        .task(id: item.path) { thumb.value = await ShelfThumbnails.image(for: item.url, points: 36) }
    }

    /// Sağ tık menüsü; hepsi yalnız raf kaydına ya da dosyayı açmaya/paylaşmaya yarar.
    private func menu(anchor: NSView) -> NSMenu {
        let url = item.url
        let id = item.id
        let m = NSMenu()
        m.autoenablesItems = false
        m.addItem(ClosureMenuItem("Aç") { ShelfActions.open(url) })
        m.addItem(ClosureMenuItem("Finder'da göster") { ShelfActions.reveal([url]) })
        m.addItem(ClosureMenuItem("AirDrop") { ShelfActions.airDrop([url]) })
        m.addItem(ClosureMenuItem("Paylaş…") { [weak anchor] in ShelfActions.share([url], anchor: anchor) })
        m.addItem(.separator())
        m.addItem(ClosureMenuItem("Raftan kaldır") {
            withAnimation(.easeOut(duration: 0.2)) { shelf.remove(id) }
        })
        // Yasir: raftan doğrudan silme. Yalnız Çöp'e taşır (geri alınabilir), kalıcı silme yok.
        m.addItem(ClosureMenuItem("Çöp'e taşı") {
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
                withAnimation(.easeOut(duration: 0.2)) { shelf.remove(id) }
            } else {
                NSSound.beep()
            }
        })
        return m
    }
}

/// Blok tabanlı menü öğesi.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("init(coder:) kullanılmaz") }
    @objc private func fire() { handler() }
}

// MARK: - Küçük resim

/// QuickLook küçük resimleri (asenkron, önbellekli). Yol günlüğe yazılmaz.
@MainActor
enum ShelfThumbnails {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>(); c.countLimit = 120; return c
    }()

    static func image(for url: URL, points: CGFloat) async -> NSImage? {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: points, height: points),
                                                   scale: scale, representationTypes: .all)
        let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        let img = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(img, forKey: key)
        return img
    }
}

// MARK: - Döşeme etkileşimi (AppKit)

/// Döşemenin üstünde saydam katman: çift tık açar, sağ tık menü verir, sürükleme dosyayı KOPYALAMA işlemiyle verir
/// (işlem maskesi yalnız .copy; Finder asla taşıyıp kaynağı silmez).
struct ShelfTileInteraction: NSViewRepresentable {
    let url: URL
    let onOpen: () -> Void
    let onHover: (Bool) -> Void
    /// true: dışarı sürükleme başladı, false: bitti
    let onDrag: (Bool) -> Void
    let menu: (NSView) -> NSMenu

    func makeNSView(context: Context) -> ShelfTileNSView { ShelfTileNSView() }
    func updateNSView(_ v: ShelfTileNSView, context: Context) { v.spec = self }
}

final class ShelfTileNSView: NSView, NSDraggingSource {
    var spec: ShelfTileInteraction?
    private var downPoint: NSPoint?
    private var dragStarted = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { spec?.onHover(true) }
    override func mouseExited(with event: NSEvent) { spec?.onHover(false) }

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        dragStarted = false
        if event.clickCount == 2 { spec?.onOpen() }
    }

    override func mouseUp(with event: NSEvent) { downPoint = nil }

    override func mouseDragged(with event: NSEvent) {
        guard !dragStarted, let down = downPoint, let spec else { return }
        let p = event.locationInWindow
        guard hypot(p.x - down.x, p.y - down.y) > 4 else { return }
        dragStarted = true
        let icon = NSWorkspace.shared.icon(forFile: spec.url.path)
        icon.size = NSSize(width: 48, height: 48)
        let item = NSDraggingItem(pasteboardWriter: spec.url as NSURL)
        let at = convert(p, from: nil)
        item.setDraggingFrame(NSRect(x: at.x - 24, y: at.y - 24, width: 48, height: 48), contents: icon)
        spec.onDrag(true)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? { spec?.menu(self) }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        downPoint = nil
        spec?.onDrag(false)
    }
}

// MARK: - Bırakma bölmeleri

/// Sürükleme sırasında açık notch'un içeriği: solda "Rafa bırak", sağda "AirDrop".
/// Hangi bölmeye bırakıldığını panelin içerik görünümü belirler (sol/sağ yarı); burası yalnız çizer.
struct ShelfDropZones: View {
    @ObservedObject var model: NotchModel

    private static let blue = Color(red: 0x37/255, green: 0x8A/255, blue: 0xDD/255)

    var body: some View {
        HStack(spacing: 12) {
            zone(symbol: "tray.and.arrow.down.fill", title: "Rafa bırak", sub: "sonra kullanmak için",
                 active: model.dropZone == .shelf, blue: false)
            zone(symbol: "wave.3.right.circle.fill", title: "AirDrop", sub: "iPhone'a gönder",
                 active: model.dropZone == .airdrop, blue: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func zone(symbol: String, title: String, sub: String, active: Bool, blue: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 26 * NotchScale.text, weight: .medium))
            Text(title).font(.system(size: 15 * NotchScale.text, weight: .semibold))
            Text(sub).font(.system(size: 11.5 * NotchScale.text)).opacity(0.7)
        }
        .foregroundStyle(blue ? Color.white : Color.white.opacity(active ? 1 : 0.85))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(blue ? Self.blue.opacity(active ? 0.85 : 0.55) : Color.white.opacity(active ? 0.14 : 0.04)))
        .overlay(
            Group {
                if blue {
                    shape.stroke(Self.blue.opacity(active ? 1 : 0), lineWidth: 2)
                } else {
                    shape.stroke(Color.white.opacity(active ? 0.9 : 0.45),
                                 style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
            }
        )
        .scaleEffect(active ? 1.015 : 1)
        .animation(.easeOut(duration: 0.12), value: active)
    }
}
