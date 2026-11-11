import SwiftUI
import AppKit
import CoveExtras

// MARK: - Pano sekmesi

/// Son 20 kopyalanan öğe, iki sütunlu kartlar. Dokununca panoya geri kopyalanır.
/// Sekme açılınca yeni öğeler görülmüş sayılır.
struct ClipboardTab: View {
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var settings: Settings
    @StateObject private var clock = TickClock(interval: 30)
    @StateObject private var copied = Box<UUID?>(nil)

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Pano").font(.system(size: 13 * NotchScale.text, weight: .semibold))
                Spacer()
                if !clipboard.items.isEmpty {
                    Button { withAnimation(.easeOut(duration: 0.2)) { clipboard.clear() } } label: {
                        Text("Temizle").font(.system(size: 11.5 * NotchScale.text, weight: .medium))
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(NotchButtonStyle(padding: 4))
                }
            }
            if !settings.clipboardEnabled {
                empty("doc.on.clipboard", "Pano geçmişi kapalı", "Ayarlar › Notch › Pano geçmişini tut")
            } else if clipboard.items.isEmpty {
                empty("doc.on.clipboard", "Henüz kopyalanan bir şey yok", nil)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(clipboard.items.prefix(20))) { item in
                            ClipCard(item: item, now: clock.now, copied: copied.value == item.id,
                                     copy: { copy(item) },
                                     remove: { withAnimation(.easeOut(duration: 0.2)) { clipboard.remove(item.id) } })
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            clipboard.markSeen()
            clock.start()
        }
        .onDisappear { clock.stop() }
        // Sekme açıkken kopyalanan öğe de görülmüş sayılır
        .onChange(of: clipboard.unseenCount) { _, c in
            if c > 0 { clipboard.markSeen() }
        }
    }

    private func copy(_ item: ClipItem) {
        clipboard.copy(item)
        clipboard.markSeen()
        withAnimation(.easeOut(duration: 0.15)) { copied.value = item.id }
        let box = copied
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            MainActor.assumeIsolated {
                guard box.value == item.id else { return }
                withAnimation(.easeOut(duration: 0.2)) { box.value = nil }
            }
        }
    }

    private func empty(_ symbol: String, _ title: String, _ hint: String?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20 * NotchScale.text))
            Text(title).font(.system(size: 12 * NotchScale.text))
            if let hint { Text(hint).font(.system(size: 10.5 * NotchScale.text)).foregroundStyle(Color.white.opacity(0.4)) }
        }
        .foregroundStyle(Color.white.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ClipCard: View {
    let item: ClipItem
    let now: Date
    let copied: Bool
    let copy: () -> Void
    let remove: () -> Void
    @StateObject private var hover = Box(false)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(meta)
                .font(.system(size: 10 * NotchScale.text))
                .foregroundStyle(Color.white.opacity(0.5))
                .lineLimit(1)
        }
        .frame(height: 50 * NotchScale.text)
        .notchCard(padding: 8, radius: 14)
        .overlay(alignment: .topTrailing) {
            if hover.value && !copied {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Kaldır")
                .padding(5)
                .transition(.opacity)
            }
        }
        .overlay {
            if copied {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.6))
                    .overlay(
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ok)
                            Text("Kopyalandı").fontWeight(.semibold)
                        }
                        .font(.system(size: 12 * NotchScale.text))
                    )
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: copy)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover.value = h } }
        .help("Panoya kopyala")
    }

    @ViewBuilder private var content: some View {
        let font = Font.system(size: 11.5 * NotchScale.text)
        switch item.kind {
        case .text:
            Text(item.text ?? "").font(font).lineLimit(2)
        case .link:
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "link").font(.system(size: 10.5 * NotchScale.text, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.62))
                Text(Self.linkText(item.text ?? "")).font(font).lineLimit(2)
            }
        case .image:
            if let img = item.image {
                Image(nsImage: img).resizable().interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Label("Görsel", systemImage: "photo").font(font)
            }
        case .file:
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "doc.fill").font(.system(size: 11 * NotchScale.text))
                    .foregroundStyle(Color.white.opacity(0.62))
                Text(Self.fileName(item.text ?? "")).font(font).lineLimit(2)
            }
        }
    }

    private var meta: String {
        let rel = NotifyTime.relative(item.date, now: now)
        if let app = item.sourceApp, !app.isEmpty { return "\(app) · \(rel)" }
        return rel
    }

    /// "alan.com/yol" (şema ve sondaki / atılır)
    static func linkText(_ s: String) -> String {
        guard let u = URL(string: s), let host = u.host else { return s }
        let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = u.path == "/" ? "" : u.path
        return h + path
    }

    static func fileName(_ s: String) -> String {
        let name = (URL(string: s)?.isFileURL == true ? URL(string: s)!.path : s) as NSString
        return name.lastPathComponent.isEmpty ? s : name.lastPathComponent
    }
}
