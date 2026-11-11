import Foundation
import IOBluetooth
import CoreBluetooth

/// Bluetooth denetleyicisinin açık/kapalı durumu.
///
/// `IOBluetoothHostController.powerState` TCC denetimine tabidir: Info.plist'te
/// `NSBluetoothAlwaysUsageDescription` yoksa süreç SIGABRT ile sonlandırılır, varsa
/// kullanıcıya izin istemi çıkar. Bu yüzden IOBluetooth yalnız anahtar mevcut ve izin
/// zaten verilmişse kullanılır; aksi halde izin gerektirmeyen `system_profiler` okunur.
enum BluetoothBackend {
    static var canUseIOBluetooth: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
            && CBManager.authorization == .allowedAlways
    }

    static func isPoweredOn() async -> Bool? {
        if canUseIOBluetooth {
            return await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .utility).async {
                    guard let c = IOBluetoothHostController.default() else { cont.resume(returning: nil); return }
                    cont.resume(returning: c.powerState == kBluetoothHCIPowerStateON)
                }
            }
        }
        let r = await ProcessRunner.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json", "-detailLevel", "mini"])
        guard r.status == 0 else { return nil }
        return parseSystemProfiler(r.stdout)
    }

    /// `"controller_state" : "attrib_on"` alanını okur.
    static func parseSystemProfiler(_ json: String) -> Bool? {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for item in items {
            if let ctrl = item["controller_properties"] as? [String: Any],
               let state = ctrl["controller_state"] as? String {
                return state.hasSuffix("_on")
            }
        }
        return nil
    }
}
