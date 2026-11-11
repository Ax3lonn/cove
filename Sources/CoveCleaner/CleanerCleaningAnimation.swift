import SwiftUI
import AppKit

// "Temizleniyor" animasyonu (~1,5 sn, onaydan sonra bir kez oynar).
// Seçili öğeler (ya da en büyük ≤6 tanesinin çipleri) halkanın altındaki çöp kutusuna uçar,
// halkadaki amber yay boşalır, ortadaki sayı sıfıra iner, sonunda yeşil "kazandın" kapsülü çıkar.
// Gerçek taşıma paralel yürür; animasyon yalnız görseldir. Sonsuz tekrar eden animasyon yok.

final class CleaningAnimState: ObservableObject {
    struct Chip: Identifiable {
        let id: Int
        let name: String
        let size: String
        let color: Color
        let start: CGPoint
    }

    enum Outcome: Equatable {
        case success(Int64)
        case partial(moved: Int64, skipped: Int)
    }

    @Published var active = false
    @Published var chips: [Chip] = []
    @Published var launched: Set<Int> = []
    @Published var landed = 0
    @Published var counter: Double = 0
    @Published var drain: Double = 1
    @Published var outcome: Outcome?
    @Published var capsuleScale: CGFloat = 0
    /// Taşınan öğelerin URL'leri (kartlardaki satırları soluklaştırmak için).
    @Published var flyingURLs: Set<URL> = []

    private(set) var arcFraction: Double = 0
    private(set) var target: CGPoint = .zero
    private(set) var reduceMotion = false
    private var total: Int64 = 0
    private var animDone = false
    private var result: (moved: Int64, skipped: Int)?
    private var token = 0

    /// Animasyonu başlatır. `frames`: adlandırılmış koordinat alanındaki kart/satır/çöp çerçeveleri.
    func start(items: [CleanItem], categoryOf: [URL: String], frames: [String: CGRect], ringTotal: Int64) {
        token += 1
        let current = token
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        total = items.reduce(0) { $0 + $1.bytes }
        animDone = false
        result = nil
        outcome = nil
        capsuleScale = 0
        launched = []
        landed = 0
        arcFraction = ringTotal > 0 ? min(max(Double(total) / Double(ringTotal), 0.04), 1) : 0.04
        let trash = frames["trash"] ?? .zero
        target = CGPoint(x: trash.midX, y: trash.midY)
        chips = reduceMotion ? [] : Self.makeChips(items: items, categoryOf: categoryOf, frames: frames)
        counter = Double(total)
        drain = 1
        withAnimation(.easeInOut(duration: 0.2)) {
            active = true
            flyingURLs = Set(items.map(\.url))
        }

        if reduceMotion {
            after(0.1, current) { withAnimation(.easeInOut(duration: 0.35)) { self.counter = 0 } }
            after(0.5, current) { self.animDone = true; self.tryFinish() }
            return
        }

        after(0.02, current) {
            withAnimation(.easeIn(duration: 1.3)) {
                self.counter = 0
                self.drain = 0
            }
        }
        let flight = 0.5
        for chip in chips {
            let delay = 0.05 + 0.13 * Double(chip.id)
            after(delay, current) { withAnimation(.easeIn(duration: flight)) { _ = self.launched.insert(chip.id) } }
            after(delay + flight - 0.05, current) { self.landed += 1 }
        }
        let lastLanding = 0.05 + 0.13 * Double(max(chips.count - 1, 0)) + flight
        after(max(1.4, lastLanding + 0.1), current) { self.animDone = true; self.tryFinish() }
    }

    /// Gerçek taşıma bitti (yeniden taramadan önce çağrılır).
    func trashFinished(moved: Int64, skipped: Int) {
        guard active, result == nil else { return }
        result = (moved, skipped)
        tryFinish()
    }

    private func tryFinish() {
        guard active, animDone, outcome == nil, let r = result else { return }
        let current = token
        let success = r.skipped == 0 && r.moved > 0
        if !success { counter = Double(r.moved) }
        outcome = success ? .success(r.moved) : .partial(moved: r.moved, skipped: r.skipped)
        NSHapticFeedbackManager.defaultPerformer.perform(success ? .levelChange : .generic, performanceTime: .now)
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.25)) { capsuleScale = 1 }
        } else {
            withAnimation(.easeOut(duration: 0.18)) { capsuleScale = 1.15 }
            after(0.18, current) { withAnimation(.easeInOut(duration: 0.14)) { self.capsuleScale = 1 } }
        }
        after(success ? 1.8 : 3.2, current) {
            withAnimation(.easeInOut(duration: 0.3)) {
                self.active = false
                self.outcome = nil
                self.capsuleScale = 0
                self.flyingURLs = []
            }
            self.chips = []
            self.launched = []
        }
    }

    private func after(_ seconds: Double, _ current: Int, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            guard self.token == current else { return }
            work()
        }
    }

    /// En büyük ≤6 öğe için çip; başlangıç noktası görünür satırı, yoksa kategori kartı.
    private static func makeChips(items: [CleanItem], categoryOf: [URL: String], frames: [String: CGRect]) -> [Chip] {
        let root = frames["root"] ?? .zero
        func visible(_ r: CGRect) -> Bool { r.height > 0 && r.midY > root.minY + 10 && r.midY < root.maxY - 10 }
        var perCategory: [String: Int] = [:]
        return items.sorted { $0.bytes > $1.bytes }.prefix(6).enumerated().map { index, item in
            let cat = categoryOf[item.url] ?? ""
            let start: CGPoint
            if let row = frames["item:" + item.url.path], visible(row) {
                start = CGPoint(x: row.midX, y: row.midY)
            } else if let card = frames["cat:" + cat], visible(card) {
                let k = perCategory[cat, default: 0]
                perCategory[cat] = k + 1
                start = CGPoint(x: card.maxX - 130, y: card.midY + CGFloat(k) * 5)
            } else {
                start = CGPoint(x: root.maxX - 200, y: root.midY)
            }
            return Chip(id: index, name: item.name, size: CleanerPalette.size(item.bytes),
                        color: CleanerPalette.color(cat), start: start)
        }
    }
}

// MARK: - Çerçeve toplama

struct CleanerFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Görünümün çerçevesini temizlik penceresinin koordinat alanında bildirir.
    func cleanerFrame(_ key: String) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: CleanerFrameKey.self,
                                   value: [key: geo.frame(in: .named(CleaningSpace.name))])
        })
    }
}

enum CleaningSpace { static let name = "cleanerRoot" }

// MARK: - Görünümler

/// Uçan çipler katmanı (dokunmaları engellemez).
struct CleaningFlightLayer: View {
    @ObservedObject var anim: CleaningAnimState
    var body: some View {
        ZStack {
            ForEach(anim.chips) { chip in
                let flying = anim.launched.contains(chip.id)
                HStack(spacing: 6) {
                    Circle().fill(chip.color).frame(width: 7, height: 7)
                    Text(chip.name).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(chip.size).font(.system(size: 11, design: .rounded).monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: 200)
                .background(Capsule().fill(Color(hex: 0x24232A)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                .fixedSize()
                .scaleEffect(flying ? 0.2 : 1)
                .rotationEffect(.degrees(flying ? -25 : 0))
                .opacity(flying ? 0 : 1)
                .position(flying ? anim.target : chip.start)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

/// Halkadaki boşalan amber "seçili" yayı.
struct CleaningDrainArc: View {
    @ObservedObject var anim: CleaningAnimState
    var lineWidth: CGFloat = 20
    var body: some View {
        if anim.active && !anim.reduceMotion {
            Circle()
                .trim(from: 0, to: anim.arcFraction * anim.drain)
                .stroke(CleanerPalette.amber, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .shadow(color: CleanerPalette.amber.opacity(0.6), radius: 6)
                .transition(.opacity)
        }
    }
}

/// Sıfıra sayan bayt göstergesi (her karede yeniden biçimlenir; yalnız animasyon sürerken).
struct CountingBytes: View, Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(CleanerPalette.size(Int64(max(value, 0).rounded())))
    }
}

/// Halka ile Temizle düğmesi arasındaki çöp kutusu; çip indikçe sallanır.
struct CleaningTrashIcon: View {
    @ObservedObject var anim: CleaningAnimState
    var body: some View {
        Image(systemName: anim.outcome == nil ? "trash.fill" : "trash")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(CleanerPalette.amber)
            .keyframeAnimator(initialValue: 0.0, trigger: anim.landed) { content, angle in
                content.rotationEffect(.degrees(angle), anchor: .bottom)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(8, duration: 0.06)
                    CubicKeyframe(-8, duration: 0.09)
                    CubicKeyframe(5, duration: 0.07)
                    CubicKeyframe(0, duration: 0.07)
                }
            }
            .opacity(anim.active ? 1 : 0)
    }
}

/// Sonuç kapsülü: yeşil "✓ X kazandın" ya da amber kısmi sonuç notu.
struct CleaningResultCapsule: View {
    @ObservedObject var anim: CleaningAnimState
    var body: some View {
        if let outcome = anim.outcome {
            let (icon, text, color): (String, String, Color) = {
                switch outcome {
                case .success(let moved):
                    return ("checkmark", "\(CleanerEngine.format(moved)) kazandın", Color(hex: 0x1D9E75))
                case .partial(let moved, let skipped):
                    let head = moved > 0 ? "\(CleanerEngine.format(moved)) taşındı" : "Hiçbir şey taşınamadı"
                    return ("exclamationmark.triangle.fill", head + (skipped > 0 ? " · \(skipped) öğe atlandı" : ""), CleanerPalette.amber)
                }
            }()
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(text).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Capsule().fill(color))
            .shadow(color: color.opacity(0.45), radius: 10, y: 3)
            .scaleEffect(anim.reduceMotion ? 1 : anim.capsuleScale)
            .opacity(anim.reduceMotion ? Double(anim.capsuleScale) : 1)
            .allowsHitTesting(false)
        }
    }
}
