import AppKit
import SwiftUI
import Combine
import CoveMedia

/// Açık notch'un arka plan rengi ve "son çalan" hafızası.
/// Kapak rengi parça başına bir kez, ana iş parçacığı dışında hesaplanır ve önbelleğe alınır.
/// Kendi zamanlayıcısı yok: yalnız parça/ayar değişince ve notch açılınca yeniden hesaplar.
@MainActor
final class NotchAmbience: ObservableObject {
    /// Arka plan tonu (siyah = renksiz)
    @Published private(set) var tint: Color = .black
    /// Aynı tonun parlak hali: kapak gölgesi ve ince vurgular için
    @Published private(set) var glow: Color = .black.opacity(0.5)
    /// Müzik çalmıyor (ya da parça yok): Ana sekmede "Şimdi" kartı gösterilir
    @Published private(set) var isIdle = true
    /// Son çalan parçanın başlığı (notch katmanında hatırlanır)
    @Published private(set) var lastTitle: String?
    /// Kapaktan türetilmiş parlak renk (kapalı notch'taki ses dalgası için); kapak tonu yoksa nil
    @Published private(set) var coverAccent: Color?

    private weak var state: AppState?
    private var bag = Set<AnyCancellable>()
    private var cache: [String: HSB] = [:]
    private var currentKey = ""
    private var pendingKey: String?
    private var appliedTint: HSB?
    private var appliedFromCover = false

    struct HSB: Equatable, Sendable {
        var h: Double, s: Double, b: Double
        var color: Color { Color(hue: h, saturation: s, brightness: b) }
        /// Beyaz yazı okunur kalsın: parlaklık 0,22–0,38, doygunluk ≤ 0,75
        var readable: HSB { HSB(h: h, s: min(0.75, s), b: min(0.38, max(0.22, b))) }
    }

    func start(state: AppState, expanded: AnyPublisher<Bool, Never>) {
        self.state = state
        state.nowPlaying.$track
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &bag)
        state.settings.objectWillChange
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &bag)
        // Açılınca günün saatini tazele (saat dilimi kapalıyken değişmiş olabilir)
        expanded.removeDuplicates().filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &bag)
        refresh()
    }

    /// Ayarlardaki kaynaklara göre süzülmüş, çalan parça
    private func playingTrack() -> NowPlayingTrack? {
        guard let state, let t = state.nowPlaying.track, state.settings.showMusic,
              state.settings.allows(t), t.isPlaying else { return nil }
        return t
    }

    func refresh() {
        guard let state else { return }
        let settings = state.settings
        let track = playingTrack()
        if let t = track, lastTitle != t.title { lastTitle = t.title }
        let idle = track == nil
        if isIdle != idle { isIdle = idle }

        switch settings.notchTint {
        case "black":
            apply(nil)
        case "accent":
            apply(Self.hsb(of: settings.accentColor).readable)
        default:
            if let t = track {
                coverTint(for: t)
            } else if settings.idleTint == "accent" {
                apply(Self.hsb(of: settings.accentColor).readable)
            } else {
                apply(Self.timeOfDay())
            }
        }
    }

    private func coverTint(for t: NowPlayingTrack) {
        guard let img = t.artwork else {
            // Kapak henüz gelmedi: vurgu rengine yakın, kısık bir ton
            currentKey = ""
            apply(Self.hsb(of: state?.settings.accentColor ?? .purple).readable)
            return
        }
        let key = "\(t.appName)|\(t.title)|\(t.artist)|\(ObjectIdentifier(img).hashValue)"
        if let c = cache[key] { currentKey = key; apply(c, fromCover: true); return }
        guard pendingKey != key else { return }
        pendingKey = key
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let box = CGImageBox(image: cg)
        Task.detached(priority: .utility) { [weak self] in
            let c = NotchAmbience.dominant(box.image)
            await self?.finish(key: key, color: c)
        }
    }

    private func finish(key: String, color c: HSB) {
        if cache.count > 64 { cache.removeAll() }
        cache[key] = c
        if pendingKey == key { pendingKey = nil }
        // Bu arada parça değişmediyse uygula
        if let now = playingTrack(), let a = now.artwork,
           "\(now.appName)|\(now.title)|\(now.artist)|\(ObjectIdentifier(a).hashValue)" == key,
           state?.settings.notchTint == "cover" {
            currentKey = key
            apply(c, fromCover: true)
        }
    }

    private func apply(_ c: HSB?, fromCover: Bool = false) {
        guard c != appliedTint || fromCover != appliedFromCover else { return }
        appliedTint = c
        appliedFromCover = fromCover
        withAnimation(.easeInOut(duration: 0.8)) {
            coverAccent = fromCover ? c.map { Color(hue: $0.h, saturation: min(0.65, $0.s), brightness: 0.95) } : nil
            tint = c?.color ?? .black
            glow = c.map { Color(hue: $0.h, saturation: min(0.8, $0.s + 0.1), brightness: 0.85) } ?? .black.opacity(0.5)
        }
    }

    // MARK: Renk hesapları

    static func hsb(of color: Color) -> HSB {
        let ns = NSColor(color).usingColorSpace(.deviceRGB) ?? .systemPurple
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return HSB(h: Double(h), s: Double(s), b: Double(b) * 0.45)
    }

    /// Günün saatine göre ton: sabah amber, gündüz mavi, akşam mor, gece lacivert
    static func timeOfDay(_ date: Date = Date()) -> HSB {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 6..<11: return HSB(h: 0.07, s: 0.72, b: 0.34)
        case 11..<17: return HSB(h: 0.59, s: 0.66, b: 0.34)
        case 17..<21: return HSB(h: 0.84, s: 0.58, b: 0.31)
        default: return HSB(h: 0.63, s: 0.72, b: 0.22)
        }
    }

    /// Kapağı 24×24'e küçültüp canlı piksellere ağırlık veren ortalama renk.
    /// Gri/çok koyu/çok açık pikseller az sayılır; sonuç biraz doygunlaştırılıp okunur aralığa kısılır.
    nonisolated static func dominant(_ image: CGImage) -> HSB {
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let ok: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return HSB(h: 0.75, s: 0.4, b: 0.3) }
        var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0
        var ar = 0.0, ag = 0.0, ab = 0.0
        for i in 0..<(n * n) {
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            ar += r; ag += g; ab += b
            let mx = max(r, g, b), mn = min(r, g, b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let lum = mx
            let mid = (lum > 0.12 && lum < 0.97) ? 1.0 : 0.08
            let w = (sat * sat + 0.015) * mid
            sr += r * w; sg += g * w; sb += b * w; sw += w
        }
        let count = Double(n * n)
        var (r, g, b) = sw > 0.0001 ? (sr / sw, sg / sw, sb / sw) : (ar / count, ag / count, ab / count)
        r = min(1, max(0, r)); g = min(1, max(0, g)); b = min(1, max(0, b))
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        let s = mx > 0 ? d / mx : 0
        // Doygunluğu biraz artır; gri kapaklar gri kalsın
        let boosted = s < 0.08 ? s : min(0.75, s * 1.25 + 0.05)
        return HSB(h: h, s: boosted, b: mx * 0.42).readable
    }
}

/// CGImage'ı ayrı iş parçacığına taşımak için (CGImage değişmez ve iş parçacığı güvenli).
private struct CGImageBox: @unchecked Sendable { let image: CGImage }

// MARK: - Arka plan ve kart stili

/// Açık notch arka planı: kamera şeridi siyah, altında tona geçen dikey degrade.
struct NotchBackdrop: View {
    @ObservedObject var ambience: NotchAmbience
    var notchHeight: CGFloat
    var height: CGFloat
    var active: Bool

    var body: some View {
        let h = max(1, height)
        let start = min(0.9, notchHeight / h)
        let full = min(0.95, max(start + 0.05, (notchHeight + 34) / h))
        ZStack {
            Color.black
            ambience.tint
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: start),
                        .init(color: .black, location: full),
                        .init(color: .black, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                )
                .opacity(active ? 1 : 0)
            // Alt kenara doğru hafif derinlik
            LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .center, endPoint: .bottom)
                .opacity(active ? 1 : 0)
        }
    }
}

/// Kart dolgusu (beyaz opaklığı); notch kökünde ayardaki `cardOpacity` ile verilir.
private struct NotchCardOpacityKey: EnvironmentKey {
    static let defaultValue: Double = 0.10
}

extension EnvironmentValues {
    var notchCardOpacity: Double {
        get { self[NotchCardOpacityKey.self] }
        set { self[NotchCardOpacityKey.self] = newValue }
    }
}

/// Açık notch kartı: yuvarlak 18, beyaz dolgu (ayardan, varsayılan %10), sert kenar yok.
struct NotchCard: ViewModifier {
    var padding: CGFloat = 12
    var radius: CGFloat = 18
    @Environment(\.notchCardOpacity) private var opacity

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.white.opacity(opacity))
            )
    }
}

extension View {
    func notchCard(padding: CGFloat = 12, radius: CGFloat = 18) -> some View {
        modifier(NotchCard(padding: padding, radius: radius))
    }
}

/// Kapsül çip: beyaz %10 dolgu, 11,5 pt.
struct NotchChip<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 4) { content }
            .font(.system(size: 11.5 * NotchScale.text))
            .foregroundStyle(Color.white.opacity(0.82))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 24 * min(1.2, NotchScale.text))
            .background(Capsule().fill(Color.white.opacity(0.10)))
    }
}
