import SwiftUI
import AppKit
import CoveSystem
import CoveMedia
import CoveNotify

/// Önizleme durumu.
enum CPPreviewMode: String, CaseIterable {
    case closed, open, music, notification
    var title: String {
        switch self {
        case .closed: return "Kapalı"
        case .open: return "Açık"
        case .music: return "Müzik"
        case .notification: return "Bildirim"
        }
    }
}

/// Sağ sütun: mini masaüstünde canlı notch önizlemesi ve durum seçici.
struct CPPreviewPane: View {
    @ObservedObject var settings: Settings
    let state: AppState
    @ObservedObject var mode: Box<CPPreviewMode>
    var tint: Color
    @ObservedObject private var wallpaper = CPWallpaper.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Canlı önizleme").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(CPTheme.caption)
                Spacer()
                Text(summary).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(CPTheme.caption)
            }
            .padding(.horizontal, 4)

            GeometryReader { g in
                ZStack(alignment: .top) {
                    desktop(g.size)
                    menuBar
                    CPNotchMock(settings: settings, system: state.system,
                                nowPlaying: state.nowPlaying, notifications: state.notifications,
                                mode: mode.value, available: g.size.width - 20)
                        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: mode.value)
                }
                .frame(width: g.size.width, height: g.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            }
            .frame(minHeight: 230, maxHeight: 300)

            HStack(spacing: 4) {
                ForEach(CPPreviewMode.allCases, id: \.self) { m in
                    CPModeButton(title: m.title, selected: mode.value == m, tint: tint) { mode.value = m }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))

            Text("Ayar değiştikçe anında güncellenir; değerler canlı veriden gelir.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .onAppear { wallpaper.load() }
    }

    private var summary: String {
        "Köşe \(Int(settings.notchCornerRadius)) · Omuz \(Int(settings.notchShoulder)) · Kanat ×\(CPFormat.decimal(settings.collapsedWingScale))"
    }

    @ViewBuilder
    private func desktop(_ size: CGSize) -> some View {
        if let img = wallpaper.image {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height, alignment: .top)
                .blur(radius: 3)
                .overlay(Color.black.opacity(0.12))
                .clipped()
        } else {
            LinearGradient(colors: [CPTheme.rgb(0x2B, 0x3A, 0x8C), CPTheme.rgb(0x8C, 0x3B, 0x8E), CPTheme.rgb(0xE0, 0x7A, 0x5F)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var menuBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "apple.logo").font(.system(size: 9, weight: .semibold))
            Text("Finder").font(.system(size: 9, weight: .semibold))
            Spacer()
            Image(systemName: settings.menuBarIcon).font(.system(size: 9, weight: .semibold))
            Image(systemName: "wifi").font(.system(size: 9))
            Text(CPFormat.time(Date())).font(.system(size: 9).monospacedDigit())
        }
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 10)
        .frame(height: 18)
        .background(Color.black.opacity(0.18))
    }
}

private struct CPModeButton: View {
    var title: String
    var selected: Bool
    var tint: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(maxWidth: .infinity).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? tint.opacity(0.55) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Notch taklidi

/// Gerçek NotchShape ile, ayarlara göre gerçek ölçülerde çizip küçülten notch.
struct CPNotchMock: View {
    @ObservedObject var settings: Settings
    @ObservedObject var system: SystemMonitor
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var notifications: NotificationMirror
    var mode: CPPreviewMode
    var available: CGFloat

    static let cameraWidth: CGFloat = 185
    static let barHeight: CGFloat = 32

    private var design: Font.Design { settings.fontDesign == "rounded" ? .rounded : .default }

    // MARK: Ölçüler

    private func itemWidth(_ id: String) -> CGFloat {
        baseItemWidth(id) + (spark(id) ? WingLayout.sparkExtra : 0)
    }

    private func spark(_ id: String) -> Bool {
        WingLayout.hasSpark(id, style: settings.indicatorStyle, enabled: settings.showSparklines)
    }

    private func baseItemWidth(_ id: String) -> CGFloat {
        switch id {
        case "music": return 16
        case "weather", "time": return 34
        case "event": return 36
        default: break
        }
        switch settings.indicatorStyle {
        case "iconNumber": return id == "battery" ? 38 : 30
        case "number", "bar": return 22
        default: return 16
        }
    }

    private func wingWidth(_ ids: [String]) -> CGFloat {
        guard !ids.isEmpty else { return 0 }
        let w = ids.map(itemWidth).reduce(0, +) + 8 * CGFloat(ids.count - 1) + 16
        return (w * settings.collapsedWingScale).rounded()
    }

    /// Sağ kanat: döngü modunda son öğe yerine döngünün ilk öğesi (sağ kanat boşsa kanadın tamamı);
    /// yuva en geniş döngü öğesi kadar yer tutar
    private var rightIDs: [String] {
        guard settings.wingCycle else { return settings.rightWing }
        var r = settings.rightWing
        if !r.isEmpty { r.removeLast() }
        if let c = settings.cycleItems.first(where: { !settings.leftWing.contains($0) && !r.contains($0) }) { r.append(c) }
        return r
    }

    private var rightWingWidth: CGFloat {
        guard settings.wingCycle else { return wingWidth(settings.rightWing) }
        var fixed = settings.rightWing
        if !fixed.isEmpty { fixed.removeLast() }
        let slot = settings.cycleItems.map(itemWidth).max() ?? 0
        guard slot > 0 else { return wingWidth(fixed) }
        let w = fixed.map(itemWidth).reduce(0, +) + slot + 8 * CGFloat(fixed.count) + 16
        return (w * settings.collapsedWingScale).rounded()
    }

    private var collapsedWing: CGFloat { max(wingWidth(settings.leftWing), rightWingWidth) }
    private var collapsedShoulder: CGFloat { (settings.notchShoulder * 8 / 14).rounded() }

    private var expandedSize: CGSize {
        let base: CGSize
        switch settings.panelSize {
        case "compact": base = CGSize(width: 560, height: 230)
        case "wide": base = CGSize(width: 780, height: 276)
        default: base = CGSize(width: 660, height: 258)
        }
        let s = settings.notchScale
        return CGSize(width: (base.width * s).rounded(), height: (38 + (base.height - 38) * s).rounded())
    }

    private var size: CGSize {
        let collapsedW = Self.cameraWidth + collapsedWing * 2 + collapsedShoulder * 2
        switch mode {
        case .closed: return CGSize(width: collapsedW, height: Self.barHeight)
        case .notification: return CGSize(width: max(440, collapsedW), height: Self.barHeight + 50)
        case .open, .music: return expandedSize
        }
    }

    private var radii: (top: CGFloat, bottom: CGFloat) {
        let k = settings.notchCornerRadius / 36
        switch mode {
        case .closed: return (collapsedShoulder, (10 * k).rounded())
        case .notification: return (collapsedShoulder, (22 * k).rounded())
        case .open, .music: return (settings.notchShoulder, settings.notchCornerRadius)
        }
    }

    var body: some View {
        let s = size
        let k = min(0.62, max(0.2, available / max(s.width, 1)))
        let shape = NotchShape(topRadius: radii.top, bottomRadius: radii.bottom)
        ZStack(alignment: .top) {
            backdrop(height: s.height)
            content
                .padding(.horizontal, radii.top)
        }
        .frame(width: s.width, height: s.height)
        .clipShape(shape)
        .shadow(color: .black.opacity(settings.notchShadow ? (mode == .closed ? 0.35 : 0.5) : 0),
                radius: settings.notchShadow ? (mode == .closed ? 6 : 18) : 0, x: 0, y: settings.notchShadow ? 6 : 0)
        .environment(\.colorScheme, .dark)
        .scaleEffect(k, anchor: .top)
        .frame(width: s.width * k, height: s.height * k, alignment: .top)
    }

    // MARK: Arka plan

    private var tint: Color {
        switch settings.notchTint {
        case "black": return .black
        case "accent": return Self.readable(settings.accent)
        default:
            if mode == .music {
                if let t = nowPlaying.track, let art = t.artwork { return CPCoverTint.color(for: t, art) }
                return Self.readable(settings.accent)
            }
            return settings.idleTint == "accent" ? Self.readable(settings.accent) : NotchAmbience.timeOfDay().color
        }
    }

    static func readable(_ accent: String) -> Color {
        NotchAmbience.hsb(of: CPAccent.color(accent)).readable.color
    }

    @ViewBuilder
    private func backdrop(height: CGFloat) -> some View {
        if mode == .open || mode == .music {
            let start = min(0.9, Self.barHeight / height)
            let full = min(0.95, (Self.barHeight + 34) / height)
            ZStack {
                Color.black
                tint.mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .clear, location: start),
                    .init(color: .black, location: full), .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom))
                LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
            }
        } else {
            Color.black
        }
    }

    // MARK: İçerik

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .closed:
            HStack(spacing: 0) {
                wing(settings.leftWing, mirrored: false).frame(width: collapsedWing, alignment: .leading)
                Spacer(minLength: Self.cameraWidth)
                wing(rightIDs, mirrored: true).frame(width: collapsedWing, alignment: .trailing)
            }
            .frame(height: Self.barHeight)
            .overlay(alignment: .bottom) {
                if settings.glowLine { glowLine.padding(.horizontal, 18) }
            }
        case .notification:
            notification
        case .open:
            expanded { homeCards }
        case .music:
            expanded { music }
        }
    }

    private func wing(_ ids: [String], mirrored: Bool) -> some View {
        HStack(spacing: 8 * settings.collapsedWingScale) {
            ForEach(ids, id: \.self) { item($0, mirrored: mirrored) }
        }
        .padding(.horizontal, 8)
    }

    /// Alt kenar ışığı (önizlemede durağan: nefes yok)
    private var glowLine: some View {
        let (c1, c2) = NotchGlow.colors(base: NotchGlow.previewBase(settings), ram: system.memoryFraction,
                                        settings: settings)
        let g = LinearGradient(stops: [.init(color: c1.opacity(0), location: 0), .init(color: c1, location: 0.22),
                                       .init(color: c2, location: 0.78), .init(color: c2.opacity(0), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
        return ZStack(alignment: .bottom) {
            Rectangle().fill(g).frame(height: 6).blur(radius: 3).opacity(0.55)
            Capsule().fill(g).frame(height: 2).padding(.bottom, 1)
        }
        .frame(height: 9)
        .animation(.easeInOut(duration: 0.6), value: "\(c1)\(c2)")
    }

    private func fraction(_ id: String) -> Double? {
        switch id {
        case "cpu": return system.cpuFraction
        case "ram": return system.memoryFraction
        case "disk": return system.diskUsedFraction
        case "swap": return system.memoryTotalBytes == 0 ? 0 : min(1, Double(system.swapUsedBytes) / Double(system.memoryTotalBytes))
        case "battery": return 0.82
        case "export": return 0.4
        default: return nil
        }
    }

    private func color(_ id: String, _ f: Double) -> Color {
        if !settings.statusColors { return .white.opacity(0.9) }
        switch id {
        case "cpu": return Palette.level(f, warnAt: settings.cpuWarn)
        case "ram": return Palette.level(f, warnAt: settings.ramWarn)
        case "export": return Palette.export
        case "battery": return f < 0.2 ? Palette.crit : Palette.ok
        default: return Palette.level(f)
        }
    }

    @ViewBuilder
    private func item(_ id: String, mirrored: Bool = false) -> some View {
        switch id {
        case "music":
            EqualizerIcon(playing: nowPlaying.track?.isPlaying == true)
        case "weather":
            text("18°")
        case "time":
            text(CPFormat.time(Date()))
        case "event":
            text("25 dk")
        default:
            if let f = fraction(id) {
                let c = color(id, f)
                switch settings.indicatorStyle {
                case "number":
                    text("\(Int((f * 100).rounded()))", color: c)
                case "bar":
                    Bar(fraction: f, color: c, height: 4).frame(width: 22)
                case "dot":
                    Circle().fill(c).frame(width: 7, height: 7)
                case "ring":
                    Ring(fraction: f, color: c, lineWidth: 2.4).frame(width: 14, height: 14)
                default:
                    let indicator = HStack(spacing: 3) {
                        Image(systemName: CPWingItem.symbol(id)).font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(c)
                        text("\(Int((f * 100).rounded()))")
                    }
                    if spark(id) {
                        let chart = SparkCell(id: id, color: c, history: SparkHistory.shared)
                            .frame(width: WingLayout.sparkWidth, height: 12)
                        HStack(spacing: 4) {
                            if mirrored { chart; indicator } else { indicator; chart }
                        }
                    } else {
                        indicator
                    }
                }
            }
        }
    }

    private func text(_ s: String, color: Color = .white.opacity(0.9)) -> some View {
        Text(s).font(.system(size: 11, weight: .semibold, design: design)).monospacedDigit()
            .foregroundStyle(color).lineLimit(1)
    }

    // MARK: Açık

    private func expanded<C: View>(@ViewBuilder _ inner: () -> C) -> some View {
        let fs = settings.notchScale
        return VStack(alignment: .leading, spacing: 12 * fs) {
            HStack(spacing: 8) {
                ForEach(["Ana", "Müzik", "Sistem", "Bildirimler"], id: \.self) { t in
                    Text(t).font(.system(size: 11 * fs, weight: t == "Ana" ? .semibold : .medium, design: design))
                        .foregroundStyle(.white.opacity(t == "Ana" ? 1 : 0.55))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(t == "Ana" ? 0.14 : 0)))
                }
                Spacer()
                Image(systemName: "gearshape").font(.system(size: 12 * fs)).foregroundStyle(.white.opacity(0.6))
            }
            inner()
            Spacer(minLength: 0)
            if settings.showFooter {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive").font(.system(size: 10 * fs))
                    Text("\(ByteFormat.gb(system.diskFreeBytes, digits: 0)) boş").font(.system(size: 10.5 * fs, design: design))
                    Spacer()
                    Text(CPFormat.time(Date())).font(.system(size: 10.5 * fs, design: design).monospacedDigit())
                }
                .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, Self.barHeight + 6)
        .padding(.bottom, 14)
    }

    private var homeCards: some View {
        let ids = settings.homeCards.isEmpty ? ["cpu"] : settings.homeCards
        let fs = settings.notchScale
        return HStack(spacing: 10) {
            ForEach(ids, id: \.self) { id in
                VStack(alignment: .leading, spacing: 6 * fs) {
                    HStack(spacing: 4) {
                        Image(systemName: CPWingItem.symbol(id)).font(.system(size: 10 * fs, weight: .semibold))
                        Text(CPWingItem.short(id)).font(.system(size: 10.5 * fs, weight: .medium, design: design))
                    }
                    .foregroundStyle(.white.opacity(0.62))
                    Text(cardValue(id)).font(.system(size: 20 * fs, weight: .semibold, design: design)).monospacedDigit()
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                    if let f = fraction(id) {
                        Bar(fraction: f, color: color(id, f), height: 4 * fs)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(settings.cardOpacity)))
            }
        }
    }

    private func cardValue(_ id: String) -> String {
        switch id {
        case "weather": return "18°"
        default: return CPFormat.percent(fraction(id))
        }
    }

    private var music: some View {
        let fs = settings.notchScale
        let t = nowPlaying.track
        return HStack(spacing: 14) {
            Group {
                if let art = t?.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [CPAccent.color(settings.accent), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Image(systemName: "music.note").font(.system(size: 26 * fs)).foregroundStyle(.white.opacity(0.7)))
                }
            }
            .frame(width: 92 * fs, height: 92 * fs)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 5 * fs) {
                Text(t?.title ?? "Şarkı adı").font(.system(size: 15 * fs, weight: .semibold, design: design)).lineLimit(1)
                Text(t?.artist ?? "Sanatçı").font(.system(size: 12 * fs, design: design)).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
                if settings.showProgress {
                    let p: Double = {
                        guard let d = t?.duration, d > 0, let pos = t?.position else { return 0.35 }
                        return min(1, pos / d)
                    }()
                    Bar(fraction: p, color: .white.opacity(0.85), height: 4 * fs).padding(.top, 6)
                }
                HStack(spacing: 22 * fs) {
                    Image(systemName: "backward.fill")
                    Image(systemName: t?.isPlaying == false ? "play.fill" : "pause.fill").font(.system(size: 18 * fs))
                    Image(systemName: "forward.fill")
                }
                .font(.system(size: 13 * fs))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(settings.cardOpacity)))
    }

    // MARK: Bildirim

    private var notification: some View {
        let n = notifications.latest
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: [Palette.ok, CPTheme.rgb(0x15, 0x7E, 0x55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 32, height: 32)
                .overlay(Image(systemName: "message.fill").font(.system(size: 15)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(n?.appName ?? "Mesajlar").font(.system(size: 12.5, weight: .semibold, design: design)).lineLimit(1)
                Text(n?.title ?? "Akşam görüşelim mi?").font(.system(size: 11.5, design: design))
                    .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            .foregroundStyle(.white)
            Spacer()
            Text("şimdi").font(.system(size: 10.5, design: design)).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 14)
        .padding(.top, Self.barHeight + 4)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Kapak tonu önbelleği (parça başına bir kez hesaplanır).
@MainActor
enum CPCoverTint {
    private static var cache: [String: Color] = [:]

    static func color(for t: NowPlayingTrack, _ art: NSImage) -> Color {
        let key = "\(t.appName)|\(t.title)|\(ObjectIdentifier(art).hashValue)"
        if let c = cache[key] { return c }
        guard let cg = art.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .black }
        let c = NotchAmbience.dominant(cg).color
        if cache.count > 16 { cache.removeAll() }
        cache[key] = c
        return c
    }
}
