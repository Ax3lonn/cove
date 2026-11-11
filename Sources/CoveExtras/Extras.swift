import Foundation
import AppKit
import Combine

// SÖZLEŞME: public API'yi değiştirme (ekleme serbest); notch arayüzü bunu kullanıyor.

// MARK: - Pano geçmişi

public enum ClipKind: String, Sendable { case text, link, image, file }

public struct ClipItem: Identifiable, Equatable {
    public let id: UUID
    public var kind: ClipKind
    public var text: String?          // metin/bağlantı/dosya yolu
    public var image: NSImage?        // görsel (küçük önizleme)
    public var sourceApp: String?     // kopyalandığı uygulama
    public var date: Date
    public init(id: UUID = UUID(), kind: ClipKind, text: String?, image: NSImage?, sourceApp: String?, date: Date) {
        self.id = id; self.kind = kind; self.text = text; self.image = image; self.sourceApp = sourceApp; self.date = date
    }
}

@MainActor
public final class ClipboardHistory: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []
    /// Notch'ta gösterilecek yeni (görülmemiş) öğe sayısı
    @Published public private(set) var unseenCount: Int = 0
    public var enabled: Bool = true
    public var maxItems: Int = 20 { didSet { trim() } }
    public init() {}
    public func start() { startPolling() }
    public func stop() { stopPolling() }
    /// Öğeyi panoya geri kopyalar
    public func copy(_ item: ClipItem) { writeBack(item) }
    public func remove(_ id: UUID) { items.removeAll { $0.id == id }; payloads[id] = nil }
    public func clear() { items.removeAll(); payloads.removeAll(); unseenCount = 0 }
    public func markSeen() { unseenCount = 0 }

    // İç durum (yalnız bellekte)
    var timer: Timer?
    var lastChangeCount: Int = NSPasteboard.general.changeCount
    var payloads: [UUID: ClipPayload] = [:]
    func setItems(_ new: [ClipItem]) { items = new }
    func bumpUnseen() { unseenCount += 1 }
}

// MARK: - Kamera / mikrofon

@MainActor
public final class PrivacyMonitor: ObservableObject {
    @Published public private(set) var cameraInUse: Bool = false
    @Published public private(set) var micInUse: Bool = false
    /// Kullanan uygulama(lar) tahmini; macOS kesin bilgiyi vermeyebilir
    @Published public private(set) var likelyApps: [String] = []
    public init() {}
    public func start() { startMonitoring() }

    var started = false
    var fallbackTimer: Timer?
    var cmioDevices: [UInt32] = []
    var audioDevices: [UInt32] = []
    func publish(camera: Bool, mic: Bool, apps: [String]) {
        if cameraInUse != camera { cameraInUse = camera }
        if micInUse != mic { micInUse = mic }
        if likelyApps != apps { likelyApps = apps }
    }
}

// MARK: - Beyin'e hızlı not

@MainActor
public final class QuickNoteStore: ObservableObject {
    /// Bugün eklenen son notlar (yeniden eskiye)
    @Published public private(set) var recent: [String] = []
    /// Notların yazıldığı klasör (varsayılan: ~/Documents/Beyin/notes/gelen-kutusu)
    public var folder: URL
    public init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Documents/Beyin/notes/gelen-kutusu", isDirectory: true)) { self.folder = folder }
    /// Notu günün dosyasına ekler. Hata olursa Türkçe açıklama döner.
    @discardableResult
    public func add(_ text: String) -> String? { appendNote(text) }
    public func loadToday() { recent = readToday() }
}
