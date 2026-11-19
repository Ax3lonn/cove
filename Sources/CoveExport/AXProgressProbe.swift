import ApplicationServices
import Foundation

/// What the Accessibility tree of an Adobe app tells us about a running export.
struct AXScanResult: Equatable {
    var progress: Double?          // 0...1
    var fileName: String?
    var remaining: TimeInterval?   // the app's own estimate, if visible
}

/// Reads AXProgressIndicator values and nearby static texts (output file name,
/// "remaining"/"kalan" time) from AME's queue/encoding panel or Premiere's export
/// progress dialog. Requires Accessibility permission; never prompts.
/// Not thread-safe: use from one serial queue. One instance per process.
final class AXProgressProbe {
    private var pid: pid_t = 0
    private var progressElement: AXUIElement?
    private var remainingElement: AXUIElement?
    private var cachedFileName: String?
    private var fastReads = 0

    private static let nodeBudget = 4000
    private static let maxDepth = 45
    private static let attributes = ["AXRole", "AXChildren", "AXValue", "AXMinValue", "AXMaxValue", "AXTitle", "AXDescription"] as CFArray

    static let mediaExtensions = "mp4|mov|mxf|m4v|mkv|avi|webm|mpg|mpeg|m2t|m2ts|ts|mts|wav|mp3|aac|m4a|aif|aiff|gif|png|jpe?g|tiff?|dpx|exr|h264|h265|hevc|wmv|flv|3gp"
    private static let fileNameRegex = try! NSRegularExpression(
        pattern: "([^/\\\\:\\n\\t]{1,200}\\.(?:\(mediaExtensions)))(?![\\w])", options: [.caseInsensitive])
    private static let percentRegex = try! NSRegularExpression(pattern: "^\\s*(\\d{1,3}(?:[.,]\\d+)?)\\s*%\\s*$")
    private static let durationRegex = try! NSRegularExpression(pattern: "(\\d{1,3}):(\\d{2})(?::(\\d{2}))?")
    private static let remainingKeywords = ["remaining", "kalan", "restant", "verbleib", "rimanent", "restante", "残り", "剩余", "남은", "осталось"]

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func configureGlobalTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }

    /// Ucuz kontrol: uygulamanın pencere sayısı (AX ağacı gezilmez). Okunamazsa nil.
    static func windowCount(pid: pid_t) -> Int? {
        let app = AXUIElementCreateApplication(pid)
        return (copy(app, "AXWindows") as? [AXUIElement])?.count
    }

    /// Hızlı yol için önbellekli ilerleme elemanı var mı?
    var hasCachedProgress: Bool { progressElement != nil }

    func invalidate() {
        progressElement = nil
        remainingElement = nil
        cachedFileName = nil
        fastReads = 0
    }

    /// Returns nil when no determinate progress UI is visible.
    /// strict: Premiere için yalnız diyalog/yüzen pencere ya da başlığında export kelimesi geçen pencere sayılır
    /// (Premiere 2026 ana penceresinde her zaman "Dışa aktar" çalışma alanı sekmesi var).
    var strict = false

    func scan(pid: pid_t) -> AXScanResult? {
        if pid != self.pid { invalidate(); self.pid = pid }

        // Fast path: re-read cached elements; full rescan every ~20 s or when stale.
        if let element = progressElement, fastReads < 10,
           let p = Self.progressFraction(element), p > 0, p < 1 {
            fastReads += 1
            var result = AXScanResult(progress: p, fileName: cachedFileName, remaining: nil)
            if let r = remainingElement, let text = Self.string(r, "AXValue") ?? Self.string(r, "AXTitle") {
                result.remaining = Self.parseDuration(text)
            }
            return result
        }
        return fullScan(pid: pid)
    }

    // MARK: - Full tree walk

    private struct TextNode { let order: Int; let element: AXUIElement; let text: String; var window: Int = 0 }
    private struct ProgressNode { let order: Int; let element: AXUIElement; let fraction: Double; var window: Int = 0 }

    /// Yalnız bu kelimelerden birini içeren pencerelerdeki ilerleme export sayılır
    /// (Premiere'in yakınlaştırma "%75" yazısı, önbellek/indeksleme çubukları yanlış alarm veriyordu).
    static let exportKeywords = ["export", "dışa aktar", "disa aktar", "encod", "kodla", "render", "işleniyor", "rendering", "queue", "kuyruk"]

    private func fullScan(pid: pid_t) -> AXScanResult? {
        invalidate()
        let app = AXUIElementCreateApplication(pid)
        guard let windows = Self.copy(app, "AXWindows") as? [AXUIElement], !windows.isEmpty else { return nil }

        // Dialogs / floating panels first: Premiere's export progress is a modal dialog
        // and its main window (timeline) can be huge.
        let ordered = windows.sorted { Self.windowRank($0) < Self.windowRank($1) }

        var progressNodes: [ProgressNode] = []
        var texts: [TextNode] = []
        var order = 0
        var visited = 0

        for (wIndex, window) in ordered.enumerated() {
            var stack: [(AXUIElement, Int)] = [(window, 0)]
            if let title = Self.string(window, "AXTitle"), !title.isEmpty {
                texts.append(TextNode(order: order, element: window, text: title, window: wIndex))
            }
            while let (element, depth) = stack.popLast() {
                visited += 1
                if visited > Self.nodeBudget { break }
                order += 1

                var raw: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(element, Self.attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &raw) == .success,
                      let values = raw as? [AnyObject], values.count == 7 else { continue }
                let role = Self.clean(values[0]) as? String ?? ""
                let children = Self.clean(values[1]) as? [AXUIElement] ?? []
                let value = Self.clean(values[2])

                if role == "AXProgressIndicator", let number = value as? NSNumber {
                    let minV = (Self.clean(values[3]) as? NSNumber)?.doubleValue ?? 0
                    var maxV = (Self.clean(values[4]) as? NSNumber)?.doubleValue ?? 1
                    let v = number.doubleValue
                    if maxV <= minV { maxV = v > 1 ? 100 : 1 }
                    let fraction = min(max((v - minV) / (maxV - minV), 0), 1)
                    progressNodes.append(ProgressNode(order: order, element: element, fraction: fraction, window: wIndex))
                } else {
                    let text = (value as? String) ?? (Self.clean(values[5]) as? String) ?? (Self.clean(values[6]) as? String)
                    if let text, !text.isEmpty, text.count < 400 {
                        texts.append(TextNode(order: order, element: element, text: text, window: wIndex))
                    }
                }

                if depth < Self.maxDepth {
                    for child in children.reversed() { stack.append((child, depth + 1)) }
                }
            }
            if visited > Self.nodeBudget { break }
        }

        // Yalnız export/kodlama penceresindeki ilerlemeyi say
        var exportWindows = Set(texts.filter { node in
            let l = node.text.lowercased()
            return Self.exportKeywords.contains(where: { l.contains($0) })
        }.map(\.window))
        if strict {
            exportWindows = exportWindows.filter { i in
                let w = ordered[i]
                let sub = Self.string(w, "AXSubrole") ?? ""
                let title = (Self.string(w, "AXTitle") ?? "").lowercased()
                // Premiere ana penceresi de AXDialog görünüyor; başlığı proje yolu (".../x.prproj") → ana pencere
                if title.contains("/") || title.contains(".prproj") { return false }
                return sub == "AXDialog" || sub == "AXSystemDialog" || sub == "AXFloatingWindow"
                    || Self.exportKeywords.contains(where: { title.contains($0) })
            }
        }
        if UserDefaults.standard.bool(forKey: "debugLog") {
            let desc = ordered.enumerated().map { (i, w) -> String in
                let sub = Self.string(w, "AXSubrole") ?? "-"
                let title = Self.string(w, "AXTitle") ?? ""
                let prog = progressNodes.filter { $0.window == i }.map { String(format: "%.2f", $0.fraction) }
                return "[\(i)] \(sub) '\(title.prefix(40))' export=\(exportWindows.contains(i)) progress=\(prog)"
            }.joined(separator: " | ")
            let line = "\(Date()) strict=\(strict) \(desc)\n"
            let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Cove/export.log")
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
            else { try? line.data(using: .utf8)!.write(to: url) }
        }
        progressNodes = progressNodes.filter { exportWindows.contains($0.window) }
        texts = texts.filter { exportWindows.contains($0.window) }

        // Pick the running progress bar (first in tree order = top of the queue).
        var progress: Double?
        var anchorOrder: Int?
        if let running = progressNodes.first(where: { $0.fraction > 0.0005 && $0.fraction < 0.9995 }) {
            progress = running.fraction
            anchorOrder = running.order
            progressElement = running.element
        } else if !strict, let percentNode = texts.first(where: { Self.percent($0.text).map { $0 > 0 && $0 < 100 } ?? false }) {
            // Yazıdan yüzde okuma Premiere'de güvenilmez (yakınlaştırma "%10" gibi); yalnız AME için
            progress = Self.percent(percentNode.text).map { $0 / 100 }
            anchorOrder = percentNode.order
            progressElement = nil
        }
        guard let progress, let anchor = anchorOrder else { return nil }

        // Output file name: the media-file text closest to the progress bar.
        var fileName: String?
        var best = Int.max
        for node in texts {
            guard let name = Self.mediaFileName(in: node.text) else { continue }
            let distance = abs(node.order - anchor)
            if distance < best { best = distance; fileName = name }
        }
        cachedFileName = fileName

        // App's own remaining-time label ("Remaining: 00:03:12", "Kalan Süre" + next text).
        var remaining: TimeInterval?
        var bestRemaining = Int.max
        for (index, node) in texts.enumerated() {
            let lower = node.text.lowercased()
            guard Self.remainingKeywords.contains(where: { lower.contains($0) }) else { continue }
            var candidate: (TextNode, TimeInterval)?
            if let d = Self.parseDuration(node.text) {
                candidate = (node, d)
            } else {
                for next in texts.dropFirst(index + 1).prefix(2) {
                    if let d = Self.parseDuration(next.text) { candidate = (next, d); break }
                }
            }
            if let (textNode, d) = candidate {
                let distance = abs(textNode.order - anchor)
                if distance < bestRemaining {
                    bestRemaining = distance
                    remaining = d
                    remainingElement = textNode.element
                }
            }
        }

        return AXScanResult(progress: progress, fileName: fileName, remaining: remaining)
    }

    // MARK: - Helpers

    private static func windowRank(_ window: AXUIElement) -> Int {
        switch string(window, "AXSubrole") ?? "" {
        case "AXDialog", "AXSystemDialog": return 0
        case "AXFloatingWindow": return 1
        default: return 2
        }
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value else { return nil }
        return clean(value)
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    /// AXUIElementCopyMultipleAttributeValues returns AXValue(.axError) for missing attributes.
    private static func clean(_ value: AnyObject) -> AnyObject? {
        if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { return nil }
        return value
    }

    private static func progressFraction(_ element: AXUIElement) -> Double? {
        guard let v = (copy(element, "AXValue") as? NSNumber)?.doubleValue else { return nil }
        let minV = (copy(element, "AXMinValue") as? NSNumber)?.doubleValue ?? 0
        var maxV = (copy(element, "AXMaxValue") as? NSNumber)?.doubleValue ?? 1
        if maxV <= minV { maxV = v > 1 ? 100 : 1 }
        return min(max((v - minV) / (maxV - minV), 0), 1)
    }

    static func mediaFileName(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = fileNameRegex.matches(in: text, range: range).last,
              let r = Range(match.range(at: 1), in: text) else { return nil }
        let name = String(text[r]).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private static func percent(_ text: String) -> Double? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = percentRegex.firstMatch(in: text, range: range),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return Double(text[r].replacingOccurrences(of: ",", with: "."))
    }

    static func parseDuration(_ text: String) -> TimeInterval? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = durationRegex.firstMatch(in: text, range: range) else { return nil }
        func group(_ i: Int) -> Double? {
            guard let r = Range(match.range(at: i), in: text) else { return nil }
            return Double(text[r])
        }
        guard let a = group(1), let b = group(2) else { return nil }
        if let c = group(3) { return a * 3600 + b * 60 + c }   // HH:MM:SS
        return a * 60 + b                                       // MM:SS
    }
}
