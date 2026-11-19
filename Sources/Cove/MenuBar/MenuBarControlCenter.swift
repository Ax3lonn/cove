import AppKit
import SwiftUI
import CoveSystem
import CoveMedia
import CoveControls
import CoveDevices
import CoveCleaner

// Cove simgesinin denetim masası: macOS Denetim Merkezi düzeninde modüller.
// 320 genişlik, koyu yarı saydam zemin, 16 yuvarlak beyaz %9 modüller, 8 pt aralık.
// Görünümler yalnız pencere açıkken var olur; kapanınca bırakılır (boşta iş yok).

private enum CC {
    static let width: CGFloat = 320
    static let gap: CGFloat = 8
    static let radius: CGFloat = 16
    static let fill = Color.white.opacity(0.09)
    static let idleCircle = Color.white.opacity(0.14)
    static let blue = Color(red: 0.04, green: 0.52, blue: 1.0)
    static let purple = Color(red: 0.58, green: 0.42, blue: 0.96)
    static let amber = Color(red: 0xEF/255, green: 0x9F/255, blue: 0x27/255)
}

/// Eylemler denetleyiciden gelir: pencereyi kapatıp ilgili işi yapar.
struct MBControlCenterActions {
    var toggleNotch: () -> Void
    var openCleaner: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

struct MBControlCenterView: View {
    let state: AppState
    let ambience: NotchAmbience
    let actions: MBControlCenterActions

    var body: some View {
        VStack(spacing: CC.gap) {
            CCTopRow(controls: state.controls, devices: state.devices, settings: state.settings, actions: actions)
            CCDisplayModule(controls: state.controls)
            CCSoundModule(controls: state.controls)
            CCNowPlayingModule(player: state.nowPlaying, settings: state.settings)
            CCStatsRow(system: state.system, settings: state.settings)
            CCFooter(cleaner: state.cleaner, actions: actions)
            CCErrorLine(controls: state.controls)
        }
        .padding(12)
        .frame(width: CC.width)
        .foregroundStyle(.white)
        .background(CCBackdrop(ambience: ambience))
        .environment(\.colorScheme, .dark)
        .onAppear { state.controls.clearError() }   // eski hata yeni açılışta görünmesin
    }
}

// MARK: - Zemin ve modül

/// Koyu yarı saydam zemin; altta notch tonunun hafif izi.
private struct CCBackdrop: View {
    @ObservedObject var ambience: NotchAmbience
    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
            LinearGradient(colors: [.clear, ambience.tint.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

private extension View {
    func ccModule(padding: CGFloat = 10) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CC.radius, style: .continuous).fill(CC.fill))
    }
}

/// Modül düğmesi: üzerine gelince hafif aydınlanır, basınca küçülür.
private struct CCTileStyle: ButtonStyle {
    var radius: CGFloat = CC.radius
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        CCTileBody(configuration: configuration, radius: radius, filled: filled)
    }
}

private struct CCTileBody: View {
    let configuration: ButtonStyleConfiguration
    let radius: CGFloat
    let filled: Bool
    @StateObject private var hover = Box(false)
    var body: some View {
        let base: Double = filled ? 0.09 : 0
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(base + (hover.value ? 0.06 : 0) + (configuration.isPressed ? 0.04 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: hover.value)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .onHover { hover.value = $0 }
    }
}

/// Yuvarlak simge: açıkken renkli dolgu, kapalıyken beyaz %14.
private struct CCCircleIcon: View {
    var symbol: String
    var on: Bool
    var color: Color = CC.blue
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            Circle().fill(on ? color : CC.idleCircle)
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: on)
    }
}

// MARK: - Üst sıra: bağlantılar + üç küçük modül

private struct CCTopRow: View {
    @ObservedObject var controls: SystemControls
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var settings: Settings
    let actions: MBControlCenterActions

    var body: some View {
        HStack(alignment: .top, spacing: CC.gap) {
            VStack(alignment: .leading, spacing: 2) {
                row(symbol: "wifi", on: controls.wifiOn, title: "Wi‑Fi", subtitle: wifiSubtitle) {
                    controls.setWifi(!controls.wifiOn)
                }
                row(symbol: "bluetooth", fallback: "dot.radiowaves.left.and.right", on: controls.bluetoothOn,
                    title: "Bluetooth", subtitle: bluetoothSubtitle) {
                    controls.openBluetoothSettings()
                }
                row(symbol: "moon.fill", on: false, title: "Odak", subtitle: focusSubtitle) {
                    controls.runFocusShortcut(named: settings.focusShortcutName)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: CC.radius, style: .continuous).fill(CC.fill))

            VStack(spacing: CC.gap) {
                small(symbol: controls.keepAwake ? "cup.and.saucer.fill" : "cup.and.saucer",
                      title: "Uyanık tut", on: controls.keepAwake, color: CC.blue) {
                    controls.setKeepAwake(!controls.keepAwake)
                }
                small(symbol: "circle.lefthalf.filled", title: "Karanlık mod", on: controls.darkMode, color: CC.purple) {
                    controls.toggleDarkMode()
                }
                small(symbol: "rectangle.topthird.inset.filled", title: "Notch'u aç", on: false, color: CC.blue) {
                    actions.toggleNotch()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var wifiSubtitle: String {
        guard controls.wifiOn else { return "Kapalı" }
        if let n = controls.wifiName, !n.isEmpty { return n }
        return "Bağlı"
    }

    private var bluetoothSubtitle: String {
        guard controls.bluetoothOn else { return "Kapalı" }
        let n = devices.devices.count
        return n > 0 ? "\(n) cihaz" : "Açık"
    }

    private var focusSubtitle: String {
        let name = settings.focusShortcutName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Kestirme gerekli" : "Aç/kapat"
    }

    private func row(symbol: String, fallback: String? = nil, on: Bool, title: String, subtitle: String,
                     action: @escaping () -> Void) -> some View {
        let name = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil ? (fallback ?? symbol) : symbol
        return Button(action: action) {
            HStack(spacing: 9) {
                CCCircleIcon(symbol: name, on: on)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                        .lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CCTileStyle(radius: 11, filled: false))
    }

    private func small(symbol: String, title: String, on: Bool, color: Color,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                CCCircleIcon(symbol: symbol, on: on, color: color, size: 26)
                Text(title).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(CCTileStyle())
    }
}

// MARK: - Kaydırıcı

/// Denetim Merkezi kaydırıcısı: 26 pt kapsül, beyaz dolgu, solda simge.
/// Sürüklerken ~20 Hz'de değer gönderir; bırakınca son değeri gönderir.
/// `onIconTap` verilirse simgeye dokunmak değer yerine onu çalıştırır (ör. sessize al).
private struct CCSlider: View {
    var value: Double
    var icon: String
    var dimmed = false
    var onChange: (Double) -> Void
    var onIconTap: (() -> Void)? = nil
    @StateObject private var drag = Box<Double?>(nil)
    @StateObject private var throttle = CCThrottle()

    private let height: CGFloat = 26

    var body: some View {
        let v = max(0, min(1, drag.value ?? value))
        GeometryReader { g in
            let w = max(1, g.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.13))
                Capsule().fill(Color.white.opacity(dimmed ? 0.45 : 0.94))
                    .frame(width: max(height, w * v))
                    .animation(drag.value == nil ? .easeOut(duration: 0.2) : nil, value: v)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.72))
                    .frame(width: height, height: height)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        if isIconTap(d) { return }
                        let nv = max(0, min(1, d.location.x / w))
                        drag.value = nv
                        let now = Date()
                        if now.timeIntervalSince(throttle.last) >= 0.05 {
                            throttle.last = now
                            onChange(nv)
                        }
                    }
                    .onEnded { d in
                        if isIconTap(d) {
                            onIconTap?()
                            drag.value = nil
                            return
                        }
                        let nv = max(0, min(1, d.location.x / w))
                        throttle.last = Date()
                        onChange(nv)
                        drag.value = nil
                    }
            )
        }
        .frame(height: height)
    }

    private func isIconTap(_ d: DragGesture.Value) -> Bool {
        onIconTap != nil && drag.value == nil && d.startLocation.x <= height
            && abs(d.translation.width) < 4 && abs(d.translation.height) < 4
    }
}

/// Gönderim zamanını tutar; yayın yapmaz (sürüklerken gereksiz çizim olmasın).
private final class CCThrottle: ObservableObject {
    var last = Date.distantPast
}

private struct CCModuleTitle: View {
    var text: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 6)
            if let trailing {
                Text(trailing).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.dim)
            }
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - Ekran ve ses

private struct CCDisplayModule: View {
    @ObservedObject var controls: SystemControls
    var body: some View {
        if let b = controls.brightness {
            VStack(alignment: .leading, spacing: 8) {
                CCModuleTitle(text: "Ekran")
                CCSlider(value: b, icon: b < 0.5 ? "sun.min.fill" : "sun.max.fill") { controls.setBrightness($0) }
            }
            .ccModule()
        }
    }
}

private struct CCSoundModule: View {
    @ObservedObject var controls: SystemControls
    var body: some View {
        let silent = controls.muted || controls.volume < 0.01
        let device = controls.outputDeviceName.trimmingCharacters(in: .whitespaces)
        VStack(alignment: .leading, spacing: 8) {
            CCModuleTitle(text: device.isEmpty ? "Ses" : "Ses · \(device)",
                          trailing: controls.muted ? "Sessiz" : "%\(Int((controls.volume * 100).rounded()))")
            CCSlider(value: controls.volume, icon: silent ? "speaker.slash.fill" : volumeIcon,
                     dimmed: controls.muted,
                     onChange: { controls.setVolume($0) },
                     onIconTap: { controls.toggleMute() })
                .help(controls.muted ? "Sesi aç" : "Sessize al")
        }
        .ccModule()
    }

    private var volumeIcon: String {
        switch controls.volume {
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

// MARK: - Şimdi çalıyor

private struct CCNowPlayingModule: View {
    @ObservedObject var player: NowPlayingService
    @ObservedObject var settings: Settings

    var body: some View {
        if let t = player.track, settings.allows(t), !t.title.isEmpty {
            HStack(spacing: 10) {
                artwork(t)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(t.artist.isEmpty ? t.appName : t.artist)
                        .font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    Button { player.previous() } label: {
                        Image(systemName: "backward.fill").font(.system(size: 12)).frame(width: 18, height: 18)
                    }
                    Button { player.playPause() } label: {
                        Image(systemName: t.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 16))
                            .frame(width: 20, height: 20)
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 12)).frame(width: 18, height: 18)
                    }
                }
                .buttonStyle(NotchButtonStyle(padding: 5))
            }
            .ccModule(padding: 8)
        }
    }

    private func artwork(_ t: NowPlayingTrack) -> some View {
        Group {
            if let img = t.artwork, settings.showArtwork {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: 15)).foregroundStyle(Palette.dim)
                }
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Göstergeler

/// Büyük yüzde: küçük "%" önde (Türkçe yazım), rakam yuvarlak ve sabit genişlikte.
struct MBBigPercent: View {
    var value: Int?
    var size: CGFloat = 26
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("%").font(.system(size: size * 0.5, weight: .medium, design: .rounded)).foregroundStyle(Palette.dim)
            Text(value.map(String.init) ?? "–").font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }
}

private struct CCStatsRow: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var settings: Settings

    var body: some View {
        HStack(spacing: CC.gap) {
            stat("CPU", system.cpuFraction, color: settings.level(system.cpuFraction, warnAt: settings.cpuWarn))
            stat("RAM", system.memoryFraction, color: settings.level(system.memoryFraction, warnAt: settings.ramWarn))
        }
    }

    private func stat(_ title: String, _ f: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.dim)
            MBBigPercent(value: f.map { Int(($0 * 100).rounded()) }, size: 17)
            Bar(fraction: f ?? 0, color: color, height: 3)
        }
        .ccModule()
    }
}

// MARK: - Alt sıra

private struct CCFooter: View {
    @ObservedObject var cleaner: CleanerEngine
    let actions: MBControlCenterActions

    var body: some View {
        HStack(spacing: CC.gap) {
            Button(action: actions.openCleaner) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 11.5, weight: .semibold))
                    Text("Temizlik").font(.system(size: 12, weight: .medium))
                    if cleaner.safeBytes > 0 {
                        Text(CleanerEngine.format(cleaner.safeBytes))
                            .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.dim).lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
            }
            .buttonStyle(CCTileStyle())

            Button(action: actions.openSettings) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 11.5, weight: .semibold))
                    Text("Kontrol paneli").font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
            }
            .buttonStyle(CCTileStyle())

            Button(action: actions.quit) {
                Image(systemName: "power").font(.system(size: 13, weight: .semibold))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(CCTileStyle())
            .help("Cove'dan çık")
        }
    }
}

// MARK: - Hata satırı

private struct CCErrorLine: View {
    @ObservedObject var controls: SystemControls
    var body: some View {
        if let e = controls.lastError, !e.isEmpty {
            Button { controls.clearError() } label: {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                    Text(e).font(.system(size: 10.5)).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(CC.amber)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Kapat")
        }
    }
}
