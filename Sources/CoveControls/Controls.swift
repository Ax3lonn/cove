import Foundation
import Combine
import AppKit
import CoreAudio
import CoreGraphics
import IOKit.pwr_mgt
import IOBluetooth
import CoreWLAN

/// SÖZLEŞME: public API'yi değiştirme (ekleme serbest); notch arayüzü bunu kullanıyor.
public enum HUDKind: String, Sendable { case volume, brightness }

public struct HUDEvent: Equatable, Sendable {
    public var kind: HUDKind
    public var value: Double          // 0...1
    public var muted: Bool
    public var date: Date
    public init(kind: HUDKind, value: Double, muted: Bool, date: Date) { self.kind = kind; self.value = value; self.muted = muted; self.date = date }
}

@MainActor
public final class SystemControls: ObservableObject {
    // Ses (CoreAudio, varsayılan çıkış aygıtı)
    @Published public private(set) var volume: Double = 0      // 0...1
    @Published public private(set) var muted: Bool = false
    @Published public private(set) var outputDeviceName: String = ""
    // Parlaklık (yerleşik ekran; okunamıyorsa nil)
    @Published public private(set) var brightness: Double?
    // Wi‑Fi
    @Published public private(set) var wifiOn: Bool = false
    @Published public private(set) var wifiName: String?
    // Diğer
    @Published public private(set) var darkMode: Bool = false
    @Published public private(set) var keepAwake: Bool = false
    @Published public private(set) var bluetoothOn: Bool = true
    /// Ses ya da parlaklık kullanıcı tarafından değişince (notch göstergesi için)
    @Published public private(set) var lastHUD: HUDEvent?
    /// Son işlemde kullanıcıya gösterilecek hata/ipucu (Türkçe), yoksa nil
    @Published public private(set) var lastError: String?

    // MARK: Durum
    private var started = false
    private let ioQueue = DispatchQueue(label: "cove.controls.io", qos: .userInitiated)

    // Ses
    private var audioDevice: AudioDeviceID?
    private var audioListenAddresses: [AudioObjectPropertyAddress] = []
    private var audioDeviceBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceBlock: AudioObjectPropertyListenerBlock?

    // Parlaklık
    private let brightnessBackend = BrightnessBackend()
    private var brightnessTask: Task<Void, Never>?
    private var fastPollUntil = Date.distantPast
    private var keyMonitor: Any?

    // Wi‑Fi / Bluetooth
    private let wifiRelay = WiFiEventRelay()
    private var slowPollTask: Task<Void, Never>?

    // Gözlemciler
    private var distObservers: [NSObjectProtocol] = []

    // Uyanık tut (deinit ana aktörde olmadığı için nonisolated)
    nonisolated(unsafe) private var assertionID: IOPMAssertionID = 0

    public init() {}

    deinit {
        if assertionID != 0 { IOPMAssertionRelease(assertionID) }
    }

    // MARK: Başlat

    public func start() {
        guard !started else { return }
        started = true
        startAudio()
        startBrightness()
        startWiFi()
        startDarkMode()
        startSlowPoll()
    }

    /// Uygulama kapanırken dinleyicileri ve uyanık tutma iddiasını bırakır.
    public func stop() {
        guard started else { return }
        started = false
        detachAudioDevice()
        if let b = defaultDeviceBlock {
            var a = AudioBackend.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(AudioBackend.systemObject, &a, DispatchQueue.main, b)
            defaultDeviceBlock = nil
        }
        brightnessTask?.cancel(); brightnessTask = nil
        slowPollTask?.cancel(); slowPollTask = nil
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        let dnc = DistributedNotificationCenter.default()
        distObservers.forEach { dnc.removeObserver($0) }
        distObservers.removeAll()
        CWWiFiClientStop()
        setKeepAwake(false)
    }

    private func CWWiFiClientStop() {
        try? WiFiClientHolder.client.stopMonitoringAllEvents()
    }

    // MARK: Ses

    private func startAudio() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachDefaultOutputDevice() }
        }
        defaultDeviceBlock = block
        var a = AudioBackend.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(AudioBackend.systemObject, &a, DispatchQueue.main, block)
        attachDefaultOutputDevice()
    }

    private func detachAudioDevice() {
        guard let dev = audioDevice, let block = audioDeviceBlock else { return }
        for var addr in audioListenAddresses {
            AudioObjectRemovePropertyListenerBlock(dev, &addr, DispatchQueue.main, block)
        }
        audioDevice = nil
        audioDeviceBlock = nil
        audioListenAddresses = []
    }

    /// Varsayılan aygıt değişince dinleyicileri yeni aygıta taşır (HUD yayınlamaz).
    private func attachDefaultOutputDevice() {
        detachAudioDevice()
        guard let dev = AudioBackend.defaultOutputDevice() else {
            outputDeviceName = ""
            return
        }
        audioDevice = dev
        outputDeviceName = AudioBackend.deviceName(dev)
        readAudio(publishHUD: false)

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.readAudio(publishHUD: true) }
        }
        audioDeviceBlock = block
        audioListenAddresses = AudioBackend.listenAddresses(dev)
        for var addr in audioListenAddresses {
            AudioObjectAddPropertyListenerBlock(dev, &addr, DispatchQueue.main, block)
        }
    }

    private func readAudio(publishHUD: Bool) {
        guard let dev = audioDevice else { return }
        let v = AudioBackend.volume(dev) ?? volume
        let m = AudioBackend.isMuted(dev)
        let changed = abs(v - volume) > 0.0005 || m != muted
        volume = v
        muted = m
        if publishHUD && changed {
            lastHUD = HUDEvent(kind: .volume, value: v, muted: m, date: Date())
        }
    }

    public func setVolume(_ v: Double) {
        guard let dev = audioDevice else {
            lastError = "Ses çıkış aygıtı bulunamadı."
            return
        }
        let target = min(max(v, 0), 1)
        let unmute = muted && target > 0
        ioQueue.async { [weak self] in
            let ok = AudioBackend.setVolume(dev, target)
            if unmute { AudioBackend.setMuted(dev, false) }
            if !ok {
                Task { @MainActor in self?.lastError = "Bu ses aygıtının düzeyi değiştirilemiyor." }
            }
        }
    }

    public func toggleMute() {
        guard let dev = audioDevice else {
            lastError = "Ses çıkış aygıtı bulunamadı."
            return
        }
        let target = !muted
        ioQueue.async { [weak self] in
            if !AudioBackend.setMuted(dev, target) {
                Task { @MainActor in self?.lastError = "Bu ses aygıtı sessize alınamıyor." }
            }
        }
    }

    // MARK: Parlaklık

    private func startBrightness() {
        guard brightnessBackend.isAvailable else {
            brightness = nil
            lastError = brightnessBackend.loadError
            return
        }
        if BrightnessBackend.builtinDisplay() == nil {
            brightness = nil
            lastError = "Yerleşik ekran bulunamadı (kapak kapalı olabilir); parlaklık gösterilemiyor."
        }

        // Parlaklık tuşları (gözlemlenebiliyorsa) hızlı yoklamayı tetikler.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            guard event.subtype.rawValue == 8 else { return }
            let key = (event.data1 & 0xFFFF0000) >> 16
            if key == 2 || key == 3 { // NX_KEYTYPE_BRIGHTNESS_UP / _DOWN
                Task { @MainActor in self?.lastBrightnessKeyAt = Date(); self?.noteBrightnessKeyEvent() }
            }
        }
        // İsteğe bağlı: bazı sürümlerde yayınlanan bildirimler (güvenilmez).
        let dnc = DistributedNotificationCenter.default()
        for name in ["com.apple.BezelServices.BrightnessChanged", "com.apple.BezelServices.BMDisplayHWReconfiguredEvent"] {
            distObservers.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.noteBrightnessKeyEvent() }
            })
        }

        restartBrightnessLoop(initial: true)
    }

    /// Değişim sürerken / tuştan sonraki 3 sn içinde 0,5 sn; aksi halde 3 sn aralıkla yoklar.
    private func restartBrightnessLoop(initial: Bool) {
        brightnessTask?.cancel()
        brightnessTask = Task { [weak self] in
            var first = initial
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollBrightness(publishHUD: !first)
                first = false
                let fast = Date() < self.fastPollUntil
                try? await Task.sleep(nanoseconds: fast ? 500_000_000 : 3_000_000_000)
            }
        }
    }

    /// Son parlaklık tuşu zamanı. Gösterge yalnız tuşla yapılan değişimde çıkar;
    /// otomatik parlaklığın (ortam ışığı) değişimleri göstergeyi açmaz (Yasir, 2026-11-23).
    private var lastBrightnessKeyAt: Date = .distantPast

    /// Parlaklık tuşuna basıldığında (ya da arayüz bildirdiğinde) 3 sn hızlı yoklama.
    public func noteBrightnessKeyEvent() {
        guard brightnessBackend.isAvailable, started else { return }
        let wasFast = Date() < fastPollUntil
        fastPollUntil = Date().addingTimeInterval(3)
        if !wasFast { restartBrightnessLoop(initial: false) }
    }

    private func readBrightnessOffMain() async -> Double? {
        let backend = brightnessBackend
        return await withCheckedContinuation { cont in
            ioQueue.async { cont.resume(returning: backend.read()) }
        }
    }

    private func pollBrightness(publishHUD: Bool) async {
        let v = await readBrightnessOffMain()
        guard let v else {
            if brightness != nil { brightness = nil }
            return
        }
        let old = brightness
        brightness = v
        if let old, abs(old - v) > 0.004 {
            fastPollUntil = Date().addingTimeInterval(3)   // değişiyor: hızlı yoklamaya geç
            let byKey = Date().timeIntervalSince(lastBrightnessKeyAt) < 1.5
            if publishHUD, byKey { lastHUD = HUDEvent(kind: .brightness, value: v, muted: false, date: Date()) }
        }
    }

    public func setBrightness(_ v: Double) {
        guard brightnessBackend.isAvailable else {
            lastError = brightnessBackend.loadError ?? "Parlaklık değiştirilemiyor."
            return
        }
        let target = min(max(v, 0), 1)
        brightness = target   // kendi değişikliğimiz yoklamada tekrar HUD üretmesin
        noteBrightnessKeyEvent()
        let backend = brightnessBackend
        ioQueue.async { [weak self] in
            if !backend.write(target) {
                Task { @MainActor in self?.lastError = "Yerleşik ekranın parlaklığı değiştirilemedi." }
            }
        }
    }

    // MARK: Wi‑Fi

    private func startWiFi() {
        wifiRelay.onChange = { [weak self] in
            Task { @MainActor in self?.refreshWiFi() }
        }
        let client = WiFiClientHolder.client
        client.delegate = wifiRelay
        try? client.startMonitoringEvent(with: .powerDidChange)
        try? client.startMonitoringEvent(with: .ssidDidChange)
        try? client.startMonitoringEvent(with: .linkDidChange)
        refreshWiFi()
    }

    private func refreshWiFi() {
        ioQueue.async { [weak self] in
            let s = WiFiBackend.snapshot()
            Task { @MainActor in
                guard let self else { return }
                if self.wifiOn != s.on { self.wifiOn = s.on }
                if self.wifiName != s.name { self.wifiName = s.name }
            }
        }
    }

    public func setWifi(_ on: Bool) {
        ioQueue.async { [weak self] in
            let err = WiFiBackend.setPower(on)
            Task { @MainActor in
                if let err { self?.lastError = err }
                self?.refreshWiFi()
            }
        }
    }

    // MARK: Karanlık mod

    private static func readDarkMode() -> Bool {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let v = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String
        return v?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    private func startDarkMode() {
        darkMode = Self.readDarkMode()
        let dnc = DistributedNotificationCenter.default()
        distObservers.append(dnc.addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
                                             object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.darkMode = Self.readDarkMode() }
        })
    }

    public func toggleDarkMode() {
        // AppleScript ayrı bir osascript sürecinde çalışır: izin istemi ya da System Events
        // yavaşlığı ana iş parçacığını bloklamaz. İzin yine Cove'a atfedilir.
        let script = "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        Task { [weak self] in
            let r = await ProcessRunner.run("/usr/bin/osascript", ["-e", script])
            guard let self else { return }
            if r.status != 0 {
                if r.stderr.contains("-1743") {
                    self.lastError = "Karanlık modu değiştirmek için izin gerekiyor: Sistem Ayarları › Gizlilik ve Güvenlik › Otomasyon bölümünde Cove için \"System Events\" iznini aç."
                } else {
                    let msg = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.lastError = "Karanlık mod değiştirilemedi" + (msg.isEmpty ? "." : ": \(msg)")
                }
            }
            self.darkMode = Self.readDarkMode()
        }
    }

    // MARK: Uyanık tut

    public func setKeepAwake(_ on: Bool) {
        if on {
            guard assertionID == 0 else { keepAwake = true; return }
            var id: IOPMAssertionID = 0
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                "Cove: uyanık tut" as CFString, &id)
            if r == kIOReturnSuccess {
                assertionID = id
                keepAwake = true
            } else {
                keepAwake = false
                lastError = "Mac uyanık tutulamadı (IOKit hatası \(r))."
            }
        } else {
            if assertionID != 0 { IOPMAssertionRelease(assertionID); assertionID = 0 }
            keepAwake = false
        }
    }

    // MARK: Bluetooth + yavaş yoklama

    private func startSlowPoll() {
        slowPollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.refreshBluetooth()
                self.refreshWiFi()
                try? await Task.sleep(nanoseconds: 10_000_000_000)
            }
        }
    }

    private func refreshBluetooth() {
        Task { [weak self] in
            guard let on = await BluetoothBackend.isPoweredOn() else { return }
            if self?.bluetoothOn != on { self?.bluetoothOn = on }
        }
    }

    /// Bluetooth'u açıp kapatmanın açık yolu yok: Bluetooth ayarlarını açar
    public func openBluetoothSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") else { return }
        if !NSWorkspace.shared.open(url) {
            lastError = "Bluetooth ayarları açılamadı."
        }
    }

    // MARK: Odak kısayolu

    /// Odak için kullanıcının Kestirmeler'de kurduğu kısayolu çalıştırır
    public func runFocusShortcut(named: String) {
        let name = named.trimmingCharacters(in: .whitespacesAndNewlines)
        let notFound = "Kestirmeler'de '\(name)' adlı bir kısayol bulunamadı. Odak'ı açıp kapatan bir kısayol oluştur."
        guard !name.isEmpty else { lastError = notFound; return }
        Task { [weak self] in
            let r = await ProcessRunner.run("/usr/bin/shortcuts", ["run", name])
            if r.status != 0 { self?.lastError = notFound }
        }
    }

    /// Arayüz hatayı gösterdikten sonra temizleyebilir.
    public func clearError() { lastError = nil }
}

/// CWWiFiClient tek örnek; delegesi zayıf tutulduğu için relay SystemControls'ta saklanır.
enum WiFiClientHolder {
    nonisolated(unsafe) static let client = CWWiFiClient.shared()
}
