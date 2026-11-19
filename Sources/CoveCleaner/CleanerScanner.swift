import Foundation

// Tarama mantığı. Hiçbir şey silmez; yalnız okur ve boyut ölçer.
// Önbellek sınıflandırması ve Chromium önbellek klasörü kuralları Purge'den
// (MIT lisansı, Purge katkıcıları) uyarlanmıştır: SafetyTierList.swift,
// CacheDiscoveryPaths.swift.

enum CleanerScanner {
    static let categoryOrder = ["premiere", "caches", "dev", "large", "leftovers", "ai"]

    static let mb: Int64 = 1_000_000
    static let gb: Int64 = 1_000_000_000

    static func scanCategory(id: String, context: ScanContext) -> CleanCategory? {
        switch id {
        case "caches":
            return CleanCategory(id: id, title: "Uygulama önbellekleri", sfSymbol: "shippingbox",
                                 items: sorted(scanCaches(context)))
        case "premiere":
            return CleanCategory(id: id, title: "Premiere ve Adobe", sfSymbol: "film.stack",
                                 items: sorted(scanAdobe(context)))
        case "dev":
            return CleanCategory(id: id, title: "Geliştirici artıkları", sfSymbol: "hammer",
                                 items: sorted(scanDev(context)))
        case "large":
            return CleanCategory(id: id, title: "Büyük dosyalar", sfSymbol: "doc.zipper",
                                 items: sorted(scanLarge(context)))
        case "leftovers":
            return CleanCategory(id: id, title: "Kaldırılmış uygulama artıkları", sfSymbol: "app.dashed",
                                 items: sorted(scanLeftovers(context)))
        case "ai":
            let items = sorted(scanAppleIntelligence())
            if items.isEmpty { return nil }
            return CleanCategory(id: id, title: "Apple Intelligence modelleri", sfSymbol: "sparkles",
                                 items: items)
        default:
            return nil
        }
    }

    static func sorted(_ items: [CleanItem]) -> [CleanItem] {
        items.sorted { $0.bytes > $1.bytes }
    }

    // MARK: - Ortak yardımcılar

    private static let sizeKeys: Set<URLResourceKey> = [
        .isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
    ]

    /// Diskte kapladığı alan. Sembolik bağlar izlenmez; okunamayan yerler sessizce atlanır.
    static func allocatedSize(_ url: URL) -> Int64 {
        guard let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        else { return 0 }
        if rv.isSymbolicLink == true { return 0 }
        if rv.isDirectory != true {
            return Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(sizeKeys),
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        while let next = enumerator.nextObject() {
            autoreleasepool {
                guard let file = next as? URL,
                      let v = try? file.resourceValues(forKeys: sizeKeys),
                      v.isRegularFile == true else { return }
                total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            }
        }
        return total
    }

    /// Bir klasörün doğrudan çocukları (sembolik bağlar hariç). Okunamazsa boş.
    static func children(of url: URL, includeHidden: Bool = false) -> [URL] {
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: options
        ) else { return [] }
        return items.filter { !CleanerGuard.isSymlink($0) }
    }

    static func isDirectory(_ url: URL) -> Bool {
        let rv = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return rv?.isDirectory == true && rv?.isSymbolicLink != true
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) && !CleanerGuard.isSymlink(url)
    }

    /// Taramaya uygun mu: ev içinde, korunmuyor, bağ değil.
    static func scannable(_ url: URL, _ ctx: ScanContext) -> Bool {
        CleanerGuard.isInsideHome(url, home: ctx.home)
            && !CleanerGuard.isProtected(url, home: ctx.home)
            && !CleanerGuard.isSymlink(url)
    }

    static func lib(_ ctx: ScanContext, _ rel: String) -> URL {
        ctx.home.appendingPathComponent("Library").appendingPathComponent(rel)
    }

    // MARK: - 1. Uygulama önbellekleri

    /// Başka kategorilere ait ~/Library/Caches klasörleri (çift sayımı önlemek için).
    static func cacheBelongsElsewhere(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("com.adobe.") || lower.hasPrefix("adobe") || lower == "csxs" { return true }
        return devCacheNames.contains(lower)
    }

    static let devCacheNames: Set<String> = [
        "homebrew", "pip", "pip-tools", "yarn", "cocoapods", "go-build", "com.apple.dt.xcode",
        "pnpm", "ms-playwright", "node-gyp", "typescript", "pypoetry", "deno", "bun",
    ]

    /// Purge SafetyTierList.definitelySafeBundlePrefixes (MIT) + birkaç ek.
    static let safeCachePrefixes: [String] = [
        "com.google.chrome", "org.mozilla.firefox", "com.brave.browser", "company.thebrowser.browser",
        "com.spotify.client", "com.tinyspeck.slackmacgap", "com.figma.desktop", "us.zoom.xos",
        "com.microsoft.vscode", "com.todesktop", "com.raycast.macos", "com.runningwithcrayons.alfred",
        "com.hnc.discord", "net.whatsapp.whatsapp", "ru.keepcoder.telegram", "notion.id", "com.linear",
        "com.loom.desktop", "com.grammarly", "com.microsoft.teams", "com.microsoft.edgemac",
        "com.operasoftware.opera", "com.vivaldi.vivaldi",
    ]

    /// Önbellek klasörü adları (tam eşleşme) — uygulamalar bunları kendiliğinden yeniden oluşturur.
    static let safeCacheNames: Set<String> = [
        "google", "firefox", "bravesoftware", "microsoft edge", "spotify", "slack", "discord",
        "gpucache", "shadercache", "code cache", "cacheddata", "component_crx_cache",
        "chrome_crashpad_handler", "lsmimagecache", "sharedimagecache",
    ]

    /// Purge SafetyTierList.checkFirst (MIT): silinebilir ama kullanıcıya bedeli var.
    static let checkFirstCaches: Set<String> = [
        "com.apple.spotlight", "com.apple.mail", "com.apple.photos", "com.apple.music", "com.apple.maps",
        "com.apple.geoservices", "com.dropbox.client2", "com.google.googledrive", "com.google.drivefs",
        "com.microsoft.onedrive", "com.apple.cloudd", "com.1password.1password", "com.apple.icloud",
        "cloudkit", "geoservices", "onedrive",
    ]

    static func scanCaches(_ ctx: ScanContext) -> [CleanItem] {
        var items: [CleanItem] = []
        let cachesRoot = lib(ctx, "Caches")
        for dir in children(of: cachesRoot) {
            let name = dir.lastPathComponent
            guard !cacheBelongsElsewhere(name), scannable(dir, ctx) else { continue }
            let size = allocatedSize(dir)
            guard size >= 5 * mb else { continue }
            items.append(classifyCache(url: dir, name: name, bytes: size, ctx: ctx))
        }
        items += scanApplicationSupportCaches(ctx)
        return items
    }

    static func classifyCache(url: URL, name: String, bytes: Int64, ctx: ScanContext) -> CleanItem {
        let lower = name.lowercased()
        let runningMatch = folderAppRunning(lower, ctx)
        if checkFirstCaches.contains(lower) {
            return CleanItem(url: url, name: name, bytes: bytes, safety: .review,
                             explanation: "Silinebilir ama bedeli var: yeniden eşitleme, dizinleme ya da yeniden oturum açma gerekebilir.")
        }
        let knownSafe = lower.hasSuffix(".shipit")
            || safeCacheNames.contains(lower)
            || safeCachePrefixes.contains { lower.hasPrefix($0) }
        if knownSafe {
            if runningMatch {
                return CleanItem(url: url, name: name, bytes: bytes, safety: .review,
                                 explanation: runningKnownSafeText)
            }
            let text = lower.hasSuffix(".shipit")
                ? "Uygulama güncellemesinden kalan indirme. Güncelleme bittiyse gereksiz."
                : "Bilinen güvenli önbellek. Uygulama gerektiğinde yeniden oluşturur."
            return CleanItem(url: url, name: name, bytes: bytes, safety: .safe, explanation: text)
        }
        if lower.hasPrefix("com.apple.") {
            return CleanItem(url: url, name: name, bytes: bytes, safety: .review,
                             explanation: "macOS bileşeninin önbelleği. Genelde yeniden oluşur ama sistem bir süre yavaşlayabilir; emin değilsen bırak.")
        }
        return CleanItem(url: url, name: name, bytes: bytes, safety: .review,
                         explanation: runningMatch
                            ? "Tanınmayan önbellek ve uygulama açık. İçeriğine Finder'da bakıp karar ver."
                            : "Tanınmayan önbellek. Çoğu uygulama yeniden oluşturur, ama bazıları indirilmiş içerik tutar; kontrol et.")
    }

    static let runningKnownSafeText = "Bilinen güvenli önbellek, ama uygulama şu an açık. Kapatıp öyle temizlemek daha iyi."
    static let runningChromiumText = "Tarayıcı/Electron önbelleği; uygulama açık olduğu için önce kapatman iyi olur."

    /// Klasör adı paket kimliğinden farklı olan bilinen önbellekler (ör. Chrome → "Google").
    static let folderAppAliases: [String: [String]] = [
        "google": ["com.google.chrome"], "bravesoftware": ["com.brave.browser"],
        "microsoft edge": ["com.microsoft.edgemac"], "firefox": ["org.mozilla.firefox"],
        "spotify": ["com.spotify.client"], "slack": ["com.tinyspeck.slackmacgap"],
        "discord": ["com.hnc.discord"], "code": ["com.microsoft.vscode"],
    ]

    /// Klasörün ait olduğu uygulama şu an açık mı (paket kimliği, ad ya da bilinen takma ad).
    static func folderAppRunning(_ lower: String, _ ctx: ScanContext) -> Bool {
        if ctx.runningAppNames.contains(lower) { return true }
        let aliases = folderAppAliases[lower] ?? []
        return ctx.runningBundleIDs.contains { id in
            let l = id.lowercased()
            return l == lower || aliases.contains { l == $0 || l.hasPrefix($0 + ".") }
        }
    }

    /// Bir kategoride, şu an açık uygulamalar yüzünden "kontrol et"e düşürülen öğelerin
    /// kullanıcıya gösterilecek açıklaması. Güvenlik kararını değiştirmez, yalnız gerekçeyi söyler.
    static func downgradeNotes(for category: CleanCategory, context ctx: ScanContext) -> [String] {
        switch category.id {
        case "premiere":
            let downgraded = category.items.filter { $0.safety == .review && $0.name != "Analyzer Cache Files" && ($0.explanation.hasPrefix(adobeRunningText) || $0.explanation == adobeCacheRunningText) }
            guard !downgraded.isEmpty else { return [] }
            let names = runningAdobeNames(ctx)
            let who = names.isEmpty ? "Bir Adobe uygulaması" : names.joined(separator: ", ")
            return ["\(who) açık olduğu için Adobe önbellekleri (\(CleanerFormat.bytes(downgraded.reduce(0) { $0 + $1.bytes }))) kontrol bekliyor. Kapatıp yeniden tarayınca güvenliye döner."]
        case "caches":
            let downgraded = category.items.filter { $0.explanation == runningKnownSafeText || $0.explanation == runningChromiumText }
            guard !downgraded.isEmpty else { return [] }
            var apps: [String] = []
            for item in downgraded {
                let app = item.name.components(separatedBy: " › ").first ?? item.name
                let label = prettyAppName(app)
                if !apps.contains(label) { apps.append(label) }
            }
            return ["Çalışan uygulamaların önbellekleri kontrol bekliyor (\(apps.prefix(4).joined(separator: ", ")) · \(CleanerFormat.bytes(downgraded.reduce(0) { $0 + $1.bytes })))."]
        default:
            return []
        }
    }

    static func prettyAppName(_ folder: String) -> String {
        switch folder.lowercased() {
        case "google", "com.google.chrome": return "Chrome"
        case "com.spotify.client", "spotify": return "Spotify"
        case "com.tinyspeck.slackmacgap", "slack": return "Slack"
        case "com.hnc.discord", "discord": return "Discord"
        case "bravesoftware", "com.brave.browser": return "Brave"
        case "com.microsoft.vscode", "code": return "VS Code"
        default:
            if folder.contains("."), let last = folder.split(separator: ".").last { return String(last).capitalized }
            return folder
        }
    }

    static func runningAdobeNames(_ ctx: ScanContext) -> [String] {
        let table: [(String, String)] = [
            ("com.adobe.premierepro", "Premiere"), ("com.adobe.ame", "Media Encoder"),
            ("com.adobe.aftereffects", "After Effects"), ("com.adobe.audition", "Audition"),
            ("com.adobe.photoshop", "Photoshop"), ("com.adobe.illustrator", "Illustrator"),
            ("com.adobe.lightroom", "Lightroom"), ("com.adobe.indesign", "InDesign"),
        ]
        let ids = ctx.runningBundleIDs.map { $0.lowercased() }
        return table.filter { entry in ids.contains { $0.hasPrefix(entry.0) } }.map(\.1)
    }

    // Chromium/Electron önbellekleri (Purge CacheDiscoveryPaths'ten uyarlandı, MIT).
    static let chromiumDirectCacheNames: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "ShaderCache", "GrShaderCache", "DawnCache",
        "DawnWebGPUCache", "DawnGraphiteCache", "GraphiteDawnCache", "CachedData", "component_crx_cache",
    ]
    static let chromiumProfileCacheNames: Set<String> = [
        "GPUCache", "ShaderCache", "Code Cache", "Cache", "DawnCache", "DawnWebGPUCache",
        "DawnGraphiteCache", "GraphiteDawnCache",
    ]
    static let chromiumMarkers = ["Local State", "Network Persistent State"]

    static func isChromiumDataFolder(_ url: URL) -> Bool {
        chromiumMarkers.contains { exists(url.appendingPathComponent($0)) }
    }

    /// "Cache" adı tek başına yetmez; içinde Chromium düzeni olmalı (Purge #226).
    static func hasChromiumHTTPCacheLayout(_ url: URL) -> Bool {
        if isDirectory(url.appendingPathComponent("Cache_Data")) { return true }
        return ["index", "data_0"].allSatisfy { exists(url.appendingPathComponent($0)) }
    }

    static func isChromiumCacheFolder(_ url: URL, names: Set<String>) -> Bool {
        let name = url.lastPathComponent
        guard names.contains(name), isDirectory(url) else { return false }
        return name != "Cache" || hasChromiumHTTPCacheLayout(url)
    }

    static func scanApplicationSupportCaches(_ ctx: ScanContext) -> [CleanItem] {
        let root = lib(ctx, "Application Support")
        var items: [CleanItem] = []
        for appRoot in children(of: root) where isDirectory(appRoot) {
            let appName = appRoot.lastPathComponent
            let lower = appName.lowercased()
            if lower == "adobe" || lower.hasPrefix("com.apple.") || !scannable(appRoot, ctx) { continue }

            // Uygulama kökü ve en çok iki seviye altındaki Chromium depoları.
            var storages: [URL] = []
            var level = [appRoot]
            if isChromiumDataFolder(appRoot) { storages.append(appRoot) }
            for _ in 1...2 {
                level = level.flatMap { children(of: $0).filter { isDirectory($0) && $0.lastPathComponent != "Service Worker" } }
                storages += level.filter(isChromiumDataFolder)
            }

            var seen = Set<String>()
            var candidates: [URL] = []
            for storage in storages {
                for child in children(of: storage) {
                    if isChromiumCacheFolder(child, names: chromiumDirectCacheNames) {
                        candidates.append(child)
                    } else if isDirectory(child), exists(child.appendingPathComponent("Preferences")) {
                        // Profil klasörü (Default, Profile 1 …)
                        for c in children(of: child) where isChromiumCacheFolder(c, names: chromiumProfileCacheNames) {
                            candidates.append(c)
                        }
                    }
                }
            }
            let crashpad = appRoot.appendingPathComponent("Crashpad/completed")
            if isDirectory(crashpad) { candidates.append(crashpad) }

            let running = folderAppRunning(lower, ctx)
            for url in candidates {
                let path = url.standardizedFileURL.path
                guard !path.contains("/Service Worker/"), seen.insert(path).inserted, scannable(url, ctx) else { continue }
                let size = allocatedSize(url)
                guard size >= 5 * mb else { continue }
                let rel = String(path.dropFirst(appRoot.standardizedFileURL.path.count + 1))
                items.append(CleanItem(
                    url: url, name: "\(appName) › \(rel)", bytes: size,
                    safety: running ? .review : .safe,
                    explanation: running
                        ? runningChromiumText
                        : "Tarayıcı/Electron önbelleği (GPU, kod, HTTP). Uygulama açılınca yeniden oluşturur."
                ))
            }
        }
        return items
    }

    // MARK: - 2. Premiere ve Adobe

    static func adobeVideoAppRunning(_ ctx: ScanContext) -> Bool {
        ctx.runningBundleIDs.contains { id in
            let l = id.lowercased()
            return l.hasPrefix("com.adobe.premierepro") || l.hasPrefix("com.adobe.ame")
                || l.hasPrefix("com.adobe.aftereffects") || l.hasPrefix("com.adobe.audition")
        }
    }

    /// Arka planda hep çalışan Creative Cloud yardımcıları sayılmaz; yalnız asıl uygulamalar.
    static let adobeMainAppPrefixes = [
        "com.adobe.premierepro", "com.adobe.ame", "com.adobe.aftereffects", "com.adobe.audition",
        "com.adobe.photoshop", "com.adobe.illustrator", "com.adobe.lightroom", "com.adobe.indesign",
        "com.adobe.character-animator", "com.adobe.prelude",
    ]

    static func anyAdobeAppRunning(_ ctx: ScanContext) -> Bool {
        ctx.runningBundleIDs.contains { id in
            let l = id.lowercased()
            return adobeMainAppPrefixes.contains { l.hasPrefix($0) }
        }
    }

    /// Premiere'in medya önbelleği konumları: com.Adobe.Common *.plist → "Media Cache".
    static func adobeMediaCacheRoots(_ ctx: ScanContext) -> (files: [URL], database: [URL]) {
        var files: [URL] = []
        var database: [URL] = []
        let common = lib(ctx, "Application Support/Adobe/Common")
        files.append(common.appendingPathComponent("Media Cache Files"))
        database.append(common.appendingPathComponent("Media Cache"))
        for plist in children(of: lib(ctx, "Preferences")) {
            let name = plist.lastPathComponent
            guard name.hasPrefix("com.Adobe.Common"), name.hasSuffix(".plist"),
                  let data = try? Data(contentsOf: plist),
                  let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let mc = dict["Media Cache"] as? [String: Any] else { continue }
            if let folder = mc["FolderPath"] as? String, !folder.isEmpty {
                files.append(URL(fileURLWithPath: folder).appendingPathComponent("Media Cache Files"))
            }
            if let db = mc["DatabasePath"] as? String, !db.isEmpty {
                database.append(URL(fileURLWithPath: db).appendingPathComponent("Media Cache"))
            }
        }
        func unique(_ urls: [URL]) -> [URL] {
            var seen = Set<String>()
            return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
        }
        return (unique(files), unique(database))
    }

    static let adobeRunningText = "Premiere/Media Encoder şu an açık. Açıkken silmek projeyi bozmaz ama önbelleği kilitler; önce kapat."
    static let adobeCacheRunningText = "Adobe önbelleği; bir Adobe uygulaması açık olduğu için önce kapatman daha iyi."

    static func scanAdobe(_ ctx: ScanContext) -> [CleanItem] {
        var items: [CleanItem] = []
        let videoRunning = adobeVideoAppRunning(ctx)
        let runningNote = adobeRunningText
        let roots = adobeMediaCacheRoots(ctx)

        func add(_ url: URL, name: String, safeText: String, minBytes: Int64 = mb, alwaysReview: Bool = false) {
            guard exists(url) else { return }
            if !CleanerGuard.isInsideHome(url, home: ctx.home) {
                // Harici disk vb.: ev dışında hiçbir şeyi taşımayız.
                let size = allocatedSize(url)
                guard size >= minBytes else { return }
                items.append(CleanItem(url: url, name: name, bytes: size, safety: .info,
                                       explanation: "Ev klasörü dışında (\(url.deletingLastPathComponent().path)). Cove buraya dokunmaz; Premiere › Ayarlar › Medya Önbelleği › Sil ile temizle."))
                return
            }
            guard scannable(url, ctx) else { return }
            let size = allocatedSize(url)
            guard size >= minBytes else { return }
            let safety: CleanSafety = (videoRunning || alwaysReview) ? .review : .safe
            items.append(CleanItem(url: url, name: name, bytes: size, safety: safety,
                                   explanation: videoRunning ? runningNote + " " + safeText : safeText))
        }

        for url in roots.files {
            add(url, name: "Medya Önbelleği Dosyaları",
                safeText: "Premiere'in içe aktarma sırasında ürettiği uyumlu ses (.cfa) ve indeks dosyaları. Premiere gerektiğinde yeniden oluşturur; projeyi ilk açışta bir süre yeniden işler. En iyisi Premiere kapalıyken temizlemek.")
        }
        for url in roots.database {
            add(url, name: "Medya Önbelleği Veritabanı",
                safeText: "Medya önbelleğinin veritabanı. Premiere kapalıyken silinirse yeniden kurulur.")
        }
        let common = lib(ctx, "Application Support/Adobe/Common")
        add(common.appendingPathComponent("Peak Files"), name: "Peak Files (ses dalga formları)",
            safeText: "Ses dalga formu önbelleği (.pek). Premiere/Audition açılınca yeniden çizer.")
        add(common.appendingPathComponent("Analyzer Cache Files"), name: "Analyzer Cache Files",
            safeText: "Medya analiz önbelleği (sahne/konuşma algılama). Yeniden oluşturulabilir ama analizler tekrar çalışır; kontrol et.",
            alwaysReview: true)

        // ~/Library/Caches altındaki Adobe önbellekleri.
        let anyAdobe = anyAdobeAppRunning(ctx)
        for dir in children(of: lib(ctx, "Caches")) {
            let name = dir.lastPathComponent
            let lower = name.lowercased()
            guard lower.hasPrefix("com.adobe.") || lower.hasPrefix("adobe") || lower == "csxs",
                  scannable(dir, ctx) else { continue }
            let size = allocatedSize(dir)
            guard size >= 5 * mb else { continue }
            let thisRunning = ctx.runningBundleIDs.contains { id in
                let l = id.lowercased()
                return l == lower || lower.hasPrefix(l) || l.hasPrefix(lower)
            }
            let isMainAppCache = adobeMainAppPrefixes.contains { lower.hasPrefix($0) }
            // Uygulamaya özel önbellek: yalnız o uygulama açıksa; ortak olanlar (Adobe, CSXS): herhangi biri açıksa.
            let review = isMainAppCache ? (thisRunning || (lower.hasPrefix("com.adobe.premierepro") && videoRunning)) : (thisRunning || anyAdobe)
            items.append(CleanItem(url: dir, name: name, bytes: size, safety: review ? .review : .safe,
                                   explanation: review
                                    ? adobeCacheRunningText
                                    : "Adobe uygulama önbelleği. Uygulama açılınca yeniden oluşturur."))
        }
        return items
    }

    // MARK: - 3. Geliştirici artıkları

    static func scanDev(_ ctx: ScanContext) -> [CleanItem] {
        let candidates: [(String, String, String)] = [
            ("Library/Caches/Homebrew", "Homebrew indirmeleri", "brew'ün indirdiği paket arşivleri. Gerekirse yeniden indirilir (brew cleanup ile aynı)."),
            (".npm/_cacache", "npm önbelleği", "npm paket önbelleği. Sonraki kurulumda yeniden indirilir."),
            (".npm/_npx", "npx önbelleği", "npx ile çalıştırılan geçici paketler. Sonraki kullanımda yeniden indirilir."),
            ("Library/Caches/pip", "pip önbelleği", "Python paket önbelleği. Yeniden indirilir."),
            (".cache/pip", "pip önbelleği (.cache)", "Python paket önbelleği. Yeniden indirilir."),
            ("Library/Caches/Yarn", "Yarn önbelleği", "Yarn paket önbelleği. Yeniden indirilir."),
            (".yarn/berry/cache", "Yarn Berry önbelleği", "Yarn paket önbelleği. Yeniden indirilir."),
            ("Library/Caches/pnpm", "pnpm önbelleği", "pnpm meta veri önbelleği. Yeniden indirilir."),
            ("Library/Caches/CocoaPods", "CocoaPods önbelleği", "CocoaPods önbelleği. Yeniden indirilir."),
            ("Library/Caches/go-build", "Go derleme önbelleği", "Go derleme önbelleği. Sonraki derlemede yeniden oluşur."),
            (".bun/install/cache", "Bun önbelleği", "Bun paket önbelleği. Yeniden indirilir."),
            ("Library/Developer/Xcode/DerivedData", "Xcode DerivedData", "Xcode derleme çıktıları. Sonraki derlemede yeniden oluşur."),
            ("Library/Developer/CoreSimulator/Caches", "Simülatör önbellekleri", "iOS simülatörü önbellekleri. Yeniden oluşur."),
            ("Library/Caches/com.apple.dt.Xcode", "Xcode önbelleği", "Xcode önbelleği. Yeniden oluşur."),
            (".gradle/caches", "Gradle önbelleği", "Gradle bağımlılık/derleme önbelleği. Yeniden indirilir."),
        ]
        var items: [CleanItem] = []
        for (rel, name, text) in candidates {
            let url = ctx.home.appendingPathComponent(rel)
            guard exists(url), scannable(url, ctx) else { continue }
            let size = allocatedSize(url)
            guard size >= mb else { continue }
            items.append(CleanItem(url: url, name: name, bytes: size, safety: .safe, explanation: text))
        }
        // Playwright tarayıcıları: yeniden indirmek zahmetli olabilir → kontrol et.
        let playwright = lib(ctx, "Caches/ms-playwright")
        if exists(playwright), scannable(playwright, ctx) {
            let size = allocatedSize(playwright)
            if size >= mb {
                items.append(CleanItem(url: playwright, name: "Playwright tarayıcıları", bytes: size, safety: .review,
                                       explanation: "Playwright'ın indirdiği tarayıcılar. Silinirse `npx playwright install` ile yeniden indirilmeli."))
            }
        }
        return items
    }

    // MARK: - 4. Büyük dosyalar

    static let largeRootNames = ["Downloads", "Movies", "Desktop"]

    /// "Büyük dosyalar" kategorisi bu dosyayı listeler mi? (video artıkları çift saymasın diye aynı kural)
    /// Kural: kök klasörlerden birinin altında, yol parçalarında gizli (.) ad yok ve boyut >= 1 GB.
    static func largeCategoryOwns(_ url: URL, bytes: Int64, home: URL) -> Bool {
        guard bytes >= gb else { return false }
        let path = url.standardizedFileURL.path
        for rootName in largeRootNames {
            let prefix = home.standardizedFileURL.appendingPathComponent(rootName).path + "/"
            if path.hasPrefix(prefix) {
                return !path.dropFirst(prefix.count).split(separator: "/").contains { $0.hasPrefix(".") }
            }
        }
        return false
    }

    static func scanLarge(_ ctx: ScanContext) -> [CleanItem] {
        var items: [CleanItem] = []
        let roots = largeRootNames.map { ctx.home.appendingPathComponent($0) }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                      .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        for root in roots where exists(root) && scannable(root, ctx) {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }
            while let next = enumerator.nextObject() {
                autoreleasepool {
                    guard let url = next as? URL,
                          let v = try? url.resourceValues(forKeys: Set(keys)) else { return }
                    if v.isSymbolicLink == true { return }
                    if v.isDirectory == true {
                        if CleanerGuard.isProtected(url, home: ctx.home) { enumerator.skipDescendants() }
                        return   // paketler (.fcpbundle, .app …) raporlanmaz
                    }
                    guard v.isRegularFile == true else { return }
                    let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                    guard size >= gb, !CleanerGuard.isProtected(url, home: ctx.home) else { return }
                    let folder = root.lastPathComponent
                    let ext = url.pathExtension.lowercased()
                    let partial = ["crdownload", "download", "part", "partial"].contains(ext)
                    let rel = String(url.standardizedFileURL.path.dropFirst(ctx.home.standardizedFileURL.path.count + 1))
                    items.append(CleanItem(
                        url: url, name: url.lastPathComponent, bytes: size, safety: .review,
                        explanation: partial
                            ? "~/\(rel) — yarım kalmış bir indirme. Tarayıcıda hâlâ iniyor olabilir; indirme bitmediyse dokunma."
                            : "~/\(rel) — \(folder) klasöründe 1 GB'tan büyük dosya. Kendin karar ver; hâlâ kullandığın bir çekim ya da proje olabilir."))
                }
            }
        }
        return items
    }

    // MARK: - 5. Kaldırılmış uygulama artıkları

    /// Yüklü uygulamaların paket kimlikleri ve adları.
    static func installedApps(_ ctx: ScanContext) -> (ids: Set<String>, names: Set<String>) {
        var ids = Set<String>()
        var names = Set<String>()
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            ctx.home.appendingPathComponent("Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"),
            URL(fileURLWithPath: "/Library/Application Support"),   // yardımcı uygulamalar (ör. Logi, Adobe)
        ]
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else { continue }
            while let next = enumerator.nextObject() {
                autoreleasepool {
                    guard let url = next as? URL else { return }
                    if enumerator.level > 4 { enumerator.skipDescendants(); return }
                    guard url.pathExtension == "app" else { return }
                    names.insert(url.deletingPathExtension().lastPathComponent.lowercased())
                    if let bundle = Bundle(url: url) {
                        if let id = bundle.bundleIdentifier { ids.insert(id.lowercased()) }
                        for key in ["CFBundleName", "CFBundleDisplayName"] {
                            if let n = bundle.object(forInfoDictionaryKey: key) as? String { names.insert(n.lowercased()) }
                        }
                    }
                }
            }
        }
        for id in ctx.runningBundleIDs { ids.insert(id.lowercased()) }
        return (ids, names)
    }

    /// "com.vendor.app" biçiminde mi (en az üç parça, yalnız güvenli karakterler).
    static func looksLikeBundleID(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.allSatisfy({ !$0.isEmpty }) else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return s.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// Hiçbir yüklü/çalışan uygulamayla ilişkisi yoksa true. Belirsizse false (dokunma).
    static func isOrphan(_ rawID: String, installed: (ids: Set<String>, names: Set<String>)) -> Bool {
        let id = rawID.lowercased()
        guard looksLikeBundleID(id) else { return false }
        if id.hasPrefix("com.apple.") || id.hasPrefix("group.") || id.hasPrefix("apple") { return false }
        // Aynı üreticiden yüklü bir uygulama varsa belirsiz say (eski sürüm, yardımcı vb.).
        let v = vendor(id)
        for app in installed.ids {
            if app == id || id.hasPrefix(app + ".") || app.hasPrefix(id + ".") { return false }
            if vendor(app) == v { return false }
        }
        // Son parça yüklü bir uygulamanın adına benziyorsa yine belirsiz.
        if let last = id.split(separator: ".").last.map(String.init), installed.names.contains(last) { return false }
        return true
    }

    static func scanLeftovers(_ ctx: ScanContext) -> [CleanItem] {
        let installed = installedApps(ctx)
        var items: [CleanItem] = []

        func add(_ url: URL, id: String, kind: String) {
            guard scannable(url, ctx) else { return }
            let size = allocatedSize(url)
            items.append(CleanItem(
                url: url, name: "\(id) (\(kind))", bytes: size, safety: .review,
                explanation: "\(kind): \(id) kimliğine sahip yüklü bir uygulama bulunamadı. Uygulama kaldırılmış olabilir; harici diskten çalışan bir uygulamaysa ya da yeniden kuracaksan tutmak isteyebilirsin."))
        }

        var groupBytes: [String: Int64] = [:]
        // Application Support
        for dir in children(of: lib(ctx, "Application Support")) where isDirectory(dir) {
            let id = dir.lastPathComponent
            if isOrphan(id, installed: installed) { add(dir, id: id, kind: "Uygulama verisi") }
        }
        // Containers (yalnız Tam Disk Erişimi varken; yoksa macOS her uygulama için izin sorar)
        if ctx.fullDiskAccess {
            for dir in children(of: lib(ctx, "Containers")) where isDirectory(dir) {
                let id = dir.lastPathComponent
                if isOrphan(id, installed: installed) { add(dir, id: id, kind: "Konteyner") }
            }
        }
        for item in items {
            let id = String(item.name.split(separator: " ").first ?? "").lowercased()
            groupBytes[id, default: 0] += item.bytes
        }
        // Preferences plist'leri: yalnız artığı başka yerde de bulunan kimlikler için
        // (tek başına birkaç KB'lik plist'leri listeleyip kalabalık yapmamak için).
        for plist in children(of: lib(ctx, "Preferences")) where plist.pathExtension == "plist" {
            let id = plist.deletingPathExtension().lastPathComponent
            guard groupBytes[id.lowercased()] != nil, isOrphan(id, installed: installed) else { continue }
            add(plist, id: id, kind: "Tercih dosyası")
        }
        // Yalnız 1 MB üstü toplamı olan kimlikleri göster.
        var totals: [String: Int64] = [:]
        for item in items {
            let id = String(item.name.split(separator: " ").first ?? "").lowercased()
            totals[id, default: 0] += item.bytes
        }
        return items.filter {
            let id = String($0.name.split(separator: " ").first ?? "").lowercased()
            return (totals[id] ?? 0) >= mb
        }
    }

    // MARK: - 6. Apple Intelligence modelleri (salt bilgi)

    static let aiAssetHints: [(String, String)] = [
        ("FM_GenerativeModels", "Temel üretken dil modeli"),
        ("FM_Visual", "Görsel üretim modeli (Image Playground)"),
        ("FM_Overrides", "Model ayarları"),
        ("IF_Planner", "Siri/Intelligence planlayıcı"),
        ("SummarizationKit", "Özetleme"),
        ("Photos_MagicCleanup", "Fotoğraflar › Temizle"),
        ("Photos_SpatialPhotosRelive", "Uzamsal fotoğraflar"),
        ("Handwriting_Synthesis", "El yazısı sentezi"),
        ("Shortcuts_Generator", "Kestirmeler üretici"),
        ("TKModelMessages", "Mesaj modelleri"),
        ("Siri_", "Siri"),
        ("SearchQueryUnderstanding", "Arama anlama"),
        ("Speech_", "Konuşma tanıma"),
        ("Translation_", "Çeviri"),
        ("LinguisticData", "Dil verisi"),
        ("Vision_", "Görüntü anlama"),
    ]

    static func scanAppleIntelligence() -> [CleanItem] {
        let root = URL(fileURLWithPath: "/System/Library/AssetsV2")
        var items: [CleanItem] = []
        for dir in children(of: root) {
            let name = dir.lastPathComponent
            guard name.hasPrefix("com_apple_MobileAsset_UAF_") else { continue }
            let short = String(name.dropFirst("com_apple_MobileAsset_UAF_".count))
            let label = aiAssetHints.first { short.hasPrefix($0.0) }?.1
            if (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) == nil {
                // SIP korumalı: boyut okunamıyor. Yalnız ana üretken modeli göster.
                if short.hasPrefix("FM_") {
                    items.append(CleanItem(
                        url: dir, name: (label ?? short) + " (\(short))", bytes: 0, safety: .info,
                        explanation: "macOS bu klasörü koruyor; boyutu okunamıyor (genelde birkaç GB). Cove silemez; yer açmak için Sistem Ayarları › Apple Intelligence ve Siri'den özelliği kapat."))
                }
                continue
            }
            let size = allocatedSize(dir)
            guard size >= 10 * mb else { continue }
            items.append(CleanItem(
                url: dir, name: label.map { "\($0) (\(short))" } ?? short, bytes: size, safety: .info,
                explanation: "macOS'in cihaz üstü model dosyası. Cove bunu silemez: sistem klasöründe ve yönetici izni ister. Yer açmak için Sistem Ayarları › Apple Intelligence ve Siri'den özelliği kapatabilirsin; macOS modelleri kendisi kaldırır."))
        }
        return items
    }

    // MARK: - Tam Disk Erişimi

    /// Tam Disk Erişimi var mı? Yalnız TCC korumalı bir klasörün listesini okumayı dener.
    static func detectFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let probes = ["Library/Safari", "Library/Mail", "Library/Application Support/com.apple.TCC"]
        for rel in probes {
            if (try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(rel).path)) != nil {
                return true
            }
        }
        return false
    }
}
