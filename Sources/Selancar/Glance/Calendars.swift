import AppKit
import EventKit
import SelancarCore

/// Whether Selancar may read the calendars of this Mac.
enum CalendarAccess { case notAsked, allowed, refused }

struct CalendarName: Equatable, Identifiable {
    var id: String
    var title: String
    /// The account it comes from, when macOS names one.
    var account: String
}

/// Where events come from. The app has the calendars of the Mac behind it, and a test has made-up ones.
protocol CalendarSource: AnyObject {
    var access: CalendarAccess { get }
    /// The question of macOS. It comes once: after a no this returns without one.
    func ask() async
    func calendars() async -> [CalendarName]
    /// - Parameter calendars: Only of these.
    func events(from start: Date, to end: Date, in calendars: Set<String>) async -> [CalendarEvent]
    /// Something in them, or the permission, is different.
    var changed: Signal { get }
}

/// The calendars of this Mac, with every account the person added in System Settings. Nothing is asked from a server here:
/// macOS keeps them up to date by itself.
final class MacCalendars: CalendarSource {
    let changed = Signal()
    private let shelf = Shelf()
    private var watch: NSObjectProtocol?

    /// The store of macOS can take a while, so it never works in front.
    private actor Shelf {
        /// Made anew after a yes, because one from before knows nothing.
        private var store: EKEventStore?

        private var open: EKEventStore {
            if let store { return store }
            let new = EKEventStore()
            store = new
            return new
        }

        func ask() async {
            _ = try? await EKEventStore().requestFullAccessToEvents()
            store = nil
        }

        func calendars() -> [CalendarName] {
            open.calendars(for: .event).map {
                CalendarName(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "")
            }
        }

        func events(_ start: Date, _ end: Date, _ ids: Set<String>) -> [CalendarEvent] {
            let calendars = open.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
            // None would mean all of them.
            guard !calendars.isEmpty else { return [] }
            return open.events(matching: open.predicateForEvents(withStart: start, end: end, calendars: calendars)).compactMap {
                event in
                // One that repeats has the same name each time.
                guard event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
                let own = event.attendees?.first { $0.isCurrentUser }
                guard own?.participantStatus != .declined else { return nil }
                return CalendarEvent(
                    id: "\(event.calendarItemIdentifier) \(start.timeIntervalSince1970)", title: event.title ?? "", start: start,
                    end: end,
                    isAllDay: event.isAllDay, link: CallLink.first(in: event.url, event.location, event.notes))
            }
        }
    }

    init() {
        watch = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.changed() }
        }
    }

    var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        // Only writing is of no use here, and Selancar never writes.
        default: .refused
        }
    }

    func ask() async {
        await shelf.ask()
        changed()
    }

    func calendars() async -> [CalendarName] { await shelf.calendars() }

    func events(from start: Date, to end: Date, in calendars: Set<String>) async -> [CalendarEvent] {
        await shelf.events(start, end, calendars)
    }
}

/// While somebody only tries Selancar, and in tests: nothing real is read, and macOS asks nothing.
final class NoCalendars: CalendarSource {
    let access = CalendarAccess.notAsked
    let changed = Signal()
    func ask() async {}
    func calendars() async -> [CalendarName] { [] }
    func events(from start: Date, to end: Date, in calendars: Set<String>) async -> [CalendarEvent] { [] }
}
