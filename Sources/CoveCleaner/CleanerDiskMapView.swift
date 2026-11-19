import SwiftUI
import AppKit

// "Ne yer kaplıyor?" haritası ve "Video projesi artıkları" bölümü (temizlik penceresi).
// Harita yalnız okur: satırdan silme yok, yalnız "Finder'da göster".
// Not: @State makrosu yok; görünüm durumu küçük ObservableObject kutusunda.

enum DiskMapPalette {
    static let purple = Color(hex: 0x7F77DD)
}

final class DiskMapUIState: ObservableObject {
    /// Haritada inilen klasörlerin kimlikleri (kökten başlayarak).
    @Published var path: [String] = []
    @Published var showAllVideo = false
}

private enum DiskMapText {
    static func time(_ d: Date) -> String {
        d.formatted(.dateTime.hour().minute().locale(Locale(identifier: "tr_TR")))
    }

    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 60 ? "\(t / 60) dk \(t % 60) sn" : "\(max(1, t)) sn"
    }

    static func count(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "tr_TR")))
    }
}

// MARK: - Ne yer kaplıyor?

struct DiskMapSection: View {
    @ObservedObject var model: DiskMapModel
    @StateObject private var ui = DiskMapUIState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.isScanning {
                ProgressView(value: model.progress)
                    .tint(DiskMapPalette.purple)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            if let root = model.root {
                let chain = resolve(root)
                let current = chain.last ?? root
                VStack(alignment: .leading, spacing: 0) {
                    if chain.count > 1 { breadcrumb(chain) }
                    ForEach(current.children) { node in
                        DiskMapRow(node: node, maxBytes: current.children.first?.bytes ?? 1) {
                            guard node.canDescend else { return }
                            withAnimation(.easeInOut(duration: 0.18)) { ui.path.append(node.id) }
                        }
                    }
                    if current.children.isEmpty {
                        Text("Bu klasörde gösterilecek büyük bir şey yok.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    if !current.lockedNames.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "lock.fill").font(.system(size: 9))
                            Text("Korunan, taranmadı: " + current.lockedNames.joined(separator: ", "))
                                .lineLimit(2)
                        }
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .padding(.horizontal, 14).padding(.top, 6)
                    }
                    footer
                }
                .padding(.bottom, 10)
            } else {
                Text(model.isScanning ? "Taranıyor…" : (model.wasCancelled ? "Tarama iptal edildi." : "Henüz taranmadı."))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CleanerPalette.card))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func resolve(_ root: DiskMapNode) -> [DiskMapNode] {
        var chain = [root]
        for id in ui.path {
            guard let next = chain[chain.count - 1].children.first(where: { $0.id == id }), next.canDescend else { break }
            chain.append(next)
        }
        return chain
    }

    private var header: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(DiskMapPalette.purple)
                .frame(width: 28, height: 28)
                .overlay(Image(systemName: "chart.bar.xaxis").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text("Ne yer kaplıyor?").font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if model.isScanning {
                Button("Durdur") { model.cancel() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CleanerPalette.amber)
            } else {
                Button("Yenile") { model.refresh() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CleanerPalette.amber)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var subtitle: String {
        if model.isScanning {
            return model.visitedCount > 0 ? "Taranıyor · \(DiskMapText.count(model.visitedCount)) öğe görüldü" : "Taranıyor…"
        }
        if let f = model.finishedAt {
            return "Ev klasörü · son tarama \(DiskMapText.time(f)) · \(DiskMapText.duration(model.lastDuration))"
        }
        return "Ev klasörünün en büyük klasörleri"
    }

    private func breadcrumb(_ chain: [DiskMapNode]) -> some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { _ = ui.path.popLast() }
            } label: {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(CleanerPalette.amber)
            .help("Geri")
            ForEach(Array(chain.enumerated()), id: \.element.id) { index, node in
                if index > 0 { Text("›").foregroundStyle(.tertiary) }
                if index == chain.count - 1 {
                    Text(node.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                } else {
                    Button(node.name) {
                        withAnimation(.easeInOut(duration: 0.18)) { ui.path = Array(ui.path.prefix(index)) }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Harita yalnız gösterir; buradan hiçbir şey silinmez. Korunan konumlar ve paket içleri taranmaz.")
            if model.unreadableCount > 0 {
                Text("\(DiskMapText.count(model.unreadableCount)) klasör okunamadı (izin gerekebilir); boyutlara dahil değil.")
            }
        }
        .font(.system(size: 10.5)).foregroundStyle(.tertiary)
        .padding(.horizontal, 14).padding(.top, 8)
    }
}

private struct DiskMapRow: View {
    let node: DiskMapNode
    let maxBytes: Int64
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 14)
            Text(node.name)
                .font(.system(size: 12))
                .foregroundStyle(node.isOther ? .secondary : .primary)
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 150, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(CleanerPalette.track)
                    Capsule()
                        .fill(node.isOther ? CleanerPalette.other : DiskMapPalette.purple)
                        .frame(width: max(3, geo.size.width * CGFloat(Double(node.bytes) / Double(max(maxBytes, 1)))))
                }
            }
            .frame(height: 8)
            Text(CleanerPalette.size(node.bytes))
                .font(.system(size: 12, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)
            if let url = node.url {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(CleanerPalette.amber.opacity(0.9))
                .help("Finder'da göster")
            } else {
                Color.clear.frame(width: 12, height: 12)
            }
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .opacity(node.canDescend ? 1 : 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .contextMenu {
            if let url = node.url {
                Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Yolu kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.path, forType: .string)
                }
            }
        }
    }

    private var icon: String {
        if node.isOther { return "ellipsis" }
        if node.isPackage { return "shippingbox" }
        return node.isDirectory ? "folder" : "doc"
    }
}

// MARK: - Video projesi artıkları

struct VideoArtifactsSection: View {
    @ObservedObject var engine: CleanerEngine
    @ObservedObject var model: DiskMapModel
    let flying: Set<URL>
    @StateObject private var ui = DiskMapUIState()
    private let collapsedLimit = 25

    var body: some View {
        let list = model.visibleArtifacts
        let shown = ui.showAllVideo ? list : Array(list.prefix(collapsedLimit))
        VStack(alignment: .leading, spacing: 0) {
            header(list)
            if !list.isEmpty {
                ForEach(shown) { artifact in
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, 14)
                    VideoArtifactRow(engine: engine, artifact: artifact)
                        .opacity(flying.contains(artifact.item.url) ? 0.3 : 1)
                        .cleanerFrame("item:" + artifact.item.url.path)
                }
                if list.count > collapsedLimit {
                    Button(ui.showAllVideo ? "Daha az göster" : "Tümünü göster (\(list.count))") {
                        withAnimation(.easeInOut(duration: 0.2)) { ui.showAllVideo.toggle() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CleanerPalette.amber)
                    .padding(.horizontal, 14).padding(.top, 8)
                }
            }
            Text("Hiçbiri otomatik seçilmez · yalnız Çöp'e taşınır")
                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10)
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CleanerPalette.card))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func header(_ list: [VideoArtifact]) -> some View {
        let total = list.filter { $0.item.safety != .info }.reduce(Int64(0)) { $0 + $1.item.bytes }
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(CleanerPalette.amber)
                .frame(width: 28, height: 28)
                .overlay(Image(systemName: "film.stack").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text("Video projesi artıkları").font(.system(size: 13, weight: .medium))
                Text(subtitle(list)).font(.system(size: 11))
                    .foregroundStyle(list.isEmpty ? Color.secondary : CleanerPalette.amber.opacity(0.9))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if model.isScanning && list.isEmpty {
                ProgressView().controlSize(.small)
            } else {
                Text(CleanerPalette.size(total))
                    .font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func subtitle(_ list: [VideoArtifact]) -> String {
        if model.isScanning && list.isEmpty { return "Taranıyor…" }
        if list.isEmpty { return model.finishedAt == nil ? "Henüz taranmadı" : "Bir şey bulunamadı" }
        return "\(list.count) öğe · kontrol et"
    }
}

private struct VideoArtifactRow: View {
    @ObservedObject var engine: CleanerEngine
    let artifact: VideoArtifact

    private var item: CleanItem { artifact.item }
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
            Image(systemName: artifact.kind.symbol)
                .font(.system(size: 12))
                .foregroundStyle(CleanerPalette.amber)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(CleanerPalette.amber.opacity(0.14)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name + (artifact.project.isEmpty ? "" : " · " + artifact.project))
                        .font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                    SafetyBadge(safety: item.safety)
                }
                Text(item.explanation)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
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
