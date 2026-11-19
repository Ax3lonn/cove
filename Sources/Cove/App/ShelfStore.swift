import Foundation
import Combine

/// Rafta duran tek kayıt: yalnız yol ve eklenme tarihi. Dosyanın kopyası alınmaz.
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    let path: String
    let added: Date
    var url: URL { URL(fileURLWithPath: path) }
}

/// Dosyanın o an okunan bilgisi (arka planda ölçülür). Nil = dosya yok.
struct ShelfFileInfo: Equatable, Sendable {
    var sizeText: String
    var isDirectory: Bool
}

/// Bırakma bölmesi: sol "Rafa bırak", sağ "AirDrop".
enum ShelfDropZone: Equatable {
    case shelf, airdrop
}

/// Dosya rafı: kayıtlar UserDefaults'ta (yol + tarih). Asıl dosyaya HİÇBİR ZAMAN dokunulmaz;
/// kaldırma, boşaltma ve süre dolumu yalnız bu kaydı siler. Günlüğe dosya adı yazılmaz.
@MainActor
final class ShelfStore: ObservableObject {
    /// Eklendikten sonra raftan kendiliğinden düşme süresi (24 saat)
    static let lifetime: TimeInterval = 24 * 3600
    private static let key = "shelfItems"

    /// En yeni başta
    @Published private(set) var items: [ShelfItem] = []
    /// Dosya bilgileri; henüz ölçülmediyse yok
    @Published private(set) var info: [UUID: ShelfFileInfo] = [:]
    private var timer: Timer?

    init() {
        let raw = UserDefaults.standard.array(forKey: Self.key) as? [[String: Any]] ?? []
        var seen = Set<String>()
        let now = Date()
        items = raw.compactMap { d in
            guard let path = d["path"] as? String, let t = d["added"] as? Double,
                  seen.insert(path).inserted else { return nil }
            let added = Date(timeIntervalSince1970: t)
            guard now.timeIntervalSince(added) < Self.lifetime else { return nil }
            return ShelfItem(id: UUID(), path: path, added: added)
        }
        if items.count != raw.count { save() }
    }

    /// Açılışta bir kez: yokluğu denetle ve düzenli aralıkla (2 dk) süre dolumuna bak.
    func start() {
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Ekleme / kaldırma

    /// Dosyaları rafa ekler; aynı yol ikinci kez eklenmez. Eklenen sayıyı döndürür.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var added = 0
        for u in urls where u.isFileURL {
            let path = u.standardizedFileURL.path
            guard !path.isEmpty, !items.contains(where: { $0.path == path }) else { continue }
            items.insert(ShelfItem(id: UUID(), path: path, added: Date()), at: 0)
            added += 1
        }
        if added > 0 { save(); refresh() }
        return added
    }

    /// Yalnız raf kaydını siler; dosyaya dokunmaz.
    func remove(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        info[id] = nil
        save()
    }

    /// Yolu verilen kaydı raftan siler; dosyaya dokunmaz.
    func remove(path: String) {
        if let id = items.first(where: { $0.path == path })?.id { remove(id) }
    }

    /// Yalnız raf kayıtlarını siler; dosyalara dokunmaz.
    func clear() {
        guard !items.isEmpty else { return }
        items = []
        info = [:]
        save()
    }

    // MARK: Denetim

    /// Süresi dolanı at, kalanların varlığını arka planda denetle (silinen/taşınan raftan düşer).
    func refresh() {
        dropExpired()
        guard !items.isEmpty else { return }
        let snapshot = items.map { ($0.id, $0.path) }
        Task { [weak self] in
            let results = await Task.detached(priority: .utility) {
                snapshot.map { ($0.0, ShelfStore.stat($0.1)) }
            }.value
            self?.apply(results)
        }
    }

    private func dropExpired() {
        let now = Date()
        let kept = items.filter { now.timeIntervalSince($0.added) < Self.lifetime }
        guard kept.count != items.count else { return }
        items = kept
        let ids = Set(kept.map(\.id))
        info = info.filter { ids.contains($0.key) }
        save()
    }

    private func apply(_ results: [(UUID, ShelfFileInfo?)]) {
        var missing = Set<UUID>()
        var newInfo = info
        for (id, i) in results {
            guard items.contains(where: { $0.id == id }) else { continue }
            if let i { if newInfo[id] != i { newInfo[id] = i } } else { missing.insert(id) }
        }
        if newInfo != info { info = newInfo }
        guard !missing.isEmpty else { return }
        items.removeAll { missing.contains($0.id) }
        info = info.filter { !missing.contains($0.key) }
        save()
    }

    nonisolated private static func stat(_ path: String) -> ShelfFileInfo? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        let dir = v?.isDirectory ?? false
        if dir { return ShelfFileInfo(sizeText: "Klasör", isDirectory: true) }
        let size = Int64(v?.fileSize ?? 0)
        return ShelfFileInfo(sizeText: ByteCountFormatter.string(fromByteCount: size, countStyle: .file), isDirectory: false)
    }

    private func save() {
        let raw = items.map { ["path": $0.path, "added": $0.added.timeIntervalSince1970] as [String: Any] }
        UserDefaults.standard.set(raw, forKey: Self.key)
    }
}
