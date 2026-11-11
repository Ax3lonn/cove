import SwiftUI
import AppKit

// MARK: - Tema

enum CPTheme {
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> Color {
        Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }
    /// Cam görünümünde arka planın üstüne binen ince koyu ton
    static let veil = Color.black.opacity(0.30)
    static let groupFill = Color.white.opacity(0.045)
    static let groupBorder = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.07)
    static let caption = Color.white.opacity(0.55)
    static let rowFont = Font.system(size: 13)
}

// MARK: - Seçenekler

enum CPAccent {
    static let all: [(id: String, label: String)] = [
        ("green", "Yeşil"), ("purple", "Mor"), ("coral", "Mercan"), ("blue", "Mavi"),
        ("pink", "Pembe"), ("amber", "Kehribar"), ("white", "Beyaz"),
    ]

    static func label(_ id: String) -> String { all.first { $0.id == id }?.label ?? id }

    /// Notch'taki `Settings.accentColor` ile aynı eşleme.
    static func color(_ id: String) -> Color {
        switch id {
        case "green": return Palette.ok
        case "coral": return Color(red: 0xD8/255, green: 0x5A/255, blue: 0x30/255)
        case "blue": return Color(red: 0x37/255, green: 0x8A/255, blue: 0xDD/255)
        case "pink": return Color(red: 0xD4/255, green: 0x53/255, blue: 0x7E/255)
        case "amber": return Palette.warn
        case "white": return .white
        default: return Palette.export
        }
    }
}

enum CPWingItem {
    static let all = ["cpu", "ram", "disk", "swap", "battery", "weather", "event", "time", "music", "export"]
    /// Döngü modunda gösterilebilecek öğeler
    static let cyclable = ["time", "weather", "event", "battery", "cpu", "ram", "disk"]
    /// Açık notch ana sekme kartları
    static let homeCards = ["cpu", "ram", "disk", "swap", "battery", "weather"]

    static func label(_ id: String) -> String {
        switch id {
        case "cpu": return "CPU"
        case "ram": return "RAM"
        case "disk": return "Disk"
        case "swap": return "Swap"
        case "music": return "Müzik"
        case "export": return "Export"
        case "battery": return "Pil"
        case "weather": return "Hava durumu"
        case "event": return "Sıradaki etkinlik"
        case "time": return "Saat"
        default: return id
        }
    }

    static func short(_ id: String) -> String {
        switch id {
        case "weather": return "Hava"
        case "event": return "Etkinlik"
        default: return label(id)
        }
    }

    static func symbol(_ id: String) -> String {
        switch id {
        case "cpu": return "cpu"
        case "ram": return "memorychip"
        case "disk": return "internaldrive"
        case "swap": return "arrow.left.arrow.right"
        case "music": return "music.note"
        case "export": return "square.and.arrow.up"
        case "battery": return "battery.75"
        case "weather": return "cloud.sun"
        case "event": return "calendar"
        case "time": return "clock"
        default: return "questionmark"
        }
    }
}

enum CPSection {
    static func label(_ id: String) -> String {
        switch id {
        case "music": return "Müzik"
        case "system": return "Sistem"
        default: return id
        }
    }
}

enum CPFormat {
    static func percent(_ f: Double?) -> String {
        guard let f else { return "—" }
        return "%\(Int((f * 100).rounded()))"
    }

    static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    /// "12,5" ya da "12.5" girişini sayıya çevirir.
    static func number(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".")
        return t.isEmpty ? nil : Double(t)
    }

    static func decimal(_ v: Double, digits: Int = 2) -> String {
        String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",")
    }

    static func matches(_ text: String, _ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR")) != nil
    }
}

enum CPLinks {
    static func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
    static let automation = "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
    static let fullDisk = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
}

// MARK: - Grafikler

/// Doluluk çubuğu.
struct CPMeter: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(color)
                    .frame(width: g.size.width * max(0, min(1, fraction)))
                    .animation(.easeOut(duration: 0.4), value: fraction)
            }
        }
        .frame(height: height)
    }
}

/// Basit sütun grafiği.
struct CPBarChart: View {
    var values: [Double]
    var color: Color
    var height: CGFloat = 60
    var body: some View {
        let maxV = max(values.max() ?? 0, 0.0001)
        GeometryReader { g in
            let n = max(values.count, 1)
            let w = g.size.width / CGFloat(n)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    Rectangle()
                        .fill(v > 0 ? color : Color.white.opacity(0.08))
                        .frame(width: max(1, w - 2), height: max(1.5, g.size.height * CGFloat(v / maxV)))
                        .frame(width: w, alignment: .bottom)
                }
            }
            .frame(height: g.size.height, alignment: .bottom)
        }
        .frame(height: height)
    }
}

/// 0...1 değerli çizgi grafiği (CPU/RAM geçmişi).
struct CPLineChart: View {
    var series: [(values: [Double], color: Color)]
    var capacity: Int
    var height: CGFloat = 60
    var body: some View {
        GeometryReader { g in
            ZStack {
                ForEach([0.25, 0.5, 0.75], id: \.self) { y in
                    Path { p in
                        let yy = g.size.height * (1 - y)
                        p.move(to: CGPoint(x: 0, y: yy)); p.addLine(to: CGPoint(x: g.size.width, y: yy))
                    }
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                }
                ForEach(Array(series.enumerated()), id: \.offset) { _, s in
                    Path { p in
                        let step = g.size.width / CGFloat(max(capacity - 1, 1))
                        let start = capacity - s.values.count
                        for (i, v) in s.values.enumerated() {
                            let pt = CGPoint(x: CGFloat(start + i) * step,
                                             y: g.size.height * (1 - CGFloat(max(0, min(1, v)))))
                            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                        }
                    }
                    .stroke(s.color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Bölüm ve satırlar

/// Grup içindeki satırların arasına ince çizgi koyan düzen.
struct CPRowStack: _VariadicView_UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let lastID = children.last?.id
        VStack(alignment: .leading, spacing: 0) {
            ForEach(children) { child in
                child
                if child.id != lastID {
                    Rectangle().fill(CPTheme.hairline).frame(height: 1)
                }
            }
        }
    }
}

/// Ayar bölümü: küçük başlık, isteğe bağlı açıklama ve "Varsayılana dön", altında satır grubu.
/// Kimliği başlığıdır; arama sonucundan buraya kaydırılır.
struct CPGroup<Content: View>: View {
    var title: String
    var description: String? = nil
    var onReset: (() -> Void)? = nil
    /// true: içerik satırlara bölünmez, serbest dizilir
    var freeform: Bool = false
    @ViewBuilder var content: Content
    @Environment(\.cpHighlight) private var highlight

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(CPTheme.caption)
                Spacer(minLength: 8)
                if let onReset {
                    CPLinkButton(title: "Varsayılana dön", action: onReset)
                }
            }
            .padding(.horizontal, 4)
            if let description {
                Text(description).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            Group {
                if freeform {
                    VStack(alignment: .leading, spacing: 10) { content }
                        .padding(.vertical, 10)
                } else {
                    _VariadicView.Tree(CPRowStack()) { content }
                }
            }
            .font(CPTheme.rowFont)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CPTheme.groupFill))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(highlight == title ? Color.accentColor.opacity(0.9) : CPTheme.groupBorder,
                                  lineWidth: highlight == title ? 1.5 : 1)
            )
            .animation(.easeOut(duration: 0.3), value: highlight)
        }
        .id(title)
    }
}

/// Bağlantı görünümlü küçük düğme (sekme rengiyle).
struct CPLinkButton: View {
    var title: String
    var action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tint)
                .underline(hover.value)
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

/// Satır: solda başlık (ve isteğe bağlı alt yazı), sağda denetim.
struct CPRow<Trailing: View>: View {
    var title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension CPRow where Trailing == Text {
    /// Salt okunur değer satırı.
    init(_ title: String, value: String) {
        self.title = title
        self.subtitle = nil
        self.trailing = Text(value).foregroundStyle(.secondary)
    }
}

/// Anahtar satırı; renk sekmenin `.tint` değerinden gelir.
struct CPToggleRow: View {
    var title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    init(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
    }

    var body: some View {
        CPRow(title: title, subtitle: subtitle) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

/// Segmentli seçici satırı.
struct CPPickerRow<V: Hashable>: View {
    var title: String
    var subtitle: String? = nil
    @Binding var selection: V
    var options: [(V, String)]
    var menu = false

    var body: some View {
        CPRow(title: title, subtitle: subtitle) {
            Picker(title, selection: $selection) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in Text(o.1).tag(o.0) }
            }
            .labelsHidden()
            .modifier(CPPickerStyle(menu: menu))
            .fixedSize()
        }
    }
}

private struct CPPickerStyle: ViewModifier {
    var menu: Bool
    func body(content: Content) -> some View {
        if menu { content.pickerStyle(.menu) } else { content.pickerStyle(.segmented) }
    }
}

/// Değeri sağda gösteren kaydırıcı satırı.
struct CPSliderRow: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String
    var valueWidth: CGFloat = 52

    var body: some View {
        CPRow(title: title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: step)
                    .controlSize(.small)
                    .frame(minWidth: 110, maxWidth: 180)
                Text(format(value))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: valueWidth, alignment: .trailing)
            }
        }
    }
}

/// Yüzde etiketli kaydırıcı satırı.
struct CPPercentSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0.5...0.95
    var step: Double = 0.05
    var body: some View {
        CPSliderRow(title: title, value: $value, range: range, step: step,
                    format: { CPFormat.percent($0) }, valueWidth: 42)
    }
}

/// Saniye etiketli kaydırıcı satırı.
struct CPSecondsSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double = 0.05
    var body: some View {
        CPSliderRow(title: title, value: $value, range: range, step: step,
                    format: { CPFormat.decimal($0) + " sn" }, valueWidth: 58)
    }
}

/// Bilgi/ipucu kutusu.
struct CPInfoBox<Content: View>: View {
    var tint: Color = .blue
    var symbol: String = "info.circle.fill"
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 8) { content }
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint.opacity(0.4), lineWidth: 1))
        .padding(.vertical, 8)
    }
}

extension CPInfoBox where Content == Text {
    init(_ text: String, tint: Color = .blue, symbol: String = "info.circle.fill") {
        self.tint = tint
        self.symbol = symbol
        self.content = Text(text)
    }
}

/// Küçük durum kapsülü.
struct CPStatusCapsule: View {
    var text: String
    var symbol: String
    var color: Color

    init(_ text: String, symbol: String, color: Color) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    init(ok: Bool, okText: String, badText: String) {
        self.init(ok ? okText : badText,
                  symbol: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                  color: ok ? Palette.ok : Palette.warn)
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(text).font(.system(size: 11, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
        .fixedSize()
    }
}

/// İzin/durum satırı.
struct CPStatusRow: View {
    var title: String
    var ok: Bool
    var okText: String
    var badText: String
    var body: some View {
        CPRow(title: title) {
            CPStatusCapsule(ok: ok, okText: okText, badText: badText)
        }
    }
}

/// Seçilebilir çipler (ör. döngü öğeleri, ana sekme kartları). Seçim sırası korunur.
struct CPChipPicker: View {
    var options: [String]
    @Binding var selection: [String]
    var label: (String) -> String = CPWingItem.short
    var symbol: (String) -> String = CPWingItem.symbol
    var limit: Int? = nil

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(options, id: \.self) { id in
                let index = selection.firstIndex(of: id)
                Button {
                    if let index { selection.remove(at: index) }
                    else if limit.map({ selection.count < $0 }) ?? true { selection.append(id) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: symbol(id)).font(.system(size: 10.5, weight: .semibold))
                        Text(label(id)).font(.system(size: 11.5)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let index {
                            Text("\(index + 1)").font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(.tint)
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 26)
                    .foregroundStyle(index != nil ? Color.white : Color.secondary)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(index != nil ? Color.white.opacity(0.14) : Color.white.opacity(0.04)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(CPWingItem.label(id))
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Vurgu ortamı

private struct CPHighlightKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// Arama sonucundan gelinen bölümün başlığı (kısa süre vurgulanır)
    var cpHighlight: String? {
        get { self[CPHighlightKey.self] }
        set { self[CPHighlightKey.self] = newValue }
    }
}

// MARK: - Cam arka plan

/// macOS'un pencere arkası bulanıklığı.
struct CPGlass: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Masaüstü resmini küçültülmüş olarak, ana iş parçacığı dışında yükler.
@MainActor
final class CPWallpaper: ObservableObject {
    static let shared = CPWallpaper()
    @Published private(set) var image: NSImage?
    private var loadedURL: URL?

    func load() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen), url != loadedURL else { return }
        loadedURL = url
        Task.detached(priority: .utility) {
            let img = CPWallpaper.thumbnail(url)
            await MainActor.run { CPWallpaper.shared.image = img }
        }
    }

    nonisolated private static func thumbnail(_ url: URL) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
