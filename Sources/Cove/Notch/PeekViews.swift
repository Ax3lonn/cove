import SwiftUI
import CoveExtras
import CoveDevices
import CoveControls
import CoveNotify
import AppKit

// MARK: - Cihaz ve pil yardımcıları

extension ConnectedDevice {
    /// Cihaz türüne (AirPods için ada) göre SF Symbol
    var symbol: String {
        switch kind {
        case .headphones:
            let n = name.lowercased()
            if n.contains("airpods pro") { return "airpodspro" }
            if n.contains("airpods max") { return "airpodsmax" }
            if n.contains("airpods") { return "airpods" }
            return "headphones"
        case .mouse: return "magicmouse"
        case .keyboard: return "keyboard"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .speaker: return "hifispeaker"
        case .gamepad: return "gamecontroller"
        case .phone: return "iphone"
        case .mac: return "laptopcomputer"
        case .other: return "antenna.radiowaves.left.and.right"
        }
    }

    var kindLabel: String {
        switch kind {
        case .headphones: return "Kulaklık"
        case .mouse: return "Fare"
        case .keyboard: return "Klavye"
        case .trackpad: return "İzleme dörtgeni"
        case .speaker: return "Hoparlör"
        case .gamepad: return "Oyun kumandası"
        case .phone: return "Telefon"
        case .mac: return "Mac"
        case .other: return "Cihaz"
        }
    }

    /// Tek sayı olarak pil: genel değer, yoksa kulaklıkların düşüğü, yoksa kutu
    var mainBattery: Int? {
        battery ?? [batteryLeft, batteryRight].compactMap { $0 }.min() ?? batteryCase
    }

    /// "S 78 · Ş 80 · K 40" (AirPods) ya da "%82"; bilgi yoksa nil
    var batteryText: String? {
        if batteryLeft != nil || batteryRight != nil {
            var parts: [String] = []
            if let l = batteryLeft { parts.append("S \(l)") }
            if let r = batteryRight { parts.append("Ş \(r)") }
            if let c = batteryCase { parts.append("K \(c)") }
            return parts.joined(separator: " · ")
        }
        if let b = battery { return "%\(b)" }
        if let c = batteryCase { return "K \(c)" }
        return nil
    }
}

enum BatteryGlyph {
    /// battery.100/75/50/25/0; şarjdayken battery.100.bolt
    static func symbol(_ p: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch p {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
    static func color(_ p: Int, charging: Bool) -> Color {
        if charging { return Palette.ok }
        if p <= 10 { return Palette.crit }
        if p <= 20 { return Palette.warn }
        return .white.opacity(0.92)
    }
}

enum HUDGlyph {
    static func symbol(_ e: HUDEvent) -> String {
        switch e.kind {
        case .volume:
            if e.muted || e.value <= 0.001 { return "speaker.slash.fill" }
            if e.value < 0.34 { return "speaker.wave.1.fill" }
            if e.value < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .brightness:
            return e.value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        }
    }
}

// MARK: - Göz atma görünümü

/// Kapalı ile açık arası geçici durum: cihaz bildirimi ya da ses/parlaklık göstergesi.
struct PeekView: View {
    let peek: NotchPeek
    let state: AppState
    @ObservedObject var model: NotchModel

    var body: some View {
        Group {
            switch peek {
            case .device(let e): DevicePeek(event: e, model: model)
            case .hud(let e): HUDPeek(event: e, model: model)
            case .notification(let n): NotificationPeek(note: n, model: model)
            case .screenshot(let e): ScreenshotPeek(event: e, state: state, model: model)
            case .note: QuickNotePeek(draft: model.noteDraft, notes: state.quickNotes, model: model)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if case .note = peek { return }
            if case .screenshot = peek { return }
            if case .notification(let n) = peek { state.notifications.open(n); return }
            if state.settings.openMode == "click" { model.onTap() }
        }
    }
}

/// Cihaz bağlandı/ayrıldı: solda simge + ad, sağda pil ya da durum.
private struct DevicePeek: View {
    let event: DeviceEvent
    @ObservedObject var model: NotchModel

    var body: some View {
        let d = event.device
        let wing = model.devicePeekWing
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: d.symbol).font(.system(size: 12, weight: .semibold))
                Text(d.name.isEmpty ? d.kindLabel : d.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail)
            }
            .foregroundStyle(.white.opacity(event.connected ? 0.95 : 0.45))
            .padding(.leading, 6)
            .frame(width: wing, alignment: .leading)

            Color.clear.frame(width: model.notchWidth)

            right(d)
                .padding(.trailing, 6)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: model.notchHeight)
        .padding(.horizontal, model.collapsedShoulder)
    }

    @ViewBuilder private func right(_ d: ConnectedDevice) -> some View {
        if !event.connected {
            Text("Ayrıldı").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.dim)
        } else if let p = d.mainBattery {
            IconText(symbol: BatteryGlyph.symbol(p, charging: d.isCharging), text: "%\(p)",
                     color: BatteryGlyph.color(p, charging: d.isCharging))
        } else {
            Text("Bağlandı").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
        }
    }
}

/// Ses/parlaklık: çentiğin altındaki şeritte simge, ince çubuk ve sayı.
private struct HUDPeek: View {
    let event: HUDEvent
    @ObservedObject var model: NotchModel

    var body: some View {
        let v = max(0, min(1, event.value))
        let dimmed = event.kind == .volume && event.muted
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchHeight)
            HStack(spacing: 10) {
                Image(systemName: HUDGlyph.symbol(event))
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 20)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.track)
                        Capsule().fill(Color.white.opacity(dimmed ? 0.35 : 0.95))
                            .frame(width: g.size.width * v)
                            .animation(.easeOut(duration: 0.12), value: v)
                    }
                }
                .frame(height: 5)
                Text("\(Int((v * 100).rounded()))")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    .frame(width: 26, alignment: .trailing)
            }
            .foregroundStyle(.white.opacity(dimmed ? 0.55 : 0.95))
            .padding(.horizontal, 16 + model.collapsedShoulder)
            .frame(height: NotchModel.hudStrip - 2)
            Spacer(minLength: 0)
        }
    }
}


/// Bildirim: uygulama simgesi, gönderen · uygulama, ilk satır. Tıklayınca uygulama açılır.
private struct NotificationPeek: View {
    let note: MirroredNotification
    @ObservedObject var model: NotchModel

    private var icon: NSImage? {
        guard let id = note.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchHeight)
            HStack(spacing: 10) {
                Group {
                    if let icon { Image(nsImage: icon).resizable().interpolation(.high) }
                    else { Image(systemName: "bell.fill").font(.system(size: 16)).foregroundStyle(.white) }
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(note.title.isEmpty ? note.appName : "\(note.title) · \(note.appName)")
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text("şimdi").font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.5))
                    }
                    if !note.body.isEmpty {
                        Text(note.body).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.75)).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 18)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
    }
}

/// Ekran görüntüsü rafa eklendi: solda küçük resim (sürükle · çift tık aç), ortada metin, sağda AirDrop ve Sil.
private struct ScreenshotPeek: View {
    let event: ScreenshotEvent
    let state: AppState
    @ObservedObject var model: NotchModel
    @StateObject private var thumb = Box<NSImage?>(nil)

    private static let blue = Color(red: 0x37/255, green: 0x8A/255, blue: 0xDD/255)

    var body: some View {
        let url = event.url
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchHeight)
            HStack(spacing: 10) {
                ZStack {
                    if let img = thumb.value {
                        Image(nsImage: img).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "photo").font(.system(size: 16)).foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    ShelfTileInteraction(
                        url: url,
                        onOpen: { ShelfActions.open(url) },
                        onHover: { _ in },
                        onDrag: { began in model.onPeekDrag(began) },
                        menu: { _ in NSMenu() })
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ekran görüntüsü rafa eklendi")
                        .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text("sürükle · çift tık aç")
                        .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                capsule("AirDrop", fill: Self.blue) {
                    ShelfActions.airDrop([url])
                    model.onDismissPeek()
                }
                capsule("Sil", fill: Color.white.opacity(0.16)) {
                    if state.screenshots.trash(url) { model.onDismissPeek() } else { NSSound.beep() }
                }
            }
            .padding(.horizontal, 18)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .task(id: url.path) { thumb.value = await ShelfThumbnails.image(for: url, points: 40) }
    }

    private func capsule(_ title: String, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Beyin'e hızlı not

/// Hızlı not taslağı: yazılan metin ve sonuç (denetleyici yazar, görünüm okur)
@MainActor
final class QuickNoteDraft: ObservableObject {
    @Published var text = ""
    @Published var saved = false
    @Published var error: String?
    /// Görünüm alanı odaklasın diye her açılışta artar
    @Published var focusToken = 0
    var submit: () -> Void = {}
}

/// ⌥N ya da kalem düğmesi: notch aşağı uzar, tek satırlık alan odakta. Enter kaydeder, Esc vazgeçer.
private struct QuickNotePeek: View {
    @ObservedObject var draft: QuickNoteDraft
    @ObservedObject var notes: QuickNoteStore
    @ObservedObject var model: NotchModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchHeight)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    if draft.saved {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ok)
                        Text("Beyin'e eklendi").fontWeight(.semibold)
                        Spacer(minLength: 0)
                    } else {
                        Image(systemName: "square.and.pencil").foregroundStyle(Color.white.opacity(0.62))
                        TextField("Beyin'e not…", text: $draft.text)
                            .textFieldStyle(.plain)
                            .focused($focused)
                            .onSubmit { draft.submit() }
                    }
                }
                .font(.system(size: 13))
                .frame(height: 30)
                .padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
                .transition(.opacity)
                if let e = draft.error, !draft.saved {
                    Text(e).font(.system(size: 11)).foregroundStyle(Palette.warn).lineLimit(1)
                }
                ForEach(Array(notes.recent.prefix(2).enumerated()), id: \.offset) { _, n in
                    Text(n).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1).truncationMode(.tail)
                        .padding(.horizontal, 10)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
        .onAppear { focusSoon() }
        .onChange(of: draft.focusToken) { _, _ in focusSoon() }
    }

    /// Pencere anahtar olduktan sonra odakla (aynı turda odak tutmayabilir)
    private func focusSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }
}
