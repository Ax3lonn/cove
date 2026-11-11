import ApplicationServices
import AppKit
import Foundation

/// Low-level Accessibility helpers and banner parsing for the NotificationCenter process.
/// All reads are bounded (depth / node count) and use a short messaging timeout.
enum NotifyAX {
    static let maxDepth = 8
    static let nodeBudget = 200
    static let bodyLimit = 140

    static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        guard let s = copy(element, attribute) as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copy(element, "AXChildren") as? [AXUIElement]) ?? []
    }

    static func windows(of app: AXUIElement) -> [AXUIElement] {
        (copy(app, "AXWindows") as? [AXUIElement]) ?? []
    }

    static func size(_ element: AXUIElement) -> CGSize? {
        guard let v = copy(element, "AXSize"), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        // swiftlint:disable:next force_cast
        return AXValueGetValue(v as! AXValue, .cgSize, &s) ? s : nil
    }

    // MARK: - Banner discovery

    /// A notification-shaped container found in the tree.
    struct RawBanner {
        var description: String?        // container AXDescription
        var containerTitle: String?     // container AXTitle
        var texts: [(id: String?, value: String)] = []
        var imageDescriptions: [String] = []
        var outline: [String] = []      // role/subrole/identifier outline (no text values)
    }

    /// Walks every window of the NotificationCenter app and returns banner candidates.
    /// Containers whose subrole mentions "Banner"/"Alert"/"Notification" are preferred; if none are
    /// found, a small window is treated as a single banner (older layouts).
    static func scanBanners(app: AXUIElement) -> [RawBanner] {
        var result: [RawBanner] = []
        var budget = nodeBudget
        for window in windows(of: app).prefix(6) {
            var found: [RawBanner] = []
            findContainers(window, depth: 0, budget: &budget, out: &found)
            if found.isEmpty {
                // Fallback: whole small window = one banner. Large windows (widgets / history panel) are skipped.
                if let s = size(window), s.height > 0, s.height <= 260 {
                    var b = RawBanner()
                    b.description = string(window, "AXDescription")
                    var inner = nodeBudget
                    collect(window, depth: 0, budget: &inner, into: &b)
                    if !b.texts.isEmpty || b.description != nil { found.append(b) }
                }
            }
            result.append(contentsOf: found)
            if budget <= 0 { break }
        }
        return result
    }

    private static func isBannerContainer(role: String?, subrole: String?) -> Bool {
        guard let sub = subrole?.lowercased() else { return false }
        guard role == "AXGroup" || role == "AXButton" || role == "AXUnknown" || role == nil else { return false }
        return sub.contains("notificationcenterbanner") || sub.contains("notificationcenteralert")
            || sub.contains("notificationcenternotification") || (sub.contains("notification") && !sub.contains("stack"))
    }

    private static func findContainers(_ element: AXUIElement, depth: Int, budget: inout Int, out: inout [RawBanner]) {
        guard depth <= maxDepth, budget > 0 else { return }
        budget -= 1
        let role = string(element, "AXRole")
        let subrole = string(element, "AXSubrole")
        if isBannerContainer(role: role, subrole: subrole) {
            var b = RawBanner()
            b.description = string(element, "AXDescription")
            b.containerTitle = string(element, "AXTitle")
            var inner = 80
            collect(element, depth: 0, budget: &inner, into: &b)
            budget -= (80 - inner)
            out.append(b)
            return
        }
        for child in children(element) {
            findContainers(child, depth: depth + 1, budget: &budget, out: &out)
            if budget <= 0 { return }
        }
    }

    /// Collects static texts / image descriptions in document order, plus a text-free outline.
    private static func collect(_ element: AXUIElement, depth: Int, budget: inout Int, into b: inout RawBanner) {
        guard depth <= maxDepth, budget > 0 else { return }
        budget -= 1
        let role = string(element, "AXRole") ?? "?"
        let subrole = string(element, "AXSubrole")
        let ident = string(element, "AXIdentifier")
        var line = String(repeating: "  ", count: depth) + role
        if let subrole { line += "/" + subrole }
        if let ident { line += " #" + ident }
        if string(element, "AXDescription") != nil { line += " [desc]" }
        if role == "AXStaticText" || role == "AXTextArea" || role == "AXTextField" {
            if let v = string(element, "AXValue") ?? string(element, "AXTitle") ?? string(element, "AXDescription") {
                b.texts.append((ident, v))
                line += " [text \(v.count)ch]"
            }
        } else if role == "AXImage" {
            if let d = string(element, "AXDescription") ?? string(element, "AXTitle") { b.imageDescriptions.append(d) }
        }
        if b.outline.count < 60 { b.outline.append(line) }
        for child in children(element) {
            collect(child, depth: depth + 1, budget: &budget, into: &b)
            if budget <= 0 { return }
        }
    }

    // MARK: - Parsing

    struct Parsed: Equatable {
        var appName: String
        var title: String
        var body: String
    }

    /// Turns a raw banner into app/title/body using layered heuristics.
    /// `isKnownApp` answers whether a string is the display name of an installed/running app.
    static func parse(_ b: RawBanner, isKnownApp: (String) -> Bool) -> Parsed? {
        var texts = b.texts.map { $0 }
        // Drop UI chrome strings (timestamps like "now"/"şimdi", counters).
        texts.removeAll { isChrome($0.value) }

        let descParts = (b.description ?? "")
            .components(separatedBy: ", ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 1) App name: known app among image descriptions, container title, desc parts, texts.
        var appName: String?
        for cand in b.imageDescriptions + [b.containerTitle].compactMap({ $0 }) + descParts.prefix(1) where isKnownApp(cand) {
            appName = cand; break
        }
        if appName == nil, let idx = texts.firstIndex(where: { isKnownApp($0.value) }), texts.count >= 2 {
            appName = texts[idx].value
            texts.remove(at: idx)
        } else if let a = appName, texts.count >= 2, let idx = texts.firstIndex(where: { $0.value == a }) {
            texts.remove(at: idx)
        }

        // 2) Title/body from identified texts.
        var title: String?
        var bodyParts: [String] = []
        let byID = Dictionary(texts.compactMap { t in t.id.map { ($0.lowercased(), t.value) } }, uniquingKeysWith: { a, _ in a })
        if let t = byID["title"] {
            title = t
            if let s = byID["subtitle"] { bodyParts.append(s) }
            if let bd = byID["body"] ?? byID["message"] { bodyParts.append(bd) }
        }
        if title == nil, let first = texts.first {
            title = first.value
            bodyParts = texts.dropFirst().map(\.value)
        }

        // 3) Fallback: parse "AppName, Title, Body" description.
        if title == nil, !descParts.isEmpty {
            var parts = descParts
            if appName == nil, parts.count >= 3 { appName = parts.removeFirst() }
            else if let a = appName, parts.first == a { parts.removeFirst() }
            title = parts.first
            bodyParts = Array(parts.dropFirst())
        }

        // App name fallback: first description component that is not the title.
        if appName == nil, let first = descParts.first, first != title, descParts.count >= 2 { appName = first }
        if appName == nil, let ct = b.containerTitle, ct != title { appName = ct }

        guard let finalTitle = title, !finalTitle.isEmpty else { return nil }
        var body = bodyParts.filter { $0 != finalTitle && $0 != appName }.joined(separator: " ")
        body = body.replacingOccurrences(of: "\n", with: " ")
        if body.count > bodyLimit { body = String(body.prefix(bodyLimit - 1)) + "…" }
        return Parsed(appName: appName ?? "Bildirim", title: finalTitle, body: body)
    }

    private static let chromeWords: Set<String> = ["now", "şimdi", "jetzt", "maintenant", "ahora", "ora", "agora", "сейчас", "今", "现在", "지금"]
    private static func isChrome(_ s: String) -> Bool {
        let l = s.lowercased()
        if chromeWords.contains(l) { return true }
        if l.count <= 8, l.range(of: #"^\d{1,2}[:.]\d{2}( ?[ap]m)?$|^\d+ ?(m|dk|min|h|sa|s)$|^\+?\d+$"#, options: .regularExpression) != nil { return true }
        return false
    }
}
