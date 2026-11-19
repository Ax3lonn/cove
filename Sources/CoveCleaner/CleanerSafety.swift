import Foundation

// Güvenlik kuralları. Temizleyicinin en önemli dosyası.
//
// Bazı kurallar açık kaynak Purge uygulamasından (MIT lisansı, telif hakkı
// Purge katkıcılarına aittir) uyarlanmıştır: SafetyTierList, CacheDiscoveryPaths
// ve FileDeleter'daki korunan kök listeleri. MIT lisansı kopyalanan/uyarlanan
// kısımlar için izin bildirimini korumamızı ister; bu not o amaçla burada.

/// Taramada kullanılan, Sendable bağlam.
struct ScanContext: Sendable {
    let home: URL
    let runningBundleIDs: Set<String>
    let runningAppNames: Set<String>
    let fullDiskAccess: Bool
}

enum CleanerGuard {
    /// Ev klasörüne göre asla dokunulmayan yollar (ve altındaki her şey).
    static let protectedRelativePaths: [String] = [
        "Documents/Beyin",                       // kullanıcının not kasası
        "Library/Mobile Documents",              // iCloud Drive
        "Library/CloudStorage",                  // OneDrive/Dropbox/Google Drive
        "Library/Keychains",
        "Library/Mail",
        "Library/Messages",
        "Library/Photos",
        "Library/Safari",
        "Library/Cookies",
        "Library/Accounts",
        "Library/Calendars",
        "Library/IdentityServices",
        "Library/Passes",
        "Library/Sharing",
        "Library/Suggestions",
        "Library/HomeKit",
        "Library/Group Containers",
        "Library/Application Support/AddressBook",
        "Library/Application Support/MobileSync",      // iPhone yedekleri
        "Library/Application Support/CallHistoryDB",
        "Library/Application Support/CallHistoryTransactions",
        "Library/Application Support/Knowledge",
        "Library/Application Support/com.apple.TCC",
        "Library/Application Support/com.apple.sharedfilelist",
        "Library/Application Support/CloudDocs",
        "Library/Application Support/FileProvider",
        "Library/Application Support/SyncServices",
        "Library/Application Support/iCloud",
        "Library/Application Support/FaceTime",
        "Pictures",
        "Music",
        ".ssh",
        ".gnupg",
    ]

    /// Ev klasörü altında doğrudan taşınmaması gereken kök klasörler (kendileri).
    static let protectedRootsThemselves: [String] = [
        "", "Library", "Library/Caches", "Library/Application Support", "Library/Preferences",
        "Library/Containers", "Library/Developer", "Library/Developer/Xcode", "Desktop", "Documents",
        "Downloads", "Movies", "Applications", ".npm", ".cache", "Library/Application Support/Adobe",
        "Library/Application Support/Adobe/Common",
    ]

    /// Bu uzantılı paketlerin içine ya da kendilerine asla dokunulmaz.
    static let protectedPackageExtensions: Set<String> = [
        "photoslibrary", "photolibrary", "musiclibrary", "tvlibrary", "fcpbundle", "imovielibrary",
        "aplibrary", "migratedphotolibrary", "keychain", "keychain-db",
    ]

    /// APFS çoğunlukla harf duyarsızdır; korunan yol eşleşmesi de harf duyarsız olmalı (yalnız eşleşmeyi genişletir).
    static func hasPrefixCI(_ path: String, _ prefix: String) -> Bool {
        path.range(of: prefix, options: [.caseInsensitive, .anchored]) != nil
    }

    static func equalsOrInside(_ path: String, _ base: String) -> Bool {
        path.compare(base, options: .caseInsensitive) == .orderedSame || hasPrefixCI(path, base + "/")
    }

    static func homePath(_ home: URL) -> String {
        home.standardizedFileURL.path
    }

    /// Yol ev klasörünün altında mı (ev klasörünün kendisi değil).
    static func isInsideHome(_ url: URL, home: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let h = homePath(home)
        return hasPrefixCI(path, h + "/") && !path.contains("/../")
    }

    /// Korunan bir yolun içinde mi (tarama da yapılmaz).
    static func isProtected(_ url: URL, home: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let h = homePath(home)
        for rel in protectedRelativePaths {
            let p = h + "/" + rel
            if equalsOrInside(path, p) { return true }
        }
        // Apple uygulamalarının konteynerleri.
        let containers = h + "/Library/Containers/"
        if hasPrefixCI(path, containers) {
            let rest = path.dropFirst(containers.count)
            let name = rest.split(separator: "/").first.map(String.init) ?? ""
            if name.lowercased().hasPrefix("com.apple.") { return true }
        }
        for component in url.standardizedFileURL.pathComponents {
            let ext = (component as NSString).pathExtension.lowercased()
            if !ext.isEmpty, protectedPackageExtensions.contains(ext) { return true }
        }
        return false
    }

    static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    /// Çöp'e taşımadan hemen önce son kontrol. Tek bir kural bile tutmazsa taşınmaz.
    static func trashRefusal(for item: CleanItem, home: URL) -> String? {
        let url = item.url.standardizedFileURL
        if item.safety == .info { return "\(item.name): yalnız bilgi amaçlı, taşınamaz." }
        guard url.isFileURL else { return "\(item.name): geçersiz yol." }
        guard isInsideHome(url, home: home) else { return "\(item.name): ev klasörü dışında, dokunulmadı." }
        if isProtected(url, home: home) { return "\(item.name): korunan konumda, dokunulmadı." }
        let rel = String(url.path.dropFirst(homePath(home).count + 1))
        if protectedRootsThemselves.contains(where: { $0.compare(rel, options: .caseInsensitive) == .orderedSame }) { return "\(item.name): kök klasör, dokunulmadı." }
        // Yolun hiçbir ara parçası sembolik bağ olmamalı (bağın gösterdiği yere kaçmamak için).
        var cursor = home.standardizedFileURL
        for part in rel.split(separator: "/").dropLast() {
            cursor.appendPathComponent(String(part))
            if isSymlink(cursor) { return "\(item.name): yol bir sembolik bağ içeriyor, dokunulmadı." }
        }
        guard FileManager.default.fileExists(atPath: url.path) || isSymlink(url) else {
            return "\(item.name): artık yok."
        }
        return nil
    }
}

/// Çöp'e taşıma. Yalnız FileManager.trashItem kullanılır; kalıcı silme yoktur.
enum CleanerTrash {
    static func moveToTrash(_ items: [CleanItem], home: URL) -> TrashReport {
        var moved = 0
        var bytes: Int64 = 0
        var failures: [String] = []
        for item in items {
            if let refusal = CleanerGuard.trashRefusal(for: item, home: home) {
                failures.append(refusal)
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                moved += 1
                bytes += item.bytes
            } catch {
                failures.append("\(item.name): taşınamadı (\(error.localizedDescription))")
            }
        }
        return TrashReport(movedCount: moved, movedBytes: bytes, failures: failures, date: Date())
    }
}
