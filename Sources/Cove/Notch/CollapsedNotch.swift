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

    /// Bir öğenin kapalı notch'taki sabit genişliği.
    /// Genişlikler 11,5 pt yazıyla ölçüldü; dar kalınca metin "22:…" diye kesiliyordu.
    static func baseWidth(_ id: String) -> CGFloat {
        switch id {
        case "artwork": return 20
        case "music": return 16
        case "weather": return 46
        case "time": return 44
        // Bağlama göre kapalı notch öğeleri
        case "ctxExport": return 48
        case "ctxExportTime": return 54
        case "ctxRAM": return 72
        case "ctxDisk": return 60
        case "ctxClip", "ctxBell", "ctxShelf": return 36
        case "ctxBattery": return 46
        default: return 30
        }
    }

    /// Öğe listesinin kanat genişliği; boşsa 0. `slot`: müzik başlığı kutusunun genişliği.
    /// `scale`: kapalı kanat çarpanı; sabit öğe genişliklerini ve aralıkları ölçekler (müzik başlığı/yuva hariç)
    static func wingWidth(_ ids: [String], slot: CGFloat? = nil, scale: CGFloat = 1) -> CGFloat {
        var widths = ids.map { itemWidth($0, scale: scale) }
        if let slot { widths.append(slot) }
        guard !widths.isEmpty else { return 0 }
        return (widths.reduce(0, +) + spacing * scale * CGFloat(widths.count - 1) + padding).rounded()
    }

    /// Çarpan uygulanmış öğe genişliği (görünüm ve denetleyici aynı değeri kullanır)
    static func itemWidth(_ id: String, scale: CGFloat) -> CGFloat {
        let w = baseWidth(id)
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

    /// Export göstergesi görünür mü: iş sürüyor ya da yeni bitti (10 sn)
    static func exportVisible(state: AppState, now: Date) -> Bool {
        let s = state.settings
        guard s.exportMode else { return false }
        if state.export.job != nil { return true }
        if s.exportFinishFlash, let at = state.export.finishedAt { return now.timeIntervalSince(at) < 10 }
        return false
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
        // Raf: yeni pano/bildirimin arkasında; hava ve pil gibi sürekli bilgilerin önünde
        // (en sona konursa dizüstünde pil hep bulunduğundan hiç görünmezdi)
        if state.settings.shelfEnabled, !state.shelf.items.isEmpty { return ["ctxShelf"] }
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
            WingView(items: model.leftItems, titleWidth: model.musicTitleWidth, scale: model.wingScale,
                     state: state, battery: model.battery, ambience: model.ambience)
                .frame(width: wing)
            Color.clear.frame(width: model.notchWidth)
            HStack(spacing: 0) {
                WingView(items: model.rightItems, titleWidth: model.musicArtistWidth, scale: model.wingScale,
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
        .padding(.horizontal, model.collapsedShoulder)
        // Görünen siyahın tamamı tıklanabilir (omuzlar dahil; dış dolgu RootView'da)
        .contentShape(Rectangle())
        .onTapGesture { if settings.openMode == "click" { model.onTap() } }
    }
}

/// Bir kanattaki göstergeler, denetleyicinin hesapladığı sırayla.
struct WingView: View {
    let items: [String]
    let titleWidth: CGFloat
    let scale: CGFloat
    let state: AppState
    @ObservedObject var system: SystemMonitor
    @ObservedObject var player: NowPlayingService
    @ObservedObject var export: ExportMonitorService
    @ObservedObject var weather: WeatherService
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var settings: Settings
    @ObservedObject var ambience: NotchAmbience
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var notifications: NotificationMirror
    @ObservedObject var shelf: ShelfStore

    init(items: [String], titleWidth: CGFloat, scale: CGFloat = 1,
         state: AppState, battery: BatteryMonitor, ambience: NotchAmbience) {
        self.items = items; self.titleWidth = titleWidth
        self.scale = scale
        self.ambience = ambience
        self.state = state
        system = state.system; player = state.nowPlaying
        export = state.export; weather = state.weather
        self.battery = battery; settings = state.settings
        clipboard = state.clipboard; notifications = state.notifications
        shelf = state.shelf
    }

    var body: some View {
        HStack(spacing: WingLayout.spacing * scale) {
            ForEach(items, id: \.self) { id in
                item(id).frame(width: (id == "musicTitle" || id == "musicArtist") ? titleWidth
                               : WingLayout.itemWidth(id, scale: scale))
            }
        }
    }

    @ViewBuilder private func item(_ id: String) -> some View {
        switch id {
        case "weather":
            if let w = weather.current {
                IconText(symbol: w.sfSymbol, text: settings.temperature(w.temperatureC), color: .white.opacity(0.92))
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
                IconText(symbol: "square.and.arrow.up",
                         text: "\(Int((max(0, min(1, job.progress ?? 0.25)) * 100).rounded()))",
                         color: settings.accentColor)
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
        case "ctxShelf":
            IconText(symbol: "tray.full", text: "\(shelf.items.count)", color: .white.opacity(0.92))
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
