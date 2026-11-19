import SwiftUI
import CoveSystem
import CoveCleaner
import CoveMedia
import CoveExport
import CoveDevices
import CoveNotify

// MARK: - Ayarlardan türeyen yardımcılar

extension Settings {
    var accentColor: Color {
        switch accent {
        case "green": return Palette.ok
        case "coral": return Color(red: 0xD8/255, green: 0x5A/255, blue: 0x30/255)
        case "blue": return Color(red: 0x37/255, green: 0x8A/255, blue: 0xDD/255)
        case "pink": return Color(red: 0xD4/255, green: 0x53/255, blue: 0x7E/255)
        case "amber": return Palette.warn
        case "white": return .white
        default: return Palette.export
        }
    }
    /// Durum rengi; "durum renkleri" kapalıysa sade beyaz
    func level(_ f: Double, warnAt: Double) -> Color {
        statusColors ? Palette.level(f, warnAt: warnAt) : .white.opacity(0.9)
    }
    func allows(_ t: NowPlayingTrack) -> Bool {
        switch t.appName {
        case "Spotify": return sourceSpotify
        case "YouTube": return sourceYouTube
        default: return sourceMusic
        }
    }
    func temperature(_ c: Double) -> String {
        fahrenheit ? "\(Int((c * 9 / 5 + 32).rounded()))°F" : "\(Int(c.rounded()))°"
    }
}

struct NotchRootView: View {
    @ObservedObject var model: NotchModel
    let state: AppState

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
        let open = model.expanded
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if open {
                    // İçerik son boyutta sabit; şekil yayla büyürken yeniden dizilmez, şekle kırpılır
                    ExpandedNotch(state: state, model: model)
                        .frame(width: model.expandedSize.width, height: model.expandedSize.height, alignment: .top)
                        .transition(.notchContent)
                } else if let peek = model.peek, let ps = model.peekSize {
                    PeekView(peek: peek, state: state, model: model)
                        .frame(width: ps.width, height: ps.height, alignment: .top)
                        .id(peek.key)
                        .transition(.modifier(active: FocusPull(blur: 6, opacity: 0, scale: 0.96), identity: .identity))
                } else {
                    CollapsedNotch(state: state, model: model)
                        .frame(width: model.collapsedSize.width, height: model.notchHeight)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .background(
                NotchBackdrop(ambience: model.ambience, notchHeight: model.notchHeight, height: size.height, active: open)
                    .clipShape(shape)
                    // Gölge yalnız ayar açıkken (önizlemeyle aynı: kapalıda hafif, açıkta derin)
                    .shadow(color: .black.opacity(model.shadow ? (open ? 0.4 : 0.3) : 0),
                            radius: model.shadow ? (open ? 18 : 4) : 0, x: 0, y: model.shadow ? (open ? 8 : 2) : 0)
            )
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fontDesign(model.fontRounded ? .rounded : nil)
        .environment(\.notchCardOpacity, model.cardOpacity)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Açık notch

struct ExpandedNotch: View {
    let state: AppState
    @ObservedObject var model: NotchModel
    @ObservedObject var export: ExportMonitorService
    @ObservedObject var settings: Settings

    init(state: AppState, model: NotchModel) {
        self.state = state; self.model = model
        export = state.export; settings = state.settings
    }

    /// Export odağı (uygulama kuralı "export"): export bölümü sekme içeriğinin üstünde
    private var exportFirst: Bool { model.appMode == "export" && export.job != nil }

    var body: some View {
        Group {
            if model.dragging && settings.shelfEnabled {
                // Dosya sürüklenirken: Rafa bırak | AirDrop
                ShelfDropZones(model: model).transition(.opacity)
            } else {
                content
            }
        }
        .padding(.top, model.notchHeight + 4)
        .padding(.horizontal, 20 + model.expandedShoulder)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .onAppear { state.shelf.refresh() }
    }

    private var content: some View {
        VStack(spacing: 8) {
            IslandTabBar(model: model, state: state)
            if exportFirst, let job = export.job {
                ExportSection(job: job, state: state).notchCard(padding: 10, radius: 16)
            }
            ZStack(alignment: .topLeading) {
                tabContent(currentTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .id(currentTab)
                    .transition(.tabFocus)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Export sürerken her sekmede görünür (Ana sekme kendi içinde gösteriyor)
            if !exportFirst, currentTab != .home, settings.exportMode, let job = export.job {
                ExportSection(job: job, state: state).notchCard(padding: 10, radius: 16)
            }
        }
    }

    /// Denetim sekmesi ya da raf ayarlardan kapatıldıysa Ana sekmeye düş
    private var currentTab: NotchTab {
        if model.tab == .controls && !settings.showControlTab { return .home }
        if model.tab == .shelf && !settings.shelfEnabled { return .home }
        return model.tab
    }

    @ViewBuilder private func tabContent(_ tab: NotchTab) -> some View {
        switch tab {
        case .home: HomeTab(state: state, model: model, battery: model.battery, ambience: model.ambience, exportFirst: exportFirst)
        case .controls: ControlsTab(state: state, battery: model.battery)
        case .music: MusicTab(player: state.nowPlaying, settings: settings, ambience: model.ambience)
        case .system: SystemTab(system: state.system, settings: settings)
        case .cleaner: CleanerTab(state: state)
        case .notifications: NotificationsTab(notifications: state.notifications)
        case .clipboard: ClipboardTab(clipboard: state.clipboard, settings: settings)
        case .shelf: ShelfTab(shelf: state.shelf, model: model)
        }
    }
}

/// Açık notch'ta ikincil yazı rengi (beyaz %62)
enum NotchInk {
    static let secondary = Color.white.opacity(0.62)
}

/// "Ana" sekme: solda büyük müzik (ya da "Şimdi") kartı, sağda 2×2 küçük kartlar, altta çipler.
struct HomeTab: View {
    let state: AppState
    let model: NotchModel
    let battery: BatteryMonitor
    @ObservedObject var export: ExportMonitorService
    @ObservedObject var settings: Settings
    @ObservedObject var ambience: NotchAmbience
    /// Export bölümü zaten üstte gösteriliyor (export odağı)
    var exportFirst = false

    init(state: AppState, model: NotchModel, battery: BatteryMonitor, ambience: NotchAmbience, exportFirst: Bool = false) {
        self.state = state; self.model = model; self.battery = battery; self.ambience = ambience
        self.exportFirst = exportFirst
        export = state.export; settings = state.settings
    }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { g in
                let leftW = ((g.size.width - 10) * 0.55).rounded()
                HStack(spacing: 10) {
                    Group {
                        if ambience.isIdle {
                            NowCard(state: state, ambience: ambience, height: g.size.height)
                        } else {
                            MusicCard(player: state.nowPlaying, settings: settings, ambience: ambience, height: g.size.height)
                        }
                    }
                    .frame(width: leftW, height: g.size.height)
                    .transition(.modifier(active: FocusPull(blur: 8, opacity: 0, scale: 0.98, anchor: .center), identity: .identityCenter))
                    StatGrid(state: state, battery: battery, height: g.size.height)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .animation(.easeInOut(duration: 0.35), value: ambience.isIdle)
            }
            if !exportFirst, settings.exportMode, let job = export.job {
                ExportSection(job: job, state: state).notchCard(padding: 10, radius: 16)
            } else if settings.showFooter {
                HomeChips(state: state, model: model, battery: battery)
            }
        }
    }
}

// MARK: Müzik kartı

struct MusicCard: View {
    @ObservedObject var player: NowPlayingService
    @ObservedObject var settings: Settings
    @ObservedObject var ambience: NotchAmbience
    var height: CGFloat
    @StateObject private var nudge = Box<CGFloat>(0)

    var body: some View {
        let track = player.track.flatMap { settings.allows($0) ? $0 : nil }
        let pad: CGFloat = 14
        let art = max(48, min(84, height - pad * 2))
        HStack(alignment: .center, spacing: 14) {
            if settings.showArtwork {
                NotchArtwork(track: track, size: art, radius: 14, nudge: nudge.value, glow: ambience.glow)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let t = track {
                    Text(t.title).font(.system(size: 15 * NotchScale.text, weight: .semibold)).lineLimit(1)
                    Text(t.artist.isEmpty ? t.appName : t.artist)
                        .font(.system(size: 12 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
                        .padding(.top, 2)
                    if t.appName == "YouTube" && player.needsChromeJavaScriptSetting {
                        Text("Kontrol için Chrome: Görünüm › Geliştirici › Apple Events'ten JavaScript'e izin ver")
                            .font(.system(size: 9.5 * NotchScale.text)).foregroundStyle(Palette.warn).lineLimit(2)
                            .padding(.top, 2)
                    }
                    if settings.showProgress, let d = t.duration, d > 0 {
                        let pos = min(d, max(0, t.position ?? 0))
                        VStack(spacing: 4) {
                            Bar(fraction: pos / d, color: .white.opacity(0.92), height: 4)
                            HStack {
                                Text(pos.mmss)
                                Spacer()
                                Text("-" + (d - pos).mmss)
                            }
                            .font(.system(size: 10.5 * NotchScale.text, design: .rounded)).monospacedDigit()
                            .foregroundStyle(NotchInk.secondary)
                        }
                        .padding(.top, 9)
                    }
                    TrackControls(player: player, isPlaying: t.isPlaying, nudge: nudge, iconSize: 17, spacing: 16)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                } else {
                    NoTrackText(player: player)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .notchCard(padding: pad)
    }
}

// MARK: Şimdi kartı (müzik yokken)

/// Dakikada bir tetiklenen saat; yalnız kart görünürken çalışır.
@MainActor
final class MinuteClock: ObservableObject {
    @Published var now = Date()
    private var timer: Timer?

    func start() {
        now = Date()
        guard timer == nil else { return }
        let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
        let t = Timer(fire: next, interval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.now = Date() }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }
}

struct NowCard: View {
    let state: AppState
    @ObservedObject var ambience: NotchAmbience
    var height: CGFloat
    @ObservedObject var calendar: CalendarService
    @ObservedObject var weather: WeatherService
    @ObservedObject var settings: Settings
    @StateObject private var clock = MinuteClock()

    init(state: AppState, ambience: NotchAmbience, height: CGFloat) {
        self.state = state; self.ambience = ambience; self.height = height
        calendar = state.calendar; weather = state.weather; settings = state.settings
    }

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "HH:mm"; return f
    }()
    private static let dateFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "EEEE, d MMMM"; return f
    }()

    var body: some View {
        let compact = height < 138 * NotchScale.text
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Self.timeFormat.string(from: clock.now))
                    .font(.system(size: (compact ? 28 : 34) * NotchScale.text, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if compact {
                    Text(Self.dateFormat.string(from: clock.now))
                        .font(.system(size: 12 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
                }
            }
            if !compact {
                Text(Self.dateFormat.string(from: clock.now))
                    .font(.system(size: 12 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            Spacer(minLength: 6)
            VStack(alignment: .leading, spacing: 4) {
                if settings.showCalendar, let e = calendar.nextEvent {
                    line("calendar", NotchFormat.event(e))
                }
                if settings.showWeather, let w = weather.current {
                    line(w.sfSymbol, "\(w.city) · \(settings.temperature(w.temperatureC))")
                }
                if let last = ambience.lastTitle {
                    Button { state.nowPlaying.playPause() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "music.note").frame(width: 15)
                            Text("Son çalan: \(last)").lineLimit(1)
                            Image(systemName: "play.fill").font(.system(size: 9 * NotchScale.text))
                        }
                        .foregroundStyle(Color.white.opacity(0.85))
                    }
                    .buttonStyle(NotchButtonStyle(padding: 2))
                    .padding(.leading, -2)
                } else if calendar.nextEvent == nil && weather.current == nil {
                    line("music.note", "Çalan bir şey yok")
                }
            }
            .font(.system(size: 11.5 * NotchScale.text))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .notchCard(padding: 14)
        .onAppear { clock.start() }
        .onDisappear { clock.stop() }
    }

    private func line(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).frame(width: 15)
            Text(text).lineLimit(1)
        }
        .foregroundStyle(Color.white.opacity(0.78))
    }
}

// MARK: 2×2 küçük kartlar

/// Ana sekmenin küçük kartları: ayardaki `homeCards` sırasıyla, en çok dört kart, ikişerli satırlar.
struct StatGrid: View {
    let state: AppState
    var height: CGFloat
    @ObservedObject var system: SystemMonitor
    @ObservedObject var settings: Settings
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var weather: WeatherService
    @ObservedObject var diskMap: DiskMapModel

    static let known: Set<String> = ["cpu", "ram", "disk", "diskmap", "swap", "battery", "weather"]
    static let fallback = ["cpu", "ram", "disk", "battery"]

    init(state: AppState, battery: BatteryMonitor, height: CGFloat) {
        self.state = state; self.height = height
        system = state.system; settings = state.settings
        self.battery = battery; weather = state.weather
        diskMap = state.cleaner.diskMap
    }

    private var ids: [String] {
        var seen = Set<String>()
        let list = settings.homeCards.filter { Self.known.contains($0) && seen.insert($0).inserted }
        return Array((list.isEmpty ? Self.fallback : list).prefix(4))
    }

    var body: some View {
        let ids = self.ids
        let rows = stride(from: 0, to: ids.count, by: 2).map { Array(ids[$0..<min($0 + 2, ids.count)]) }
        let cellH = max(30, (height - 10 * CGFloat(rows.count - 1)) / CGFloat(max(1, rows.count)))
        VStack(spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.self) { id in card(id, height: cellH) }
                }
            }
        }
    }

    @ViewBuilder private func card(_ id: String, height cellH: CGFloat) -> some View {
        switch id {
        case "cpu":
            StatCard(label: "CPU", value: "%\(Int(system.cpuFraction * 100))", fraction: system.cpuFraction,
                     color: settings.level(system.cpuFraction, warnAt: settings.cpuWarn), height: cellH)
        case "ram":
            StatCard(label: "RAM", value: "%\(Int(system.memoryFraction * 100))", fraction: system.memoryFraction,
                     color: settings.level(system.memoryFraction, warnAt: settings.ramWarn), height: cellH)
        case "disk":
            StatCard(label: "Disk boş", value: ByteFormat.gb(system.diskFreeBytes, digits: 0), fraction: system.diskUsedFraction,
                     color: settings.level(system.diskUsedFraction, warnAt: 0.9), height: cellH)
        case "diskmap":
            DiskMapCard(state: state, system: system, diskMap: diskMap, height: cellH)
        case "swap":
            let f = system.memoryTotalBytes == 0 ? 0 : min(1, Double(system.swapUsedBytes) / Double(system.memoryTotalBytes))
            StatCard(label: "Swap", value: ByteFormat.gb(system.swapUsedBytes), fraction: f,
                     color: settings.level(f, warnAt: 0.5), height: cellH)
        case "battery":
            if let p = battery.percent {
                let f = Double(p) / 100
                StatCard(label: battery.isCharging ? "Pil · şarjda" : "Pil", value: "%\(p)", fraction: f,
                         color: battery.isCharging ? Palette.ok : settings.level(1 - f, warnAt: 0.85), height: cellH)
            } else {
                StatCard(label: "Pil", value: "–", fraction: nil, color: .white.opacity(0.9), height: cellH)
            }
        default: // "weather"
            if let w = weather.current {
                StatCard(label: w.city, value: settings.temperature(w.temperatureC), fraction: nil,
                         color: .white.opacity(0.9), height: cellH, symbol: w.sfSymbol)
            } else {
                StatCard(label: "Hava", value: "–", fraction: nil, color: .white.opacity(0.9), height: cellH,
                         symbol: "cloud")
            }
        }
    }
}

/// "Disk" kartı: boş alan, en büyük klasör, video artıkları. Son haritalama sonucunu gösterir;
/// kendi başına tarama başlatmaz. Tıklayınca temizlik penceresi açılır (orada taranır).
struct DiskMapCard: View {
    let state: AppState
    @ObservedObject var system: SystemMonitor
    @ObservedObject var diskMap: DiskMapModel
    var height: CGFloat

    var body: some View {
        // Yasir: kart sıkışıktı → diğer kartlar gibi büyük değer + çubuk + tek kısa satır; en büyük klasör ipucunda
        let s = diskMap.summary
        let used = system.diskUsedFraction
        let roomy = height >= 66 * NotchScale.text
        let tip = s.map { "En büyük: \($0.biggestName) · \(CleanerEngine.format($0.biggestBytes))\nTemizlik penceresini aç" }
            ?? "Temizlik penceresini aç"
        return Button { state.openCleaner() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Disk").font(.system(size: 11 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
                if roomy { Spacer(minLength: 0) }
                Text("\(ByteFormat.gb(system.diskFreeBytes, digits: 0)) boş")
                    .font(.system(size: (roomy ? 18 : 15) * NotchScale.text, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, roomy ? 0 : 2)
                Bar(fraction: used, color: state.settings.level(used, warnAt: 0.9), height: 3).padding(.top, 4)
                Spacer(minLength: 2)
                Text(s.map { "\(CleanerEngine.format($0.videoBytes)) artık" } ?? "Henüz taranmadı")
                    .font(.system(size: 10 * NotchScale.text))
                    .foregroundStyle(s == nil ? NotchInk.secondary : Palette.warn)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .notchCard(padding: 8, radius: 18)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
    }
}

struct StatCard: View {
    var label: String
    var value: String
    /// nil: çubuk yok (ör. hava)
    var fraction: Double?
    var color: Color
    var height: CGFloat
    /// Değerin yanında renkli simge (ör. hava durumu)
    var symbol: String? = nil

    @ViewBuilder private func valueText(_ size: CGFloat) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).symbolRenderingMode(.multicolor)
                    .font(.system(size: size * 0.8, weight: .semibold))
            }
            Text(value).font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    var body: some View {
        let roomy = height >= 66 * NotchScale.text
        Group {
            if roomy {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(.system(size: 11 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    valueText(20 * NotchScale.text)
                    if let fraction {
                        Bar(fraction: fraction, color: color, height: 3).frame(width: 44).padding(.top, 4)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(label).font(.system(size: 11 * NotchScale.text)).foregroundStyle(NotchInk.secondary).lineLimit(1)
                        Spacer(minLength: 4)
                        valueText(16 * NotchScale.text)
                    }
                    if let fraction { Bar(fraction: fraction, color: color, height: 3) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .notchCard(padding: roomy ? 11 : 8, radius: 18)
        .frame(height: height)
    }
}

/// Önceki / oynat-duraklat / sonraki. İleri-geri basınca kapak o yöne itilip geri yaylanır.
struct TrackControls: View {
    let player: NowPlayingService
    var isPlaying: Bool
    @ObservedObject var nudge: Box<CGFloat>
    var iconSize: CGFloat
    var spacing: CGFloat

    var body: some View {
        HStack(spacing: spacing) {
            Button { push(-1); player.previous() } label: { Image(systemName: "backward.fill") }
            Button { player.playPause() } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").frame(width: iconSize * 1.3)
            }
            Button { push(1); player.next() } label: { Image(systemName: "forward.fill") }
        }
        .buttonStyle(NotchButtonStyle())
        .font(.system(size: iconSize))
    }

    private func push(_ dir: CGFloat) {
        withAnimation(.easeOut(duration: 0.08)) { nudge.value = dir * 7 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [nudge] in
            withAnimation(.spring(response: 0.38, dampingFraction: 0.52)) { nudge.value = 0 }
        }
    }
}

/// Çalan parça yokken (ya da izin eksikken) gösterilen iki satır.
struct NoTrackText: View {
    @ObservedObject var player: NowPlayingService
    var body: some View {
        VStack(alignment: .leading, spacing: 3) { lines }
    }
    @ViewBuilder private var lines: some View {
        if player.needsAutomationPermission {
            Text("Müzik izni gerekli").font(.system(size: 13 * NotchScale.text, weight: .medium))
            Text("Sistem Ayarları › Gizlilik › Otomasyon › Cove").font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.warn)
        } else {
            Text("Çalan bir şey yok").font(.system(size: 13 * NotchScale.text, weight: .medium))
            Text("Spotify, Müzik ya da YouTube'u başlat").font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.dim)
        }
    }
}

/// Parça kapağı. Parça/kapak değişince yenisi küçükten büyüyüp netleşerek girer.
struct NotchArtwork: View {
    let track: NowPlayingTrack?
    var size: CGFloat
    var radius: CGFloat
    var nudge: CGFloat = 0
    /// Kapak renginden yumuşak gölge
    var glow: Color? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(Color.white.opacity(0.08))
            Group {
                if let img = track?.artwork {
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(shape)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.3))
                        .foregroundStyle(Palette.dim)
                }
            }
            .id(key)
            .transition(.artworkIn)
        }
        .frame(width: size, height: size)
        .shadow(color: (glow ?? .clear).opacity(0.5), radius: 14, x: 0, y: 6)
        .offset(x: nudge)
    }

    private var key: String {
        guard let t = track else { return "-" }
        let art = t.artwork.map { ObjectIdentifier($0).hashValue } ?? 0
        return "\(t.appName)|\(t.title)|\(t.artist)|\(art)"
    }
}

struct ExportSection: View {
    let job: ExportJob
    let state: AppState
    @ObservedObject var system: SystemMonitor
    @ObservedObject var settings: Settings

    init(job: ExportJob, state: AppState) {
        self.job = job; self.state = state; system = state.system; settings = state.settings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "film")
                Text(job.fileName ?? job.appName).font(.system(size: 12 * NotchScale.text, weight: .medium)).lineLimit(1)
                Spacer()
                Text(statusText).font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.dim)
            }
            if let p = job.progress {
                Bar(fraction: p, color: settings.accentColor)
            } else {
                ProgressView().progressViewStyle(.linear).tint(settings.accentColor)
            }
            if settings.exportSuggestClose, system.memoryFraction >= settings.ramWarn, let heavy = state.heaviestNonAdobeApp() {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("RAM dolu, export yavaşlıyor. \(heavy.name) (\(ByteFormat.gb(heavy.bytes))) kapatılsın mı?")
                        .lineLimit(1)
                    Spacer()
                    Button { heavy.app.terminate() } label: {
                        Text("Kapat").padding(.horizontal, 4)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.3), lineWidth: 0.5).padding(-2))
                    }
                    .buttonStyle(NotchButtonStyle(padding: 3))
                }
                .font(.system(size: 11 * NotchScale.text)).foregroundStyle(Palette.warn)
            }
        }
    }

    private var statusText: String {
        var s: [String] = []
        if let p = job.progress { s.append("%\(Int(p * 100))") }
        if let r = job.remaining { s.append("kalan \(r.trDuration)") }
        else { s.append("\(Date().timeIntervalSince(job.startedAt).trDuration) sürüyor") }
        return s.joined(separator: " · ")
    }
}

/// Ana sekmenin alt satırı: pil çipleri solda, sıradaki etkinlik ve hava sağda.
struct HomeChips: View {
    let state: AppState
    let model: NotchModel
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var notifications: NotificationMirror
    @ObservedObject var devices: DeviceMonitor
    @ObservedObject var calendar: CalendarService
    @ObservedObject var weather: WeatherService
    @ObservedObject var settings: Settings
    @ObservedObject var player: NowPlayingService

    init(state: AppState, model: NotchModel, battery: BatteryMonitor) {
        self.state = state; self.model = model; self.battery = battery; devices = state.devices
        notifications = state.notifications
        calendar = state.calendar; weather = state.weather; settings = state.settings
        player = state.nowPlaying
    }

    /// Müzik çalmazken etkinlik ve hava zaten "Şimdi" kartında; alt satırda tekrar gösterme
    private var musicCardShown: Bool { player.track?.isPlaying == true }

    var body: some View {
        HStack(spacing: 6) {
            DeviceBatteryChips(devices: devices, battery: battery, limit: 3)
            Spacer(minLength: 6)
            if notifications.unreadCount > 0 {
                Button {
                    withAnimation(NotchMotion.tab(settings.animationSpeed)) { model.tab = .notifications }
                } label: {
                    NotchChip {
                        Image(systemName: "bell.badge")
                        Text("\(notifications.unreadCount)").monospacedDigit()
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Bildirimler")
            }
            if musicCardShown, settings.showCalendar, let e = calendar.nextEvent {
                NotchChip {
                    Image(systemName: "calendar")
                    Text(NotchFormat.event(e))
                }
                .frame(maxWidth: 220, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
            }
            if musicCardShown, settings.showWeather, let w = weather.current {
                NotchChip {
                    Image(systemName: w.sfSymbol).symbolRenderingMode(.multicolor)
                    Text(settings.temperature(w.temperatureC)).monospacedDigit()
                }
                .help(w.city)
            }
        }
    }
}

enum NotchFormat {
    private static let hm: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "HH:mm"; return f
    }()
    static func event(_ e: UpcomingEvent) -> String {
        if e.isOngoing { return "Şimdi: \(e.title)" }
        return "\(hm.string(from: e.start)) \(e.title)"
    }
}
