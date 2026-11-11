import SwiftUI
import CoveSystem
import CoveMedia
import CoveExport
import CoveExtras
import CoveNotify

// MARK: - Kanat düzeni

/// Kapalı notch kanatlarının ölçüleri ve hangi öğenin şu an görünür olduğu.
/// Denetleyici genişliği buradan hesaplar, görünüm aynı ölçüyle çizer; tetik alanı çizilen şekille birebir örtüşür.
@MainActor
enum WingLayout {
    /// Öğeler arası boşluk
    static let spacing: CGFloat = 4
    /// Kanat başına toplam iç pay (kamera tarafı + dış taraf)
    static let padding: CGFloat = 8

    /// Bir öğenin kapalı notch'taki sabit genişliği
    /// Mini grafik (34 pt) + aradaki boşluk
    static let sparkExtra: CGFloat = 38
    static let sparkWidth: CGFloat = 34

    /// Bu öğenin yanında mini grafik çizilir mi (yalnız simge+sayı biçiminde, geçmişi olan göstergeler)
    static func hasSpark(_ id: String, style: String, enabled: Bool) -> Bool {
        enabled && style == "iconNumber" && (id == "cpu" || id == "ram")
    }

    static func width(_ id: String, style: String, spark: Bool = false) -> CGFloat {
        hasSpark(id, style: style, enabled: spark) ? baseWidth(id, style: style) + sparkExtra : baseWidth(id, style: style)
    }

    /// Genişlikler 11,5 pt yazıyla ölçüldü; dar kalınca metin "22:…" diye kesiliyordu.
    static func baseWidth(_ id: String, style: String) -> CGFloat {
        switch id {
        case "artwork": return 20
        case "music": return 16
        case "weather": return 46
        case "event": return 46
        case "time": return 44
        // Bağlama göre kapalı notch öğeleri
        case "ctxExport": return 48
        case "ctxExportTime": return 54
        case "ctxRAM": return 72
        case "ctxDisk": return 60
        case "ctxClip", "ctxBell": return 36
        case "ctxBattery": return 46
        default: break
        }
        switch style {
        case "iconNumber": return id == "battery" ? 38 : 30
        case "number": return 22
        case "bar": return 22
        default: return 16   // ring, dot
        }
    }

    /// Öğe listesinin kanat genişliği; boşsa 0. `slot`: döngü yuvasının genişliği.
    /// `scale`: kapalı kanat çarpanı; sabit öğe genişliklerini ve aralıkları ölçekler (müzik başlığı/yuva hariç)
    static func wingWidth(_ ids: [String], style: String, slot: CGFloat? = nil, scale: CGFloat = 1,
                          spark: Bool = false) -> CGFloat {
        var widths = ids.map { itemWidth($0, style: style, scale: scale, spark: spark) }
        if let slot { widths.append(slot) }
        guard !widths.isEmpty else { return 0 }
        return (widths.reduce(0, +) + spacing * scale * CGFloat(widths.count - 1) + padding).rounded()
    }

    /// Çarpan uygulanmış öğe genişliği (görünüm ve denetleyici aynı değeri kullanır)
    static func itemWidth(_ id: String, style: String, scale: CGFloat, spark: Bool = false) -> CGFloat {
        let w = width(id, style: style, spark: spark)
        return scale == 1 ? w : (w * scale).rounded()
    }

    /// Müzik canlı etkinliği: ayar açık ve izin verilen bir parça çalıyor
    static func musicLive(_ state: AppState) -> Bool {
        let s = state.settings
        guard s.musicLiveActivity, s.showMusic, let t = state.nowPlaying.track else { return false }
        return t.isPlaying && s.allows(t)
    }

    // MARK: Müzik başlığı

    /// Sol kanatta şarkı adı, sağ kanatta sanatçı kutusunun en geniş hali; taşan metin kayar.
    /// (Yasir: tek kutuda 150 fazla uzundu; ad + sanatçıyı iki kanada bölünce boşluk da doluyor)
    static let musicTitleMax: CGFloat = 120
    static let musicArtistMax: CGFloat = 100
    /// Kayan metnin kenar solma genişliği
    static let marqueeFade: CGFloat = 8
    static let titleFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    static let artistFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    private static var measured: [String: CGFloat] = [:]

    static func musicArtist(_ t: NowPlayingTrack) -> String {
        t.artist.trimmingCharacters(in: .whitespaces)
    }

    /// Metnin doğal genişliği (önbellekte; yoklama her saniye çağırsa da yeniden ölçmez)
    static func textNatural(_ text: String, font: NSFont) -> CGFloat {
        let key = font.fontName + "\u{1}" + text
        if let w = measured[key] { return w }
        if measured.count > 32 { measured.removeAll() }
        let w = ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width) + 1
        measured[key] = w
        return w
    }

    static func musicTitleNatural(_ t: NowPlayingTrack) -> CGFloat { textNatural(t.title, font: titleFont) }
    static func musicArtistNatural(_ t: NowPlayingTrack) -> CGFloat { textNatural(musicArtist(t), font: artistFont) }

    /// Kanatta ayrılan kutu: metin sığıyorsa kendi genişliği, değilse en fazla sınır
    static func musicTitleBox(_ t: NowPlayingTrack) -> CGFloat { min(musicTitleNatural(t), musicTitleMax) }
    static func musicArtistBox(_ t: NowPlayingTrack) -> CGFloat {
        musicArtist(t).isEmpty ? 0 : min(musicArtistNatural(t), musicArtistMax)
    }

    static func isVisible(_ id: String, state: AppState, battery: BatteryMonitor, now: Date) -> Bool {
        let s = state.settings
        switch id {
        case "cpu": return s.showCPU
        case "ram": return s.showRAM
        case "disk", "swap", "time": return true
        case "music":
            guard s.showMusic, let t = state.nowPlaying.track else { return false }
            return s.allows(t)
        case "export":
            guard s.exportMode else { return false }
            if state.export.job != nil { return true }
            if s.exportFinishFlash, let at = state.export.finishedAt { return now.timeIntervalSince(at) < 10 }
            return false
        case "battery": return battery.percent != nil
        case "weather": return state.weather.current != nil
        case "event":
            guard let e = state.calendar.nextEvent else { return false }
            return e.isOngoing || e.start.timeIntervalSince(now) <= 24 * 3600
        default: return false
        }
    }

    // MARK: Bağlama göre

    /// RAM eşiği aşıldı ya da takas belleği RAM'in yarısından fazla
    static func memoryPressure(_ state: AppState) -> Bool {
        let sys = state.system
        if sys.memoryFraction >= state.settings.ramWarn { return true }
        return sys.memoryTotalBytes > 0 && sys.swapUsedBytes > sys.memoryTotalBytes / 2
    }

    /// Boş disk 10 GB'ın altında
    static func diskLow(_ state: AppState) -> Bool {
        state.system.diskTotalBytes > 0 && state.system.diskFreeBytes < 10_000_000_000
    }

    /// Sol kanat (export ve müzik yokken): uyarı varsa uyarı, yoksa saat
    static func contextLeft(_ state: AppState) -> [String] {
        if memoryPressure(state) { return ["ctxRAM"] }
        if diskLow(state) { return ["ctxDisk"] }
        return ["time"]
    }

    /// Sağ kanat (export ve müzik yokken): yeni pano → okunmamış bildirim → hava → pil
    static func contextRight(_ state: AppState, battery: BatteryMonitor) -> [String] {
        if state.settings.clipboardEnabled, state.clipboard.unseenCount > 0 { return ["ctxClip"] }
        if state.notifications.unreadCount > 0 { return ["ctxBell"] }
        if state.weather.current != nil { return ["weather"] }
        if battery.percent != nil { return ["ctxBattery"] }
        return []
    }

    /// Export kalan süresi: "<1 dk" / "12 dk" / "1:05"
    static func remainingText(_ t: TimeInterval) -> String {
        let s = Int(max(0, t))
        if s < 60 { return "<1 dk" }
        if s < 3600 { return "\(s / 60) dk" }
        return String(format: "%d:%02d", s / 3600, (s % 3600) / 60)
    }

    /// Sıradaki etkinliğe kalan süre: "şimdi" / "45dk" / "3sa"
    static func eventText(_ e: UpcomingEvent, now: Date) -> String {
        let m = Int(e.start.timeIntervalSince(now) / 60)
        if e.isOngoing || m <= 0 { return "şimdi" }
        if m < 60 { return "\(m)dk" }
        return "\(m / 60)sa"
    }
}

// MARK: - Kapalı notch

struct CollapsedNotch: View {
    let state: AppState
    @ObservedObject var model: NotchModel
    @ObservedObject var settings: Settings

    init(state: AppState, model: NotchModel) {
        self.state = state; self.model = model
        settings = state.settings
    }

    var body: some View {
        let wing = model.wingWidth
        HStack(spacing: 0) {
            WingView(items: model.leftItems, cycleItem: nil, slotWidth: 0, titleWidth: model.musicTitleWidth,
                     scale: model.wingScale, mirrored: false,
                     state: state, battery: model.battery, ambience: model.ambience)
                .frame(width: wing)
            Color.clear.frame(width: model.notchWidth)
            HStack(spacing: 0) {
                WingView(items: model.rightItems, cycleItem: model.cycleItem, slotWidth: model.cycleSlotWidth, titleWidth: model.musicArtistWidth,
                         scale: model.wingScale, mirrored: true,
                         state: state, battery: model.battery, ambience: model.ambience)
                    .frame(maxWidth: .infinity)
                if model.privacyDots > 0 {
                    PrivacyDots(privacy: state.privacy)
                        .padding(.trailing, PrivacyDots.trailing)
                        .transition(.opacity)
                }
            }
            .frame(width: wing)
        }
        .frame(height: model.notchHeight)   // içerik donanım çentiği yüksekliğinde dikey ortalı
        .overlay(alignment: .bottom) {
            // Alt kenarda ışık çizgisi (gövdenin alt yaylarından 18 pt içeride)
            if settings.glowLine && model.appMode != "minimal" {
                NotchGlowLine(system: state.system, ambience: model.ambience, settings: settings)
                    .frame(height: GlowLineNSView.glowHeight + 3)
                    .padding(.horizontal, 18)
            }
        }
        .padding(.horizontal, model.collapsedShoulder)
        // Görünen siyahın tamamı tıklanabilir (omuzlar dahil; dış dolgu RootView'da)
        .contentShape(Rectangle())
        .onTapGesture { if settings.openMode == "click" { model.onTap() } }
    }
}

/// Bir kanattaki göstergeler, ayardaki sırayla. `cycleItem` sağ kanadın sonundaki döngü yuvası.
struct WingView: View {
    let items: [String]
    let cycleItem: String?
    let slotWidth: CGFloat
    let titleWidth: CGFloat
    let scale: CGFloat
    /// Sağ kanat: mini grafik göstergenin önünde (ayna)
    let mirrored: Bool
    let state: AppState
    @ObservedObject var system: SystemMonitor
    @ObservedObject var player: NowPlayingService
    @ObservedObject var export: ExportMonitorService
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var settings: Settings
    @ObservedObject var ambience: NotchAmbience
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var notifications: NotificationMirror

    init(items: [String], cycleItem: String?, slotWidth: CGFloat, titleWidth: CGFloat, scale: CGFloat = 1,
         mirrored: Bool = false,
         state: AppState, battery: BatteryMonitor, ambience: NotchAmbience) {
        self.items = items; self.cycleItem = cycleItem; self.slotWidth = slotWidth; self.titleWidth = titleWidth
        self.scale = scale; self.mirrored = mirrored
        self.ambience = ambience
        self.state = state
        system = state.system; player = state.nowPlaying
        export = state.export; weather = state.weather; calendar = state.calendar
        self.battery = battery; settings = state.settings
        clipboard = state.clipboard; notifications = state.notifications
    }

    var body: some View {
        let style = settings.indicatorStyle
        HStack(spacing: WingLayout.spacing * scale) {
            ForEach(items, id: \.self) { id in
                item(id).frame(width: (id == "musicTitle" || id == "musicArtist") ? titleWidth
                               : WingLayout.itemWidth(id, style: style, scale: scale, spark: settings.showSparklines))
            }
            if let c = cycleItem {
                ZStack {
                    item(c)
                        .id(c)
                        .transition(.modifier(active: FocusPull(blur: 5, opacity: 0, scale: 0.9, anchor: .center),
                                              identity: .identityCenter))
                }
                .frame(width: slotWidth)
            }
        }
    }

    @ViewBuilder private func item(_ id: String) -> some View {
        let style = settings.indicatorStyle
        switch id {
        case "cpu":
            let c = settings.level(system.cpuFraction, warnAt: settings.cpuWarn)
            sparked(id, color: c) {
                Indicator(fraction: system.cpuFraction, color: c, style: style, symbol: "cpu")
            }
        case "ram":
            let c = settings.level(system.memoryFraction, warnAt: settings.ramWarn)
            sparked(id, color: c) {
                Indicator(fraction: system.memoryFraction, color: c, style: style, symbol: "memorychip")
            }
        case "disk":
            Indicator(fraction: system.diskUsedFraction, color: settings.level(system.diskUsedFraction, warnAt: 0.9),
                      style: style, symbol: "internaldrive")
        case "swap":
            let f = system.memoryTotalBytes == 0 ? 0 : Double(system.swapUsedBytes) / Double(system.memoryTotalBytes)
            Indicator(fraction: f, color: settings.level(f, warnAt: 0.5), style: style, symbol: "arrow.left.arrow.right")
        case "battery":
            if let p = battery.percent {
                let f = Double(p) / 100
                Indicator(fraction: f, color: battery.isCharging ? Palette.ok : settings.level(1 - f, warnAt: 0.85),
                          style: style, symbol: battery.symbol)
            }
        case "weather":
            if let w = weather.current {
                IconText(symbol: w.sfSymbol, text: settings.temperature(w.temperatureC), color: .white.opacity(0.92))
            }
        case "event":
            if let e = calendar.nextEvent {
                TimelineView(.everyMinute) { ctx in
                    let soon = e.isOngoing || e.start.timeIntervalSince(ctx.date) <= 10 * 60
                    IconText(symbol: "calendar", text: WingLayout.eventText(e, now: ctx.date),
                             color: soon ? Palette.warn : .white.opacity(0.92))
                }
            }
        case "time":
            TimelineView(.everyMinute) { ctx in
                Text(Self.clock.string(from: ctx.date))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
        case "artwork":
            NotchArtwork(track: player.track, size: 18, radius: 5)
        case "music":
            if let t = player.track { EqualizerIcon(playing: t.isPlaying, color: ambience.coverAccent ?? .white.opacity(0.9)) }
        case "musicTitle":
            if let t = player.track {
                MusicTitleMarquee(text: t.title, secondary: false,
                                  natural: WingLayout.musicTitleNatural(t), box: WingLayout.musicTitleBox(t),
                                  playing: t.isPlaying)
            }
        case "musicArtist":
            if let t = player.track {
                MusicTitleMarquee(text: WingLayout.musicArtist(t), secondary: true,
                                  natural: WingLayout.musicArtistNatural(t), box: WingLayout.musicArtistBox(t),
                                  playing: t.isPlaying)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        case "export":
            if let job = export.job {
                Indicator(fraction: job.progress ?? 0.25, color: settings.accentColor, style: style, symbol: "square.and.arrow.up")
            } else if export.finishedAt != nil {
                Image(systemName: export.lastFinishedSucceeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(export.lastFinishedSucceeded ? Palette.ok : Palette.crit)
            }
        case "ctxExport":
            if let job = export.job {
                HStack(spacing: 3) {
                    Image(systemName: "film").font(.system(size: 11, weight: .semibold))
                    if let p = job.progress {
                        Text("%\(Int((max(0, min(1, p)) * 100).rounded()))")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    } else {
                        LayerSpinner(color: NSColor(settings.accentColor)).frame(width: 11, height: 11)
                    }
                }
                .foregroundStyle(settings.accentColor)
                .lineLimit(1)
            } else if export.finishedAt != nil {
                Image(systemName: export.lastFinishedSucceeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(export.lastFinishedSucceeded ? Palette.ok : Palette.crit)
            }
        case "ctxExportTime":
            if let r = export.job?.remaining {
                IconText(symbol: "hourglass", text: WingLayout.remainingText(r), color: .white.opacity(0.92))
            }
        case "ctxRAM":
            IconText(symbol: "exclamationmark.triangle.fill",
                     text: "RAM %\(Int((system.memoryFraction * 100).rounded()))", color: Palette.warn)
        case "ctxDisk":
            IconText(symbol: "internaldrive.fill",
                     text: "\(max(0, system.diskFreeBytes) / 1_000_000_000) GB", color: Palette.crit)
        case "ctxClip":
            IconText(symbol: "doc.on.clipboard", text: "\(clipboard.unseenCount)", color: .white.opacity(0.92))
        case "ctxBell":
            IconText(symbol: "bell.fill", text: "\(notifications.unreadCount)", color: .white.opacity(0.92))
        case "ctxBattery":
            if let p = battery.percent {
                let f = Double(p) / 100
                IconText(symbol: battery.symbol, text: "\(p)",
                         color: battery.isCharging ? Palette.ok : settings.level(1 - f, warnAt: 0.85))
            }
        default:
            EmptyView()
        }
    }

    /// Göstergenin yanına mini grafik ekler (ayar açık ve biçim uygunsa). Sol kanatta sayıdan sonra,
    /// sağ kanatta simgeden önce.
    @ViewBuilder private func sparked<V: View>(_ id: String, color: Color, @ViewBuilder _ content: () -> V) -> some View {
        let style = settings.indicatorStyle
        if WingLayout.hasSpark(id, style: style, enabled: settings.showSparklines) {
            let chart = SparkCell(id: id, color: color, history: SparkHistory.shared)
                .frame(width: (WingLayout.sparkWidth * scale).rounded(), height: 12)
            let base = WingLayout.itemWidth(id, style: style, scale: scale)
            HStack(spacing: (WingLayout.sparkExtra - WingLayout.sparkWidth) * scale) {
                if mirrored {
                    chart
                    content().frame(width: base)
                } else {
                    content().frame(width: base)
                    chart
                }
            }
        } else {
            content()
        }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "HH:mm"; return f
    }()
}

/// Kamera (yeşil) / mikrofon (turuncu) kullanımda: sağ kanadın en ucunda küçük nokta(lar).
/// Her modda, her şeyin üstünde görünür (önce gizlilik).
struct PrivacyDots: View {
    @ObservedObject var privacy: PrivacyMonitor
    static let dot: CGFloat = 5
    static let gap: CGFloat = 3
    static let trailing: CGFloat = 5

    /// Nokta sayısına göre sağ kanada eklenen genişlik
    static func extraWidth(_ count: Int) -> CGFloat {
        count == 0 ? 0 : CGFloat(count) * dot + CGFloat(count - 1) * gap + trailing + 3
    }

    var body: some View {
        HStack(spacing: Self.gap) {
            if privacy.cameraInUse { Circle().fill(Palette.ok).frame(width: Self.dot, height: Self.dot) }
            if privacy.micInUse { Circle().fill(Palette.warn).frame(width: Self.dot, height: Self.dot) }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(tooltip)
    }

    private var tooltip: String {
        let what: String
        switch (privacy.cameraInUse, privacy.micInUse) {
        case (true, true): what = "Kamera ve mikrofon kullanımda"
        case (true, false): what = "Kamera kullanımda"
        default: what = "Mikrofon kullanımda"
        }
        return privacy.likelyApps.isEmpty ? what : "\(what): \(privacy.likelyApps.joined(separator: ", "))"
    }
}

/// Simge + kısa metin (kapalı notch'ta siyah üzerinde okunur boyut)
struct IconText: View {
    var symbol: String
    var text: String
    var color: Color
    var body: some View {
        HStack(spacing: 2.5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            Text(text).font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

/// Kapalı notch göstergesi: simge+sayı / halka / sayı / çubuk / nokta.
struct Indicator: View {
    var fraction: Double
    var color: Color
    var style: String
    var symbol: String? = nil
    var pulse = false

    var body: some View {
        switch style {
        case "iconNumber":
            if let symbol {
                IconText(symbol: symbol, text: percentText, color: color)
            } else {
                number
            }
        case "number":
            number
        case "bar":
            Bar(fraction: fraction, color: color, height: 4).frame(width: 18)
        case "dot":
            Circle().fill(color).frame(width: 8, height: 8)
        default:
            Ring(fraction: fraction, color: color, pulse: pulse).frame(width: 14, height: 14)
        }
    }

    private var percentText: String { "\(Int((max(0, min(1, fraction)) * 100).rounded()))" }

    private var number: some View {
        Text(percentText)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

// MARK: - Kayan müzik başlığı

/// Kapalı notch'ta "Başlık · Sanatçı". Sığmıyorsa yavaşça (≈25 pt/sn) ileri-geri kayar, uçlarda 1,5 sn bekler.
/// Tek bir doğrusal ofset animasyonu; görev görünüm ekrandayken ve parça çalarken yaşar
/// (notch açılınca / göz atma gelince görünüm kalkar, görev iptal olur). Sığan metinde hiç animasyon yok.
struct MusicTitleMarquee: View {
    let text: String
    /// true: sanatçı gibi ikincil metin (soluk)
    let secondary: Bool
    let natural: CGFloat
    let box: CGFloat
    let playing: Bool

    var body: some View {
        // Core Animation ile kayar (bkz. LayerAnimations.swift)
        LayerMarquee(text: text,
                     font: secondary ? WingLayout.artistFont : WingLayout.titleFont,
                     color: secondary ? NSColor.white.withAlphaComponent(0.6) : .white,
                     natural: natural, box: box, playing: playing, alignTrailing: secondary)
            .frame(width: box, height: 16)
            .id(text)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.25), value: text)
    }
}
