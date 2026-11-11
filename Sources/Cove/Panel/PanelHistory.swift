import Foundation
import Combine
import CoveSystem

/// Kontrol paneli açıkken CPU/RAM geçmişini tutan küçük halka tampon.
/// Varsayılan: 5 sn'de bir örnek, son 5 dakika (60 örnek).
@MainActor
final class CPHistory: ObservableObject {
    @Published private(set) var cpu: [Double] = []
    @Published private(set) var ram: [Double] = []

    let capacity: Int
    let interval: TimeInterval
    private weak var monitor: SystemMonitor?
    private var timer: Timer?

    init(capacity: Int = 60, interval: TimeInterval = 5) {
        self.capacity = capacity
        self.interval = interval
    }

    func start(_ monitor: SystemMonitor) {
        self.monitor = monitor
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard let m = monitor else { return }
        push(&cpu, m.cpuFraction)
        push(&ram, m.memoryFraction)
    }

    private func push(_ arr: inout [Double], _ v: Double) {
        arr.append(v)
        if arr.count > capacity { arr.removeFirst(arr.count - capacity) }
    }
}
