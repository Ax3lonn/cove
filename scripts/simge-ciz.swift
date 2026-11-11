// Cove uygulama simgesi ("A · Koy"): 1024×1024 PNG çizer. Kullanım: swift scripts/simge-ciz.swift <çıktı.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
// SVG koordinatlarıyla çalış (y aşağı)
ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1)

func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 0xff) / 255, green: CGFloat((h >> 8) & 0xff) / 255, blue: CGFloat(h & 0xff) / 255, alpha: a)
}

// Zemin: macOS simge ızgarası (824 kare, 100 pay), sürekli köşe
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
// Hafif gölge
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: rgb(0x000000, 0.35))
ctx.addPath(squircle); ctx.setFillColor(rgb(0x2a2470)); ctx.fillPath()
ctx.restoreGState()
// Mor → yeşil geçiş
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0x3C3489), rgb(0x0F6E56)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 924, y: 924), options: [])
// Üstten hafif parlaklık
let shine = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xFFFFFF, 0.14), rgb(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(shine, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 520), options: [])

// Çentik
let notch = CGMutablePath()
notch.move(to: CGPoint(x: 300, y: 300))
notch.addLine(to: CGPoint(x: 724, y: 300))
notch.addQuadCurve(to: CGPoint(x: 650, y: 400), control: CGPoint(x: 724, y: 380))
notch.addLine(to: CGPoint(x: 374, y: 400))
notch.addQuadCurve(to: CGPoint(x: 300, y: 300), control: CGPoint(x: 300, y: 380))
notch.closeSubpath()
ctx.addPath(notch); ctx.setFillColor(rgb(0x000000)); ctx.fillPath()

// Dalgalar
func wave(y: CGFloat, x0: CGFloat, x1: CGFloat, amp: CGFloat, width: CGFloat, color: CGColor) {
    let p = CGMutablePath()
    let mid = (x0 + x1) / 2
    p.move(to: CGPoint(x: x0, y: y))
    p.addQuadCurve(to: CGPoint(x: mid, y: y), control: CGPoint(x: (x0 + mid) / 2, y: y - amp))
    p.addQuadCurve(to: CGPoint(x: x1, y: y), control: CGPoint(x: (mid + x1) / 2, y: y + amp))
    ctx.addPath(p); ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.strokePath()
}
wave(y: 650, x0: 260, x1: 764, amp: 180, width: 42, color: rgb(0x9FE1CB))
wave(y: 760, x0: 300, x1: 724, amp: 140, width: 30, color: rgb(0xCECBF6, 0.8))
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Yazıldı: \(out)")
