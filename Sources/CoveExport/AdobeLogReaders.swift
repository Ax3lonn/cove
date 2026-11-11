import Foundation
import SQLite3

/// A finished encode reported by Adobe's own logs.
struct LoggedFinish: Equatable {
    var outputPath: String
    var succeeded: Bool
    var finishedAt: Date
    var encodeSeconds: Double?
}

/// Paths verified on this machine (Nov 2026, AME 26.5.2 / Premiere 26.5.2):
///   ~/Documents/Adobe/Adobe Media Encoder/26.0/AMEEncodingLog.txt        (UTF-16LE, UI language)
///   ~/Documents/Adobe/Adobe Media Encoder/26.0/logs/Adobe Media Encoder Log.txt (UTF-8, English, live)
///   ~/Documents/Adobe/Premiere Pro/26.0/AMERequestDB                      (SQLite, Premiere -> AME queue)
enum AdobePaths {
    static var root: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Adobe", isDirectory: true)
    }

    /// "26.5.2" -> ".../Adobe Media Encoder/26.0"; falls back to the highest numeric folder.
    static func mediaEncoderFolder(version: String?) -> URL? {
        versionFolder(in: root.appendingPathComponent("Adobe Media Encoder", isDirectory: true),
                      version: version, marker: "AMEEncodingLog.txt")
    }

    static func requestDatabases() -> [URL] {
        let base = root.appendingPathComponent("Premiere Pro", isDirectory: true)
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: base.path) else { return [] }
        return dirs.map { base.appendingPathComponent($0).appendingPathComponent("AMERequestDB") }
            .filter { fm.fileExists(atPath: $0.path) }
            .sorted { modificationDate($0) > modificationDate($1) }
    }

    private static func versionFolder(in base: URL, version: String?, marker: String) -> URL? {
        let fm = FileManager.default
        if let major = version?.split(separator: ".").first {
            let candidate = base.appendingPathComponent("\(major).0", isDirectory: true)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        guard let dirs = try? fm.contentsOfDirectory(atPath: base.path) else { return nil }
        let numeric = dirs.compactMap { name -> (Double, String)? in Double(name).map { ($0, name) } }
            .sorted { $0.0 > $1.0 }
        for (_, name) in numeric {
            let url = base.appendingPathComponent(name, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent(marker).path)
                || fm.fileExists(atPath: url.appendingPathComponent("logs").path) { return url }
        }
        return nil
    }

    static func modificationDate(_ url: URL) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
    }
}

// MARK: - AME application log (live, English markers)

/// Tails `logs/Adobe Media Encoder Log.txt`. Observed markers:
///   `Ticks = 43235 <tid> <AMEApp> <5> Activated codec is: MPEG4`                      -> encode started
///   `... <ExporterHost::BeginThreadExport> <5> Exporter finished in : 763.384 seconds.
///        Result code: 0 Destination:/path/out.mp4`                                       -> finished (0 = OK)
/// Ticks are milliseconds since the header `Log file created: Tue Nov 10 17:41:52 2026` (UTC).
/// The file is rotated to `... Log-last.txt` on every AME launch.
final class AMEAppLogTail {
    private(set) var encodingActive = false
    private(set) var activeSince: Date?

    private var fileNumber: UInt64 = 0
    private var offset: UInt64 = 0
    private var createdAt: Date?

    private static let lineRegex = try! NSRegularExpression(pattern: "^Ticks = (\\d+)\\s+<[^>]*> <([^>]*)> <\\d+> (.*)$")
    private static let finishRegex = try! NSRegularExpression(
        pattern: "Exporter finished in : ([\\d.]+) seconds\\. Result code: (-?\\d+) Destination:(.*)$")
    private static let headerFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return f
    }()

    func reset() {
        encodingActive = false
        activeSince = nil
        fileNumber = 0
        offset = 0
        createdAt = nil
    }

    /// Reads appended lines; returns finishes seen since the last call.
    func poll(folder: URL) -> [LoggedFinish] {
        let url = folder.appendingPathComponent("logs/Adobe Media Encoder Log.txt")
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.uint64Value else { return [] }
        let number = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        if number != fileNumber || size < offset {
            // New log (AME relaunched) or rotated.
            encodingActive = false
            activeSince = nil
            fileNumber = number
            offset = 0
            createdAt = nil
            let creation = attrs[.creationDate] as? Date
            createdAt = Self.headerDate(url: url, fileCreation: creation)
        }
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }

        // The log is mostly per-frame spam; never read more than 8 MB per poll.
        if size - offset > 8 << 20 { offset = size - (8 << 20) }
        do { try handle.seek(toOffset: offset) } catch { return [] }
        guard let data = try? handle.read(upToCount: Int(size - offset)), !data.isEmpty,
              let lastNewline = data.lastIndex(of: 0x0A) else { return [] }
        let consumed = data.prefix(through: lastNewline)
        offset += UInt64(consumed.count)

        let base = createdAt ?? Date()
        var finishes: [LoggedFinish] = []
        let text = String(decoding: consumed, as: UTF8.self)
        text.enumerateLines { line, _ in
            guard line.hasPrefix("Ticks"), !line.contains("<SharedMemoryVideoFrame>") else { return }
            let range = NSRange(line.startIndex..., in: line)
            guard let m = Self.lineRegex.firstMatch(in: line, range: range),
                  let ticksR = Range(m.range(at: 1), in: line),
                  let msgR = Range(m.range(at: 3), in: line),
                  let ticks = Double(line[ticksR]) else { return }
            let message = String(line[msgR])
            let at = base.addingTimeInterval(ticks / 1000)
            if message.hasPrefix("Activated codec is:") {
                self.encodingActive = true
                self.activeSince = at
            } else if message.contains("Exporter finished in :") {
                let mr = NSRange(message.startIndex..., in: message)
                if let f = Self.finishRegex.firstMatch(in: message, range: mr),
                   let sR = Range(f.range(at: 1), in: message),
                   let cR = Range(f.range(at: 2), in: message),
                   let pR = Range(f.range(at: 3), in: message) {
                    let path = message[pR].trimmingCharacters(in: .whitespaces)
                    finishes.append(LoggedFinish(outputPath: path,
                                                 succeeded: Int(message[cR]) == 0,
                                                 finishedAt: at,
                                                 encodeSeconds: Double(message[sR])))
                }
                self.encodingActive = false
                self.activeSince = nil
            }
        }
        return finishes
    }

    private static func headerDate(url: URL, fileCreation: Date?) -> Date? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return fileCreation }
        defer { try? handle.close() }
        let head = String(decoding: (try? handle.read(upToCount: 200)) ?? Data(), as: UTF8.self)
        let prefix = "Log file created: "
        if let line = head.split(separator: "\n").first, line.hasPrefix(prefix),
           let parsed = headerFormatter.date(from: String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)) {
            // Guard against a different header time zone: trust the file system if they disagree.
            if let fileCreation, abs(parsed.timeIntervalSince(fileCreation)) > 120 { return fileCreation }
            return parsed
        }
        return fileCreation
    }
}

// MARK: - AMEEncodingLog.txt (written once per finished job, localized)

/// Block layout (Turkish UI on this machine; labels are localized, structure is not):
/// ```
///  - Kaynak Dosya: /var/folders/.../Project_1.prproj
///  - Çıktı Dosyası: /Users/.../Out.mp4
///  ...
///  - Kodlama Süresi: 00:12:44
/// 11/10/2026 08:55:19 PM : Dosya Başarılı Bir Şekilde Kodlandı
/// ```
/// A failed/stopped job's status line is followed by a `-----` separated reason block.
final class AMEEncodingLogReader {
    private var lastModification: Date?
    private var lastEmitted: Date

    private static let pathLine = try! NSRegularExpression(pattern: "^\\s*-\\s*[^:/]{1,80}:\\s*(/.+?)\\s*$")
    private static let durationLine = try! NSRegularExpression(pattern: "^\\s*-\\s*[^:/]{1,80}:\\s*(\\d{1,3}):(\\d{2}):(\\d{2})\\s*$")
    private static let statusLine = try! NSRegularExpression(
        pattern: "^(\\d{1,2}/\\d{1,2}/\\d{4} \\d{1,2}:\\d{2}:\\d{2}(?: [AP]M)?) : (.+)$")
    private static let formatters: [DateFormatter] = ["MM/dd/yyyy hh:mm:ss a", "MM/dd/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm:ss"].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = $0
        return f
    }
    private static let projectExtensions: Set<String> = ["prproj", "aep", "epr", "xml", "sqpreset"]

    /// Only entries finishing after `since` are reported (no stale "export bitti" on launch).
    init(since: Date) { lastEmitted = since }

    func poll(folder: URL) -> [LoggedFinish] {
        let url = folder.appendingPathComponent("AMEEncodingLog.txt")
        let mtime = AdobePaths.modificationDate(url)
        guard mtime != .distantPast, mtime != lastModification else { return [] }
        lastModification = mtime
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }

        let size = (try? handle.seekToEnd()) ?? 0
        let window: UInt64 = 256 << 10
        let start = size > window ? (size - window) & ~1 : 0      // keep UTF-16 alignment
        try? handle.seek(toOffset: start)
        guard var data = try? handle.readToEnd(), !data.isEmpty else { return [] }
        if data.starts(with: [0xFF, 0xFE]) { data.removeFirst(2) }
        guard let text = String(data: data, encoding: .utf16LittleEndian) else { return [] }

        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r\u{0}")) }
        var paths: [String] = []
        var seconds: Double?
        var result: [LoggedFinish] = []

        for (i, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            if let m = Self.durationLine.firstMatch(in: line, range: range) {
                let parts = (1...3).compactMap { Range(m.range(at: $0), in: line).flatMap { Double(line[$0]) } }
                if parts.count == 3 { seconds = parts[0] * 3600 + parts[1] * 60 + parts[2] }
            } else if let m = Self.pathLine.firstMatch(in: line, range: range), let r = Range(m.range(at: 1), in: line) {
                paths.append(String(line[r]))
            } else if let m = Self.statusLine.firstMatch(in: line, range: range), let dR = Range(m.range(at: 1), in: line) {
                defer { paths.removeAll(); seconds = nil }
                guard !paths.isEmpty else { continue }   // queue started/paused/stopped lines
                let output = paths.last { !Self.projectExtensions.contains(($0 as NSString).pathExtension.lowercased()) } ?? paths.last!
                let date = Self.parseDate(String(line[dR])) ?? mtime
                let nextNonEmpty = lines.dropFirst(i + 1).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let failed = nextNonEmpty?.hasPrefix("---") ?? false
                result.append(LoggedFinish(outputPath: output, succeeded: !failed, finishedAt: date, encodeSeconds: seconds))
            }
        }

        let fresh = result.filter { $0.finishedAt > lastEmitted }
        if let newest = result.map(\.finishedAt).max(), newest > lastEmitted { lastEmitted = newest }
        return fresh
    }

    private static func parseDate(_ s: String) -> Date? {
        for f in formatters { if let d = f.date(from: s) { return d } }
        return nil
    }
}

// MARK: - Premiere -> AME request database (file name hint while encoding)

/// `AMETableF(targetPath, application, requester, status, timeStamp UTC, ...)`.
/// Observed status values: 2 = done, 4 = (probably) cancelled/failed. Meaning of
/// in-flight values is unverified, so this is only a hint for the file name.
enum AMERequestDBHint {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func latestTarget(notBefore: Date) -> String? {
        for url in AdobePaths.requestDatabases().prefix(2) {
            if let hit = query(url: url, notBefore: notBefore) { return hit }
        }
        return nil
    }

    private static func query(url: URL, notBefore: Date) -> String? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(db); return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 150)
        var stmt: OpaquePointer?
        let sql = "SELECT targetPath, status, timeStamp FROM AMETableF ORDER BY timeStamp DESC LIMIT 10"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        var pending: String?
        var recent: String?
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let p = sqlite3_column_text(stmt, 0), let t = sqlite3_column_text(stmt, 2) else { continue }
            let path = String(cString: p)
            let status = sqlite3_column_int(stmt, 1)
            guard let date = formatter.date(from: String(cString: t)), date >= notBefore else { continue }
            if status != 2 && status != 4 && pending == nil { pending = path }
            if recent == nil { recent = path }
        }
        return pending ?? recent
    }
}
