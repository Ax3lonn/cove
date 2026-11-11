import Foundation
import Combine
import IOKit.ps

/// Dahili pilin doluluğu ve şarj durumu. Pili olmayan Mac'te `percent` nil kalır ve zamanlayıcı kurulmaz.
/// Dakikada bir okunur; yalnız değer değişince yayınlanır.
@MainActor
final class BatteryMonitor: ObservableObject {
    /// 0...100; nil = pil yok
    @Published private(set) var percent: Int?
    @Published private(set) var isCharging = false

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        guard percent != nil else { return }   // pil yok: boşuna uyanma
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        var newPercent: Int?
        var newCharging = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                      (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
                let cur = (d[kIOPSCurrentCapacityKey] as? Int) ?? 0
                let maxCap = max(1, (d[kIOPSMaxCapacityKey] as? Int) ?? 100)
                newPercent = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100).rounded())))
                newCharging = (d[kIOPSIsChargingKey] as? Bool) ?? false
                break
            }
        }
        if newPercent != percent { percent = newPercent }
        if newCharging != isCharging { isCharging = newCharging }
    }

    /// SF Symbol adı: battery.100/75/50/25/0, şarjdayken battery.100.bolt
    var symbol: String {
        if isCharging { return "battery.100.bolt" }
        let p = percent ?? 0
        switch p {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}
