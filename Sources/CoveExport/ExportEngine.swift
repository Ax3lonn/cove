import ApplicationServices
import Foundation

enum AdobeAppKind: Sendable {
    case mediaEncoder, premiere

    var displayName: String {
        switch self {
        case .mediaEncoder: return "Adobe Media Encoder"
        case .premiere: return "Premiere Pro"
        }
    }

    /// CPU percent (100 = one core) that must be sustained for `cpuSustain` seconds.
    /// AME at idle is ~0-5 %; Premiere legitimately burns several cores during playback,
    /// so its threshold is much higher (CPU-only detection for Premiere is a weak signal).
    var cpuThreshold: Double {
        switch self {
        case .mediaEncoder: return 60
        case .premiere: return 250
        }
    }

    /// Tam AX taramasını tetikleyen ön koşul CPU eşiği (iki ardışık örnek).
    var axGateCPU: Double {
        switch self {
        case .mediaEncoder: return 15
        case .premiere: return 60
        }
    }

    static func from(bundleID: String?, name: String?) -> AdobeAppKind? {
        let id = bundleID ?? ""
        if id.hasPrefix("com.adobe.ame.application") { return .mediaEncoder }
        if id.hasPrefix("com.adobe.PremierePro") { return .premiere }
        let n = name ?? ""
        if n.hasPrefix("Adobe Media Encoder") { return .mediaEncoder }
        if n.hasPrefix("Adobe Premiere Pro") { return .premiere }
        return nil
    }
}

struct AdobeTarget: Sendable, Equatable {
    var kind: AdobeAppKind
    var pid: pid_t
    var bundleDirectory: String   // e.g. "/Applications/Adobe Media Encoder 2026/" (covers helpers)
    var version: String?
    var launchDate: Date?
}

struct EngineOutput: Sendable {
    var job: ExportJob?
    var method: ExportDetectionMethod?
    var finished: (job: ExportJob, succeeded: Bool)?
    var needsAccessibility: Bool
}

/// Background state machine. All mutable state is confined to `queue`.
final class ExportEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.cove.export-monitor", qos: .utility)
    private let publish: @Sendable (EngineOutput) -> Void
    private let startedAt = Date()

    private var timer: DispatchSourceTimer?
    private var targets: [pid_t: AdobeTarget] = [:]
    private var states: [pid_t: TrackState] = [:]

    private let cpuSampler = ProcessCPUSampler()
    private let appLog = AMEAppLogTail()
    private let encodingLog: AMEEncodingLogReader
    private var recentFinishes: [String: Date] = [:]

    private static let interval: TimeInterval = 2
    private static let cpuSustain: TimeInterval = 10
    private static let launchGrace: TimeInterval = 20
    private static let cpuCooldown: TimeInterval = 6
    /// İş izlenmiyorken tam AX taramasının en seyrek/en sık aralığı.
    private static let idleFullScanInterval: TimeInterval = 20

    private struct TrackState {
        var launchedAt: Date
        var probe = AXProgressProbe()
        var estimator = ProgressEstimator()
        var cpuHighSince: Date?
        var cpuLowSince: Date?
        var cpuActive = false
        var job: ExportJob?
        var method: ExportDetectionMethod?
        var lastProgress: Double?
        var misses = 0
        var hintFileName: String?
        var hintCheckedAt: Date?
        var axGateStreak = 0
        var lastWindowCount: Int?
        var lastFullScanAt: Date?
    }

    init(publish: @escaping @Sendable (EngineOutput) -> Void) {
        self.publish = publish
        self.encodingLog = AMEEncodingLogReader(since: Date().addingTimeInterval(-5))
        AXProgressProbe.configureGlobalTimeout()
    }

    func update(targets newTargets: [AdobeTarget]) {
        queue.async { [self] in
            let incoming = Dictionary(newTargets.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
            let removed = targets.values.filter { incoming[$0.pid] == nil }
            targets = incoming
            for t in removed { states[t.pid] = nil }

            if removed.contains(where: { $0.kind == .mediaEncoder }) {
                // AME quit: give it a moment to flush the encoding log, then report and reset.
                let version = removed.first { $0.kind == .mediaEncoder }?.version
                queue.asyncAfter(deadline: .now() + 1.5) { [self] in
                    let finishes = pollAMELogs(version: version, now: Date())
                    if !targets.values.contains(where: { $0.kind == .mediaEncoder }) { appLog.reset() }
                    emit(finished: finishes.last, now: Date())
                }
            }

            if targets.isEmpty {
                timer?.cancel(); timer = nil
                _ = cpuSampler.sample(prefixes: [])
                emit(finished: nil, now: Date())
            } else if timer == nil {
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.schedule(deadline: .now(), repeating: Self.interval, leeway: .milliseconds(300))
                t.setEventHandler { [weak self] in self?.tick() }
                timer = t
                t.resume()
            }
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel(); timer = nil
            targets.removeAll(); states.removeAll()
        }
    }

    // MARK: - Tick

    private func tick() {
        let now = Date()
        let trusted = AXProgressProbe.isTrusted
        let cpu = cpuSampler.sample(prefixes: Array(Set(targets.values.map(\.bundleDirectory))))

        var finishes: [(job: ExportJob, succeeded: Bool)] = []
        if let ame = targets.values.first(where: { $0.kind == .mediaEncoder }) {
            finishes += pollAMELogs(version: ame.version, now: now)
        }
        for target in targets.values {
            if let f = evaluate(target, cpu: cpu[target.bundleDirectory] ?? 0, trusted: trusted, now: now) {
                finishes.append(f)
            }
        }
        emit(finished: finishes.last, now: now, trusted: trusted)
    }

    private func emit(finished: (job: ExportJob, succeeded: Bool)?, now: Date, trusted: Bool? = nil) {
        let candidates = states.values.compactMap { s -> (ExportJob, ExportDetectionMethod?)? in
            guard let job = s.job else { return nil }
            return (job, s.method)
        }
        let best = candidates.sorted { a, b in
            if (a.0.progress != nil) != (b.0.progress != nil) { return a.0.progress != nil }
            let aAME = a.0.appName == AdobeAppKind.mediaEncoder.displayName
            let bAME = b.0.appName == AdobeAppKind.mediaEncoder.displayName
            if aAME != bAME { return aAME }
            return a.0.startedAt < b.0.startedAt
        }.first
        publish(EngineOutput(job: best?.0, method: best?.1, finished: finished,
                             needsAccessibility: !(trusted ?? AXProgressProbe.isTrusted)))
    }

    /// Reads both AME logs; converts finishes into `ExportJob`s and ends the AME job.
    private func pollAMELogs(version: String?, now: Date) -> [(job: ExportJob, succeeded: Bool)] {
        guard let folder = AdobePaths.mediaEncoderFolder(version: version) else { return [] }
        let logged = appLog.poll(folder: folder) + encodingLog.poll(folder: folder)
        var out: [(job: ExportJob, succeeded: Bool)] = []
        for f in logged where f.finishedAt >= startedAt.addingTimeInterval(-5) {
            let name = (f.outputPath as NSString).lastPathComponent
            guard registerFinish(key: name, now: now) else { continue }
            let started = f.encodeSeconds.map { f.finishedAt.addingTimeInterval(-$0) } ?? f.finishedAt
            out.append((ExportJob(appName: AdobeAppKind.mediaEncoder.displayName, fileName: name,
                                  progress: 1, startedAt: started, remaining: 0), f.succeeded))
        }
        if !out.isEmpty {
            // The finished item is over; if the queue continues, the next tick starts a new job.
            for (pid, target) in targets where target.kind == .mediaEncoder {
                states[pid]?.job = nil
                states[pid]?.lastProgress = nil
                states[pid]?.estimator.reset()
                states[pid]?.hintFileName = nil
                states[pid]?.hintCheckedAt = nil
                states[pid]?.probe.invalidate()
            }
        }
        return out
    }

    /// Returns false when this output was already reported recently (log + AX dedupe).
    private func registerFinish(key: String, now: Date) -> Bool {
        let k = key.precomposedStringWithCanonicalMapping.lowercased()
        recentFinishes = recentFinishes.filter { now.timeIntervalSince($0.value) < 300 }
        if recentFinishes[k] != nil { return false }
        recentFinishes[k] = now
        return true
    }

    private func evaluate(_ target: AdobeTarget, cpu: Double, trusted: Bool, now: Date) -> (job: ExportJob, succeeded: Bool)? {
        var st = states[target.pid] ?? TrackState(launchedAt: target.launchDate ?? now)
        defer { states[target.pid] = st }

        // 1) Accessibility (exact progress + file name), only with permission.
        st.probe.strict = (target.kind == .premiere)
        // Ön koşul sağlanmadıkça pahalı tam ağaç taraması yapılmaz (Premiere/AME boşta iken ~4000 düğüm / 2 sn).
        var ax: AXScanResult?
        if trusted {
            if cpu >= target.kind.axGateCPU { st.axGateStreak += 1 } else { st.axGateStreak = 0 }
            let windows = AXProgressProbe.windowCount(pid: target.pid)
            let windowsChanged = windows != st.lastWindowCount   // yeni/kapanan pencere (ilk tick dahil)
            st.lastWindowCount = windows
            let tracking = st.job != nil || st.probe.hasCachedProgress
            let cpuGate = st.axGateStreak >= 2
            let idleDue = st.lastFullScanAt.map { now.timeIntervalSince($0) >= Self.idleFullScanInterval } ?? true
            if tracking || cpuGate || windowsChanged || idleDue {
                st.lastFullScanAt = now
                ax = st.probe.scan(pid: target.pid)
            }
        }

        // 2) CPU with hysteresis.
        // Premiere'de CPU yalnız başına zayıf sinyal (oynatma, efekt önizleme, otomasyon yanlış alarm veriyor):
        // Erişilebilirlik izni varken Premiere için yalnız AX'e (export penceresi) güvenilir.
        let cpuSignalAllowed = !(trusted && target.kind == .premiere)
        let threshold = target.kind.cpuThreshold
        if !cpuSignalAllowed {
            st.cpuActive = false; st.cpuHighSince = nil; st.cpuLowSince = nil
        } else if cpu >= threshold {
            st.cpuLowSince = nil
            if st.cpuHighSince == nil { st.cpuHighSince = now }
            if let since = st.cpuHighSince, now.timeIntervalSince(since) >= Self.cpuSustain,
               now.timeIntervalSince(st.launchedAt) >= Self.launchGrace {
                st.cpuActive = true
            }
        } else if !st.cpuActive {
            st.cpuHighSince = nil
        } else if cpu < threshold * 0.5 {
            if st.cpuLowSince == nil { st.cpuLowSince = now }
            if let low = st.cpuLowSince, now.timeIntervalSince(low) >= Self.cpuCooldown {
                st.cpuActive = false; st.cpuHighSince = nil; st.cpuLowSince = nil
            }
        } else {
            st.cpuLowSince = nil
        }

        // 3) Decide which signal wins.
        var method: ExportDetectionMethod?
        var progress: Double?
        if let p = ax?.progress {
            method = .accessibility; progress = p
        } else if target.kind == .mediaEncoder && appLog.encodingActive {
            method = .encoderLog
        } else if st.cpuActive {
            method = .cpuActivity
        }

        guard let method else {
            guard let job = st.job else { return nil }
            st.misses += 1
            if st.misses < 2 { return nil }     // 4 s grace against flicker
            let lastProgress = st.lastProgress
            st.job = nil; st.method = nil; st.lastProgress = nil
            st.estimator.reset(); st.hintFileName = nil; st.hintCheckedAt = nil
            // Progress UI vanished near the end: treat as done (Premiere has no completion log).
            if let lp = lastProgress, lp >= 0.9 {
                let key = job.fileName ?? "\(target.kind.displayName)-\(job.startedAt.timeIntervalSince1970)"
                if registerFinish(key: key, now: now) {
                    var done = job; done.progress = 1; done.remaining = 0
                    return (done, true)
                }
            }
            return nil
        }
        st.misses = 0

        var fileName = ax?.fileName
        var finishedPrevious: (job: ExportJob, succeeded: Bool)?

        // New item? (file name changed or progress jumped back)
        if let current = st.job {
            let nameChanged = fileName != nil && current.fileName != nil && fileName != current.fileName
            let wentBack = progress != nil && st.lastProgress != nil && progress! < st.lastProgress! - 0.25
            if nameChanged || wentBack {
                if let lp = st.lastProgress, lp >= 0.9, registerFinish(key: current.fileName ?? UUID().uuidString, now: now) {
                    var done = current; done.progress = 1; done.remaining = 0
                    finishedPrevious = (done, true)
                }
                st.job = nil; st.lastProgress = nil; st.estimator.reset()
                st.hintFileName = nil; st.hintCheckedAt = nil
            }
        }

        let startedAt: Date = st.job?.startedAt
            ?? (method == .encoderLog ? appLog.activeSince : nil)
            ?? (method == .cpuActivity ? st.cpuHighSince : nil)
            ?? now

        // File name hint from Premiere's AME request DB (AME only, when AX gave none).
        if fileName == nil, target.kind == .mediaEncoder {
            if st.hintCheckedAt.map({ now.timeIntervalSince($0) >= 30 }) ?? true, st.hintFileName == nil {
                st.hintCheckedAt = now
                st.hintFileName = AMERequestDBHint.latestTarget(notBefore: startedAt.addingTimeInterval(-30 * 60))
                    .map { ($0 as NSString).lastPathComponent }
            }
            fileName = st.hintFileName
        }

        var remaining: TimeInterval?
        if let p = progress {
            let estimate = st.estimator.add(progress: p, at: now)
            remaining = ax?.remaining ?? estimate
            st.lastProgress = p
        }

        st.method = method
        st.job = ExportJob(appName: target.kind.displayName,
                           fileName: fileName ?? st.job?.fileName,
                           progress: progress,
                           startedAt: startedAt,
                           remaining: remaining)
        return finishedPrevious
    }
}
