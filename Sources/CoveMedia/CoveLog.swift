import Foundation

/// Basit tanı günlüğü: ~/Library/Logs/Cove/media.log (yalnız hata ve durum değişimleri).
/// Gizlilik: şarkı/proje adı gibi içerik asla yazılmaz; yalnız hata kodu + kısa genel mesaj.
/// Boyut 256 KB'ı geçince media.log.1 olarak döndürülür (tek yedek).
enum CoveLog {
    private static let queue = DispatchQueue(label: "cove.log")
    private static let maxBytes = 256 * 1024
    private static let dir: URL = {
        let d = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cove", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static var url: URL { dir.appendingPathComponent("media.log") }
    private static var backupURL: URL { dir.appendingPathComponent("media.log.1") }
    private static var last: String?

    /// Hata koduna karşılık gelen kısa, içeriksiz mesaj.
    static func generic(_ code: Int) -> String {
        switch code {
        case -1743: return "otomasyon izni yok"
        case -600: return "uygulama çalışmıyor"
        case -1728: return "nesne bulunamadı"
        case -1712: return "zaman aşımı"
        case -1: return "derleme/bilinmeyen hata"
        default: return "betik hatası"
        }
    }

    private static func rotateIfNeeded() {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxBytes else { return }
        try? fm.removeItem(at: backupURL)
        try? fm.moveItem(at: url, to: backupURL)
    }

    /// error=false olan satırlar yalnız Kontrol paneli › Gelişmiş › Tanı günlüğü açıkken yazılır.
    /// Çağıranlar mesaja içerik (başlık, sanatçı, proje adı) koymamalıdır.
    static func write(_ message: String, error: Bool = false) {
        guard error || UserDefaults.standard.bool(forKey: "debugLog") else { return }
        queue.async {
            guard message != last else { return }   // aynı satırı tekrar yazma
            last = message
            rotateIfNeeded()
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
            } else {
                try? line.data(using: .utf8)!.write(to: url)
            }
        }
    }
}
