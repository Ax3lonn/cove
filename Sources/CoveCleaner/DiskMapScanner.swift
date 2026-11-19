import Foundation

// Disk haritası ve video projesi artıkları: SALT OKUR. Hiçbir şeyi silmez, taşımaz, değiştirmez.
// Tek bir ev klasörü yürüyüşü hem boyut ağacını hem video artıklarını çıkarır.
// Kurallar (Yasir'in kararları):
//  - CleanerGuard.isProtected yolları taranmaz, içine inilmez (haritada "korunan" diye anılır).
//  - Sembolik bağlar izlenmez. Paketler (.app, .photoslibrary, .fcpbundle …) tek öğedir.
//  - Hiçbir dosya adı günlüğe yazılmaz.

// MARK: - Genel türler

public struct DiskMapNode: Identifiable, Sendable {
    public let id: String
    public let url: URL?
    public let name: String
    public let bytes: Int64
    public let isDirectory: Bool
    public let isPackage: Bool
    /// "Diğer" toplu satırı (içine inilmez, Finder'da gösterilmez).
    public let isOther: Bool
    /// En büyük 8 çocuk (+ varsa "Diğer"), boyuta göre azalan.
    public let children: [DiskMapNode]
    /// Bu klasörde taranmayan korunan öğelerin adları.
    public let lockedNames: [String]
    public var canDescend: Bool { isDirectory && !isPackage && !isOther && !children.isEmpty }
}

public enum VideoArtifactKind: String, Sendable {
    case proxy, preview, aeCache, autoSave, bigVideo

    public var title: String {
        switch self {
        case .proxy: return "Proxy"
        case .preview: return "Önizleme render'ı"
        case .aeCache: return "After Effects disk önbelleği"
        case .autoSave: return "Premiere otomatik kayıt"
        case .bigVideo: return "Büyük video"
        }
    }

    public var symbol: String {
        switch self {
        case .proxy: return "rectangle.compress.vertical"
        case .preview: return "play.rectangle"
        case .aeCache: return "memorychip"
        case .autoSave: return "clock.arrow.circlepath"
        case .bigVideo: return "film"
        }
    }
}

/// "Video projesi artıkları" listesindeki bir satır. Güvenlik her zaman .review (ev dışıysa .info).
public struct VideoArtifact: Identifiable, Sendable {
    public let item: CleanItem
    public let kind: VideoArtifactKind
    /// Artığı içeren proje klasörünün adı.
    public let project: String
    public var id: URL { item.url }
}

struct DiskMapScanResult: Sendable {
    let root: DiskMapNode
    let artifacts: [VideoArtifact]
    let unreadable: Int
    let lockedCount: Int
    let seconds: Double
}

// MARK: - İptal ve ilerleme

final class DiskMapControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelledFlag = false
    private var visited = 0
    private var unitsTotal = 0
    private var unitsDone = 0
    private var lastReport = Date.distantPast
    /// (görülen öğe sayısı, 0…1 oran). Çalışan iş parçacığından çağrılır; kısıtlanır.
    var onProgress: (@Sendable (Int, Double) -> Void)?

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelledFlag }
    func cancel() { lock.lock(); cancelledFlag = true; lock.unlock() }

    func setUnits(_ total: Int) { lock.lock(); unitsTotal = total; lock.unlock() }

    func unitDone() { lock.lock(); unitsDone += 1; lock.unlock(); report(force: false) }

    func addVisited(_ n: Int) {
        lock.lock(); visited += n; lock.unlock()
        report(force: false)
    }

    private func report(force: Bool) {
        lock.lock()
        let now = Date()
        guard force || now.timeIntervalSince(lastReport) > 0.25, let cb = onProgress else { lock.unlock(); return }
        lastReport = now
        let v = visited
        let f = unitsTotal > 0 ? min(0.99, Double(unitsDone) / Double(unitsTotal)) : 0
        lock.unlock()
        cb(v, f)
    }
}

/// Eşzamanlı iş parçacıklarından sonuç toplamak için kilitli kutu.
private final class SlotBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [T?]
    init(count: Int) { slots = Array(repeating: nil, count: count) }
    func set(_ i: Int, _ v: T) { lock.lock(); slots[i] = v; lock.unlock() }
    func values() -> [T?] { lock.lock(); defer { lock.unlock() }; return slots }
}

private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [VideoArtifact] = []
    private var unreadableCount = 0
    private var lockedTotal = 0

    func add(_ a: VideoArtifact) { lock.lock(); items.append(a); lock.unlock() }

    /// Bir klasör artık olarak raporlanınca içindeki ayrı kayıtlar düşer (aynı bayt iki kez sayılmaz).
    func removeInside(_ folder: URL) {
        let prefix = folder.path + "/"
        lock.lock()
        items.removeAll { $0.item.url.path.hasPrefix(prefix) }
        lock.unlock()
    }

    func noteUnreadable() { lock.lock(); unreadableCount += 1; lock.unlock() }
    func noteLocked(_ n: Int) { lock.lock(); lockedTotal += n; lock.unlock() }
    func snapshot() -> (items: [VideoArtifact], unreadable: Int, locked: Int) {
        lock.lock(); defer { lock.unlock() }
        return (items, unreadableCount, lockedTotal)
    }
}

// MARK: - Tarayıcı

enum DiskMapScanner {
    static let maxChildren = 8
    /// Çocuk listesi yalnız bu boyuttan büyük klasörler için saklanır (bellek sınırı).
    static let keepChildrenMin: Int64 = 20 * CleanerScanner.mb
    static let maxStoredDepth = 12
    static let minVideoFile: Int64 = 500 * CleanerScanner.mb
    static let minFolderArtifact: Int64 = CleanerScanner.mb
    static let autoSaveAgeDays = 30
    static let autoSaveKeep = 3
    static let videoExts: Set<String> = ["mov", "mp4", "mxf", "m4v", "avi", "mkv", "r3d", "braw"]
    static let previewNames: Set<String> = ["adobe premiere pro video previews", "adobe premiere pro audio previews"]
    static let autoSaveName = "adobe premiere pro auto-save"

    private struct Env {
        let home: URL
        let ctl: DiskMapControl
        let col: Collector
        let now: Date
    }

    private struct Walk {
        var node: DiskMapNode
        var bytes: Int64
        var hasVideo: Bool       // içeride (derin) video dosyası var
        var hasProxy: Bool       // içeride (derin) _Proxy dosyası var
        var allProxy: Bool       // içeride _Proxy olmayan görünür dosya yok
    }

    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey,
    ]

    static func scan(home rawHome: URL, control: DiskMapControl) -> DiskMapScanResult? {
        let started = Date()
        let home = rawHome.standardizedFileURL
        let env = Env(home: home, ctl: control, col: Collector(), now: started)
        control.setUnits(countUnits(home: home))
        let walk = walkDirectory(home, name: "Ev klasörü", depth: 0, detect: true, env: env)
        if control.isCancelled { return nil }

        // After Effects disk önbelleği ayrı bakılır (genelde Library altında, yürüyüş orayı atlar).
        for (url, outside) in aeCaches(home: home) {
            if control.isCancelled { return nil }
            let bytes = CleanerScanner.allocatedSize(url)
            guard bytes >= minFolderArtifact else { continue }
            let project = url.deletingLastPathComponent().lastPathComponent
            let item = CleanItem(
                url: url, name: "After Effects disk önbelleği", bytes: bytes,
                safety: outside ? .info : .review,
                explanation: outside
                    ? "Ev klasörü dışında. Cove buraya dokunmaz; After Effects › Ayarlar › Medya ve Disk Önbelleği › Disk Önbelleğini Boşalt ile temizle."
                    : "After Effects'in RAM önizleme disk önbelleği. Yeniden oluşturulabilir ama önizlemeler baştan işlenir; AE kapalıyken temizle.")
            env.col.add(VideoArtifact(item: item, kind: .aeCache, project: project))
        }

        let snap = env.col.snapshot()
        let sorted = snap.items.sorted { $0.item.bytes > $1.item.bytes }
        return DiskMapScanResult(root: walk.node, artifacts: sorted, unreadable: snap.unreadable,
                                 lockedCount: snap.locked, seconds: Date().timeIntervalSince(started))
    }

    // MARK: Yürüyüş

    /// İlerleme göstergesi için tahmini iş birimi sayısı: ev altındaki klasörler (Library hariç) + Library'nin klasörleri.
    private static func countUnits(home: URL) -> Int {
        func dirs(_ url: URL) -> [URL] {
            guard let list = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) else { return [] }
            return list.filter {
                let v = try? $0.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return v?.isDirectory == true && v?.isSymbolicLink != true
            }
        }
        let top = dirs(home)
        let lib = top.first { $0.lastPathComponent == "Library" }
        return max(1, top.count - (lib == nil ? 0 : 1) + (lib.map { dirs($0).count } ?? 0))
    }

    /// Korunan yol mu? Ata klasör zaten korunmuyorsa yalnız ilk 3 düzeyde tam kontrol gerekir; daha derinde paket uzantısı yeter.
    private static func isLocked(_ url: URL, name: String, childDepth: Int, home: URL) -> Bool {
        if childDepth <= 3 { return CleanerGuard.isProtected(url, home: home) }
        let ext = (name as NSString).pathExtension.lowercased()
        return !ext.isEmpty && CleanerGuard.protectedPackageExtensions.contains(ext)
    }

    private static func isProxyName(_ lower: String) -> Bool {
        lower.contains("_proxy") && videoExts.contains((lower as NSString).pathExtension)
    }

    private static func walkDirectory(_ url: URL, name: String, depth: Int, detect: Bool, env: Env) -> Walk {
        func empty(_ bytes: Int64 = 0) -> Walk {
            Walk(node: DiskMapNode(id: url.path, url: url, name: name, bytes: bytes, isDirectory: true, isPackage: false,
                                   isOther: false, children: [], lockedNames: []),
                 bytes: bytes, hasVideo: false, hasProxy: false, allProxy: true)
        }
        if env.ctl.isCancelled { return empty() }
        guard let entries = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: []) else {
            env.col.noteUnreadable()
            return empty()
        }
        env.ctl.addVisited(entries.count)

        var nodes: [DiskMapNode] = []
        var total: Int64 = 0
        var dirs: [(url: URL, name: String)] = []
        var lockedNames: [String] = []
        var hasVideo = false
        var hasProxy = false
        var allProxy = true
        let isAutoSaveFolder = detect && name.lowercased() == autoSaveName
        var autoSaves: [(url: URL, stem: String, date: Date, bytes: Int64)] = []

        for entry in entries {
            let entryName = entry.lastPathComponent
            guard let v = try? entry.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isSymbolicLink == true { continue }
            if v.isDirectory == true {
                if isLocked(entry, name: entryName, childDepth: depth + 1, home: env.home) {
                    lockedNames.append(entryName)
                    continue
                }
                if v.isPackage == true {
                    let size = CleanerScanner.allocatedSize(entry)
                    total += size
                    allProxy = false
                    if size > 0 {
                        nodes.append(DiskMapNode(id: entry.path, url: entry, name: entryName, bytes: size, isDirectory: true,
                                                 isPackage: true, isOther: false, children: [], lockedNames: []))
                    }
                } else {
                    dirs.append((entry, entryName))
                }
                continue
            }
            // Dosya
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            total += size
            if size > 0 {
                nodes.append(DiskMapNode(id: entry.path, url: entry, name: entryName, bytes: size, isDirectory: false,
                                         isPackage: false, isOther: false, children: [], lockedNames: []))
            }
            let lower = entryName.lowercased()
            let ext = (lower as NSString).pathExtension
            let isVideo = videoExts.contains(ext)
            if isVideo { hasVideo = true }
            let proxy = isProxyName(lower)
            if proxy { hasProxy = true } else if !entryName.hasPrefix(".") { allProxy = false }

            guard detect else { continue }
            if isAutoSaveFolder, ext == "prproj" {
                autoSaves.append((entry, autoSaveStem(entryName), v.contentModificationDate ?? .distantPast, size))
            } else if proxy {
                env.col.add(VideoArtifact(
                    item: CleanItem(url: entry, name: entryName, bytes: size, safety: .review,
                                    explanation: "Premiere proxy dosyası. Orijinal çekim değil; silinirse Premiere proxy'yi yeniden üretmeni ister."),
                    kind: .proxy, project: name))
            } else if isVideo, size >= minVideoFile,
                      !CleanerScanner.largeCategoryOwns(entry, bytes: size, home: env.home) {
                env.col.add(VideoArtifact(
                    item: CleanItem(url: entry, name: entryName, bytes: size, safety: .review,
                                    explanation: "500 MB'tan büyük video dosyası. Orijinal bir çekim ya da teslim edilmiş iş olabilir; emin değilsen dokunma."),
                    kind: .bigVideo, project: name))
            }
        }

        // Premiere otomatik kayıtları: her projenin en yeni 3 kopyası daima korunur (listelenmez).
        if isAutoSaveFolder, !autoSaves.isEmpty {
            let project = url.deletingLastPathComponent().lastPathComponent
            let cutoff = env.now.addingTimeInterval(-Double(autoSaveAgeDays) * 86_400)
            let groups = Dictionary(grouping: autoSaves, by: { $0.stem })
            for (_, copies) in groups {
                let ordered = copies.sorted { $0.date > $1.date }
                for old in ordered.dropFirst(autoSaveKeep) where old.date < cutoff {
                    env.col.add(VideoArtifact(
                        item: CleanItem(url: old.url, name: old.url.lastPathComponent, bytes: old.bytes, safety: .review,
                                        explanation: "\(autoSaveAgeDays) günden eski otomatik kayıt kopyası. Projenin en yeni \(autoSaveKeep) kopyası listelenmez, korunur."),
                        kind: .autoSave, project: project))
                }
            }
        }

        // Alt klasörler: üst düzeylerde paralel, derinde sıralı.
        func detectFor(_ childName: String) -> Bool {
            detect && !childName.hasPrefix(".") && !(depth == 0 && childName == "Library")
        }
        let dirList = dirs
        let results: [Walk?]
        if depth <= 1, dirList.count > 1 {
            let box = SlotBox<Walk>(count: dirList.count)
            DispatchQueue.concurrentPerform(iterations: dirList.count) { i in
                let d = dirList[i]
                box.set(i, walkDirectory(d.url, name: d.name, depth: depth + 1, detect: detectFor(d.name), env: env))
                if depth == 0 && d.name != "Library" || depth == 1 && name == "Library" { env.ctl.unitDone() }
            }
            results = box.values()
        } else {
            var list: [Walk?] = []
            for d in dirList {
                list.append(walkDirectory(d.url, name: d.name, depth: depth + 1, detect: detectFor(d.name), env: env))
                if depth == 0 && d.name != "Library" || depth == 1 && name == "Library" { env.ctl.unitDone() }
            }
            results = list
        }

        for (i, maybe) in results.enumerated() {
            guard let r = maybe else { continue }
            let d = dirList[i]
            total += r.bytes
            if r.bytes > 0 { nodes.append(r.node) }
            if r.hasVideo { hasVideo = true }
            if r.hasProxy { hasProxy = true }
            if !r.allProxy { allProxy = false }
            if detectFor(d.name), !env.ctl.isCancelled {
                classifyFolder(d.url, name: d.name, parent: name, walk: r, env: env)
            }
        }
        if env.ctl.isCancelled { return empty() }

        env.col.noteLocked(lockedNames.count)
        nodes.sort { $0.bytes > $1.bytes }
        var children: [DiskMapNode] = []
        if total >= keepChildrenMin, depth < maxStoredDepth {
            children = Array(nodes.prefix(maxChildren))
            let rest = nodes.dropFirst(maxChildren)
            let restBytes = rest.reduce(Int64(0)) { $0 + $1.bytes }
            if restBytes > 0 {
                children.append(DiskMapNode(id: url.path + "/\u{0}diger", url: nil, name: "Diğer (\(rest.count) öğe)", bytes: restBytes,
                                            isDirectory: false, isPackage: false, isOther: true, children: [], lockedNames: []))
            }
        }
        let node = DiskMapNode(id: url.path, url: url, name: name, bytes: total, isDirectory: true, isPackage: false,
                               isOther: false, children: children,
                               lockedNames: total >= keepChildrenMin ? Array(lockedNames.sorted().prefix(12)) : [])
        return Walk(node: node, bytes: total, hasVideo: hasVideo, hasProxy: hasProxy, allProxy: allProxy && hasProxy)
    }

    /// Bir alt klasör video artığı mı? (sonradan, boyutu bilinince)
    private static func classifyFolder(_ url: URL, name: String, parent: String, walk r: Walk, env: Env) {
        guard r.bytes >= minFolderArtifact else { return }
        let lower = name.lowercased()
        var kind: VideoArtifactKind?
        var text = ""
        var title = ""
        if previewNames.contains(lower) || lower.contains("preview files") {
            kind = .preview
            title = name
            text = "Premiere'in ürettiği önizleme render'ları. Premiere gerektiğinde yeniden render eder; projeyi açınca zaman çizelgesi bir süre yeniden işlenebilir."
        } else if (lower == "proxies" || lower == "proxy"), r.hasVideo {
            kind = .proxy
            title = name
            text = "Proxy klasörü. Orijinal çekimler değil; silinirse Premiere proxy'leri yeniden üretmeni ister."
        } else if r.hasProxy, r.allProxy {
            kind = .proxy
            title = name
            text = "İçindeki bütün dosyalar _Proxy dosyası. Orijinal çekim değil; silinirse proxy'ler yeniden üretilir."
        }
        guard let kind else { return }
        env.col.removeInside(url)
        env.col.add(VideoArtifact(
            item: CleanItem(url: url, name: title, bytes: r.bytes, safety: .review, explanation: text),
            kind: kind, project: parent))
    }

    /// "Proje-2024-03-05_14-22-10.prproj" → "Proje" (otomatik kayıt damgası kırpılır).
    static func autoSaveStem(_ fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        if let r = base.range(of: "-\\d{4}-\\d{2}-\\d{2}_\\d{2}-\\d{2}-\\d{2}$", options: .regularExpression) {
            return String(base[..<r.lowerBound])
        }
        return base
    }

    // MARK: After Effects disk önbelleği

    /// (klasör, ev dışı mı). Varsayılan konum + AE tercih dosyalarındaki özel konum.
    private static func aeCaches(home: URL) -> [(URL, Bool)] {
        let fm = FileManager.default
        var found: [URL] = []
        let base = home.appendingPathComponent("Library/Caches/Adobe/After Effects")
        for ver in CleanerScanner.children(of: base) where CleanerScanner.isDirectory(ver) {
            let cache = ver.appendingPathComponent("Disk Cache")
            if CleanerScanner.exists(cache) { found.append(cache) }
        }
        let prefs = home.appendingPathComponent("Library/Preferences/Adobe/After Effects")
        for ver in CleanerScanner.children(of: prefs) where CleanerScanner.isDirectory(ver) {
            for file in CleanerScanner.children(of: ver) where file.pathExtension.lowercased() == "txt" {
                guard let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size < 2_000_000,
                      let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                for line in text.split(whereSeparator: \.isNewline) {
                    let l = line.lowercased()
                    guard l.contains("disk cache"), l.contains("folder"),
                          let q1 = line.firstIndex(of: "/"),
                          let q2 = line[q1...].lastIndex(where: { $0 != "\"" && $0 != " " && $0 != "\t" }) else { continue }
                    var path = String(line[q1...q2])
                    if let end = path.firstIndex(of: "\"") { path = String(path[..<end]) }
                    var url = URL(fileURLWithPath: path).standardizedFileURL
                    guard fm.fileExists(atPath: url.path), CleanerScanner.isDirectory(url) else { continue }
                    // Seçilen klasörün içinde AE'nin kendi önbellek klasörü varsa onu al.
                    if let inner = CleanerScanner.children(of: url).first(where: {
                        let n = $0.lastPathComponent.lowercased()
                        return CleanerScanner.isDirectory($0) && (n.contains("disk cache"))
                    }) { url = inner }
                    // Yalnız adında "cache" geçen klasörler; yanlışlıkla Filmler gibi bir klasörü önermeyelim.
                    guard url.lastPathComponent.lowercased().contains("cache") else { continue }
                    found.append(url)
                }
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.path).inserted }.compactMap { url in
            let inside = CleanerGuard.isInsideHome(url, home: home)
            if inside && (CleanerGuard.isProtected(url, home: home) || CleanerGuard.isSymlink(url)) { return nil }
            return (url, !inside)
        }
    }
}
