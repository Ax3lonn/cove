import Foundation
import SwiftUI
import Combine
import AppKit

/// SÖZLEŞME: public API'yi değiştirme; uygulama bunu kullanıyor.
public enum CleanSafety: String, Sendable { case safe, review, info }

public struct CleanItem: Identifiable, Hashable, Sendable {
    public let id: URL
    public var url: URL { id }
    public var name: String
    public var bytes: Int64
    public var safety: CleanSafety
    public var explanation: String
    public init(url: URL, name: String, bytes: Int64, safety: CleanSafety, explanation: String) {
        self.id = url; self.name = name; self.bytes = bytes; self.safety = safety; self.explanation = explanation
    }
}

public struct CleanCategory: Identifiable, Sendable {
    public let id: String          // "caches", "premiere", "dev", "large", "leftovers", "ai"
    public var title: String       // Türkçe başlık
    public var sfSymbol: String
    public var items: [CleanItem]
    public var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    public init(id: String, title: String, sfSymbol: String, items: [CleanItem]) {
        self.id = id; self.title = title; self.sfSymbol = sfSymbol; self.items = items
    }
    /// Yalnız .safe öğelerin toplamı.
    public var safeBytes: Int64 { items.filter { $0.safety == .safe }.reduce(0) { $0 + $1.bytes } }
    /// Bu kategoride Çöp'e taşınabilecek bir şey var mı (.info kategorileri salt bilgi).
    public var isActionable: Bool { items.contains { $0.safety != .info } }
}

/// Bir Çöp'e taşıma işleminin sonucu.
public struct TrashReport: Sendable {
    public var movedCount: Int
    public var movedBytes: Int64
    public var failures: [String]   // Türkçe, kullanıcıya gösterilebilir
    public var date: Date
}

@MainActor
public final class CleanerEngine: ObservableObject {
    @Published public private(set) var categories: [CleanCategory] = []
    @Published public private(set) var isScanning = false
    @Published public private(set) var lastScan: Date?
    /// Şu an taranan kategori kimlikleri (ilerleme göstergesi için).
    @Published public private(set) var scanningCategoryIDs: Set<String> = []
    /// Kullanıcının seçtiği öğeler (kategori sayfaları arasında korunur).
    @Published public var selection: Set<URL> = []
    @Published public private(set) var hasFullDiskAccess = false
    @Published public private(set) var isTrashing = false
    @Published public private(set) var lastTrashReport: TrashReport?
    /// Güvenli öğelerin neden "kontrol et"e düştüğünü anlatan Türkçe notlar
    /// (ör. "Premiere açık olduğu için Adobe önbellekleri kontrol bekliyor"). Tarama sırasında dolar.
    @Published public private(set) var downgradeNotes: [String] = []
    /// Başlangıç diski: toplam ve kullanılabilir alan (bayt). Okunamazsa 0.
    @Published public private(set) var volumeTotal: Int64 = 0
    @Published public private(set) var volumeAvailable: Int64 = 0
    private var notesByCategory: [String: [String]] = [:]
    /// Tarama sürerken istenen, mevcut tarama bitince çalışacak kategori kimlikleri.
    private var pendingScanIDs: [String] = []

    /// Yalnız .safe öğelerin toplamı (notch'ta "X GB temizlenebilir")
    public var safeBytes: Int64 { categories.flatMap(\.items).filter { $0.safety == .safe }.reduce(0) { $0 + $1.bytes } }

    /// "Ne yer kaplıyor?" haritası ve video artıkları (yalnız pencere açılınca / elle yenilenince taranır).
    public let diskMap = DiskMapModel()

    public init() {
        diskMap.categoryURLs = { [weak self] in self?.categories.flatMap { $0.items.map(\.url) } ?? [] }
    }

    /// Tüm kategorileri arka planda tarar. Hiçbir şey silmez.
    public func scan() async {
        await scan(categoryIDs: CleanerScanner.categoryOrder)
    }

    /// Yalnız verilen kategorileri yeniden tarar.
    public func rescan(categoryIDs: [String]) async {
        await scan(categoryIDs: categoryIDs)
    }

    private func scan(categoryIDs: [String]) async {
        // Tarama sürerken gelen istek sessizce atlanmaz; kuyruğa alınır, mevcut bitince çalışır.
        guard !isScanning else {
            for id in categoryIDs where !pendingScanIDs.contains(id) { pendingScanIDs.append(id) }
            return
        }
        isScanning = true
        scanningCategoryIDs = Set(categoryIDs)
        let context = makeContext()
        hasFullDiskAccess = context.fullDiskAccess
        refreshVolume()

        await withTaskGroup(of: (String, CleanCategory?).self) { group in
            for id in categoryIDs {
                group.addTask {
                    let result = await Task.detached(priority: .userInitiated) {
                        CleanerScanner.scanCategory(id: id, context: context)
                    }.value
                    return (id, result)
                }
            }
            for await (id, category) in group {
                apply(id: id, category: category)
                notesByCategory[id] = category.map { CleanerScanner.downgradeNotes(for: $0, context: context) } ?? []
                downgradeNotes = CleanerScanner.categoryOrder.flatMap { notesByCategory[$0] ?? [] }
                scanningCategoryIDs.remove(id)
            }
        }

        scanningCategoryIDs = []
        isScanning = false
        lastScan = Date()
        refreshVolume()

        if !pendingScanIDs.isEmpty {
            let next = pendingScanIDs
            pendingScanIDs = []
            await scan(categoryIDs: next)
        }
    }

    /// Ev klasörünün bulunduğu diskin toplam ve kullanılabilir alanını okur.
    public func refreshVolume() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let v = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        else { return }
        volumeTotal = Int64(v.volumeTotalCapacity ?? 0)
        volumeAvailable = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
    }

    private func apply(id: String, category: CleanCategory?) {
        let oldItems = categories.first { $0.id == id }?.items ?? []
        let oldByURL = Dictionary(oldItems.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let previousSelection = selection
        selection.subtract(oldByURL.keys)
        if let category {
            if let index = categories.firstIndex(where: { $0.id == id }) {
                categories[index] = category
            } else {
                categories.append(category)
            }
            for item in category.items where item.safety != .info {
                if let old = oldByURL[item.url] {
                    // Önceden görülen öğe: kullanıcının seçimi (seçili/bırakılmış) yol bazında korunur.
                    // Güvenlik düştüyse (safe -> review) seçim korunmaz.
                    if previousSelection.contains(item.url), !(old.safety == .safe && item.safety != .safe) {
                        selection.insert(item.url)
                    }
                } else if item.safety == .safe {
                    // Yeni gelen güvenli öğe: varsayılan kural.
                    selection.insert(item.url)
                }
            }
        } else {
            categories.removeAll { $0.id == id }
        }
        let order = CleanerScanner.categoryOrder
        categories.sort { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
    }

    private func makeContext() -> ScanContext {
        let running = NSWorkspace.shared.runningApplications
        let ids = Set(running.compactMap { $0.bundleIdentifier })
        let names = Set(running.compactMap { $0.localizedName?.lowercased() })
        return ScanContext(
            home: FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL,
            runningBundleIDs: ids,
            runningAppNames: names,
            fullDiskAccess: CleanerScanner.detectFullDiskAccess()
        )
    }

    /// Seçilen öğeleri Çöp'e taşır, asla kalıcı silmez. Taşınan bayt sayısını döner.
    /// Her öğe taşınmadan hemen önce güvenlik kurallarından yeniden geçer;
    /// ev klasörü dışındaki, korunan ya da .info öğeler asla taşınmaz.
    /// Ardından etkilenen kategoriler yeniden taranır.
    @discardableResult
    public func moveToTrash(_ items: [CleanItem]) async -> Int64 {
        guard !items.isEmpty, !isTrashing else { return 0 }
        isTrashing = true
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        // Bir klasör de seçiliyse onun içindeki öğeler ayrıca taşınmaz (klasörle birlikte gider).
        let toTrash = Self.removingNested(items)
        let report = await Task.detached(priority: .userInitiated) {
            CleanerTrash.moveToTrash(toTrash, home: home)
        }.value
        lastTrashReport = report
        isTrashing = false

        let urls = Set(items.map(\.url))
        selection.subtract(urls)
        let affected = categories.filter { cat in cat.items.contains { urls.contains($0.url) } }.map(\.id)
        diskMap.dropMissing()
        if !affected.isEmpty { await rescan(categoryIDs: affected) }
        return report.movedBytes
    }

    /// Listede başka bir öğenin içinde kalan öğeleri eler (yalnız taşınacak kümeyi daraltır).
    nonisolated static func removingNested(_ items: [CleanItem]) -> [CleanItem] {
        let paths = items.map { $0.url.standardizedFileURL.path }
        return items.enumerated().filter { index, _ in
            let p = paths[index]
            return !paths.enumerated().contains { other, q in other != index && p.hasPrefix(q + "/") }
        }.map(\.element)
    }

    /// Türkçe bayt biçimi ("1,2 GB").
    public nonisolated static func format(_ bytes: Int64) -> String {
        CleanerFormat.bytes(bytes)
    }
}

enum CleanerFormat {
    static func bytes(_ value: Int64) -> String {
        // ByteCountFormatter'ın kendi yerel ayarı yok; ondalık ayıracını Türkçe yapmak için
        // FormatStyle'ı tr_TR ile kullanıyoruz (aynı motor).
        value.formatted(.byteCount(style: .file).locale(Locale(identifier: "tr_TR")))
    }
}
