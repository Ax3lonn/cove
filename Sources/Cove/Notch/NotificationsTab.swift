import SwiftUI
import AppKit
import CoveNotify

// MARK: - Bildirimler sekmesi

/// Oturum içi bildirim geçmişi. Sekme açılınca hepsi okundu sayılır.
struct NotificationsTab: View {
    @ObservedObject var notifications: NotificationMirror
    @StateObject private var clock = TickClock(interval: 30)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Bildirimler").font(.system(size: 13 * NotchScale.text, weight: .semibold))
                if notifications.unreadCount > 0 { UnreadBadge(count: notifications.unreadCount, large: true) }
                Spacer()
                if !notifications.history.isEmpty {
                    Button { notifications.clearHistory() } label: {
                        Text("Temizle").font(.system(size: 11.5 * NotchScale.text, weight: .medium))
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(NotchButtonStyle(padding: 4))
                }
            }
            if notifications.history.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 20 * NotchScale.text))
                    Text("Bildirim yok").font(.system(size: 12 * NotchScale.text))
                }
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(notifications.history) { n in
                            NotificationRow(note: n, now: clock.now,
                                            open: { notifications.open(n) },
                                            remove: { withAnimation(.easeOut(duration: 0.2)) { notifications.remove(n.id) } })
                                .transition(.opacity)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            notifications.markAllRead()
            clock.start()
        }
        .onDisappear { clock.stop() }
        // Sekme açıkken gelen bildirim de görülmüş sayılır
        .onChange(of: notifications.unreadCount) { _, c in
            if c > 0 { notifications.markAllRead() }
        }
    }
}

private struct NotificationRow: View {
    let note: MirroredNotification
    let now: Date
    let open: () -> Void
    let remove: () -> Void
    @StateObject private var hover = Box(false)

    private var icon: NSImage? {
        guard let id = note.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon { Image(nsImage: icon).resizable().interpolation(.high) }
                else { Image(systemName: "bell.fill").font(.system(size: 13)).foregroundStyle(.white) }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                (Text(note.title.isEmpty ? note.appName : note.title).fontWeight(.semibold)
                 + Text(meta).foregroundColor(Color.white.opacity(0.55)))
                    .font(.system(size: 12 * NotchScale.text))
                    .lineLimit(1)
                if !note.body.isEmpty {
                    Text(note.body).font(.system(size: 11.5 * NotchScale.text))
                        .foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hover.value {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.8))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Kaldır")
                .transition(.opacity)
            }
        }
        .notchCard(padding: 8, radius: 14)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover.value = h } }
    }

    private var meta: String {
        let rel = NotifyTime.relative(note.date, now: now)
        return note.title.isEmpty ? " · \(rel)" : " · \(note.appName) · \(rel)"
    }
}

/// Kırmızı okunmamış rozeti
struct UnreadBadge: View {
    let count: Int
    var large: Bool = false
    var color: Color = Palette.crit

    var body: some View {
        Text(count > 9 && !large ? "9+" : "\(count)")
            .font(.system(size: (large ? 10.5 : 8.5) * min(1.2, NotchScale.text), weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, large ? 6 : 3.5)
            .frame(minWidth: large ? 18 : 13, minHeight: large ? 16 : 13)
            .background(Capsule().fill(color))
            .fixedSize()
            .allowsHitTesting(false)
    }
}

/// Göreli Türkçe zaman: "şimdi", "2 dk", "1 sa", "dün", "3 gün"
enum NotifyTime {
    static func relative(_ date: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return "şimdi" }
        if s < 3600 { return "\(Int(s / 60)) dk" }
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) || s < 6 * 3600 { return "\(Int(s / 3600)) sa" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(date, inSameDayAs: y) { return "dün" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? 2
        return "\(max(2, days)) gün"
    }
}

/// Belirli aralıkla tetiklenen saat; yalnız görünürken çalışır (tek zamanlayıcı).
@MainActor
final class TickClock: ObservableObject {
    @Published var now = Date()
    private let interval: TimeInterval
    private var timer: Timer?

    init(interval: TimeInterval) { self.interval = interval }

    func start() {
        now = Date()
        guard timer == nil else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.now = Date() }
        }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }
}
