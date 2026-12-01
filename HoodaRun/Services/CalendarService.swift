import EventKit
import Foundation

/// Mirrors scheduled runs into Apple Calendar.
@MainActor
final class CalendarService {
    static let shared = CalendarService()
    private let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Creates or updates the event; returns its identifier (nil without access).
    func upsert(eventID: String?, spec: WorkoutSpec, start: Date, duration: TimeInterval) -> String? {
        guard hasAccess else { return nil }
        let event = eventID.flatMap { store.event(withIdentifier: $0) } ?? EKEvent(eventStore: store)
        event.title = "🏃 \(spec.name)"
        event.startDate = start
        event.endDate = start.addingTimeInterval(max(duration, 30 * 60))
        event.notes = [spec.summary, spec.notes].filter { !$0.isEmpty }.joined(separator: "\n\n")
        if event.calendar == nil { event.calendar = store.defaultCalendarForNewEvents }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            return event.eventIdentifier
        } catch {
            return eventID
        }
    }

    func remove(eventID: String?) {
        guard hasAccess, let id = eventID, let event = store.event(withIdentifier: id) else { return }
        try? store.remove(event, span: .thisEvent, commit: true)
    }
}
