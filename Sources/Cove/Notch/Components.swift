import SwiftUI

enum Palette {
    static let ok = Color(red: 0x1D/255, green: 0x9E/255, blue: 0x75/255)
    static let warn = Color(red: 0xEF/255, green: 0x9F/255, blue: 0x27/255)
    static let crit = Color(red: 0xE2/255, green: 0x4B/255, blue: 0x4A/255)
    static let export = Color(red: 0x7F/255, green: 0x77/255, blue: 0xDD/255)
    static let track = Color.white.opacity(0.16)
    static let dim = Color.white.opacity(0.62)

    /// Doluluk oranına göre durum rengi. `warnAt` kullanıcı eşiği.
    static func level(_ f: Double, warnAt: Double = 0.85) -> Color {
        if f >= warnAt { return crit }
        if f >= warnAt - 0.15 { return warn }
        return ok
    }
}

/// Halka gösterge. Kapalı notch'ta yalnız halka, açık notch'ta ortasında sayı.
struct Ring: View {
    var fraction: Double
    var color: Color
    var lineWidth: CGFloat = 2.6
    var label: String? = nil
    var labelColor: Color = .white
    var pulse = false

    @StateObject private var pulsing = Box(false)

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.5), value: fraction)
            if let label {
                Text(label).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(labelColor)
            }
        }
        .scaleEffect(pulsing.value ? 1.25 : 1)
        .onChange(of: pulse) { _, on in
            guard on else { return }
            withAnimation(.easeInOut(duration: 0.35).repeatCount(5, autoreverses: true)) { pulsing.value = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { pulsing.value = false }
        }
    }
}

struct Bar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 5
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(color).frame(width: g.size.width * max(0, min(1, fraction)))
                    .animation(.easeOut(duration: 0.5), value: fraction)
            }
        }
        .frame(height: height)
    }
}

struct SectionTitle: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.dim)
    }
}

/// Ses dalgası gibi oynayan üç çubuk (müzik çalarken kapalı notch'ta).
struct EqualizerIcon: View {
    var playing: Bool
    var color: Color = .white.opacity(0.9)
    var body: some View {
        // Core Animation ile çizilir (bkz. LayerAnimations.swift): ana iş parçacığına yük bindirmez
        LayerEqualizer(playing: playing, color: NSColor(color))
            .frame(width: 12, height: 12)
    }
}

extension TimeInterval {
    /// "1 sa 48 dk" / "9 dk"
    var trDuration: String {
        let m = Int(self / 60)
        if m >= 60 { return "\(m / 60) sa \(m % 60) dk" }
        return "\(max(1, m)) dk"
    }
}

/// Command Line Tools'ta SwiftUI'nin @State makrosu çalışmıyor; yerel görünüm durumu için küçük kutu.
final class Box<T>: ObservableObject {
    @Published var value: T
    init(_ v: T) { value = v }
}

// MARK: - Notch şekli

/// Ekranın üst kenarına yapışık notch gövdesi. Üst kenar tam genişlikte; iki üst köşede içe kıvrık
/// "omuz" (topRadius), yanlar omuz kadar içeriden iner, alt köşeler bottomRadius yayı.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let b = max(0, min(bottomRadius, (rect.width - 2 * t) / 2, rect.height - t))
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        var p = Path()
        p.move(to: CGPoint(x: minX, y: minY))
        p.addQuadCurve(to: CGPoint(x: minX + t, y: minY + t), control: CGPoint(x: minX + t, y: minY))
        p.addArc(tangent1End: CGPoint(x: minX + t, y: maxY), tangent2End: CGPoint(x: maxX - t, y: maxY), radius: b)
        p.addArc(tangent1End: CGPoint(x: maxX - t, y: maxY), tangent2End: CGPoint(x: maxX - t, y: minY + t), radius: b)
        p.addLine(to: CGPoint(x: maxX - t, y: minY + t))
        p.addQuadCurve(to: CGPoint(x: maxX, y: minY), control: CGPoint(x: maxX - t, y: minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Hareket

enum NotchMotion {
    /// Ayardaki animasyon hızına göre yay "response" çarpanı
    static func scale(_ speed: String) -> Double {
        switch speed {
        case "slow": return 1.4
        case "fast": return 0.7
        default: return 1
        }
    }
    static func expand(_ speed: String) -> Animation { .spring(response: 0.40 * scale(speed), dampingFraction: 0.55) }
    static func collapse(_ speed: String) -> Animation { .spring(response: 0.30 * scale(speed), dampingFraction: 0.98) }
    static func tab(_ speed: String) -> Animation { .spring(response: 0.40 * scale(speed), dampingFraction: 0.95) }
    static let breathe = Animation.spring(response: 0.25, dampingFraction: 0.55)
}

/// "Odak çekme": bulanık + saydam + hafif küçük halden keskine. Kimlik durumunda bulanıklık 0;
/// yani bulanıklık yalnız geçiş sırasında hesaplanır.
struct FocusPull: ViewModifier {
    var blur: CGFloat
    var opacity: Double
    var scale: CGFloat
    var anchor: UnitPoint = .top

    static let identity = FocusPull(blur: 0, opacity: 1, scale: 1)
    static let identityCenter = FocusPull(blur: 0, opacity: 1, scale: 1, anchor: .center)

    func body(content: Content) -> some View {
        content
            .blur(radius: blur)
            .opacity(opacity)
            .scaleEffect(scale, anchor: anchor)
    }
}

extension AnyTransition {
    /// Açık notch içeriği: girişte bulanıktan keskine (0,6 sn), çıkışta hızlı sönme.
    static var notchContent: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: FocusPull(blur: 20, opacity: 0, scale: 0.96), identity: .identity)
                .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6)),
            removal: .modifier(active: FocusPull(blur: 10, opacity: 0, scale: 1), identity: .identity)
                .animation(.easeOut(duration: 0.18))
        )
    }
    /// Sekme değişimi: en fazla 12 bulanıklık; animasyonu çağıran taraf verir.
    static var tabFocus: AnyTransition {
        .modifier(active: FocusPull(blur: 12, opacity: 0, scale: 0.98), identity: .identity)
    }
    /// Yeni kapak: 0,55'ten büyür, bulanıktan netleşir.
    static var artworkIn: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: FocusPull(blur: 12, opacity: 0, scale: 0.55, anchor: .center), identity: .identityCenter)
                .animation(.spring(response: 0.42, dampingFraction: 0.66).delay(0.12)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }
}

// MARK: - Düğme stili

/// Notch içi düğme: üzerine gelince 1,1 büyür, arkasında beyaz %13 yuvarlak karo belirir.
struct NotchButtonStyle: ButtonStyle {
    var padding: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View {
        NotchButtonBody(configuration: configuration, padding: padding)
    }
}

private struct NotchButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let padding: CGFloat
    @StateObject private var hover = Box(false)

    var body: some View {
        configuration.label
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.13))
                    .scaleEffect(hover.value ? 1 : 0.82)
                    .opacity(hover.value ? 1 : 0)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .scaleEffect(hover.value ? 1.1 : 1)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .onHover { h in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { hover.value = h }
            }
    }
}

extension TimeInterval {
    /// "3:07"
    var mmss: String {
        let s = max(0, Int(self.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}


/// Açık notch yazı ölçeği (Kontrol paneli › Notch › Açık notch boyutu). Görünümler açılışta okur.
enum NotchScale {
    nonisolated(unsafe) static var text: CGFloat = 1.15
}
