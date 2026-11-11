import SwiftUI
import AppKit
import Combine
import CoveSystem
import CoveMedia
import CoveCleaner
import CoveDevices
import CoveNotify

/// Cove kontrol paneli: üstte ortalı simge sekmeleri ve arama, altında renkli başlık bandı,
/// gövdede solda ayarlar, sağda canlı notch önizlemesi. Sistem görünümünden bağımsız koyu.
///
/// Not: NavigationSplitView + List(selection:) bu pencerede tıklamaya tepki vermedi;
/// sekmeler ve arama sonuçları kendi düğmelerimiz.
struct ControlPanelView: View {
    let state: AppState
    @ObservedObject var settings: Settings
    @StateObject private var tab = Box<CPTab>(.theme)
    @StateObject private var query = Box("")
    @StateObject private var previewMode = Box<CPPreviewMode>(.closed)
    @StateObject private var highlight = Box<String?>(nil)
    @StateObject private var notifCounter = CPNotificationCounter()
    @ObservedObject private var wallpaper = CPWallpaper.shared

    init(state: AppState) {
        self.state = state
        self.settings = state.settings
    }

    var body: some View {
        let current = tab.value
        VStack(spacing: 0) {
            topBar
            CPHeaderBand(tab: current, state: state, settings: settings, system: state.system,
                         nowPlaying: state.nowPlaying, devices: state.devices, cleaner: state.cleaner,
                         counter: notifCounter, notifications: state.notifications)
            columns(current)
        }
        .overlay(alignment: .topTrailing) { searchResults }
        // Sekme çubuğu saydam başlık çubuğunun içine uzanır (pencere düğmeleriyle aynı hizada)
        .ignoresSafeArea(.container, edges: .top)
        .tint(current.color)
        .frame(minWidth: 860, idealWidth: 980, minHeight: 560, idealHeight: 660)
        .background(background.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .onAppear {
            notifCounter.start(state.notifications)
            if settings.panelBackground == "wallpaper" { wallpaper.load() }
        }
        .onChange(of: settings.panelBackground) { _, v in if v == "wallpaper" { wallpaper.load() } }
        .onChange(of: tab.value) { _, t in if t == .notify { notifCounter.reset() } }
    }

    // MARK: Arka plan

    @ViewBuilder
    private var background: some View {
        switch settings.panelBackground {
        case "dark":
            CPTheme.rgb(0x17, 0x17, 0x1B)
        case "wallpaper":
            ZStack {
                CPGlass()
                if let img = wallpaper.image {
                    GeometryReader { g in
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: g.size.width, height: g.size.height).clipped()
                            .blur(radius: 40)
                    }
                }
                Color.black.opacity(0.55)
            }
        default:
            ZStack { CPGlass(); CPTheme.veil }
        }
    }

    // MARK: Üst çubuk

    private var topBar: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 78, height: 1) // pencere düğmeleri
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                ForEach(CPTab.allCases) { t in
                    CPTabButton(tab: t, selected: tab.value == t) {
                        tab.value = t
                    }
                }
            }
            Spacer(minLength: 8)
            searchField.frame(width: 168)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6).padding(.bottom, 6)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Ayarlarda ara", text: $query.value)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .onSubmit {
                    if let first = CPSearchIndex.results(query.value).first { jump(first) }
                }
            if !query.value.isEmpty {
                Button { query.value = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Aramayı temizle")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }

    // MARK: Arama sonuçları

    @ViewBuilder
    private var searchResults: some View {
        let q = query.value.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            let results = CPSearchIndex.results(q)
            VStack(alignment: .leading, spacing: 0) {
                Text(results.isEmpty ? "Sonuç yok" : "\(results.count) sonuç")
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(CPTheme.caption)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
                if !results.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(results) { r in
                                CPSearchResultRow(entry: r) { jump(r) }
                            }
                        }
                        .padding(.horizontal, 6).padding(.bottom, 6)
                    }
                    .frame(maxHeight: 360)
                }
            }
            .frame(width: 330)
            .background(
                ZStack {
                    CPGlass(material: .popover)
                    Color.black.opacity(0.35)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .padding(.top, 48).padding(.trailing, 12)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func jump(_ r: CPSearchEntry) {
        tab.value = r.tab
        query.value = ""
        highlight.value = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            highlight.value = r.group
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if highlight.value == r.group { highlight.value = nil }
        }
    }

    // MARK: Gövde

    private func columns(_ current: CPTab) -> some View {
        GeometryReader { g in
            let gap: CGFloat = 20
            let leftW = ((g.size.width - 40 - gap) * 0.55).rounded()
            let rightW = g.size.width - 40 - gap - leftW
            HStack(alignment: .top, spacing: gap) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            page(current)
                        }
                        .padding(.top, 16).padding(.bottom, 24)
                        .frame(width: leftW, alignment: .topLeading)
                        .environment(\.cpHighlight, highlight.value)
                        .id(current)
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: highlight.value) { _, h in
                        guard let h else { return }
                        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(h, anchor: .top) }
                    }
                }
                .frame(width: leftW)

                VStack(spacing: 0) {
                    CPPreviewPane(settings: settings, state: state, mode: previewMode, tint: current.color)
                    Spacer(minLength: 0)
                }
                .padding(.top, 16)
                .frame(width: rightW)
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func page(_ t: CPTab) -> some View {
        switch t {
        case .theme:
            CPThemeTab(state: state, settings: settings, system: state.system,
                       nowPlaying: state.nowPlaying, cleaner: state.cleaner, export: state.export)
        case .notch:
            CPNotchTab(settings: settings)
        case .music:
            CPMusicTab(settings: settings, nowPlaying: state.nowPlaying)
        case .notify:
            CPNotifyTab(settings: settings, notifications: state.notifications,
                        calendar: state.calendar, weather: state.weather)
        case .devices:
            CPDevicesTab(settings: settings, devices: state.devices)
        case .system:
            CPSystemTab(settings: settings, system: state.system, export: state.export)
        case .cleaner:
            CPCleanerTab(state: state, settings: settings, cleaner: state.cleaner)
        case .advanced:
            CPAdvancedTab(settings: settings)
        }
    }
}

// MARK: - Sekme düğmesi

private struct CPTabButton: View {
    var tab: CPTab
    var selected: Bool
    var action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? tab.color : Color.white.opacity(0.7))
                    .frame(height: 18)
                Text(tab.title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(0.65))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(minWidth: 52)
            .padding(.horizontal, 5).padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(selected ? 0.12 : (hover.value ? 0.05 : 0)))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .help(tab.title)
    }
}

private struct CPSearchResultRow: View {
    var entry: CPSearchEntry
    var action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                CPIconTile(symbol: entry.tab.symbol, colors: entry.tab.colors, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title).font(.system(size: 12.5)).foregroundStyle(.white).lineLimit(1)
                    Text("\(entry.tab.title) › \(entry.group)").font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(hover.value ? 0.10 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

/// Renk geçişli küçük simge karosu.
struct CPIconTile: View {
    var symbol: String
    var colors: (Color, Color)
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}

// MARK: - Başlık bandı

/// Sekme renginde 64 pt bant: simge karosu, başlık ve canlı durum.
private struct CPHeaderBand: View {
    var tab: CPTab
    let state: AppState
    @ObservedObject var settings: Settings
    @ObservedObject var system: SystemMonitor
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var cleaner: CleanerEngine
    @ObservedObject var counter: CPNotificationCounter
    @ObservedObject var notifications: NotificationMirror

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.20))
                .frame(width: 34, height: 34)
                .overlay(Image(systemName: tab.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [tab.colors.0.opacity(0.85), tab.colors.1.opacity(0.55)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .animation(.easeInOut(duration: 0.25), value: tab)
    }

    private var subtitle: String {
        switch tab {
        case .theme:
            let name = CPThemeCatalog.name(settings.activeTheme)
            let edited = settings.lookMatches(settings.activeTheme) ? "" : " · düzenlendi"
            return "\(name)\(edited) · vurgu \(CPAccent.label(settings.accent).lowercased(with: Locale(identifier: "tr_TR")))"
        case .notch:
            let open = settings.openMode == "click" ? "tıklayınca açılır" : "üzerine gelince açılır"
            let l = settings.leftWing.count + settings.rightWing.count
            return "\(open) · kanatlarda \(l) öğe"
        case .music:
            guard let t = nowPlaying.track else { return "Şu an çalan yok" }
            return "\(t.appName) · \(t.isPlaying ? "çalıyor" : "duraklatıldı") · \(t.title)"
        case .notify:
            let base = "\(notifications.unreadCount) yeni"
            return settings.notifyEnabled ? base : base + " · notch'ta kapalı"
        case .devices:
            let n = devices.devices.count
            return n == 0 ? "Bağlı cihaz yok" : "\(n) cihaz bağlı"
        case .system:
            return "CPU \(CPFormat.percent(system.cpuFraction)) · RAM \(CPFormat.percent(system.memoryFraction))"
        case .cleaner:
            if cleaner.isScanning { return "Taranıyor…" }
            return "\(CleanerEngine.format(cleaner.safeBytes)) güvenle temizlenebilir"
        case .advanced:
            let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "geliştirme"
            return "Sürüm \(v)"
        }
    }
}

// MARK: - Bildirim sayacı

/// Panel açıldığından beri (ya da Bildirim sekmesine son bakıştan beri) gelen bildirimleri sayar.
@MainActor
final class CPNotificationCounter: ObservableObject {
    @Published private(set) var count = 0
    private var bag = Set<AnyCancellable>()
    private var lastID: UUID?

    func start(_ mirror: NotificationMirror) {
        guard bag.isEmpty else { return }
        lastID = mirror.latest?.id
        mirror.$latest
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in
                MainActor.assumeIsolated {
                    guard let self, let n, n.id != self.lastID else { return }
                    self.lastID = n.id
                    self.count += 1
                }
            }
            .store(in: &bag)
    }

    func reset() { count = 0 }
}
