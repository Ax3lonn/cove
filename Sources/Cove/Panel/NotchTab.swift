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
                description: settings.collapsedMode == "classic"
                    ? "Her kanatta en çok 3 öğe olur; bir öğe yalnız bir kanatta yer alabilir."
                    : "Bağlama göre: export, müzik, uyarılar, yeni pano/bildirim ya da saat ve hava; her kanatta tek öğe. Kamera/mikrofon noktası her modda görünür.",
                onReset: {
                    settings.reset(\.collapsedMode)
                    settings.reset(\.leftWing); settings.reset(\.rightWing); settings.reset(\.indicatorStyle)
                    settings.reset(\.musicLiveActivity); settings.reset(\.wingCycle)
                    settings.reset(\.cycleItems); settings.reset(\.cycleSeconds)
                    settings.reset(\.showSparklines); settings.reset(\.glowLine); settings.reset(\.glowBreathing)
                }) {
            CPPickerRow(title: "Kapalı notch", selection: $settings.collapsedMode,
                        options: [("context", "Bağlama göre"), ("classic", "Klasik")])
            CPWingEditor(title: "Sol kanat", items: $settings.leftWing, other: settings.rightWing)
            CPWingEditor(title: "Sağ kanat", items: $settings.rightWing, other: settings.leftWing)
            CPPickerRow(title: "Gösterge biçimi", selection: $settings.indicatorStyle,
                        options: [("iconNumber", "Simge + sayı"), ("ring", "Halka"), ("number", "Sayı"),
                                  ("bar", "Çubuk"), ("dot", "Nokta")], menu: true)
            CPToggleRow("Mini grafikler", subtitle: "Simge + sayı göstergelerinin yanında: CPU/RAM son 1 dk.",
                        isOn: $settings.showSparklines)
            CPToggleRow("Alt kenarda ışık", subtitle: "Ortam renginde; RAM eşiği aşılınca uyarı rengine döner.",
                        isOn: $settings.glowLine)
            if settings.glowLine {
                CPToggleRow("Işık yavaşça nefes alsın", isOn: $settings.glowBreathing)
            }
            CPToggleRow("Kanatlarda kapak ve ses dalgası", subtitle: "Müzik çalarken.", isOn: $settings.musicLiveActivity)
            CPToggleRow("Döngü modu", subtitle: "Sağ kanadın son yuvası (sağ kanat boşsa kanadın tamamı) bilgileri sırayla gösterir; verisi olmayan atlanır.",
                        isOn: $settings.wingCycle)
            if settings.wingCycle {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Döngü öğeleri").font(.system(size: 13)).padding(.top, 8)
                    Text("Seçim sırası gösterim sırasıdır.").font(.system(size: 11)).foregroundStyle(.secondary)
                    CPChipPicker(options: CPWingItem.cyclable, selection: $settings.cycleItems)
                }
                CPSliderRow(title: "Değişme süresi", value: $settings.cycleSeconds, range: 3...15, step: 1,
                            format: { "\(Int($0)) sn" }, valueWidth: 40)
            }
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

        CPGroup(title: "Açıkken", onReset: {
            settings.reset(\.notchScale); settings.reset(\.panelSize); settings.reset(\.sections)
            settings.reset(\.homeCards); settings.reset(\.showFooter)
        }) {
            CPSliderRow(title: "Açık notch boyutu", value: $settings.notchScale, range: 1.0...1.4, step: 0.05,
                        format: { CPFormat.percent($0) }, valueWidth: 42)
            CPPickerRow(title: "Panel boyutu", selection: $settings.panelSize,
                        options: [("compact", "Kompakt"), ("normal", "Normal"), ("wide", "Geniş")])
            CPOrderEditor(items: $settings.sections, label: CPSection.label)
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

// MARK: - Kanat düzenleyici

struct CPWingEditor: View {
    var title: String
    @Binding var items: [String]
    var other: [String]

    private var available: [String] {
        CPWingItem.all.filter { !items.contains($0) && !other.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                Menu {
                    ForEach(available, id: \.self) { id in
                        Button {
                            if items.count < 3 { items.append(id) }
                        } label: { Label(CPWingItem.label(id), systemImage: CPWingItem.symbol(id)) }
                    }
                } label: {
                    Label("Ekle", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(items.count >= 3 || available.isEmpty)
            }
            if items.isEmpty {
                Text("Boş").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.element) { i, id in
                HStack(spacing: 8) {
                    Image(systemName: CPWingItem.symbol(id)).frame(width: 18).foregroundStyle(.secondary)
                    Text(CPWingItem.label(id))
                    Spacer()
                    Button { move(i, -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(i == 0).help("Yukarı taşı")
                    Button { move(i, 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(i == items.count - 1).help("Aşağı taşı")
                    Button { items.remove(at: i) } label: { Image(systemName: "minus.circle") }
                        .help("Kaldır")
                }
                .font(.system(size: 12.5))
                .buttonStyle(.borderless)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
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

/// Sabit öğeli sıralama düzenleyici (açık panel bölümleri).
struct CPOrderEditor: View {
    @Binding var items: [String]
    var label: (String) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Bölüm sırası").font(.system(size: 13))
            ForEach(Array(items.enumerated()), id: \.element) { i, id in
                HStack {
                    Text("\(i + 1).").monospacedDigit().foregroundStyle(.secondary).frame(width: 20)
                    Text(label(id))
                    Spacer()
                    Button { swap(i, i - 1) } label: { Image(systemName: "chevron.up") }.disabled(i == 0)
                    Button { swap(i, i + 1) } label: { Image(systemName: "chevron.down") }.disabled(i == items.count - 1)
                }
                .font(.system(size: 12.5))
                .buttonStyle(.borderless)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
            }
        }
        .padding(.vertical, 8)
    }

    private func swap(_ i: Int, _ j: Int) {
        guard items.indices.contains(i), items.indices.contains(j) else { return }
        items.swapAt(i, j)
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
