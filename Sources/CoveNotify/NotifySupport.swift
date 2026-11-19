import AppKit
import Foundation

/// Maps a displayed app name ("WhatsApp", "Mesajlar") to a bundle identifier.
/// Uses running apps first, then a one-time index of localized display names in the
/// standard application folders (FileManager.displayName is localized, so "Mesajlar" works).
@MainActor
final class AppNameResolver {
    private var index: [String: String]?   // lowercased display name -> bundle id

    func bundleID(for name: String) -> String? {
        let key = name.lowercased()
        for app in NSWorkspace.shared.runningApplications {
            if app.localizedName?.lowercased() == key, let id = app.bundleIdentifier { return id }
        }
        return loadIndex()[key]
    }

    func isKnown(_ name: String) -> Bool {
        guard name.count <= 60 else { return false }
        return bundleID(for: name) != nil
    }

    private func loadIndex() -> [String: String] {
        if let index { return index }
        var map: [String: String] = [:]
        let fm = FileManager.default
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                    fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var count = 0
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                count += 1
                if count > 1500 { break }
                let path = (dir as NSString).appendingPathComponent(item)
                guard let id = Bundle(path: path)?.bundleIdentifier else { continue }
                let display = (fm.displayName(atPath: path) as NSString).deletingPathExtension.lowercased()
                let plain = (item as NSString).deletingPathExtension.lowercased()
                if map[display] == nil { map[display] = id }
                if map[plain] == nil { map[plain] = id }
            }
        }
        index = map
        return map
    }
}

/// Privacy-safe logger: only counts/structure, only when UserDefaults "debugLog" is true.
enum NotifyLog {
    static let maxBytes = 256 * 1024
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "debugLog") }

    static func log(_ message: @autoclosure () -> String) {
        guard isOn else { return }
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message())\n"
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cove", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("notify.log")
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > maxBytes {
            let old = dir.appendingPathComponent("notify.log.1")
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
        }
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
