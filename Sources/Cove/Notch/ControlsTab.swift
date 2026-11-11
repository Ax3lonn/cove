import SwiftUI
import CoveDevices
import CoveControls

// MARK: - Denetim sekmesi

/// Hızlı denetimler: yuvarlak simgeli karolar, parlaklık/ses kaydırıcıları ve cihaz pilleri.
struct ControlsTab: View {
    let state: AppState
    let battery: BatteryMonitor
    @ObservedObject var controls: SystemControls
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var settings: Settings

    init(state: AppState, battery: BatteryMonitor) {
        self.state = state; self.battery = battery
        controls = state.controls; devices = state.devices; settings = state.settings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 18) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                          alignment: .leading, spacing: 6) {
                    tiles
                }
                .frame(width: 280)
                VStack(alignment: .leading, spacing: 8) {
                    sliders
                    if let err = controls.lastError {
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(err).lineLimit(2)
                        }
                        .font(.system(size: 10.5 * NotchScale.text))
                        .foregroundStyle(Palette.warn)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .notchCard(padding: 12)
            }
            Spacer(minLength: 0)
            DeviceBatteryChips(devices: devices, battery: battery)
        }
    }

    @ViewBuilder private var tiles: some View {
        ControlTile(icon: controls.wifiOn ? "wifi" : "wifi.slash", title: "Wi‑Fi",
                    subtitle: controls.wifiOn ? (controls.wifiName ?? "Açık") : "Kapalı",
                    on: controls.wifiOn) { controls.setWifi(!controls.wifiOn) }
        ControlTile(icon: "antenna.radiowaves.left.and.right", title: "Bluetooth",
                    subtitle: bluetoothSubtitle, on: controls.bluetoothOn) { controls.openBluetoothSettings() }
        ControlTile(icon: "moon.fill", title: "Odak", subtitle: "Kestirmeyi çalıştır", on: false) {
            controls.runFocusShortcut(named: settings.focusShortcutName)
        }
        ControlTile(icon: "cup.and.saucer.fill", title: "Uyanık tut",
                    subtitle: controls.keepAwake ? "Açık" : "Kapalı", on: controls.keepAwake) {
            controls.setKeepAwake(!controls.keepAwake)
        }
        ControlTile(icon: "circle.lefthalf.filled", title: "Karanlık mod",
                    subtitle: controls.darkMode ? "Açık" : "Kapalı", on: controls.darkMode) {
            controls.toggleDarkMode()
        }
    }

    private var bluetoothSubtitle: String {
        guard controls.bluetoothOn else { return "Kapalı" }
        let n = devices.devices.count
        return n > 0 ? "\(n) cihaz bağlı" : "Açık"
    }

    @ViewBuilder private var sliders: some View {
        if let b = controls.brightness {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(text: "Parlaklık")
                CapsuleSlider(value: b, icon: b < 0.5 ? "sun.min.fill" : "sun.max.fill") { controls.setBrightness($0) }
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(text: controls.outputDeviceName.isEmpty ? "Ses" : "Ses · \(controls.outputDeviceName)")
                .lineLimit(1)
            HStack(spacing: 6) {
                CapsuleSlider(value: controls.volume,
                              icon: HUDGlyph.symbol(HUDEvent(kind: .volume, value: controls.volume, muted: controls.muted, date: .distantPast)),
                              dimmed: controls.muted) { controls.setVolume($0) }
                Button { controls.toggleMute() } label: {
                    Image(systemName: controls.muted ? "speaker.slash.fill" : "speaker.fill")
                        .font(.system(size: 10.5 * NotchScale.text, weight: .semibold))
                        .foregroundStyle(controls.muted ? Color.black.opacity(0.8) : .white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(controls.muted ? Color.white.opacity(0.92) : Color.white.opacity(0.12)))
                        .contentShape(Circle())
                }
                .buttonStyle(TilePressStyle())
                .help(controls.muted ? "Sesi aç" : "Sessize al")
            }
        }
    }
}

// MARK: - Karo

/// Yuvarlak simgeli denetim karosu: açıkken mavi daire, kapalıyken beyaz %12.
struct ControlTile: View {
    let icon: String
    let title: String
    let subtitle: String
    let on: Bool
    let action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11 * NotchScale.text, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(on ? Color.blue : Color.white.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 11.5 * NotchScale.text, weight: .medium)).lineLimit(1)
                    Text(subtitle).font(.system(size: 10 * NotchScale.text)).foregroundStyle(Palette.dim).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(hover.value ? 0.14 : 0.095))
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover.value = h } }
    }
}

/// Basınca hafifçe küçülen düğme stili (karolar ve küçük daireler).
struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Kapsül kaydırıcı

/// Gönderim zamanını tutar; yayın yapmaz (sürükleme sırasında gereksiz çizim olmasın).
final class SendThrottle: ObservableObject {
    var last = Date.distantPast
}

/// Denetim Merkezi tarzı 24 pt kapsül kaydırıcı. Sürüklerken ~20 Hz'de değer gönderir.
struct CapsuleSlider: View {
    var value: Double
    var icon: String
    var dimmed = false
    var onChange: (Double) -> Void
    @StateObject private var drag = Box<Double?>(nil)
    @StateObject private var throttle = SendThrottle()

    var body: some View {
        let v = max(0, min(1, drag.value ?? value))
        GeometryReader { g in
            let w = max(1, g.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(Color.white.opacity(dimmed ? 0.45 : 0.92))
                    .frame(width: max(24, w * v))
                    .animation(drag.value == nil ? .easeOut(duration: 0.2) : nil, value: v)
                Image(systemName: icon)
                    .font(.system(size: 10.5 * NotchScale.text, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 24, height: 24)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        let nv = max(0, min(1, d.location.x / w))
                        drag.value = nv
                        let now = Date()
                        if now.timeIntervalSince(throttle.last) >= 0.05 {
                            throttle.last = now
                            onChange(nv)
                        }
                    }
                    .onEnded { d in
                        let nv = max(0, min(1, d.location.x / w))
                        throttle.last = Date()
                        onChange(nv)
                        drag.value = nil
                    }
            )
        }
        .frame(height: 24)
    }
}

// MARK: - Cihaz pilleri

/// Bağlı cihazlar + Mac'in kendi pili tek satırda.
struct DeviceBatteryRow: View {
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var battery: BatteryMonitor
    var spacing: CGFloat = 12

    var body: some View {
        let list = devices.devices.filter { $0.mainBattery != nil || !$0.name.isEmpty }
        HStack(spacing: spacing) {
            if let p = battery.percent {
                HStack(spacing: 3) {
                    Image(systemName: "laptopcomputer")
                    Text("Mac %\(p)").monospacedDigit()
                    if battery.isCharging { Image(systemName: "bolt.fill").foregroundStyle(Palette.ok) }
                }
            }
            ForEach(list) { d in
                HStack(spacing: 3) {
                    Image(systemName: d.symbol)
                    Text(d.batteryText ?? d.name).monospacedDigit()
                    if d.isCharging { Image(systemName: "bolt.fill").foregroundStyle(Palette.ok) }
                }
                .help(d.name)
            }
        }
        .font(.system(size: 11 * NotchScale.text))
        .foregroundStyle(Palette.dim)
        .lineLimit(1)
    }
}

/// Pil çipleri: Mac'in kendi pili + bağlı cihazlar (kapsül, beyaz %10).
struct DeviceBatteryChips: View {
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var battery: BatteryMonitor
    var limit = 4

    var body: some View {
        let list = devices.devices.filter { $0.mainBattery != nil || !$0.name.isEmpty }.prefix(limit)
        HStack(spacing: 6) {
            if let p = battery.percent {
                NotchChip {
                    Image(systemName: battery.symbol)
                        .foregroundStyle(battery.isCharging ? Palette.ok : Color.white.opacity(0.82))
                    Text("Mac %\(p)").monospacedDigit()
                }
            }
            ForEach(Array(list)) { d in
                NotchChip {
                    Image(systemName: d.symbol)
                    Text(d.batteryText ?? d.name).monospacedDigit()
                    if d.isCharging { Image(systemName: "bolt.fill").foregroundStyle(Palette.ok) }
                }
                .help(d.name)
            }
        }
    }
}
