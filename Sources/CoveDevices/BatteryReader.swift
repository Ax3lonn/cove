import Foundation
import IOKit

struct BatteryInfo: Sendable, Equatable {
    var main: Int?
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var charging: Bool = false
    /// system_profiler "device_minorType" (ör. "Keyboard", "Mouse", "Headset")
    var minorType: String?
    var hasAny: Bool { main != nil || left != nil || right != nil || caseLevel != nil || minorType != nil }
}

/// Pil okuyucu. Ana thread dışında (detached task) çağrılır; kendi kilidiyle korunur.
final class BatteryReader: @unchecked Sendable {
    static let profilerInterval: TimeInterval = 120
    static let profilerTimeout: TimeInterval = 8

    private let lock = NSLock()
    private var lastProfilerRun: Date?
    private var profilerCache: [ProfilerEntry] = []

    struct ProfilerEntry: Sendable { var address: String?; var name: String; var info: BatteryInfo }
    struct HIDEntry: Sendable { var address: String?; var product: String?; var percent: Int; var charging: Bool }

    /// Sonuç: ConnectedDevice.id → pil
    func read(for devices: [ConnectedDevice]) -> [String: BatteryInfo] {
        guard !devices.isEmpty else { return [:] }
        var result: [String: BatteryInfo] = [:]

        // 1) Apple HID aksesuarları (Magic Mouse/Keyboard/Trackpad, bazı Beats/AirPods sürümleri)
        let hid = Self.readHID()
        for d in devices {
            if let e = hid.first(where: { $0.address != nil && $0.address == d.id })
                ?? hid.first(where: { Self.namesMatch($0.product, d.name) }) {
                result[d.id] = BatteryInfo(main: e.percent, charging: e.charging)
            }
        }

        // 2) Pil değeri olmayan her bağlı cihaz için system_profiler yedeği (≤ 2 dk'da bir, 8 s zaman aşımı)
        let needy = devices.filter { result[$0.id] == nil }
        if !needy.isEmpty {
            let entries = profilerEntries()
            for d in needy {
                if let e = entries.first(where: { $0.address != nil && $0.address == d.id })
                    ?? entries.first(where: { Self.namesMatch($0.name, d.name) }), e.info.hasAny {
                    result[d.id] = e.info
                }
            }
        }
        return result
    }

    // MARK: - IOKit

    static func readHID() -> [HIDEntry] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var out: [HIDEntry] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func prop(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let pct = (prop("BatteryPercent") as? NSNumber)?.intValue, (0...100).contains(pct) else { continue }
            let addr = (prop("DeviceAddress") as? String).map(normalize(address:))
            let product = prop("Product") as? String
            // BatteryStatusFlags: bit 1 (0x2) şarj oluyor anlamında yaygın; bulunamazsa false
            let flags = (prop("BatteryStatusFlags") as? NSNumber)?.intValue ?? 0
            out.append(HIDEntry(address: addr, product: product, percent: pct, charging: flags & 0x2 != 0))
        }
        return out
    }

    // MARK: - system_profiler

    private func profilerEntries() -> [ProfilerEntry] {
        lock.lock()
        if let last = lastProfilerRun, Date().timeIntervalSince(last) < Self.profilerInterval {
            let c = profilerCache; lock.unlock(); return c
        }
        lastProfilerRun = Date()
        lock.unlock()

        let entries = Self.runProfiler().map(Self.parseProfiler) ?? []
        lock.lock(); profilerCache = entries; lock.unlock()
        return entries
    }

    static func runProfiler() -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in done.signal() }
        do { try proc.run() } catch { return nil }

        // Çıktıyı ayrı okur (boru dolup kilitlenmesin)
        var data = Data()
        let readDone = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            readDone.signal()
        }
        if done.wait(timeout: .now() + profilerTimeout) == .timedOut {
            proc.terminate()
            _ = done.wait(timeout: .now() + 1)
            _ = readDone.wait(timeout: .now() + 1)
            return nil
        }
        _ = readDone.wait(timeout: .now() + 2)
        return proc.terminationStatus == 0 ? data : nil
    }

    /// Yapı: {"SPBluetoothDataType":[{"device_connected":[{"<Ad>":{"device_address":"AA:BB:..",
    /// "device_minorType":"Headset","device_batteryLevelLeft":"78%", ...}}], "device_not_connected":[...]}]}
    /// Not: Türkçe yerelde değerler "%78" biçiminde gelir; rakamlar ayıklanır.
    static func parseProfiler(_ data: Data) -> [ProfilerEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var out: [ProfilerEntry] = []
        for section in sections {
            guard let connected = section["device_connected"] as? [[String: Any]] else { continue }
            for wrapper in connected {
                for (name, value) in wrapper {
                    guard let props = value as? [String: Any] else { continue }
                    var info = BatteryInfo()
                    info.minorType = props["device_minorType"] as? String
                    info.left = percent(props["device_batteryLevelLeft"])
                    info.right = percent(props["device_batteryLevelRight"])
                    info.caseLevel = percent(props["device_batteryLevelCase"])
                    info.main = percent(props["device_batteryLevelMain"]) ?? percent(props["device_batteryLevel"])
                    if info.main == nil {
                        let buds = [info.left, info.right].compactMap { $0 }
                        if !buds.isEmpty { info.main = buds.min() }
                    }
                    let addr = (props["device_address"] as? String).map(normalize(address:))
                    out.append(ProfilerEntry(address: addr, name: name, info: info))
                }
            }
        }
        return out
    }

    static func percent(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { let v = n.intValue; return (0...100).contains(v) ? v : nil }
        guard let s = any as? String else { return nil }
        let digits = s.filter(\.isNumber)
        guard let v = Int(digits), (0...100).contains(v) else { return nil }
        return v
    }

    // MARK: - Yardımcılar

    /// "AA:BB:CC:DD:EE:FF", "aa-bb-cc-dd-ee-ff", "aabbccddeeff" → "aabbccddeeff"
    static func normalize(address: String) -> String {
        address.lowercased().filter { $0.isHexDigit }
    }

    static func namesMatch(_ a: String?, _ b: String) -> Bool {
        guard let a, !a.isEmpty, !b.isEmpty else { return false }
        let x = a.lowercased().trimmingCharacters(in: .whitespaces)
        let y = b.lowercased().trimmingCharacters(in: .whitespaces)
        return x == y || x.contains(y) || y.contains(x)
    }
}
