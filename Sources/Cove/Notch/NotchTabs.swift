import SwiftUI
import CoveExtras
import CoveSystem
import CoveCleaner
import CoveMedia
import CoveNotify

/// Açık notch'taki sekmeler.
enum NotchTab: String, CaseIterable, Hashable {
    case home, music, system, notifications, clipboard, shelf, controls, cleaner

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .music: return "music.note"
        case .system: return "cpu"
        case .notifications: return "bell"
        case .clipboard: return "doc.on.clipboard"
        case .shelf: return "tray.full"
        case .controls: return "switch.2"
        case .cleaner: return "trash"
        }
    }
    var title: String {
        switch self {
        case .home: return "Ana"
        case .music: return "Müzik"
        case .system: return "Sistem"
        case .notifications: return "Bildirimler"
        case .clipboard: return "Pano"
        case .shelf: return "Raf"
        case .controls: return "Denetim"
        case .cleaner: return "Temizlik"
        }
    }
}

// MARK: - Ada sekme çubuğu

struct IslandTabBar: View {
    @ObservedObject var model: NotchModel
    let state: AppState
    @ObservedObject var settings: Settings
    @ObservedObject var notifications: NotificationMirror
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var shelf: ShelfStore
    @Namespace private var ns

    init(model: NotchModel, state: AppState) {
        self.model = model; self.state = state; settings = state.settings
        notifications = state.notifications
        clipboard = state.clipboard
        shelf = state.shelf
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach([NotchTab.home, .music, .system, .notifications, .clipboard], id: \.self) { tabItem($0) }
            if settings.shelfEnabled { tabItem(.shelf) }
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 16).padding(.horizontal, 3)
            if settings.showControlTab { tabItem(.controls) }
            tabItem(.cleaner)
            IslandItem(icon: "gearshape.fill", label: "Ayarlar", selected: false, tint: nil, ns: ns) {
                state.openSettings()
            }
            IslandItem(icon: "square.and.pencil", label: "Beyin'e not (⌥N)", selected: false, tint: nil, ns: ns) {
                model.onQuickNote()
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 34)
        .background(
            Capsule().fill(Color.black.opacity(0.32))
                .overlay(Capsule().stroke(Color.white.opacity(0.06), lineWidth: 0.5))
        )
    }

    private func badge(_ tab: NotchTab) -> Int {
        switch tab {
        case .notifications: return notifications.unreadCount
        case .clipboard: return settings.clipboardEnabled ? clipboard.unseenCount : 0
        case .shelf: return shelf.items.count
        default: return 0
        }
    }

    private func tabItem(_ tab: NotchTab) -> some View {
        let isShelf = tab == .shelf
        let count = badge(tab)
        return IslandItem(icon: tab.icon, label: tab.title, selected: model.tab == tab,
                   tint: nil, ns: ns,
                   badge: count,
                   // Raf: etiket "Raf 4", sayı rozeti kırmızı değil nötr
                   badgeColor: isShelf ? Color.white.opacity(0.28) : Palette.crit,
                   help: isShelf ? (count > 0 ? "Raf \(count)" : "Raf") : nil) {
            guard model.tab != tab else { return }
            withAnimation(NotchMotion.tab(state.settings.animationSpeed)) { model.tab = tab }
        }
    }
}

private struct IslandItem: View {
    let icon: String
    let label: String
    let selected: Bool
    let tint: Color?
    let ns: Namespace.ID
    var badge: Int = 0
    var badgeColor: Color = Palette.crit
    var help: String? = nil
    let action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5 * NotchScale.text, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 32, height: 28)
                .background {
                    if selected {
                        Capsule().fill(Color.white.opacity(0.16))
                            .matchedGeometryEffect(id: "selected", in: ns)
                    } else if hover.value {
                        Capsule().fill(Color.white.opacity(0.07))
                    }
                }
                .contentShape(Capsule())
                .overlay(alignment: .topTrailing) {
                    if badge > 0 { UnreadBadge(count: badge, color: badgeColor).offset(x: -3, y: 1) }
                }
        }
        .buttonStyle(.plain)
        .help(help ?? (badge > 0 ? "\(label) (\(badge) yeni)" : label))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover.value = h } }
    }

    private var iconColor: Color {
        if selected { return tint ?? .white }
        return .white.opacity(hover.value ? 0.95 : 0.62)
    }
}

// MARK: - Müzik

struct MusicTab: View {
    @ObservedObject var player: NowPlayingService
    @ObservedObject var settings: Settings
    @ObservedObject var ambience: NotchAmbience
    @StateObject private var nudge = Box<CGFloat>(0)

    var body: some View {
        let track = player.track.flatMap { settings.allows($0) ? $0 : nil }
        HStack(alignment: .center, spacing: 16) {
            NotchArtwork(track: track, size: 96, radius: 14, nudge: nudge.value, glow: ambience.glow)
            VStack(alignment: .leading, spacing: 4) {
                if let t = track {
                    Text(t.title).font(.system(size: 15 * NotchScale.text, weight: .semibold)).lineLimit(1)
                    Text(t.artist.isEmpty ? t.appName : "\(t.artist) · \(t.appName)")
                        .font(.system(size: 12 * NotchScale.text)).foregroundStyle(Palette.dim).lineLimit(1)
                    if t.appName == "YouTube" && player.needsChromeJavaScriptSetting {
                        Text("Kontrol için Chrome: Görünüm › Geliştirici › Apple Events'ten JavaScript'e izin ver")
                            .font(.system(size: 9.5 * NotchScale.text)).foregroundStyle(Palette.warn).lineLimit(2)
                    }
                    if let d = t.duration, d > 0 {
                        let pos = min(d, max(0, t.position ?? 0))
                        VStack(spacing: 3) {
                            Bar(fraction: pos / d, color: .white.opacity(0.92), height: 4)
                            HStack {
                                Text(pos.mmss)
                                Spacer()
                                Text("-" + (d - pos).mmss)
                            }
                            .font(.system(size: 10 * NotchScale.text, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Palette.dim)
                        }
                        .padding(.top, 4)
                    }
                    TrackControls(player: player, isPlaying: t.isPlaying, nudge: nudge, iconSize: 16, spacing: 14)
                        .frame(maxWidth: .infinity)
                } else {
                    NoTrackText(player: player)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .notchCard(padding: 14)
    }
}

// MARK: - Sistem

struct SystemTab: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var settings: Settings

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    ring("CPU", system.cpuFraction, settings.cpuWarn)
                    ring("RAM", system.memoryFraction, settings.ramWarn)
                }
                VStack(alignment: .leading, spacing: 4) {
                    let total = max(1, system.memoryTotalBytes)
                    let swapF = Double(system.swapUsedBytes) / Double(total)
                    statRow("Swap", ByteFormat.gb(system.swapUsedBytes), swapF, settings.level(swapF, warnAt: 0.5))
                    statRow("Disk", "\(ByteFormat.gb(system.diskFreeBytes, digits: 0)) boş", system.diskUsedFraction,
                            settings.level(system.diskUsedFraction, warnAt: 0.9))
                }
                .frame(width: 150)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .notchCard(padding: 12)
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle(text: "En çok bellek kullananlar")
                ForEach(Array(system.topProcesses.prefix(5))) { p in
                    HStack {
                        Text(p.name.replacingOccurrences(of: ".app", with: "")).lineLimit(1)
                        Spacer()
                        Text(ByteFormat.gb(p.memoryBytes)).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                    .font(.system(size: 11.5 * NotchScale.text))
                }
                if system.topProcesses.isEmpty {
                    Text("Ölçülüyor…").font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.dim)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .notchCard(padding: 12)
        }
    }

    private func ring(_ title: String, _ f: Double, _ warn: Double) -> some View {
        VStack(spacing: 4) {
            Ring(fraction: f, color: settings.level(f, warnAt: warn), lineWidth: 5, label: "\(Int(f * 100))")
                .frame(width: 54, height: 54)
            Text(title).font(.system(size: 10 * NotchScale.text)).foregroundStyle(Palette.dim)
        }
    }

    private func statRow(_ title: String, _ value: String, _ f: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundStyle(Palette.dim)
            }
            .font(.system(size: 10.5 * NotchScale.text))
            Bar(fraction: f, color: color, height: 3)
        }
    }
}

// MARK: - Temizlik

struct CleanerTab: View {
    let state: AppState
    @ObservedObject var cleaner: CleanerEngine

    init(state: AppState) {
        self.state = state
        cleaner = state.cleaner
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(cleaner.isScanning ? "Taranıyor…" : CleanerEngine.format(cleaner.safeBytes))
                        .font(.system(size: 22 * NotchScale.text, weight: .semibold, design: .rounded))
                    Text("güvenle temizlenebilir").font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.dim)
                }
                Spacer()
                Button { state.openCleaner() } label: {
                    Label("Temizliği aç", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 12 * NotchScale.text, weight: .medium))
                        .padding(.horizontal, 4)
                }
                .buttonStyle(NotchButtonStyle())
            }
            .notchCard(padding: 12)
            if !cleaner.categories.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                      alignment: .leading, spacing: 6) {
                ForEach(cleaner.categories.prefix(6)) { c in
                    HStack(spacing: 6) {
                        Image(systemName: c.sfSymbol).frame(width: 16).foregroundStyle(Palette.dim)
                        Text(c.title).lineLimit(1)
                        Spacer()
                        Text(CleanerEngine.format(c.totalBytes)).monospacedDigit().foregroundStyle(Palette.dim)
                    }
                    .font(.system(size: 11.5 * NotchScale.text))
                }
            }
            .notchCard(padding: 12)
            }
            if cleaner.categories.isEmpty && !cleaner.isScanning {
                Text("Henüz tarama yok").font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.dim)
                    .padding(.leading, 4)
            }
        }
    }
}
