import SwiftUI
import AppKit
import QuartzCore
import Combine
import CoveSystem

// Kapalı notch zenginleştirmeleri: göstergelerin yanında mini grafikler ve alt kenarda ışık çizgisi.
// İkisi de yalnız veri değişince yeniden çizilir; sürekli animasyon (isteğe bağlı nefes) Core Animation'da akar.

// MARK: - Geçmiş (halka tampon)

/// CPU ve RAM'in son ≈60 sn'si: SystemMonitor her yayın yaptığında bir nokta eklenir (en çok 30).
/// Kendi zamanlayıcısı yok; notch katmanında tek örnek yaşar (önizleme de aynısını okur).
@MainActor
final class SparkHistory: ObservableObject {
    static let shared = SparkHistory()
    static let capacity = 30

    @Published private(set) var cpu: [Double] = []
    @Published private(set) var ram: [Double] = []
    private var bag = Set<AnyCancellable>()

    func start(system: SystemMonitor) {
        guard bag.isEmpty else { return }
        system.$cpuFraction
            .drop(while: { $0 == 0 })   // ilk okuma öncesi 0
            .sink { [weak self] v in MainActor.assumeIsolated { self?.pushCPU(v) } }
            .store(in: &bag)
        system.$memoryUsedBytes
            .drop(while: { $0 == 0 })
            .sink { [weak self, weak system] bytes in
                MainActor.assumeIsolated {
                    let total = system?.memoryTotalBytes ?? 0
                    guard total > 0 else { return }
                    self?.pushRAM(Double(bytes) / Double(total))
                }
            }
            .store(in: &bag)
    }

    private func pushCPU(_ v: Double) {
        var a = cpu; a.append(v)
        if a.count > Self.capacity { a.removeFirst(a.count - Self.capacity) }
        cpu = a
    }

    private func pushRAM(_ v: Double) {
        var a = ram; a.append(v)
        if a.count > Self.capacity { a.removeFirst(a.count - Self.capacity) }
        ram = a
    }
}

// MARK: - Mini grafik

/// 34×12 çizgi grafik: 1,4 pt yuvarlak çizgi + altında %18 dolgu. Animasyon yok.
struct Sparkline: View {
    /// 0…1 aralığına getirilmiş değerler
    var values: [Double]
    var color: Color

    var body: some View {
        ZStack {
            SparkShape(values: values, closed: true).fill(color.opacity(0.18))
            SparkShape(values: values, closed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        .transaction { $0.animation = nil }
    }

    /// Değerleri çizim aralığına getirir: en küçük/en büyük arası (en az 0,08 aralık; düz CPU çizgisi titremesin).
    static func normalize(_ v: [Double]) -> [Double] {
        guard let mn = v.min(), let mx = v.max() else { return [] }
        let span = max(mx - mn, 0.08)
        let lo = max(0, min((mn + mx) / 2 - span / 2, 1 - span))
        return v.map { min(1, max(0, ($0 - lo) / span)) }
    }
}

private struct SparkShape: Shape {
    var values: [Double]
    var closed: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count >= 2 else {
            // Veri yok: ince taban çizgisi
            if !closed {
                p.move(to: CGPoint(x: rect.minX, y: rect.maxY - 1))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 1))
            }
            return p
        }
        let inset: CGFloat = 1   // çizgi kalınlığı kırpılmasın
        let h = rect.height - inset * 2
        let step = rect.width / CGFloat(values.count - 1)
        func pt(_ i: Int) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(i) * step, y: rect.minY + inset + h * (1 - CGFloat(values[i])))
        }
        p.move(to: pt(0))
        for i in 1..<values.count { p.addLine(to: pt(i)) }
        if closed {
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
        return p
    }
}

/// Bir göstergenin mini grafiği; yalnız kendi verisini gözler (kanat görünümü yeniden çizilmez).
struct SparkCell: View {
    let id: String
    let color: Color
    @ObservedObject var history: SparkHistory

    var body: some View {
        Sparkline(values: values, color: color)
    }

    private var values: [Double] {
        switch id {
        case "cpu": return Sparkline.normalize(history.cpu)
        case "ram": return Sparkline.normalize(history.ram)
        default: return []
        }
    }
}

// MARK: - Alt kenar ışığı

@MainActor
enum NotchGlow {
    /// Bir rengin yanındaki ikinci ton: tonu biraz kaydırılmış, biraz daha parlak
    static func companion(_ c: Color, hueShift: Double = 0.06) -> Color {
        let ns = NSColor(c).usingColorSpace(.deviceRGB) ?? .systemPurple
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var nh = Double(h) + hueShift
        if nh > 1 { nh -= 1 }
        return Color(hue: nh, saturation: Double(s), brightness: min(1, Double(b) * 1.08 + 0.04))
    }

    /// Işık renk çifti: RAM eşiği aşıldıysa kehribar, yoksa ortam rengi.
    static func colors(base: Color, ram: Double, settings: Settings) -> (Color, Color) {
        if ram >= settings.ramWarn {
            return (Palette.warn, companion(Palette.warn, hueShift: 0.03))
        }
        return (base, companion(base))
    }

    /// Önizleme için ortam rengi (notch'taki NotchAmbience mantığının durağan hali)
    static func previewBase(_ settings: Settings) -> Color {
        if settings.notchTint == "black" || settings.notchTint == "accent" || settings.idleTint == "accent" {
            return settings.accentColor
        }
        let t = NotchAmbience.timeOfDay()
        return Color(hue: t.h, saturation: min(0.8, t.s + 0.1), brightness: 0.85)
    }
}

/// Kapalı notch'un alt kenarındaki ışık çizgisi; renk verisini burada okur (kanatlar yeniden çizilmez).
struct NotchGlowLine: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var ambience: NotchAmbience
    @ObservedObject var settings: Settings

    var body: some View {
        let (c1, c2) = NotchGlow.colors(base: base, ram: system.memoryFraction, settings: settings)
        LayerGlowLine(color: NSColor(c1), color2: NSColor(c2), breathing: settings.glowBreathing)
            .allowsHitTesting(false)
    }

    /// Müzik çalarken kapak vurgusu, değilse ortam tonu (günün saati / vurgu), siyah tonda vurgu rengi
    private var base: Color {
        if let c = ambience.coverAccent { return c }
        if ambience.tint != .black { return ambience.glow }
        return settings.accentColor
    }
}

/// Çizgi + altında yumuşak parıltı. Renk değişimi 0,6 sn'lik tek seferlik geçiş; nefes (isteğe bağlı)
/// render sunucusunda akan bir opaklık animasyonu.
struct LayerGlowLine: NSViewRepresentable {
    var color: NSColor
    var color2: NSColor
    var breathing: Bool

    func makeNSView(context: Context) -> GlowLineNSView { GlowLineNSView() }
    func updateNSView(_ v: GlowLineNSView, context: Context) { v.update(color: color, color2: color2, breathing: breathing) }
}

final class GlowLineNSView: NSView {
    private let root = CALayer()
    private let line = CAGradientLayer()
    private let glow = CAGradientLayer()
    private let glowMask = CAGradientLayer()
    private var colors: [CGColor] = []
    private var isBreathing = false
    static let lineHeight: CGFloat = 2
    static let glowHeight: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(root)
        for g in [line, glow] {
            g.startPoint = CGPoint(x: 0, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 0.5)
            g.locations = [0, 0.22, 0.78, 1]
        }
        line.cornerRadius = Self.lineHeight / 2
        glow.opacity = 0.55
        // Parıltı: dikeyde çizgide yoğun, yukarı doğru sönen maske (bulanıklık filtresi gerekmez)
        glowMask.startPoint = CGPoint(x: 0.5, y: 0)
        glowMask.endPoint = CGPoint(x: 0.5, y: 1)
        glowMask.colors = [NSColor.black.withAlphaComponent(0.5).cgColor, NSColor.black.cgColor,
                           NSColor.black.withAlphaComponent(0.25).cgColor, NSColor.clear.cgColor]
        glowMask.locations = [0, 0.3, 0.6, 1]
        glow.mask = glowMask
        root.addSublayer(glow)
        root.addSublayer(line)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        root.frame = bounds
        line.frame = CGRect(x: 0, y: 1, width: bounds.width, height: Self.lineHeight)
        glow.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, Self.glowHeight + 2))
        glowMask.frame = glow.bounds
        CATransaction.commit()
    }

    func update(color: NSColor, color2: NSColor, breathing: Bool) {
        let c1 = color.usingColorSpace(.deviceRGB) ?? color
        let c2 = color2.usingColorSpace(.deviceRGB) ?? color2
        let new = [c1.withAlphaComponent(0).cgColor, c1.cgColor, c2.cgColor, c2.withAlphaComponent(0).cgColor]
        if new != colors {
            let first = colors.isEmpty
            colors = new
            CATransaction.begin(); CATransaction.setDisableActions(true)
            if !first {
                for g in [line, glow] {
                    let a = CABasicAnimation(keyPath: "colors")
                    a.fromValue = g.presentation()?.colors ?? g.colors
                    a.toValue = new
                    a.duration = 0.6
                    a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    g.add(a, forKey: "colors")
                }
            }
            line.colors = new
            glow.colors = new
            CATransaction.commit()
        }
        guard breathing != isBreathing else { return }
        isBreathing = breathing
        root.removeAnimation(forKey: "breathe")
        guard breathing else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1.0
        a.toValue = 0.6
        a.duration = 3
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        root.add(a, forKey: "breathe")
    }
}
