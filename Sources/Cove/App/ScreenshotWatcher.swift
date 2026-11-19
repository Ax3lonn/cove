import Foundation
import Combine
import AppKit

/// Yeni alınmış ekran görüntüsü: taşındıktan (ya da taşınamazsa yerinde) sonraki son yol.
struct ScreenshotEvent: Equatable {
    let id = UUID()
    let url: URL
    let date = Date()
}

/// Cove çalışırken alınan ekran görüntülerini (ve ekran kaydı videolarını) yakalar: Spotlight'ta
/// `kMDItemIsScreenCapture == 1` olan yeni dosyaları ~/Pictures/Ekran Görüntüleri klasörüne taşır,
/// rafa ekler ve `latest` ile haber verir. macOS'un kayıt yeri ayarına DOKUNULMAZ; eski dosyalar işlenmez;
/// hiçbir dosya silinmez ya da üzerine yazılmaz. Günlüğe dosya adı yazılmaz.
@MainActor
final class ScreenshotWatcher: ObservableObject {
    @Published private(set) var latest: ScreenshotEvent?
    /// Taşıma sonrası dosya yolu rafa eklensin diye
    weak var shelf: ShelfStore?

    /// Ayar açıkken true; kapanınca NSMetadataQuery durdurulur.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            enabled ? begin() : end()
        }
    }

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var startedAt = Date()
    private var handled = Set<String>()
    private var pending = Set<String>()

    // MARK: Yollar

    /// Hedef klasör: ~/Pictures/Ekran Görüntüleri
    nonisolated static var destination: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures", isDirectory: true)
            .appendingPathComponent("Ekran Görüntüleri", isDirectory: true)
    }

    /// macOS'un ekran görüntüsü kayıt yeri (yalnız okunur); yoksa ya da klasör değilse ~/Desktop.
    static func captureLocation() -> URL {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        guard let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
              !raw.isEmpty else { return desktop }
        let path = (raw as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return desktop }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    // MARK: Başlat / durdur

    private func begin() {
        guard query == nil else { return }
        startedAt = Date()
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "%K == 1", "kMDItemIsScreenCapture")
        q.searchScopes = [Self.captureLocation().path]
        q.notificationBatchingInterval = 0.3
        let nc = NotificationCenter.default
        // İlk toplama (var olan dosyalar) yok sayılır; yalnız sonradan eklenenler işlenir.
        observers.append(nc.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { [weak self] n in
            let added = (n.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem]) ?? []
            let items = added.compactMap { Self.read($0) }
            MainActor.assumeIsolated { self?.consider(items) }
        })
        query = q
        q.start()
    }

    private func end() {
        query?.stop()
        query = nil
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        pending = []
    }

    // MARK: İşleme

    nonisolated private static func read(_ item: NSMetadataItem) -> (path: String, created: Date)? {
        guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
        let created = (item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date)
            ?? (item.value(forAttribute: kMDItemContentCreationDate as String) as? Date)
        guard let created else { return nil }
        return (path, created)
    }

    private func consider(_ items: [(path: String, created: Date)]) {
        guard enabled else { return }
        let dest = Self.destination.standardizedFileURL.path
        let source = Self.captureLocation().standardizedFileURL.path
        for it in items {
            let name = (it.path as NSString).lastPathComponent
            // Yalnız kayıt klasörüne doğrudan düşenler; alt klasörlerdeki (proje vb.) dosyalara asla dokunulmaz
            guard URL(fileURLWithPath: it.path).deletingLastPathComponent().standardizedFileURL.path == source else { continue }
            // Cove başlamadan önceki dosyalar, gizli geçici adlar ve hedef klasördekiler işlenmez
            guard it.created >= startedAt.addingTimeInterval(-1), !name.hasPrefix("."),
                  !it.path.hasPrefix(dest + "/"),
                  !handled.contains(it.path), pending.insert(it.path).inserted else { continue }
            let path = it.path
            Task { [weak self] in await self?.process(path) }
        }
    }

    /// Yazım bitene kadar bekler: boyut 0'dan büyük ve art arda iki denetimde (0,6 sn arayla) aynı olmalı;
    /// en çok ~12 sn. Sonra taşır, rafa ekler, bildirir.
    private func process(_ path: String) async {
        defer { pending.remove(path) }
        let url = URL(fileURLWithPath: path)
        var last: Int64 = -1
        var stable = false
        for _ in 0..<20 {
            guard FileManager.default.fileExists(atPath: path) else { return }  // yeniden adlandırıldı/silindi
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if size > 0, size == last { stable = true; break }
            last = size
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
        guard stable, enabled, handled.insert(path).inserted else { return }
        let final = Self.move(url)
        handled.insert(final.path)
        shelf?.add([final])
        latest = ScreenshotEvent(url: final)
    }

    /// Hedef klasöre taşır (çakışırsa " 2", " 3"…); başarısızsa yerinde bırakır.
    nonisolated static func move(_ url: URL) -> URL {
        let fm = FileManager.default
        let dir = destination
        if url.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path { return url }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let base = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            var n = 1
            while n < 1000 {
                let name = (n == 1 ? base : "\(base) \(n)") + (ext.isEmpty ? "" : ".\(ext)")
                let target = dir.appendingPathComponent(name)
                if !fm.fileExists(atPath: target.path) {
                    do { try fm.moveItem(at: url, to: target); return target }
                    catch CocoaError.fileWriteFileExists { /* yarış: sonraki ada geç */ }
                }
                n += 1
            }
        } catch {}
        return url
    }

    // MARK: Eylem

    /// "Sil": yalnız Çöp'e taşır (kalıcı silme yok), sonra raf kaydını kaldırır. Başarılıysa true.
    @discardableResult
    func trash(_ url: URL) -> Bool {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch { return false }
        shelf?.remove(path: url.standardizedFileURL.path)
        return true
    }
}
