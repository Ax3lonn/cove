import SwiftUI
import AppKit

struct CPNotchTab: View {
    @ObservedObject var settings: Settings

    var body: some View {
        CPGroup(title: "Açılma", onReset: {
            settings.reset(\.openMode); settings.reset(\.openDelay); settings.reset(\.closeDelay)
            settings.reset(\.animationSpeed); settings.reset(\.wingsPassThrough)
            settings.reset(\.haptics); settings.reset(\.hideInFullscreen)
        }) {
            CPPickerRow(title: "Açılma biçimi", selection: $settings.openMode,
                        options: [("hover", "Üzerine gelince"), ("click", "Tıklayınca")])
            CPSecondsSlider(title: "Açılma gecikmesi", value: $settings.openDelay, range: 0...0.6)
            CPSecondsSlider(title: "Kapanma gecikmesi", value: $settings.closeDelay, range: 0...1.5)
            CPPickerRow(title: "Animasyon hızı", selection: $settings.animationSpeed,
                        options: [("slow", "Yavaş"), ("normal", "Normal"), ("fast", "Hızlı")])
            CPToggleRow("Yalnız çentiğin ortası açsın",
                        subtitle: "Kanatlar tıklamayı alttaki menü çubuğuna geçirir.",
                        isOn: $settings.wingsPassThrough)
            CPToggleRow("Dokunsal geri bildirim", isOn: $settings.haptics)
            CPToggleRow("Tam ekranda gizle", isOn: $settings.hideInFullscreen)
        }

        CPGroup(title: "Şekil", onReset: {
            settings.reset(\.notchCornerRadius); settings.reset(\.notchShoulder)
            settings.reset(\.collapsedWingScale); settings.reset(\.notchShadow)
        }) {
            CPSliderRow(title: "Köşe yarıçapı", value: $settings.notchCornerRadius, range: 20...48, step: 1,
                        format: { "\(Int($0)) pt" }, valueWidth: 42)
            CPSliderRow(title: "Omuz", value: $settings.notchShoulder, range: 6...22, step: 1,
                        format: { "\(Int($0)) pt" }, valueWidth: 42)
            CPSliderRow(title: "Kanat genişliği", value: $settings.collapsedWingScale, range: 0.7...1.4, step: 0.05,
                        format: { "×" + CPFormat.decimal($0) }, valueWidth: 42)
            CPToggleRow("Gölge", isOn: $settings.notchShadow)
        }

        CPGroup(title: "Kapalıyken",
                description: "Bağlama göre: export, müzik, uyarılar, yeni pano/bildirim ya da saat ve hava; her kanatta tek öğe. Kamera/mikrofon noktası her modda görünür.",
                onReset: { settings.reset(\.musicLiveActivity) }) {
            CPToggleRow("Kanatlarda kapak ve ses dalgası", subtitle: "Müzik çalarken.", isOn: $settings.musicLiveActivity)
        }

        CPGroup(title: "Pano ve hızlı not",
                description: "Notlar Beyin kasasında notes/gelen-kutusu klasörüne, günün dosyasına eklenir.",
                onReset: {
                    settings.reset(\.clipboardEnabled); settings.reset(\.quickNoteHotkey)
                }) {
            CPToggleRow("Pano geçmişini tut", subtitle: "Son 20 kopyalanan öğe notch'taki Pano sekmesinde.",
                        isOn: $settings.clipboardEnabled)
            CPToggleRow("⌥N ile Beyin'e not", subtitle: "Her yerden kısa not; Enter kaydeder, Esc vazgeçer. İzin gerekmez.",
                        isOn: $settings.quickNoteHotkey)
        }

        CPGroup(title: "Dosya rafı",
                description: "Rafa yalnız dosya yolu kaydedilir; asıl dosyaya dokunulmaz. Kayıt 24 saat sonra ya da dosya silinince/taşınınca düşer.",
                onReset: { settings.reset(\.shelfEnabled); settings.reset(\.screenshotsToShelf) }) {
            CPToggleRow("Dosya rafı", subtitle: "Notch'a dosya sürükleyince Rafa bırak ve AirDrop bölmeleri açılır.",
                        isOn: $settings.shelfEnabled)
            CPToggleRow("Ekran görüntülerini rafa al",
                        subtitle: "Yeni ekran görüntüleri Resimler › Ekran Görüntüleri klasörüne taşınır",
                        isOn: $settings.screenshotsToShelf)
                .disabled(!settings.shelfEnabled)
        }

        CPGroup(title: "Açıkken", onReset: {
            settings.reset(\.notchScale); settings.reset(\.panelSize)
            settings.reset(\.homeCards); settings.reset(\.showFooter)
        }) {
            CPSliderRow(title: "Açık notch boyutu", value: $settings.notchScale, range: 1.0...1.4, step: 0.05,
                        format: { CPFormat.percent($0) }, valueWidth: 42)
            CPPickerRow(title: "Panel boyutu", selection: $settings.panelSize,
                        options: [("compact", "Kompakt"), ("normal", "Normal"), ("wide", "Geniş")])
            VStack(alignment: .leading, spacing: 0) {
                Text("Ana sekme kartları").font(.system(size: 13)).padding(.top, 8)
                Text("Seçim sırası kart sırasıdır; en çok 4.").font(.system(size: 11)).foregroundStyle(.secondary)
                CPChipPicker(options: CPWingItem.homeCards, selection: $settings.homeCards, limit: 4)
            }
            CPToggleRow("Alt bilgi satırını göster", isOn: $settings.showFooter)
        }

        CPGroup(title: "Uygulama kuralları",
                description: "Bir uygulama öndeyken notch'un nasıl davranacağını seç.",
                onReset: { settings.reset(\.appRules) }) {
            CPAppRulesEditor(rules: $settings.appRules)
        }
    }
}

// MARK: - Uygulama kuralları

struct CPAppRulesEditor: View {
    @Binding var rules: [String: String]
    @StateObject private var pickedApp = Box("")
    @StateObject private var pickedMode = Box("minimal")
    @StateObject private var running = Box<[(id: String, name: String)]>([])

    static let modes: [(String, String)] = [("export", "Export"), ("minimal", "Minimal"), ("hidden", "Gizli")]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Picker("Uygulama", selection: $pickedApp.value) {
                    Text("Uygulama seç").tag("")
                    ForEach(running.value.filter { rules[$0.id] == nil }, id: \.id) { a in
                        Text(a.name).tag(a.id)
                    }
                }
                .labelsHidden().pickerStyle(.menu).frame(maxWidth: 170)
                Picker("Mod", selection: $pickedMode.value) {
                    ForEach(Self.modes, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
                Button("Ekle") {
                    guard !pickedApp.value.isEmpty else { return }
                    rules[pickedApp.value] = pickedMode.value
                    pickedApp.value = ""
                }
                .disabled(pickedApp.value.isEmpty)
                Button { refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Çalışan uygulamaları yenile")
            }
            .controlSize(.small)
            .padding(.top, 8)

            if rules.isEmpty {
                Text("Kural yok. Çalışan bir uygulama seç ve mod ata.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.bottom, 8)
            } else {
                ForEach(rules.keys.sorted(), id: \.self) { id in
                    HStack(spacing: 8) {
                        appIcon(id).frame(width: 18, height: 18)
                        Text(name(id)).font(.system(size: 12.5)).lineLimit(1)
                        Spacer()
                        Picker("Mod", selection: Binding(get: { rules[id] ?? "minimal" }, set: { rules[id] = $0 })) {
                            ForEach(Self.modes, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize().controlSize(.small)
                        Button { rules[id] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Kuralı kaldır")
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
                }
                Color.clear.frame(height: 4)
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        running.value = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in app.bundleIdentifier.map { (id: $0, name: app.localizedName ?? $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func name(_ id: String) -> String {
        if let n = running.value.first(where: { $0.id == id })?.name { return n }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id
    }

    @ViewBuilder
    private func appIcon(_ id: String) -> some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app.dashed").foregroundStyle(.secondary)
        }
    }
}
