import AppKit
import SwiftUI
import CoveSystem
import CoveMedia
import CoveControls
import CoveDevices

// Canlı menü çubuğu simgelerinin açılır pencereleri. Notch'un kart dilini kullanır:
// koyu zemin + kapak/gün rengi tonu, beyaz %9,5 kartlar, 3 pt çubuklar.

// MARK: - Ortak parçalar

/// Pencere zemini: üstte koyu (ok ile kaynaşsın), aşağıya doğru notch tonu.
struct MBBackdrop: View {
    @ObservedObject var ambience: NotchAmbience
    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            LinearGradient(stops: [
                .init(color: ambience.tint.opacity(0.35), location: 0),
                .init(color: ambience.tint.opacity(0.92), location: 0.55),
                .init(color: ambience.tint, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

/// Tüm pencerelerin kabı: 280 genişlik, beyaz yazı, ton zemini.
struct MBContainer<Content: View>: View {
    @ObservedObject var ambience: NotchAmbience
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(width: 280, alignment: .leading)
            .foregroundStyle(.white)
            .background(MBBackdrop(ambience: ambience))
            .environment(\.colorScheme, .dark)
    }
}

struct MBHeader: View {
    var symbol: String
    var title: String
    var tint: Color = .white
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 6)
            if let trailing {
                Text(trailing).font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
    }
}

/// Alt kısımdaki tam genişlik eylem düğmesi (kapsül, üzerine gelince açılır).
struct MBActionButton: View {
    var title: String
    var symbol: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
        }
        .buttonStyle(MBCapsuleStyle())
    }
}

private struct MBCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { MBCapsuleBody(configuration: configuration) }
}

private struct MBCapsuleBody: View {
        let configuration: ButtonStyleConfiguration
        @StateObject private var hover = Box(false)
        var body: some View {
            configuration.label
                .foregroundStyle(Color.white.opacity(0.92))
                .background(Capsule().fill(Color.white.opacity(hover.value ? 0.17 : 0.10)))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.15), value: hover.value)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
                .onHover { hover.value = $0 }
        }
}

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

// MARK: - Sistem

struct MBSystemView: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var settings: Settings
    let ambience: NotchAmbience
    let close: () -> Void

    var body: some View {
        MBContainer(ambience: ambience) {
            MBHeader(symbol: "cpu", title: "Sistem")
            HStack(spacing: 8) {
                stat("CPU", system.cpuFraction, warn: settings.cpuWarn, sub: "\(ProcessInfo.processInfo.activeProcessorCount) çekirdek")
                stat("RAM", system.memoryFraction, warn: settings.ramWarn,
                     sub: "\(ByteFormat.gb(system.memoryUsedBytes)) / \(ByteFormat.gb(system.memoryTotalBytes, digits: 0))")
            }
            HStack(spacing: 6) {
                NotchChip {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 9.5, weight: .semibold))
                    Text("Swap \(ByteFormat.gb(system.swapUsedBytes))").monospacedDigit()
                }
                NotchChip {
                    Image(systemName: "internaldrive").font(.system(size: 9.5, weight: .semibold))
                    Text("\(ByteFormat.gb(system.diskFreeBytes, digits: 0)) boş").monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle(text: "En çok bellek kullananlar")
                if system.topProcesses.isEmpty {
                    Text("Okunuyor…").font(.system(size: 12)).foregroundStyle(Palette.dim)
                }
                ForEach(system.topProcesses.prefix(5)) { p in
                    HStack(spacing: 8) {
                        Text(p.name.replacingOccurrences(of: ".app", with: ""))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(ByteFormat.gb(p.memoryBytes)).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                    .font(.system(size: 12))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .notchCard(padding: 12, radius: 16)
            MBActionButton(title: "Etkinlik İzleme'yi aç", symbol: "waveform.path.ecg") {
                close()
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
    }

    private func stat(_ title: String, _ f: Double, warn: Double, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.dim)
            MBBigPercent(value: Int((f * 100).rounded()))
            Bar(fraction: f, color: settings.level(f, warnAt: warn), height: 3)
            Text(sub).font(.system(size: 10.5)).foregroundStyle(Palette.dim).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .notchCard(padding: 12, radius: 16)
    }
}

// MARK: - Müzik

struct MBMusicView: View {
    @ObservedObject var player: NowPlayingService
    @ObservedObject var controls: SystemControls
    @ObservedObject var settings: Settings
    let ambience: NotchAmbience

    var body: some View {
        MBContainer(ambience: ambience) {
            if let t = player.track, settings.allows(t) {
                MBHeader(symbol: t.isPlaying ? "music.note" : "pause.fill",
                         title: t.isPlaying ? "Şimdi çalıyor" : "Duraklatıldı", trailing: t.appName)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        artwork(t)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(t.artist.isEmpty ? t.appName : t.artist)
                                .font(.system(size: 11.5)).foregroundStyle(Palette.dim).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    if let d = t.duration, d > 0 {
                        let pos = min(d, t.position ?? 0)
                        VStack(spacing: 4) {
                            Bar(fraction: pos / d, color: .white.opacity(0.9), height: 3)
                            HStack {
                                Text(pos.mmss); Spacer(); Text(d.mmss)
                            }
                            .font(.system(size: 10)).monospacedDigit().foregroundStyle(Palette.dim)
                        }
                    }
                    HStack(spacing: 22) {
                        Spacer()
                        Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 15)) }
                        Button { player.playPause() } label: {
                            Image(systemName: t.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 22))
                                .frame(width: 26)
                        }
                        Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 15)) }
                        Spacer()
                    }
                    .buttonStyle(NotchButtonStyle())
                }
                .notchCard(padding: 12, radius: 16)
            } else {
                MBHeader(symbol: "music.note", title: "Müzik")
                Text("Şu an çalan bir şey yok.")
                    .font(.system(size: 12)).foregroundStyle(Palette.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .notchCard(padding: 12, radius: 16)
            }
            volume
        }
    }

    private func artwork(_ t: NowPlayingTrack) -> some View {
        Group {
            if let img = t.artwork, settings.showArtwork {
                Image(nsImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: 20)).foregroundStyle(Palette.dim)
                }
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: ambience.glow.opacity(0.5), radius: 8, y: 3)
    }

    private var volume: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "hifispeaker.fill").font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                Text(controls.outputDeviceName.isEmpty ? "Ses çıkışı" : controls.outputDeviceName)
                    .font(.system(size: 11.5)).lineLimit(1)
                Spacer()
                Text(controls.muted ? "Sessiz" : "%\(Int((controls.volume * 100).rounded()))")
                    .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.dim)
            }
            HStack(spacing: 8) {
                Button { controls.toggleMute() } label: {
                    Image(systemName: controls.muted || controls.volume < 0.01 ? "speaker.slash.fill" : "speaker.fill")
                        .font(.system(size: 10.5)).frame(width: 14)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.dim)
                Slider(value: Binding(get: { controls.volume }, set: { controls.setVolume($0) }), in: 0...1)
                    .controlSize(.small)
                    .tint(.white)
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 10.5)).foregroundStyle(Palette.dim)
            }
        }
        .notchCard(padding: 12, radius: 16)
    }
}

// MARK: - Pil

struct MBBatteryView: View {
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var devices: DeviceMonitor
    let ambience: NotchAmbience

    var body: some View {
        MBContainer(ambience: ambience) {
            MBHeader(symbol: "battery.75", title: "Pil")
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer").font(.system(size: 18)).foregroundStyle(Palette.dim).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bu Mac").font(.system(size: 12.5, weight: .medium))
                    Text(battery.percent == nil ? "Pil yok" : (battery.isCharging ? "Şarj oluyor" : "Pilde"))
                        .font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                }
                Spacer()
                if let p = battery.percent {
                    Image(systemName: BatteryGlyph.symbol(p, charging: battery.isCharging))
                        .foregroundStyle(BatteryGlyph.color(p, charging: battery.isCharging))
                    MBBigPercent(value: p, size: 20)
                }
            }
            .notchCard(padding: 12, radius: 16)
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(text: "Bluetooth cihazları")
                if devices.devices.isEmpty {
                    Text("Bağlı cihaz yok.").font(.system(size: 12)).foregroundStyle(Palette.dim)
                }
                ForEach(devices.devices) { d in
                    HStack(spacing: 10) {
                        Image(systemName: d.symbol).font(.system(size: 13)).foregroundStyle(Palette.dim).frame(width: 20)
                        Text(d.name).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 8)
                        if let main = d.mainBattery {
                            Text(d.batteryText ?? "%\(main)").font(.system(size: 11)).monospacedDigit()
                                .foregroundStyle(BatteryGlyph.color(main, charging: d.isCharging))
                        } else {
                            Text("–").font(.system(size: 11)).foregroundStyle(Palette.dim)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .notchCard(padding: 12, radius: 16)
        }
    }
}
