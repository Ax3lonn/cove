import AppKit
import ApplicationServices
import Combine
import Foundation

// Export detection strategy (layered, best signal wins each 2 s poll):
//
// 1. Accessibility (needs permission, never prompted automatically):
//    walk the AX tree of Adobe Media Encoder / Premiere Pro (dialogs first), read the
//    running AXProgressIndicator, the nearest media file name text and an optional
//    "remaining/kalan" label. Elements are cached and re-read cheaply between full scans.
// 2. AME application log (no permission): `~/Documents/Adobe/Adobe Media Encoder/<ver>.0/
//    logs/Adobe Media Encoder Log.txt` logs "Activated codec is:" when an encode starts and
//    "Exporter finished in : N seconds. Result code: R Destination:/path" when it ends.
// 3. CPU fallback (no permission): proc_pid_rusage deltas summed over every process inside
//    the app bundle (incl. dynamiclinkmanager / PProHeadless). Sustained >= threshold for
//    10 s => job with progress nil. AME 60 %, Premiere 250 % (playback is noisy).
// Completion: AMEEncodingLog.txt (UTF-16LE, localized) and the app log give the output file
// and success; Premiere has no completion log, so a vanished AX progress >= 90 % counts as done.
// File name while AME encodes without AX: Premiere's `AMERequestDB` (SQLite, read-only) hint.
// Polling runs only while one of these apps is running (NSWorkspace launch/terminate).
// Reading ~/Documents may show macOS' one-time "Documents folder" consent for Cove.

/// SÖZLEŞME: public API'yi değiştirme; uygulama bunu kullanıyor.
public struct ExportJob: Equatable {
    public var appName: String          // "Adobe Media Encoder", "Premiere Pro"
    public var fileName: String?
    public var progress: Double?        // 0...1, bilinmiyorsa nil
    public var startedAt: Date
    public var remaining: TimeInterval? // bilinmiyorsa nil
    public init(appName: String, fileName: String?, progress: Double?, startedAt: Date, remaining: TimeInterval?) {
        self.appName = appName; self.fileName = fileName; self.progress = progress; self.startedAt = startedAt; self.remaining = remaining
    }
}

extension ExportJob: @unchecked Sendable {}

/// Which signal produced the current job.
public enum ExportDetectionMethod: String, Sendable, Equatable {
    case accessibility   // exact progress from the app UI
    case encoderLog      // AME log says an encode is running (progress unknown)
    case cpuActivity     // sustained CPU load (progress unknown)
}

@MainActor
public final class ExportMonitorService: ObservableObject {
    /// nil = export yok
    @Published public private(set) var job: ExportJob?
    /// Son biten export ("export bitti" flaşı için). progress = 1.
    @Published public private(set) var lastFinished: ExportJob?
    /// lastFinished'in algılandığı an (flaşı birkaç saniye göstermek için).
    @Published public private(set) var finishedAt: Date?
    /// false = AME işi hata verdi veya kullanıcı durdurdu.
    @Published public private(set) var lastFinishedSucceeded: Bool = true
    /// true = kesin yüzde/dosya adı için Erişilebilirlik izni gerekli (yoksa CPU/log tahmini çalışır).
    @Published public private(set) var needsAccessibilityPermission: Bool
    /// Mevcut işin hangi sinyalden geldiği.
    @Published public private(set) var detectionMethod: ExportDetectionMethod?

    private var engine: ExportEngine?
    private var observers: [NSObjectProtocol] = []

    public init() {
        needsAccessibilityPermission = !AXIsProcessTrusted()
    }

    public func start() {
        guard engine == nil else { return }
        let engine = ExportEngine { [weak self] output in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(output) }
            }
        }
        self.engine = engine

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshTargets() }
            })
        }
        refreshTargets()
    }

    public func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        engine?.stop()
        engine = nil
        job = nil
        detectionMethod = nil
    }

    /// Shows the system Accessibility prompt (call from a user action, not on launch).
    public func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        needsAccessibilityPermission = !AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings > Privacy & Security > Accessibility.
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshTargets() {
        let targets = NSWorkspace.shared.runningApplications.compactMap { app -> AdobeTarget? in
            guard !app.isTerminated,
                  let kind = AdobeAppKind.from(bundleID: app.bundleIdentifier, name: app.localizedName),
                  let bundleURL = app.bundleURL else { return nil }
            // Adobe installs into "/Applications/<App> 20xx/"; use that folder so helpers count.
            // If the .app sits directly in /Applications, fall back to the bundle itself.
            let parent = bundleURL.deletingLastPathComponent().path
            let dir = parent.lowercased().contains("adobe") ? parent : bundleURL.path
            let version = Bundle(url: bundleURL)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            return AdobeTarget(kind: kind, pid: app.processIdentifier,
                               bundleDirectory: dir.hasSuffix("/") ? dir : dir + "/",
                               version: version, launchDate: app.launchDate)
        }
        engine?.update(targets: targets)
        if targets.isEmpty { needsAccessibilityPermission = !AXIsProcessTrusted() }
    }

    private func apply(_ output: EngineOutput) {
        guard engine != nil else { return }
        if job != output.job { job = output.job }
        if detectionMethod != output.method { detectionMethod = output.method }
        if needsAccessibilityPermission != output.needsAccessibility {
            needsAccessibilityPermission = output.needsAccessibility
        }
        if let finished = output.finished {
            lastFinished = finished.job
            lastFinishedSucceeded = finished.succeeded
            finishedAt = Date()
        }
    }
}
