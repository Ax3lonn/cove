import SwiftUI
import AppKit
import QuartzCore

// Sürekli dönen küçük animasyonlar (ses dalgası, kayan şarkı adı) Core Animation ile çizilir:
// SwiftUI animasyonu her karede bütün notch penceresinin düzenini yeniden hesaplıyordu
// (müzik çalarken ana iş parçacığında ~%15-20 CPU). CA animasyonları render sunucusunda akar,
// ana iş parçacığına yük bindirmez.

// MARK: - Ses dalgası

struct LayerEqualizer: NSViewRepresentable {
    var playing: Bool
    var color: NSColor

    func makeNSView(context: Context) -> EqualizerNSView { EqualizerNSView() }
    func updateNSView(_ v: EqualizerNSView, context: Context) { v.update(playing: playing, color: color) }
}

final class EqualizerNSView: NSView {
    private var bars: [CALayer] = []
    private var isPlaying: Bool?
    private static let barCount = 3
    private static let barWidth: CGFloat = 2.2
    private static let gap: CGFloat = 1.5
    private static let minH: CGFloat = 3, maxH: CGFloat = 11

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<Self.barCount {
            let b = CALayer()
            b.cornerRadius = Self.barWidth / 2
            b.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer?.addSublayer(b)
            bars.append(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 12, height: 12) }

    override func layout() {
        super.layout()
        let total = CGFloat(Self.barCount) * Self.barWidth + CGFloat(Self.barCount - 1) * Self.gap
        var x = (bounds.width - total) / 2
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for b in bars {
            b.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: Self.minH)
            b.position = CGPoint(x: x + Self.barWidth / 2, y: bounds.midY)
            x += Self.barWidth + Self.gap
        }
        CATransaction.commit()
    }

    func update(playing: Bool, color: NSColor) {
        for b in bars { b.backgroundColor = color.cgColor }
        guard playing != isPlaying else { return }
        isPlaying = playing
        for (i, b) in bars.enumerated() {
            b.removeAllAnimations()
            guard playing else { continue }
            let a = CABasicAnimation(keyPath: "bounds.size.height")
            a.fromValue = Self.minH + CGFloat(i)
            a.toValue = Self.maxH - CGFloat(i)
            a.duration = [0.42, 0.31, 0.53][i % 3]
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.beginTime = CACurrentMediaTime() + Double(i) * 0.09
            b.add(a, forKey: "eq")
        }
    }
}

// MARK: - Kayan metin

struct LayerMarquee: NSViewRepresentable {
    var text: String
    var font: NSFont
    var color: NSColor
    /// Metnin doğal genişliği ve ayrılan kutu
    var natural: CGFloat
    var box: CGFloat
    var playing: Bool
    var alignTrailing: Bool = false

    func makeNSView(context: Context) -> MarqueeNSView { MarqueeNSView() }
    func updateNSView(_ v: MarqueeNSView, context: Context) {
        v.update(text: text, font: font, color: color, natural: natural, box: box, playing: playing, trailing: alignTrailing)
    }
}

final class MarqueeNSView: NSView {
    private let textLayer = CATextLayer()
    private let fadeMask = CAGradientLayer()
    private var key = ""
    private static let speed: CGFloat = 25         // pt/sn
    private static let pause: CFTimeInterval = 1.5 // uçlarda bekleme
    private static let fade: CGFloat = 8

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        textLayer.truncationMode = .none
        textLayer.isWrapped = false
        layer?.addSublayer(textLayer)
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private var state: (text: String, font: NSFont, color: NSColor, natural: CGFloat, box: CGFloat, playing: Bool, trailing: Bool)?

    func update(text: String, font: NSFont, color: NSColor, natural: CGFloat, box: CGFloat, playing: Bool, trailing: Bool) {
        state = (text, font, color, natural, box, playing, trailing)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let s = state else { return }
        let overflow = s.natural > s.box + 0.5
        let newKey = "\(s.text)|\(Int(s.natural))|\(Int(bounds.width))|\(s.playing)|\(overflow)"
        let h = ceil(s.font.ascender - s.font.descender + 2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        textLayer.string = NSAttributedString(string: s.text, attributes: [.font: s.font, .foregroundColor: s.color])
        let pad = overflow ? Self.fade : 0
        let x0: CGFloat = overflow ? pad : (s.trailing ? bounds.width - s.natural : 0)
        textLayer.frame = CGRect(x: x0, y: (bounds.height - h) / 2, width: s.natural, height: h)
        if overflow {
            fadeMask.frame = bounds
            let e = NSNumber(value: Double(Self.fade / max(bounds.width, 1)))
            fadeMask.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fadeMask.locations = [0, e, NSNumber(value: 1 - e.doubleValue), 1]
            layer?.mask = fadeMask
        } else {
            layer?.mask = nil
        }
        CATransaction.commit()

        guard newKey != key else { return }
        key = newKey
        textLayer.removeAnimation(forKey: "marquee")
        guard overflow, s.playing else { return }
        let distance = s.natural + Self.fade * 2 - bounds.width
        guard distance > 0 else { return }
        let travel = CFTimeInterval(distance / Self.speed)
        let total = Self.pause * 2 + travel * 2
        let a = CAKeyframeAnimation(keyPath: "position.x")
        let start = textLayer.position.x
        a.values = [start, start, start - distance, start - distance, start]
        a.keyTimes = [0, NSNumber(value: Self.pause / total), NSNumber(value: (Self.pause + travel) / total),
                      NSNumber(value: (Self.pause * 2 + travel) / total), 1]
        a.duration = total
        a.repeatCount = .infinity
        a.calculationMode = .linear
        textLayer.add(a, forKey: "marquee")
    }
}

// MARK: - Dönen gösterge

/// Küçük dönen yay (ilerlemesi bilinmeyen export). Dönüş render sunucusunda akar.
struct LayerSpinner: NSViewRepresentable {
    var color: NSColor

    func makeNSView(context: Context) -> SpinnerNSView { SpinnerNSView() }
    func updateNSView(_ v: SpinnerNSView, context: Context) { v.update(color: color) }
}

final class SpinnerNSView: NSView {
    private let arc = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        arc.fillColor = nil
        arc.lineWidth = 1.8
        arc.lineCap = .round
        arc.strokeStart = 0
        arc.strokeEnd = 0.7
        arc.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer?.addSublayer(arc)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 11, height: 11) }

    override func layout() {
        super.layout()
        let d = min(bounds.width, bounds.height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        arc.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        arc.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: d, height: d).insetBy(dx: 1, dy: 1), transform: nil)
        CATransaction.commit()
        if arc.animation(forKey: "spin") == nil {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = -2 * Double.pi
            a.duration = 0.9
            a.repeatCount = .infinity
            arc.add(a, forKey: "spin")
        }
    }

    func update(color: NSColor) { arc.strokeColor = color.cgColor }
}
