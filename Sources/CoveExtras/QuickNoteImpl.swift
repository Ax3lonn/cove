import Foundation

extension QuickNoteStore {
    private func fileURL(for date: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return folder.appendingPathComponent(f.string(from: date) + ".md")
    }

    private static func turkishDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "d MMMM yyyy"
        return f.string(from: date)
    }

    func appendNote(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // Çok satırlı girdiyi tek satıra indir
        text = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let now = Date()
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "en_US_POSIX")
        tf.dateFormat = "HH:mm"
        let time = tf.string(from: now)
        let line: String
        if text.hasPrefix("[ ]") {
            let rest = text.dropFirst(3).trimmingCharacters(in: .whitespaces)
            line = "- [ ] \(time) \(rest)"
        } else {
            line = "- \(time) \(text)"
        }

        let fm = FileManager.default
        let url = fileURL(for: now)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                let header = "# Gelen kutusu · \(Self.turkishDate(now))\n\n"
                guard fm.createFile(atPath: url.path, contents: Data(header.utf8)) else {
                    return "Not dosyası oluşturulamadı: \(url.lastPathComponent)"
                }
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            var chunk = line + "\n"
            if end > 0 {
                // Dosya satır sonuyla bitmiyorsa önce yeni satır ekle
                try handle.seek(toOffset: end - 1)
                if let last = try handle.read(upToCount: 1), last != Data("\n".utf8) { chunk = "\n" + chunk }
                _ = try handle.seekToEnd()
            }
            try handle.write(contentsOf: Data(chunk.utf8))
        } catch {
            return "Not kaydedilemedi: \(error.localizedDescription)"
        }
        loadToday()
        return nil
    }

    func readToday() -> [String] {
        guard let data = try? Data(contentsOf: fileURL(for: Date())),
              let content = String(data: data, encoding: .utf8) else { return [] }
        let lines = content.components(separatedBy: .newlines).filter { $0.hasPrefix("- ") }
        return Array(lines.reversed().prefix(5))
    }
}
