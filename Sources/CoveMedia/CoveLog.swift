import Foundation

/// Basit tanı günlüğü: ~/Library/Logs/Cove/media.log (yalnız hata ve durum değişimleri).
enum CoveLog {
    private static let queue = DispatchQueue(label: "cove.log")
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cove", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("media.log")
    }()
    private static var last: String?

    /// error=false olan satırlar yalnız Kontrol paneli › Gelişmiş › Tanı günlüğü açıkken yazılır.
    static func write(_ message: String, error: Bool = false) {
        guard error || UserDefaults.standard.bool(forKey: "debugLog") else { return }
        queue.async {
            guard message != last else { return }   // aynı satırı tekrar yazma
            last = message
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
            } else {
                try? line.data(using: .utf8)!.write(to: url)
            }
        }
    }
}
