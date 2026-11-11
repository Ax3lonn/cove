import Foundation
import Combine
import IOBluetooth

/// SÖZLEŞME: public API'yi değiştirme (ekleme serbest); notch arayüzü bunu kullanıyor.
public enum DeviceKind: String, Sendable { case headphones, mouse, keyboard, trackpad, speaker, gamepad, phone, mac, other }

public struct ConnectedDevice: Identifiable, Equatable, Sendable {
    public let id: String            // adres ya da kalıcı kimlik
    public var name: String
    public var kind: DeviceKind
    /// 0...100; bilinmiyorsa nil. AirPods için sol/sağ/kutu ayrı gelebilir.
    public var battery: Int?
    public var batteryLeft: Int?
    public var batteryRight: Int?
    public var batteryCase: Int?
    public var isCharging: Bool
    public init(id: String, name: String, kind: DeviceKind, battery: Int? = nil, batteryLeft: Int? = nil,
                batteryRight: Int? = nil, batteryCase: Int? = nil, isCharging: Bool = false) {
        self.id = id; self.name = name; self.kind = kind; self.battery = battery
        self.batteryLeft = batteryLeft; self.batteryRight = batteryRight; self.batteryCase = batteryCase; self.isCharging = isCharging
    }
}

public struct DeviceEvent: Equatable, Sendable {
    public var device: ConnectedDevice
    public var connected: Bool       // false = bağlantı koptu
    public var date: Date
    public init(device: ConnectedDevice, connected: Bool, date: Date) { self.device = device; self.connected = connected; self.date = date }
}

@MainActor
public final class DeviceMonitor: ObservableObject {
    /// Şu an bağlı Bluetooth cihazları (+ pil bilgisi)
    @Published public private(set) var devices: [ConnectedDevice] = []
    /// Son bağlanma/kopma olayı (notch kısa süre gösterir)
    @Published public private(set) var lastEvent: DeviceEvent?
    /// Bağlanınca/kopunca ses çal
    public var playSounds: Bool = true
    /// Ses adı: "Cove" (yerleşik kısa ton) ya da /System/Library/Sounds altındaki bir ad ("Glass", "Pop"...)
    public var soundName: String = "Cove"

    /// Pil yenileme aralığı (saniye)
    public static let batteryRefreshInterval: TimeInterval = 120
    /// Aynı cihaz için aynı yöndeki olayların yutulduğu süre
    public static let debounceInterval: TimeInterval = 2

    private var bridge: BluetoothBridge?
    private var started = false
    private var seeding = false
    private var pollTimer: Timer?
    private var lastEventTimes: [String: Date] = [:]
    private var refreshTimerTask: Task<Void, Never>?
    private var refreshInFlight = false
    private var refreshPending = false
    private let batteryReader = BatteryReader()
    private let chime = ChimePlayer()

    public init() {}

    /// Ses ayarını önizlemek için (ayarlar ekranı kullanabilir).
    public func previewSound(connected: Bool = true) {
        chime.play(soundName: soundName, connected: connected)
    }

    public func start() {
        guard !started else { return }
        started = true
        seeding = true

        let bridge = BluetoothBridge(monitor: self)
        self.bridge = bridge

        // 1) Mevcut bağlı cihazlarla tohumla (olay/ses yok)
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        var seeded: [ConnectedDevice] = []
        for dev in paired where dev.isConnected() {
            seeded.append(Self.makeDevice(dev))
            bridge.watchDisconnect(of: dev)
        }
        devices = seeded

        // 2) Bağlanma bildirimleri (kayıt anında mevcut bağlantılar için de tetiklenebilir; tohum sırasında yutulur)
        bridge.registerConnect()

        // Kayıt sırasında senkron/hemen gelen bildirimler bittikten sonra tohum modunu kapat
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.seeding = false
        }

        refreshBatteries()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollConnections() }
        }
        refreshTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(DeviceMonitor.batteryRefreshInterval * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.refreshBatteries()
            }
        }
    }

    /// İzlemeyi durdurur (opsiyonel; uygulama kapanırken).
    public func stop() {
        guard started else { return }
        started = false
        refreshTimerTask?.cancel(); refreshTimerTask = nil
        pollTimer?.invalidate(); pollTimer = nil
        bridge?.unregisterAll(); bridge = nil
    }

    public func refreshBatteries() {
        if refreshInFlight { refreshPending = true; return }
        refreshInFlight = true
        let snapshot = devices
        let reader = batteryReader
        Task { @MainActor [weak self] in
            let results = await Task.detached(priority: .utility) { reader.read(for: snapshot) }.value
            guard let self else { return }
            self.apply(results)
            self.refreshInFlight = false
            if self.refreshPending { self.refreshPending = false; self.refreshBatteries() }
        }
    }

    // MARK: - Olaylar (BluetoothBridge çağırır, main thread)

    func handleConnect(_ dev: IOBluetoothDevice) {
        bridge?.watchDisconnect(of: dev)
        let device = Self.makeDevice(dev)
        if let idx = devices.firstIndex(where: { $0.id == device.id }) {
            // Zaten listede: yalnız ad/tür güncelle, olay üretme
            devices[idx].name = device.name
            devices[idx].kind = device.kind
            return
        }
        devices.append(device)
        if !seeding, !isDuplicate(id: device.id, connected: true) {
            emit(device, connected: true)
        }
        refreshBatteries()
    }

    func handleDisconnect(_ dev: IOBluetoothDevice) {
        let id = Self.deviceID(dev)
        bridge?.forgetDisconnect(id: id)
        guard let idx = devices.firstIndex(where: { $0.id == id }) else { return }
        let device = devices.remove(at: idx)
        if !seeding, !isDuplicate(id: id, connected: false) {
            emit(device, connected: false)
        }
    }

    private func emit(_ device: ConnectedDevice, connected: Bool) {
        lastEvent = DeviceEvent(device: device, connected: connected, date: Date())
        if playSounds { chime.play(soundName: soundName, connected: connected) }
    }

    private func isDuplicate(id: String, connected: Bool) -> Bool {
        let key = id + (connected ? "+" : "-")
        let now = Date()
        defer { lastEventTimes[key] = now }
        if let last = lastEventTimes[key], now.timeIntervalSince(last) < Self.debounceInterval { return true }
        return false
    }

    private func apply(_ results: [String: BatteryInfo]) {
        var updated = devices
        for i in updated.indices {
            let info = results[updated[i].id]
            updated[i].battery = info?.main
            updated[i].batteryLeft = info?.left
            updated[i].batteryRight = info?.right
            updated[i].batteryCase = info?.caseLevel
            updated[i].isCharging = info?.charging ?? false
            // Tür bilinmiyorsa sistemin kendi sınıfından (Keyboard/Mouse/Headset...) düzelt
            if updated[i].kind == .other, let k = Self.kind(fromMinorType: info?.minorType) { updated[i].kind = k }
        }
        if updated != devices { devices = updated }
    }

    nonisolated static func kind(fromMinorType t: String?) -> DeviceKind? {
        guard let t = t?.lowercased(), !t.isEmpty else { return nil }
        if t.contains("keyboard") || t.contains("klavye") { return .keyboard }
        if t.contains("mouse") || t.contains("fare") { return .mouse }
        if t.contains("trackpad") { return .trackpad }
        if t.contains("headset") || t.contains("headphone") || t.contains("kulaklık") { return .headphones }
        if t.contains("speaker") || t.contains("hoparlör") { return .speaker }
        if t.contains("gamepad") || t.contains("joystick") { return .gamepad }
        if t.contains("phone") || t.contains("telefon") { return .phone }
        return nil
    }

    // MARK: - Yoklama (BLE cihazlar)

    /// Bluetooth LE fare/klavye/kulaklıklar için IOBluetooth bağlanma bildirimi gelmiyor;
    /// bağlı cihaz kümesini birkaç saniyede bir karşılaştırıp farkı olay olarak işle.
    private func pollConnections() {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let connected = paired.filter { $0.isConnected() }
        let ids = Set(connected.map(Self.deviceID))
        for dev in connected where !devices.contains(where: { $0.id == Self.deviceID(dev) }) {
            handleConnect(dev)
        }
        for d in devices where !ids.contains(d.id) {
            if let dev = paired.first(where: { Self.deviceID($0) == d.id }) {
                handleDisconnect(dev)
            } else {
                removeDisconnected(id: d.id)
            }
        }
    }

    private func removeDisconnected(id: String) {
        guard let idx = devices.firstIndex(where: { $0.id == id }) else { return }
        bridge?.forgetDisconnect(id: id)
        let device = devices.remove(at: idx)
        if !seeding, !isDuplicate(id: id, connected: false) { emit(device, connected: false) }
    }

    // MARK: - Eşleme

    static func deviceID(_ dev: IOBluetoothDevice) -> String {
        if let a = dev.addressString, !a.isEmpty { return BatteryReader.normalize(address: a) }
        return "name:" + (dev.name ?? "unknown")
    }

    static func makeDevice(_ dev: IOBluetoothDevice) -> ConnectedDevice {
        let name = dev.name ?? dev.addressString ?? "Bluetooth"
        return ConnectedDevice(id: deviceID(dev), name: name,
                               kind: classify(name: name, major: dev.deviceClassMajor, minor: dev.deviceClassMinor))
    }

    /// Ad sezgisi önce, sonra Bluetooth Class of Device.
    nonisolated static func classify(name: String, major: UInt32, minor: UInt32) -> DeviceKind {
        let n = name.lowercased()
        let headsetWords = ["airpods", "buds", "headphone", "headset", "beats", "earbud", "earphone", "kulaklık", "powerbeats", "wh-", "wf-"]
        if headsetWords.contains(where: { n.contains($0) }) { return .headphones }
        if n.contains("trackpad") { return .trackpad }
        if n.contains("mouse") || n.contains("fare") { return .mouse }
        if n.contains("keyboard") || n.contains("klavye") { return .keyboard }
        if n.contains("controller") || n.contains("gamepad") || n.contains("dualsense") || n.contains("dualshock") { return .gamepad }
        if n.contains("speaker") || n.contains("hoparlör") || n.contains("homepod") { return .speaker }
        if n.contains("iphone") { return .phone }

        switch major {
        case 0x01: return .mac                              // Computer
        case 0x02: return .phone                            // Phone
        case 0x04:                                          // Audio/Video
            switch minor {
            case 0x05, 0x07, 0x08, 0x0A: return .speaker     // loudspeaker, portable, car, hifi
            default: return .headphones                      // headset, handsfree, headphones...
            }
        case 0x05:                                          // Peripheral
            let low = minor & 0x0F
            if low == 0x01 || low == 0x02 { return .gamepad }  // joystick, gamepad
            if low == 0x05 { return .trackpad }                 // digitizer tablet ~ trackpad
            switch minor & 0x30 {
            case 0x10: return .keyboard
            case 0x20: return .mouse
            case 0x30: return .keyboard                         // combo
            default: return .other
            }
        default: return .other
        }
    }
}
