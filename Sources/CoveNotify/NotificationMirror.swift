import Foundation
import AppKit
import ApplicationServices
import Combine

/// SÖZLEŞME: public API'yi değiştirme (ekleme serbest); notch arayüzü bunu kullanıyor.
public struct MirroredNotification: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var appName: String          // "WhatsApp", "Mesajlar"...
    public var bundleID: String?        // bulunabildiyse (simge ve açmak için)
    public var title: String            // gönderen / başlık
    public var body: String             // ilk satır(lar)
    public var date: Date
    public init(id: UUID = UUID(), appName: String, bundleID: String?, title: String, body: String, date: Date) {
        self.id = id; self.appName = appName; self.bundleID = bundleID; self.title = title; self.body = body; self.date = date
    }
}

/// Mirrors macOS notification banners by reading the Accessibility tree of the system
/// NotificationCenter process (com.apple.notificationcenterui). Never reads the TCC-protected
/// notification database, never clicks the system banner, never logs notification contents.
@MainActor
public final class NotificationMirror: ObservableObject {
    /// Son yakalanan bildirim (notch kısa süre gösterir)
    @Published public private(set) var latest: MirroredNotification?
    /// Oturum içi bildirim geçmişi (en yeni başta, en çok 20). Yalnız bellekte; diske yazılmaz.
    @Published public private(set) var history: [MirroredNotification] = []
    /// Geçmişte henüz görülmemiş bildirim sayısı
    @Published public private(set) var unreadCount: Int = 0
    public static let historyLimit = 20
    /// Erişilebilirlik izni yoksa true
    @Published public private(set) var needsAccessibilityPermission: Bool = false
    /// Son banner'ın rol/açıklama ana hattı (metin değerleri YOK). Yalnız UserDefaults "debugLog" açıkken dolar.
    @Published public private(set) var lastDebugStructure: String?
    /// NotificationCenter sürecine bağlı mı (tanı amaçlı)
    @Published public private(set) var isAttached: Bool = false
    /// Gösterilmeyecek uygulama adları
    public var mutedApps: Set<String> = []
    /// false: AXObserver ayrılır, zamanlayıcılar durur, geçmiş silinir. true: yeniden bağlanır.
    public var enabled: Bool = true {
        didSet {
            guard enabled != oldValue, started else { return }
            if enabled { beginMonitoring() } else { endMonitoring() }
        }
    }
    /// Geçmiş öğelerinin en çok yaşı (24 saat)
    public static let historyMaxAge: TimeInterval = 24 * 3600

    nonisolated static let notificationCenterBundleID = "com.apple.notificationcenterui"

    private var started = false
    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var attachedPID: pid_t = 0
    private var trustTimer: Timer?
    private var pollTimer: Timer?
    private var pendingScan: DispatchWorkItem?
    private var workspaceTokens: [NSObjectProtocol] = []
    private var lockToken: NSObjectProtocol?
    private let resolver = AppNameResolver()
    /// Keys currently visible in NotificationCenter windows (stacking: only new content is emitted).
    private var visibleKeys: Set<String> = []
    /// Recently emitted keys -> time (5 s dedupe).
    private var recentKeys: [String: Date] = [:]
    private static let dedupeWindow: TimeInterval = 5
    /// More new banners than this in one scan = user opened the history panel; don't flood.
    private static let floodLimit = 3

    public init() {}

    public func start() {
        guard !started else { return }
        started = true
        observeWorkspace()
        observeScreenLock()
        if enabled { beginMonitoring() }
    }

    private func beginMonitoring() {
        trustTimer?.invalidate()
        checkTrustAndAttach()
        // Cheap periodic check: trust state (when missing), NotificationCenter liveness, history expiry.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pruneExpired()
                self?.checkTrustAndAttach()
            }
        }
    }

    private func endMonitoring() {
        trustTimer?.invalidate(); trustTimer = nil
        detach()
        wipe()
        recentKeys = [:]
    }

    /// Geçmişi ve son bildirimi tamamen boşaltır.
    private func wipe() {
        if !history.isEmpty { history = [] }
        if unreadCount != 0 { unreadCount = 0 }
        if latest != nil { latest = nil }
        if lastDebugStructure != nil { lastDebugStructure = nil }
    }

    private func observeScreenLock() {
        guard lockToken == nil else { return }
        lockToken = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.wipe(); self?.recentKeys = [:] }
        }
    }

    /// 24 saatten eski geçmiş öğelerini düşürür.
    private func pruneExpired() {
        let cutoff = Date().addingTimeInterval(-Self.historyMaxAge)
        let kept = history.filter { $0.date >= cutoff }
        if kept.count != history.count {
            history = kept
            if unreadCount > kept.count { unreadCount = kept.count }
        }
        if let l = latest, l.date < cutoff { latest = nil }
    }

    public func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if !trusted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        checkTrustAndAttach()
    }

    /// Bildirimin uygulamasını açar
    public func open(_ n: MirroredNotification) {
        let id = n.bundleID ?? resolver.bundleID(for: n.appName)
        guard let id, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
    }

    /// Geçmişteki tüm bildirimleri okundu say
    public func markAllRead() {
        if unreadCount != 0 { unreadCount = 0 }
    }

    /// Geçmişi boşalt
    public func clearHistory() {
        if !history.isEmpty { history = [] }
        if unreadCount != 0 { unreadCount = 0 }
    }

    /// Geçmişten tek bildirimi kaldır
    public func remove(_ id: UUID) {
        guard let i = history.firstIndex(where: { $0.id == id }) else { return }
        history.remove(at: i)
        if unreadCount > history.count { unreadCount = history.count }
    }

    private func record(_ n: MirroredNotification) {
        pruneExpired()
        var h = history
        h.insert(n, at: 0)
        if h.count > Self.historyLimit { h.removeLast(h.count - Self.historyLimit) }
        history = h
        unreadCount = min(unreadCount + 1, h.count)
    }

    // MARK: - Trust / attach

    private func checkTrustAndAttach() {
        guard enabled else { detach(); return }
        let trusted = AXIsProcessTrusted()
        if needsAccessibilityPermission == trusted { needsAccessibilityPermission = !trusted; NotifyLog.log("accessibility trusted=\(trusted)") }
        guard trusted else { detach(); return }
        if let ncPID = Self.notificationCenterPID() {
            if ncPID != attachedPID || observer == nil { attach(pid: ncPID) }
        } else {
            detach()
        }
    }

    private static func notificationCenterPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: notificationCenterBundleID)
            .first(where: { !$0.isTerminated })?.processIdentifier
    }

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        let handler: @Sendable (Notification) -> Void = { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == NotificationMirror.notificationCenterBundleID else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                MainActor.assumeIsolated { self?.checkTrustAndAttach() }
            }
        }
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: handler))
        workspaceTokens.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: handler))
    }

    private func attach(pid: pid_t) {
        detach()
        var obs: AXObserver?
        guard AXObserverCreate(pid, notifyObserverCallback, &obs) == .success, let obs else {
            NotifyLog.log("attach failed: AXObserverCreate")
            return
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var registered = 0
        for name in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification,
                     kAXLayoutChangedNotification] {
            if AXObserverAddNotification(obs, app, name as CFString, refcon) == .success { registered += 1 }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
        appElement = app
        attachedPID = pid
        isAttached = true
        NotifyLog.log("attached pid=\(pid) notifications=\(registered)")
        // Seed currently visible banners without emitting them.
        visibleKeys = Set(currentBanners().map(\.key))
        // Safety net in case AX notifications are not delivered on this macOS version.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollIfWindows() }
        }
    }

    private func detach() {
        pollTimer?.invalidate(); pollTimer = nil
        pendingScan?.cancel(); pendingScan = nil
        if let obs = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            if let app = appElement {
                for name in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification,
                             kAXLayoutChangedNotification] {
                    AXObserverRemoveNotification(obs, app, name as CFString)
                }
            }
            NotifyLog.log("detached pid=\(attachedPID)")
        }
        observer = nil
        appElement = nil
        attachedPID = 0
        visibleKeys = []
        if isAttached { isAttached = false }
    }

    // MARK: - Events

    fileprivate func handleAXEvent() {
        // Coalesce bursts (a banner creates many elements); content settles after a moment.
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.scan() }
        }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func pollIfWindows() {
        guard let app = appElement else { return }
        if NotifyAX.windows(of: app).isEmpty {
            if !visibleKeys.isEmpty { visibleKeys = [] }
            return
        }
        scan()
    }

    private struct Banner {
        let key: String
        let parsed: NotifyAX.Parsed
        let outline: [String]
    }

    private func currentBanners() -> [Banner] {
        guard let app = appElement else { return [] }
        let raws = NotifyAX.scanBanners(app: app)
        return raws.compactMap { raw in
            guard let p = NotifyAX.parse(raw, isKnownApp: { self.resolver.isKnown($0) }) else { return nil }
            return Banner(key: "\(p.appName)\u{1F}\(p.title)\u{1F}\(p.body)", parsed: p, outline: raw.outline)
        }
    }

    private func scan() {
        guard enabled, appElement != nil else { return }
        let banners = currentBanners()
        let now = Date()
        recentKeys = recentKeys.filter { now.timeIntervalSince($0.value) < Self.dedupeWindow }

        let keys = Set(banners.map(\.key))
        let fresh = banners.filter { !visibleKeys.contains($0.key) && recentKeys[$0.key] == nil }
        visibleKeys = keys
        NotifyLog.log("scan banners=\(banners.count) new=\(fresh.count)")
        guard !fresh.isEmpty else { return }
        for b in fresh { recentKeys[b.key] = now }
        if fresh.count > Self.floodLimit {
            NotifyLog.log("skip: \(fresh.count) new at once (history panel?)")
            return
        }
        // The newest banner is usually on top / first in tree order.
        guard let pick = fresh.first else { return }
        emit(pick, at: now)
    }

    private func emit(_ b: Banner, at date: Date) {
        if NotifyLog.isOn {
            lastDebugStructure = b.outline.joined(separator: "\n")
            NotifyLog.log("banner outline:\n\(lastDebugStructure ?? "")")
        } else if lastDebugStructure != nil {
            lastDebugStructure = nil
        }
        guard enabled else { return }
        let p = b.parsed
        let bundleID = resolver.bundleID(for: p.appName)
        if let own = Bundle.main.bundleIdentifier, bundleID == own { return }
        let lowerApp = p.appName.lowercased()
        if lowerApp == "cove" || lowerApp == ProcessInfo.processInfo.processName.lowercased() { return }
        if mutedApps.contains(p.appName) || mutedApps.contains(where: { $0.lowercased() == lowerApp })
            || (bundleID.map { mutedApps.contains($0) } ?? false) { return }
        let n = MirroredNotification(appName: p.appName, bundleID: bundleID, title: p.title, body: p.body, date: date)
        record(n)
        latest = n
    }
}

/// C callback; observer run loop source is on the main run loop, so this runs on the main thread.
private func notifyObserverCallback(_ observer: AXObserver, _ element: AXUIElement, _ name: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let mirror = Unmanaged<NotificationMirror>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated { mirror.handleAXEvent() }
}
