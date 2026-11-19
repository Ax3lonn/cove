import Foundation
import Combine

/// Notch kartının göstereceği küçük özet. UserDefaults'ta saklanır; taranmadıysa nil.
public struct DiskMapSummary: Codable, Sendable, Equatable {
    public var biggestName: String
    public var biggestBytes: Int64
    public var videoBytes: Int64
    public var videoCount: Int
    public var date: Date

    private static let key = "cove.diskMap.summary.v1"

    public static func load() -> DiskMapSummary? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(DiskMapSummary.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// "Ne yer kaplıyor?" haritası ve video artıkları. Tarama YALNIZ temizlik penceresi açılınca
/// (`windowOpened`) ve elle "Yenile"de (`refresh`) başlar; pencere kapanınca (`cancel`) iptal edilir.
/// Saatlik otomatik taramaya bağlı değildir. Hiçbir şeyi silmez.
@MainActor
public final class DiskMapModel: ObservableObject {
    @Published public private(set) var root: DiskMapNode?
    @Published public private(set) var artifacts: [VideoArtifact] = []
    @Published public private(set) var isScanning = false
    @Published public private(set) var progress: Double = 0
    @Published public private(set) var visitedCount = 0
    @Published public private(set) var finishedAt: Date?
    @Published public private(set) var unreadableCount = 0
    @Published public private(set) var lockedCount = 0
    @Published public private(set) var lastDuration: Double = 0
    @Published public private(set) var wasCancelled = false
    @Published public private(set) var summary: DiskMapSummary?

    /// Kategori motorundaki öğe yolları (çift sayımı elemek için). CleanerEngine bağlar.
    var categoryURLs: @MainActor () -> [URL] = { [] }

    private var control: DiskMapControl?
    private var token = 0
    /// Pencere yeniden açılınca, bundan yeni bir sonuç varsa tekrar taranmaz (saniye).
    private let freshSeconds: Double = 600

    public init() {
        summary = DiskMapSummary.load()
    }

    /// Mevcut kategorilerle çakışmayan video artıkları.
    /// Kural: bir yol (ya da üst klasörü) zaten bir temizlik kategorisinde listeleniyorsa kategori kazanır;
    /// video artıkları onu göstermez. (Büyük dosyalar ≥1 GB ve Premiere/Adobe önbellekleri böyle.)
    public var visibleArtifacts: [VideoArtifact] {
        let owned = categoryURLs().map { $0.standardizedFileURL.path }
        guard !owned.isEmpty else { return artifacts }
        return artifacts.filter { a in
            let p = a.item.url.standardizedFileURL.path
            return !owned.contains { p == $0 || p.hasPrefix($0 + "/") }
        }
    }

    public var videoBytes: Int64 { visibleArtifacts.filter { $0.item.safety != .info }.reduce(0) { $0 + $1.item.bytes } }

    // MARK: Başlat / durdur

    /// Temizlik penceresi açıldı: yeterince yeni sonuç yoksa taramayı başlatır.
    public func windowOpened() {
        guard !isScanning else { return }
        if let f = finishedAt, Date().timeIntervalSince(f) < freshSeconds { return }
        start()
    }

    /// Elle "Yenile".
    public func refresh() {
        guard !isScanning else { return }
        start()
    }

    /// Pencere kapandı ya da kullanıcı durdurdu.
    public func cancel() {
        control?.cancel()
    }

    private func start() {
        isScanning = true
        wasCancelled = false
        progress = 0
        visitedCount = 0
        token += 1
        let mine = token
        let ctl = DiskMapControl()
        ctl.onProgress = { [weak self] visited, fraction in
            Task { @MainActor [weak self] in
                guard let self, self.token == mine, self.isScanning else { return }
                self.visitedCount = visited
                self.progress = fraction
            }
        }
        control = ctl
        let home = FileManager.default.homeDirectoryForCurrentUser
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                DiskMapScanner.scan(home: home, control: ctl)
            }.value
            self?.finish(result, token: mine)
        }
    }

    private func finish(_ result: DiskMapScanResult?, token mine: Int) {
        guard mine == token else { return }
        isScanning = false
        control = nil
        guard let result else {
            wasCancelled = true      // eski sonuç korunur
            return
        }
        root = result.root
        artifacts = result.artifacts
        unreadableCount = result.unreadable
        lockedCount = result.lockedCount
        lastDuration = result.seconds
        finishedAt = Date()
        progress = 1
        updateSummary()
    }

    /// Çöp'e taşımadan sonra: artık var olmayan satırları düşür ve özeti güncelle.
    func dropMissing() {
        let fm = FileManager.default
        let kept = artifacts.filter { fm.fileExists(atPath: $0.item.url.path) }
        guard kept.count != artifacts.count else { return }
        artifacts = kept
        updateSummary()
    }

    private func updateSummary() {
        guard let root else { return }
        let biggest = root.children.first { $0.isDirectory && !$0.isOther }
        let visible = visibleArtifacts.filter { $0.item.safety != .info }
        let s = DiskMapSummary(biggestName: biggest?.name ?? "", biggestBytes: biggest?.bytes ?? 0,
                               videoBytes: visible.reduce(0) { $0 + $1.item.bytes }, videoCount: visible.count,
                               date: finishedAt ?? Date())
        summary = s
        s.save()
    }
}
