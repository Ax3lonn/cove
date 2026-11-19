import SwiftUI
import AppKit

// Temizlik penceresi · "A · Disk halkası" tasarımı.
// Solda disk halkası (kategoriler + diğer + boş alan) ve Temizle düğmesi,
// sağda durum şeridi ve açılır kategori kartları.
// Not: Yalnız Command Line Tools ile SwiftUI'nin @State makro eklentisi yok;
// görünüm durumu küçük ObservableObject kutularında tutuluyor.

public struct CleanerView: View {
    @ObservedObject var engine: CleanerEngine
    @StateObject private var ui = CleanerUIState()
    @StateObject private var anim = CleaningAnimState()

    public init(engine: CleanerEngine) { self.engine = engine }

    public var body: some View {
        HStack(spacing: 0) {
            RingPane(engine: engine, ui: ui, anim: anim)
                .frame(width: 250)
                .padding(.leading, 18)
            CardsPane(engine: engine, ui: ui, anim: anim)
        }
        .frame(minWidth: 760, minHeight: 500)
        .cleanerFrame("root")
        .coordinateSpace(name: CleaningSpace.name)
        .onPreferenceChange(CleanerFrameKey.self) { frames in ui.frames = frames }
        .overlay { CleaningFlightLayer(anim: anim) }
        .background(CleanerBackground().ignoresSafeArea())
        .overlay(alignment: .bottom) { ToastView(ui: ui) }
        .preferredColorScheme(.dark)
        .alert("Çöp'e taşınsın mı?", isPresented: $ui.confirming) {
            Button("Çöp'e taşı", role: .destructive) { trashSelected() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            let items = CleanerPalette.selectedItems(engine)
            let total = items.reduce(Int64(0)) { $0 + $1.bytes }
            let review = items.filter { $0.safety == .review }.count
            Text("\(items.count) öğe (\(CleanerEngine.format(total))) Çöp'e taşınacak. Çöp'ü boşaltana kadar geri alabilirsin."
                 + (review > 0 ? "\n\nBunların \(review) tanesi \"kontrol et\" işaretli." : ""))
        }
        .task {
            if engine.lastScan == nil && !engine.isScanning { await engine.scan() }
        }
        .onAppear {
            engine.refreshVolume()
            if !engine.categories.isEmpty && !engine.isScanning { ui.playRing() }
        }
        .onChange(of: engine.isScanning) { _, scanning in
            if !scanning { ui.playRing() }
        }
        .onChange(of: engine.lastTrashReport?.date) { _, _ in
            // Rapor, yeniden taramadan önce yazılır: animasyon gerçek sonucu buradan öğrenir.
            if let report = engine.lastTrashReport {
                anim.trashFinished(moved: report.movedBytes, skipped: report.failures.count)
            }
        }
    }

    private func trashSelected() {
        let items = CleanerPalette.selectedItems(engine)
        guard !items.isEmpty, !anim.active else { return }
        var categoryOf: [URL: String] = [:]
        for category in engine.categories { for item in category.items { categoryOf[item.url] = category.id } }
        for artifact in engine.diskMap.visibleArtifacts where categoryOf[artifact.item.url] == nil { categoryOf[artifact.item.url] = "video" }
        let categoriesTotal = engine.categories.reduce(Int64(0)) { $0 + $1.totalBytes }
        anim.start(items: items, categoryOf: categoryOf, frames: ui.frames,
                   ringTotal: engine.volumeTotal > 0 ? engine.volumeTotal : categoriesTotal)
        let previousReport = engine.lastTrashReport?.date
        Task {
            let moved = await engine.moveToTrash(items)
            // Gerçek sonuç; taşıma hiç başlamadıysa animasyon takılı kalmasın.
            if let report = engine.lastTrashReport, report.date != previousReport {
                anim.trashFinished(moved: report.movedBytes, skipped: report.failures.count)
            } else {
                anim.trashFinished(moved: moved, skipped: moved == 0 ? items.count : 0)
            }
            var text = "\(CleanerEngine.format(moved)) Çöp'e taşındı"
            if let failures = engine.lastTrashReport?.failures.count, failures > 0 {
                text += " · \(failures) öğe atlandı"
            }
            ui.showToast(text)
        }
    }
}

// MARK: - Durum kutuları

final class CleanerUIState: ObservableObject {
    @Published var expanded: Set<String> = []
    @Published var confirming = false
    @Published var toast: String?
    @Published var ringProgress: Double = 0
    /// Kart/satır/çöp çerçeveleri; yalnız animasyon başında okunur, yayımlanmaz.
    var frames: [String: CGRect] = [:]
    private var ringPlayed = false
    private var toastToken = 0

    /// Halka bölümlerinin tek seferlik açılış animasyonu.
    func playRing() {
        guard !ringPlayed else { return }
        ringPlayed = true
        ringProgress = 0
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 1.1)) { self.ringProgress = 1 }
        }
    }

    func showToast(_ text: String) {
        toastToken += 1
        let token = toastToken
        withAnimation(.spring(duration: 0.35)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard self.toastToken == token else { return }
            withAnimation(.easeInOut(duration: 0.3)) { self.toast = nil }
        }
    }

    func toggle(_ id: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }
}

// MARK: - Renkler ve yardımcılar

enum CleanerPalette {
    static let amber = Color(hex: 0xEF9F27)
    static let other = Color.white.opacity(0.22)
    static let track = Color.white.opacity(0.08)
    static let card = Color.white.opacity(0.07)

    static func color(_ id: String) -> Color {
        switch id {
        case "premiere": return Color(hex: 0xEF9F27)
        case "caches": return Color(hex: 0x378ADD)
        case "dev": return Color(hex: 0x1D9E75)
        case "large": return Color(hex: 0xD85A30)
        case "leftovers": return Color(hex: 0xD4537E)
        case "ai": return Color(hex: 0x7F77DD)
        case "video": return Color(hex: 0xEF9F27)
        default: return other
        }
    }

    static func shortName(_ id: String) -> String {
        switch id {
        case "premiere": return "Adobe"
        case "caches": return "Önbellek"
        case "dev": return "Geliştirici"
        case "large": return "Büyük"
        case "leftovers": return "Artıklar"
        case "ai": return "Apple AI"
        default: return id
        }
    }

    /// Seçili ve taşınabilir (bilgi olmayan) öğeler.
    @MainActor static func selectedItems(_ engine: CleanerEngine) -> [CleanItem] {
        let fromCategories = engine.categories.flatMap(\.items)
        let known = Set(fromCategories.map(\.url))
        // Video artıkları kategorilerle aynı seçim kümesini kullanır; yolu kategoride olanlar iki kez sayılmaz.
        let fromVideo = engine.diskMap.visibleArtifacts.map(\.item).filter { !known.contains($0.url) }
        return (fromCategories + fromVideo).filter { $0.safety != .info && engine.selection.contains($0.url) }
    }

    /// Açık bir uygulama yüzünden "kontrol et"e düşmüş mü.
    static func isRunningDowngrade(_ item: CleanItem) -> Bool {
        item.safety == .review && (
            item.explanation == CleanerScanner.runningKnownSafeText
            || item.explanation == CleanerScanner.runningChromiumText
            || item.explanation == CleanerScanner.adobeCacheRunningText
            || (item.explanation.hasPrefix(CleanerScanner.adobeRunningText) && item.name != "Analyzer Cache Files"))
    }

    static func size(_ bytes: Int64) -> String {
        bytes == 0 ? "0 MB" : CleanerEngine.format(bytes)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

private struct CleanerBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x17161C)
                RadialGradient(
                    colors: [Color(hex: 0x3A2A10), Color(hex: 0x17161C).opacity(0)],
                    center: UnitPoint(x: 140 / max(geo.size.width, 1), y: 0.38),
                    startRadius: 0,
                    endRadius: max(380, geo.size.height * 0.75)
                )
            }
        }
    }
}

// MARK: - Sol: disk halkası

private struct RingSegment: Identifiable {
    let id: String
    let start: Double
    let end: Double
    let color: Color
}

private struct RingPane: View {
    @ObservedObject var engine: CleanerEngine
    @ObservedObject var ui: CleanerUIState
    @ObservedObject var anim: CleaningAnimState

    private var selectedBytes: Int64 {
        CleanerPalette.selectedItems(engine).reduce(0) { $0 + $1.bytes }
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)
            ZStack {
                DiskRing(segments: segments, progress: ui.ringProgress, scanning: engine.isScanning && !anim.active)
                    .frame(width: 190, height: 190)
                CleaningDrainArc(anim: anim)
                    .frame(width: 190, height: 190)
                VStack(spacing: 2) {
                    centerNumber
                        .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(caption)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                .frame(width: 140)
            }

            CleaningTrashIcon(anim: anim)
                .frame(width: 22, height: 22)
                .cleanerFrame("trash")

            Button {
                ui.confirming = true
            } label: {
                HStack(spacing: 8) {
                    if engine.isTrashing {
                        ProgressView().controlSize(.small).tint(.black)
                    } else {
                        Image(systemName: "trash")
                    }
                    Text("Temizle")
                }
            }
            .buttonStyle(AmberButtonStyle())
            .disabled(CleanerPalette.selectedItems(engine).isEmpty || engine.isTrashing || engine.isScanning || anim.active)
            .overlay { CleaningResultCapsule(anim: anim) }
            .help("Seçili öğeleri Çöp'e taşır. Hiçbir şey kalıcı silinmez.")

            if engine.volumeTotal > 0 {
                Text("\(CleanerEngine.format(engine.volumeAvailable)) boş · \(CleanerEngine.format(engine.volumeTotal))")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }

            HStack(spacing: 6) {
                Button {
                    Task { await engine.scan() }
                } label: {
                    Text("Yeniden tara").underline()
                }
                .buttonStyle(.plain)
                .foregroundStyle(CleanerPalette.amber)
                .disabled(engine.isScanning || engine.isTrashing)
                if let last = engine.lastScan {
                    Text("· \(last.formatted(.dateTime.hour().minute().locale(Locale(identifier: "tr_TR"))))")
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 11))
            .padding(.top, 4)

            RingLegend(entries: legendEntries)
                .padding(.top, 20)
            Spacer(minLength: 16)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var centerNumber: some View {
        if anim.active {
            if anim.reduceMotion {
                Text(CleanerPalette.size(Int64(anim.counter))).contentTransition(.opacity)
            } else {
                CountingBytes(value: anim.counter)
            }
        } else {
            Text(CleanerPalette.size(selectedBytes))
                .contentTransition(.numericText())
                .animation(.snappy, value: selectedBytes)
        }
    }

    private var caption: String {
        if anim.active {
            switch anim.outcome {
            case .none: return "Çöp'e taşınıyor…"
            case .success: return "Çöp'e taşındı"
            case .partial: return "taşındı"
            }
        }
        return engine.isScanning ? "taranıyor…" : "temizlenebilir"
    }

    /// Diskin toplam alanına göre bölümler: kategoriler, "Diğer" ve boş alan (iz).
    private var segments: [RingSegment] {
        let categoriesTotal = engine.categories.reduce(Int64(0)) { $0 + $1.totalBytes }
        let total = engine.volumeTotal > 0 ? engine.volumeTotal : max(categoriesTotal, 1)
        let used = engine.volumeTotal > 0 ? max(engine.volumeTotal - engine.volumeAvailable, 0) : categoriesTotal
        var result: [RingSegment] = []
        var cursor = 0.0
        let gap = 0.004
        func add(_ id: String, _ bytes: Int64, _ color: Color) {
            guard bytes > 0 else { return }
            let len = Double(bytes) / Double(total)
            let visible = max(len - gap, min(len, 0.002))
            result.append(RingSegment(id: id, start: cursor, end: min(cursor + visible, 1), color: color))
            cursor += len
        }
        for category in engine.categories {
            add(category.id, category.totalBytes, CleanerPalette.color(category.id))
        }
        add("other", max(used - categoriesTotal, 0), CleanerPalette.other)
        return result
    }

    private var legendEntries: [(String, Color)] {
        var entries = engine.categories.filter { $0.totalBytes > 0 }.map { (CleanerPalette.shortName($0.id), CleanerPalette.color($0.id)) }
        entries.append(("Diğer", CleanerPalette.other))
        entries.append(("Boş", Color.white.opacity(0.12)))
        return entries
    }
}

private struct DiskRing: View {
    let segments: [RingSegment]
    let progress: Double
    let scanning: Bool
    private let lineWidth: CGFloat = 20

    var body: some View {
        ZStack {
            Circle().stroke(CleanerPalette.track, lineWidth: lineWidth)
            ForEach(segments) { seg in
                Circle()
                    .trim(from: seg.start * progress, to: seg.end * progress)
                    .stroke(seg.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            .opacity(scanning ? 0.3 : 1)
            .animation(.easeInOut(duration: 0.3), value: scanning)
            if scanning {
                TimelineView(.animation) { context in
                    let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4 * 360
                    Circle()
                        .trim(from: 0, to: 0.18)
                        .stroke(
                            AngularGradient(colors: [CleanerPalette.amber.opacity(0), CleanerPalette.amber],
                                            center: .center, startAngle: .degrees(0), endAngle: .degrees(65)),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(angle))
                }
                .transition(.opacity)
            }
        }
    }
}

private struct RingLegend: View {
    let entries: [(String, Color)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.fixed(96), alignment: .leading), GridItem(.fixed(96), alignment: .leading)],
                  alignment: .leading, spacing: 5) {
            ForEach(entries, id: \.0) { entry in
                HStack(spacing: 6) {
                    Circle().fill(entry.1).frame(width: 7, height: 7)
                    Text(entry.0).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(width: 200)
    }
}

private struct AmberButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black.opacity(isEnabled ? 0.85 : 0.45))
            .frame(width: 190, height: 40)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CleanerPalette.amber.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35))
            )
            .shadow(color: CleanerPalette.amber.opacity(isEnabled ? 0.3 : 0), radius: 10, y: 3)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

// MARK: - Sağ: durum şeridi ve kartlar

private struct CardsPane: View {
    @ObservedObject var engine: CleanerEngine
    @ObservedObject var ui: CleanerUIState
    @ObservedObject var anim: CleaningAnimState

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Temizlik").font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text("Her şey önce Çöp'e gider; hiçbir dosya kalıcı silinmez.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)

                StatusStrip(engine: engine)

                ForEach(engine.categories) { category in
                    CategoryCard(engine: engine, ui: ui, flying: anim.flyingURLs, category: category)
                        .cleanerFrame("cat:" + category.id)
                }
                if engine.categories.isEmpty && engine.isScanning {
                    Text("Taranıyor…").font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                }

                DiskMapSection(model: engine.diskMap)
                VideoArtifactsSection(engine: engine, model: engine.diskMap, flying: anim.flyingURLs)
                    .cleanerFrame("cat:video")
            }
            .padding(.top, 40)
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.automatic)
    }
}

private struct StatusStrip: View {
    @ObservedObject var engine: CleanerEngine

    var body: some View {
        let notes = engine.downgradeNotes
        let failures = engine.lastTrashReport?.failures ?? []
        let showFDA = !engine.hasFullDiskAccess && engine.lastScan != nil
        if !notes.isEmpty || showFDA || !failures.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(notes, id: \.self) { note in
                    row(icon: "exclamationmark.circle", color: CleanerPalette.amber, text: note)
                }
                if !failures.isEmpty {
                    row(icon: "xmark.circle", color: Color(hex: 0xD85A30),
                        text: "Son temizlikte \(failures.count) öğe atlandı: " + failures.prefix(2).joined(separator: " "))
                }
                if showFDA {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "lock.shield").foregroundStyle(.secondary)
                        Text("Tam Disk Erişimi yok; uygulama konteynerleri atlandı. Zorunlu değil.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button("Ayarları aç") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CleanerPalette.amber)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CleanerPalette.amber.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CleanerPalette.amber.opacity(0.18)))
        }
    }

    private func row(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum CheckState { case off, on, mixed }

struct CheckBox: View {
    let state: CheckState
    var enabled = true
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(state == .off ? Color.clear : CleanerPalette.amber)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(state == .off ? Color.white.opacity(enabled ? 0.35 : 0.15) : Color.clear, lineWidth: 1.2)
            if state != .off {
                Image(systemName: state == .on ? "checkmark" : "minus")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(.black.opacity(0.85))
            }
        }
        .frame(width: 16, height: 16)
        .contentShape(Rectangle())
    }
}

private struct CategoryCard: View {
    @ObservedObject var engine: CleanerEngine
    @ObservedObject var ui: CleanerUIState
    let flying: Set<URL>
    let category: CleanCategory

    private var isExpanded: Bool { ui.expanded.contains(category.id) }
    private var isScanningThis: Bool { engine.scanningCategoryIDs.contains(category.id) }
    private var safeItems: [CleanItem] { category.items.filter { $0.safety == .safe } }

    private var checkState: CheckState {
        let selectable = category.items.filter { $0.safety != .info }
        let selected = selectable.filter { engine.selection.contains($0.url) }
        if selected.isEmpty { return .off }
        let allSafeSelected = safeItems.allSatisfy { engine.selection.contains($0.url) }
        return (selected.count == selectable.count || (allSafeSelected && selected.count == safeItems.count)) ? .on : .mixed
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded && !category.items.isEmpty {
                VStack(spacing: 0) {
                    if let note = headerNote {
                        Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 4)
                    }
                    ForEach(category.items) { item in
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, 14)
                        ItemRow(engine: engine, item: item)
                            .opacity(flying.contains(item.url) ? 0.3 : 1)
                            .cleanerFrame("item:" + item.url.path)
                    }
                }
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CleanerPalette.card))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(CleanerPalette.color(category.id))
                .frame(width: 28, height: 28)
                .overlay(Image(systemName: category.sfSymbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(subtitleColor).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isScanningThis {
                ProgressView().controlSize(.small)
            } else {
                Text(CleanerPalette.size(category.totalBytes))
                    .font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit())
            }
            if category.isActionable {
                Button(action: toggleCategory) {
                    CheckBox(state: checkState, enabled: !safeItems.isEmpty || checkState != .off)
                }
                .buttonStyle(.plain)
                .disabled(safeItems.isEmpty && checkState == .off)
                .help(safeItems.isEmpty ? "Güvenli öğe yok; öğeleri açıp tek tek seçebilirsin." : "Güvenli öğeleri seç")
            } else {
                Color.clear.frame(width: 16, height: 16)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .opacity(category.items.isEmpty ? 0 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { if !category.items.isEmpty { ui.toggle(category.id) } }
    }

    private func toggleCategory() {
        if checkState == .off {
            engine.selection.formUnion(safeItems.map(\.url))
        } else {
            engine.selection.subtract(category.items.map(\.url))
        }
    }

    private var subtitle: String {
        if isScanningThis { return "Taranıyor…" }
        let count = category.items.count
        if count == 0 { return "Bir şey bulunamadı" }
        if !category.isActionable { return "\(count) öğe · yalnız bilgi" }
        let safe = category.safeBytes
        if safe > 0 { return "\(count) öğe · \(CleanerEngine.format(safe)) güvenli" }
        if category.items.contains(where: CleanerPalette.isRunningDowngrade) {
            return category.id == "premiere" ? "\(count) öğe · kontrol et · Adobe açık" : "\(count) öğe · kontrol et · uygulama açık"
        }
        return "\(count) öğe · kontrol et"
    }

    private var subtitleColor: Color {
        if isScanningThis || category.items.isEmpty || !category.isActionable { return .secondary }
        return category.safeBytes > 0 ? Color(hex: 0x5DCAA5) : CleanerPalette.amber.opacity(0.9)
    }

    private var headerNote: String? {
        switch category.id {
        case "premiere":
            return "Premiere'in medya önbelleği genelde en büyük kazançtır. Premiere ve Media Encoder kapalıyken temizle; ilk açılışta önbellek yeniden oluşturulur."
        case "large":
            return "1 GB'tan büyük dosyalar (İndirilenler, Filmler, Masaüstü). Hiçbiri otomatik seçilmez."
        case "leftovers":
            return "Yüklü hiçbir uygulamayla eşleşmeyen klasörler. Emin olmadığın hiçbir şeyi seçme."
        case "ai":
            return "Bu dosyalar macOS'e ait. Cove yalnız boyutlarını gösterir, silemez."
        default:
            return nil
        }
    }
}

private struct ItemRow: View {
    @ObservedObject var engine: CleanerEngine
    let item: CleanItem

    private var isSelected: Bool { engine.selection.contains(item.url) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if item.safety == .info {
                Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 16)
            } else {
                Button {
                    if isSelected { engine.selection.remove(item.url) } else { engine.selection.insert(item.url) }
                } label: { CheckBox(state: isSelected ? .on : .off) }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                    SafetyBadge(safety: item.safety)
                }
                Text(item.explanation)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(CleanerPalette.amber.opacity(0.9))
            }
            Spacer(minLength: 8)
            Text(CleanerPalette.size(item.bytes))
                .font(.system(size: 12, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .help(item.url.path)
        .contextMenu {
            Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Yolu kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}

struct SafetyBadge: View {
    let safety: CleanSafety
    var body: some View {
        let (text, color): (String, Color) = {
            switch safety {
            case .safe: return ("güvenli", Color(hex: 0x5DCAA5))
            case .review: return ("kontrol et", CleanerPalette.amber)
            case .info: return ("yalnız bilgi", .gray)
            }
        }()
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

// MARK: - Bildirim

private struct ToastView: View {
    @ObservedObject var ui: CleanerUIState
    var body: some View {
        if let text = ui.toast {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x5DCAA5))
                Text(text).font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color(hex: 0x24232A)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
