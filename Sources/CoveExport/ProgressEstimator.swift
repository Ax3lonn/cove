import Foundation

/// Estimates remaining time from a stream of (time, progress) samples using a
/// least-squares slope over a sliding window, then smooths with an EMA.
struct ProgressEstimator {
    private var samples: [(t: TimeInterval, p: Double)] = []
    private var smoothed: TimeInterval?
    private var smoothedAt: TimeInterval = 0

    private let window: TimeInterval = 60
    private let minSpan: TimeInterval = 6

    mutating func reset() {
        samples.removeAll()
        smoothed = nil
    }

    mutating func add(progress p: Double, at date: Date) -> TimeInterval? {
        let t = date.timeIntervalSinceReferenceDate
        if let last = samples.last, p < last.p - 0.02 { reset() }   // restarted / next item
        samples.append((t, p))
        samples.removeAll { t - $0.t > window }

        if p >= 0.999 { smoothed = 0; return 0 }
        guard let first = samples.first, t - first.t >= minSpan, p - first.p > 0.001 else {
            return smoothed
        }

        // Least-squares slope (progress per second).
        let n = Double(samples.count)
        let meanT = samples.reduce(0) { $0 + $1.t } / n
        let meanP = samples.reduce(0) { $0 + $1.p } / n
        var num = 0.0, den = 0.0
        for s in samples {
            num += (s.t - meanT) * (s.p - meanP)
            den += (s.t - meanT) * (s.t - meanT)
        }
        guard den > 0 else { return smoothed }
        let rate = num / den
        guard rate > 0 else { return smoothed }

        let raw = min((1 - p) / rate, 48 * 3600)
        if let s = smoothed {
            // Let the previous estimate tick down by the elapsed time before blending.
            let aged = max(0, s - (t - smoothedAt))
            smoothed = aged * 0.7 + raw * 0.3
        } else {
            smoothed = raw
        }
        smoothedAt = t
        return smoothed
    }
}
