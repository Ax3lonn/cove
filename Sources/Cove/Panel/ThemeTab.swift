import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers
import CoveSystem
import CoveMedia
import CoveCleaner
import CoveExport

// MARK: - Tema kataloğu

@MainActor
enum CPThemeCatalog {
    static let presets: [(id: String, name: String, detail: String)] = [
        ("cover", "Kapaktan", "Renk çalan şarkının kapağından, müzik yokken günün saatine göre."),
        ("minimal", "Minimal", "Siyah, halka göstergeler, gölgesiz ince kanatlar."),
        ("editor", "Editör", "Export modu ve otomatik açılma; sistem bölümü önde."),
        ("night", "Gece", "Kehribar tonlar, yuvarlak yazı, kısık kartlar."),
        ("vivid", "Canlı", "Mor vurgu, kapak rengi, daha büyük açık notch."),
    ]

    static func name(_ id: String) -> String {
        if id.hasPrefix("custom:") { return String(id.dropFirst(7)) }
        return presets.first { $0.id == id }?.name ?? "Özel görünüm"
    }

    /// Saate göre tema seçicileri için tüm temalar
    static func options(_ settings: Settings) -> [(String, String)] {
        presets.map { ($0.id, $0.name) } + settings.customThemes.keys.sorted().map { ("custom:" + $0, $0) }
    }
}

// MARK: - Tema sekmesi

struct CPThemeTab: View {
    let state: AppState
    @ObservedObject var settings: Settings
    @ObservedObject var system: SystemMonitor
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var cleaner: CleanerEngine
    @ObservedObject var export: ExportMonitorService
    @StateObject private var newName = Box("")
    @StateObject private var message = Box<String?>(nil)

    private let presetColumns = [GridItem(.adaptive(minimum: 138), spacing: 10)]
    private let statusColumns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    var body: some View {
        CPGroup(title: "Genel bakış", freeform: true) {
            LazyVGrid(columns: statusColumns, alignment: .leading, spacing: 8) {
                tile("CPU", CPFormat.percent(system.cpuFraction), system.cpuFraction, level(system.cpuFraction, settings.cpuWarn))
                tile("RAM", CPFormat.percent(system.memoryFraction), system.memoryFraction, level(system.memoryFraction, settings.ramWarn))
                tile("Disk", "\(ByteFormat.gb(system.diskFreeBytes, digits: 0)) boş", system.diskUsedFraction, level(system.diskUsedFraction, 0.9))
                tile("Temizlenebilir", CleanerEngine.format(cleaner.safeBytes), nil, .white)
                tile("Çalan", nowPlaying.track.map { $0.title } ?? "Yok", nil, .white)
                tile("Export", exportText, export.job?.progress, Palette.export)
            }
        }

        CPGroup(title: "Hazır temalar", description: "Tıklayınca uygulanır; sonra istediğin ayarı tek tek değiştirebilirsin.", freeform: true) {
            LazyVGrid(columns: presetColumns, alignment: .leading, spacing: 10) {
                ForEach(CPThemeCatalog.presets, id: \.id) { p in
                    CPPresetCard(name: p.name, detail: p.detail, look: Settings.presetLook(p.id),
                                 selected: settings.activeTheme == p.id) {
                        withAnimation(.easeInOut(duration: 0.25)) { settings.applyPreset(p.id) }
                    }
                }
            }
        }

        CPGroup(title: "Kendi temam", description: "Şu anki görünümü adıyla kaydet; JSON olarak paylaş.") {
            CPRow(title: "Temayı kaydet") {
                HStack(spacing: 6) {
                    TextField("Tema adı", text: $newName.value)
                        .textFieldStyle(.roundedBorder).frame(width: 150)
                        .onSubmit(saveTheme)
                    Button("Kaydet", action: saveTheme)
                        .disabled(newName.value.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            ForEach(settings.customThemes.keys.sorted(), id: \.self) { name in
                CPRow(title: name, subtitle: settings.activeTheme == "custom:" + name ? "Şu an kullanılıyor" : nil) {
                    HStack(spacing: 6) {
                        Button("Uygula") { settings.applyTheme("custom:" + name) }
                            .controlSize(.small)
                        Button { settings.deleteCustomTheme(named: name) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Temayı sil")
                    }
                }
            }
            CPRow(title: "Dosya", subtitle: message.value) {
                HStack(spacing: 6) {
                    Button("Dışa aktar…") { message.value = CPThemeFiles.export(settings) }
                    Button("İçe aktar…") { message.value = CPThemeFiles.importThemes(settings) }
                }
                .controlSize(.small)
            }
        }

        CPGroup(title: "Saate göre tema",
                description: "07:00'de gündüz, 20:00'de gece teması uygulanır.",
                onReset: { settings.reset(\.autoTheme); settings.reset(\.dayTheme); settings.reset(\.nightTheme) }) {
            CPToggleRow("Saate göre tema değiştir", isOn: $settings.autoTheme)
            CPPickerRow(title: "Gündüz teması", selection: $settings.dayTheme,
                        options: CPThemeCatalog.options(settings), menu: true)
                .disabled(!settings.autoTheme)
            CPPickerRow(title: "Gece teması", selection: $settings.nightTheme,
                        options: CPThemeCatalog.options(settings), menu: true)
                .disabled(!settings.autoTheme)
        }

        CPGroup(title: "Renk", onReset: {
            settings.reset(\.accent); settings.reset(\.statusColors)
            settings.reset(\.notchTint); settings.reset(\.idleTint)
        }) {
            CPRow(title: "Vurgu rengi", subtitle: CPAccent.label(settings.accent)) {
                HStack(spacing: 8) {
                    ForEach(CPAccent.all, id: \.id) { a in
                        Button { settings.accent = a.id } label: {
                            Circle()
                                .fill(CPAccent.color(a.id))
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.white.opacity(0.2)))
                                .overlay(Circle().stroke(Color.white, lineWidth: 2).padding(-3)
                                    .opacity(settings.accent == a.id ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                        .help(a.label)
                    }
                }
                .padding(.trailing, 3)
            }
            CPToggleRow("Durum renkleri",
                        subtitle: "Kapalıyken göstergeler yeşil/turuncu/kırmızı olur; kapalıysa tek renk.",
                        isOn: $settings.statusColors)
            CPPickerRow(title: "Açık notch rengi", selection: $settings.notchTint,
                        options: [("cover", "Kapaktan"), ("accent", "Vurgu"), ("black", "Siyah")])
            CPPickerRow(title: "Müzik yokken", selection: $settings.idleTint,
                        options: [("timeOfDay", "Günün saati"), ("accent", "Vurgu")])
                .disabled(settings.notchTint != "cover")
        }

        CPGroup(title: "Yazı ve kartlar", onReset: { settings.reset(\.fontDesign); settings.reset(\.cardOpacity) }) {
            CPPickerRow(title: "Yazı biçimi", selection: $settings.fontDesign,
                        options: [("default", "Standart"), ("rounded", "Yuvarlak")])
            CPSliderRow(title: "Kart opaklığı", value: $settings.cardOpacity, range: 0.04...0.20, step: 0.01,
                        format: { CPFormat.percent($0) }, valueWidth: 40)
        }

        CPGroup(title: "Menü çubuğu",
                description: "Cove simgesinin yanında isteğe bağlı canlı değerler (varsayılan kapalı).",
                onReset: {
                    settings.reset(\.menuBarIcon); settings.reset(\.liveItems)
                    settings.reset(\.liveMusicWhenPaused); settings.reset(\.menuIconOpensNotch)
                }) {
            CPRow(title: "Menü çubuğu simgesi") {
                HStack(spacing: 4) {
                    ForEach(["circle.hexagongrid", "sparkles", "waveform", "square.grid.2x2", "capsule.portrait"], id: \.self) { s in
                        Button { settings.menuBarIcon = s } label: {
                            Image(systemName: s)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 28, height: 24)
                                .foregroundStyle(settings.menuBarIcon == s ? Color.white : Color.secondary)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(settings.menuBarIcon == s ? Color.white.opacity(0.16) : Color.white.opacity(0.04)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            CPLiveItemsEditor(items: $settings.liveItems)
            CPToggleRow("Duraklatılmış müziği de göster",
                        subtitle: "Kapalıyken müzik simgesi yalnız çalarken görünür.",
                        isOn: $settings.liveMusicWhenPaused)
            CPToggleRow("Cove simgesi notch'u açsın",
                        subtitle: "Kapalıyken sol tık denetim masasını açar. Sağ tık her zaman menüyü gösterir.",
                        isOn: $settings.menuIconOpensNotch)
        }

        CPGroup(title: "Kontrol paneli", onReset: { settings.reset(\.panelBackground) }) {
            CPPickerRow(title: "Panel arka planı", selection: $settings.panelBackground,
                        options: [("glass", "Cam"), ("dark", "Koyu"), ("wallpaper", "Duvar kağıdı")])
        }
    }

    // MARK: Yardımcılar

    private var exportText: String {
        if let job = export.job { return job.progress.map { CPFormat.percent($0) } ?? "Sürüyor" }
        return "Yok"
    }

    private func level(_ f: Double, _ warn: Double) -> Color {
        settings.statusColors ? Palette.level(f, warnAt: warn) : CPAccent.color(settings.accent)
    }

    private func tile(_ label: String, _ value: String, _ fraction: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(CPTheme.caption).lineLimit(1)
            Text(value).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            if let fraction {
                CPMeter(fraction: fraction, color: color, height: 3)
            } else {
                Color.clear.frame(height: 3)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.04)))
    }

    private func saveTheme() {
        let name = newName.value.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        settings.saveCustomTheme(named: name)
        newName.value = ""
        message.value = "\"\(name)\" kaydedildi"
    }
}

// MARK: - Hazır tema kartı

private struct CPPresetCard: View {
    var name: String
    var detail: String
    var look: [String: Any]
    var selected: Bool
    var action: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                CPThemeThumbnail(look: look)
                    .frame(height: 62)
                HStack(spacing: 4) {
                    Text(name).font(.system(size: 12.5, weight: .semibold))
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(.tint)
                    }
                }
                Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(hover.value ? 0.08 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.08)),
                              lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
    }
}

/// Temanın küçük notch resmi: açık notch tonu, gölge, kanat göstergeleri.
struct CPThemeThumbnail: View {
    var look: [String: Any]

    private func s(_ k: String, _ d: String) -> String { look[k] as? String ?? d }
    private func n(_ k: String, _ d: Double) -> Double { (look[k] as? NSNumber)?.doubleValue ?? d }
    private func b(_ k: String, _ d: Bool) -> Bool { (look[k] as? NSNumber)?.boolValue ?? d }

    var body: some View {
        let accent = s("accent", "purple")
        let tintMode = s("notchTint", "cover")
        let tint: Color = {
            switch tintMode {
            case "black": return .black
            case "accent": return CPNotchMock.readable(accent)
            default: return Color(hue: 0.93, saturation: 0.6, brightness: 0.34)
            }
        }()
        let shadow = b("notchShadow", true)
        let corner = n("notchCornerRadius", 36) / 36 * 12
        let shoulder = n("notchShoulder", 14) / 14 * 5
        let wing = n("collapsedWingScale", 1)
        let style = s("indicatorStyle", "iconNumber")
        let dot = b("statusColors", true) ? Palette.ok : CPAccent.color(accent)
        GeometryReader { g in
            ZStack(alignment: .top) {
                LinearGradient(colors: [CPTheme.rgb(0x2B, 0x3A, 0x8C).opacity(0.8), CPTheme.rgb(0xC0, 0x6A, 0x7A).opacity(0.7)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                ZStack(alignment: .top) {
                    LinearGradient(colors: [.black, tint], startPoint: .top, endPoint: .bottom)
                    HStack(spacing: 4 * wing) {
                        ForEach(0..<2, id: \.self) { _ in indicator(style, dot) }
                        Spacer()
                        ForEach(0..<2, id: \.self) { i in indicator(style, i == 0 ? CPAccent.color(accent) : dot) }
                    }
                    .padding(.horizontal, 6 + shoulder)
                    .frame(height: 12)
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(n("cardOpacity", 0.1) + 0.04))
                        }
                    }
                    .padding(.horizontal, 8 + shoulder).padding(.top, 16).padding(.bottom, 6)
                }
                .frame(width: min(g.size.width - 12, 84 + 30 * wing), height: g.size.height - 10)
                .clipShape(NotchShape(topRadius: shoulder, bottomRadius: corner))
                .shadow(color: .black.opacity(shadow ? 0.55 : 0), radius: shadow ? 5 : 0, y: shadow ? 3 : 0)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    @ViewBuilder
    private func indicator(_ style: String, _ c: Color) -> some View {
        switch style {
        case "ring": Circle().stroke(c, lineWidth: 1.5).frame(width: 6, height: 6)
        case "dot": Circle().fill(c).frame(width: 4, height: 4)
        case "bar": Capsule().fill(c).frame(width: 9, height: 2)
        default: Capsule().fill(c).frame(width: 7, height: 4)
        }
    }
}

/// Canlı menü çubuğu simgeleri: aç/kapat ve sırala.
struct CPLiveItemsEditor: View {
    @Binding var items: [String]

    private var ordered: [LiveItem] {
        let on = items.compactMap(LiveItem.init(rawValue:))
        return on + LiveItem.allCases.filter { !on.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Canlı simgeler").font(.system(size: 13))
            ForEach(ordered, id: \.self) { kind in
                let index = items.firstIndex(of: kind.rawValue)
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol).frame(width: 18)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kind.label)
                        Text(kind.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let i = index {
                        Button { move(i, -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(i == 0).help("Sola taşı")
                        Button { move(i, 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(i == items.count - 1).help("Sağa taşı")
                    }
                    Toggle(kind.label, isOn: Binding(
                        get: { index != nil },
                        set: { on in
                            if on { if !items.contains(kind.rawValue) { items.append(kind.rawValue) } }
                            else { items.removeAll { $0 == kind.rawValue } }
                        }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }
                .font(.system(size: 12.5))
                .buttonStyle(.borderless)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(index != nil ? 0.06 : 0.02)))
            }
        }
        .padding(.vertical, 8)
    }

    private func move(_ i: Int, _ d: Int) {
        let j = i + d
        guard items.indices.contains(i), items.indices.contains(j) else { return }
        items.swapAt(i, j)
    }
}

// MARK: - Dışa/içe aktarma

@MainActor
enum CPThemeFiles {
    /// Kendi temalarını (yoksa şu anki görünümü) JSON dosyasına yazar. Dönüş: kısa sonuç metni.
    static func export(_ settings: Settings) -> String? {
        var themes = settings.customThemes
        if themes.isEmpty { themes["Şu anki görünüm"] = settings.lookSnapshot() }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Cove temaları.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let payload: [String: Any] = ["format": "cove-themes", "version": 1, "themes": themes]
        do {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
            return "\(themes.count) tema dışa aktarıldı"
        } catch {
            return "Yazılamadı: \(error.localizedDescription)"
        }
    }

    /// JSON dosyasındaki temaları kendi temalarına ekler (aynı ad varsa üzerine yazar).
    static func importThemes(_ settings: Settings) -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return "Dosya okunamadı"
        }
        var found: [String: [String: Any]] = [:]
        if let themes = obj["themes"] as? [String: Any] {
            found = themes.compactMapValues { $0 as? [String: Any] }
        } else if obj["accent"] != nil || obj["notchTint"] != nil {
            found[url.deletingPathExtension().lastPathComponent] = obj
        } else {
            found = obj.compactMapValues { $0 as? [String: Any] }
        }
        // Yalnız bilinen görünüm anahtarlarını al
        let known = Set(Settings.defaults.lookSnapshot().keys)
        found = found.mapValues { $0.filter { known.contains($0.key) } }.filter { !$0.value.isEmpty }
        guard !found.isEmpty else { return "Dosyada tema bulunamadı" }
        var all = settings.customThemes
        for (k, v) in found { all[k] = v }
        settings.customThemes = all
        return "\(found.count) tema içe aktarıldı"
    }
}

// MARK: - Saate göre tema

/// 07:00'de gündüz, 20:00'de gece temasını uygular. Her dönem başına bir kez uygular;
/// arada elle yapılan değişiklikler bir sonraki geçişe kadar korunur.
@MainActor
final class CPThemeScheduler {
    static let shared = CPThemeScheduler()
    private weak var settings: Settings?
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    private static let lastKey = "autoThemeLastKey"

    func start(settings: Settings) {
        guard self.settings == nil else { return }
        self.settings = settings
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.evaluate() }
        }
        settings.objectWillChange
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.evaluate() } }
            .store(in: &bag)
        evaluate()
    }

    func evaluate(now: Date = Date()) {
        guard let settings, settings.autoTheme else { return }
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let isDay = (7..<20).contains(hour)
        let id = isDay ? settings.dayTheme : settings.nightTheme
        let today = cal.startOfDay(for: now)
        let start: Date
        if isDay {
            start = cal.date(byAdding: .hour, value: 7, to: today) ?? today
        } else if hour >= 20 {
            start = cal.date(byAdding: .hour, value: 20, to: today) ?? today
        } else {
            start = cal.date(byAdding: .hour, value: -4, to: today) ?? today // dün 20:00
        }
        let key = "\(id)@\(Int(start.timeIntervalSince1970))"
        guard UserDefaults.standard.string(forKey: Self.lastKey) != key else { return }
        UserDefaults.standard.set(key, forKey: Self.lastKey)
        settings.applyTheme(id)
    }
}
