import Foundation
import EventKit
import Combine

@MainActor
public final class CalendarService: ObservableObject {
    @Published public private(set) var nextEvent: UpcomingEvent?
    @Published public private(set) var accessGranted: Bool = false

    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var started = false

    public init() {}

    public func start() {
        guard !started else { return }
        started = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let granted = (try? await self.store.requestFullAccessToEvents()) ?? false
            self.accessGranted = granted
            guard granted else { return }
            self.observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: self.store, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            self.timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            self.refresh()
        }
    }

    private func refresh() {
        let now = Date()
        let pred = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(24 * 3600), calendars: nil)
        let events = store.events(matching: pred)
            .filter { e in
                guard !e.isAllDay, e.endDate > now, e.status != .canceled else { return false }
                if let me = e.attendees?.first(where: { $0.isCurrentUser }), me.participantStatus == .declined { return false }
                return true
            }
            .sorted { $0.startDate < $1.startDate }
        if let e = events.first {
            let t = (e.title?.isEmpty == false) ? e.title! : "Etkinlik"
            let new = UpcomingEvent(title: t, start: e.startDate, isOngoing: e.startDate <= now)
            if new != nextEvent { nextEvent = new }
        } else if nextEvent != nil {
            nextEvent = nil
        }
    }
}
