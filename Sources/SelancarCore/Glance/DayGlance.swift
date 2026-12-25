import Foundation

/// An event of a calendar of the Mac. It is only in memory, for the card, and is written nowhere.
public struct CalendarEvent: Equatable, Sendable, Identifiable {
    public var id: String
    /// As somebody else wrote it. Only `name` is shown.
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var link: CallLink?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, link: CallLink? = nil) {
        (self.id, self.title, self.start, self.end, self.isAllDay, self.link) = (id, title, start, end, isAllDay, link)
    }

    /// One line of plain text. Nil when nothing is left of it.
    public var name: String? { AddressTitle.shown(title, beside: "") }
}

/// What the card of a calendar says at one moment.
public struct DayGlance: Equatable, Sendable {
    /// The one that counts now. Nil when nothing more is today.
    public var next: CalendarEvent?
    public var rest: [CalendarEvent] = []
    /// More of today than the card has room for.
    public var more = 0
    /// Minutes until an event, from ten minutes before it. For the tile, which says nothing else ever.
    public var countdown: Int?
    /// When something of this can be different, so nobody has to look all the time.
    public var changes: Date?

    public static let mostRest = 4
    public static let soon = 10.0 * 60

    public init(_ events: [CalendarEvent], at now: Date, in calendar: Calendar = .autoupdatingCurrent) {
        let day = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        // One that repeats comes once for each time, so the same name with another start is another event.
        var seen: Set<String> = []
        let events =
            events
            .filter { $0.end > now || $0.start == $0.end && $0.start >= now }
            // Right after midnight still counts when it is close.
            .filter { $0.start < tomorrow || !$0.isAllDay && $0.start.timeIntervalSince(now) <= Self.soon }
            .filter { seen.insert("\($0.id) \($0.start.timeIntervalSince1970)").inserted }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        let timed = events.filter { !$0.isAllDay }, coming = timed.filter { $0.start > now }
        let isClose = coming.first.map { $0.start.timeIntervalSince(now) <= Self.soon } == true
        // One that begins in a few minutes counts more than the one that is going on.
        next = isClose ? coming.first : timed.last { $0.start <= now } ?? coming.first ?? events.first
        let others = timed.filter { $0 != next } + events.filter { $0.isAllDay && $0 != next }
        rest = Array(others.prefix(Self.mostRest))
        more = others.count - rest.count
        if isClose, let first = coming.first { countdown = max(1, Int((first.start.timeIntervalSince(now) / 60).rounded(.up))) }
        changes = Self.change(after: now, coming, timed, countdown != nil, tomorrow)
    }

    private static func change(
        after now: Date, _ coming: [CalendarEvent], _ timed: [CalendarEvent], _ counts: Bool, _ tomorrow: Date
    ) -> Date {
        var times = [tomorrow] + timed.map(\.end) + coming.map(\.start) + coming.map { $0.start.addingTimeInterval(-soon) }
        if counts, let first = coming.first {
            // At each full minute before it begins.
            let left = first.start.timeIntervalSince(now)
            times.append(now.addingTimeInterval(left.truncatingRemainder(dividingBy: 60) + 0.05))
        }
        return times.filter { $0 > now }.min() ?? tomorrow
    }
}

/// Which pinned sites have something to say at a glance.
public enum GlanceSite: Equatable, Sendable {
    case calendar, gitHub

    public init?(_ url: URL?) {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return nil }
        let path = url.path()
        switch host {
        case "calendar.google.com", "calendar.proton.me", "calendar.notion.so", "calendar.yahoo.com", "calendar.zoho.com":
            self = .calendar
        case "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft", "www.icloud.com":
            guard path.hasPrefix("/calendar") else { return nil }
            self = .calendar
        case "github.com": self = .gitHub
        default: return nil
        }
    }
}

/// What the person chose for one profile. The names of calendars are not in it, and no event ever is.
public struct GlanceChoice: Codable, Equatable, Sendable {
    /// False after Not Now. Settings has it again.
    public var isOffered = true
    /// By the names macOS has for them. Nil until the person chose.
    public var calendars: Set<String>?
    /// The person knows that macOS does not allow it. Nothing says it again but Settings.
    public var saidRefusal = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOffered = try values.decodeIfPresent(Bool.self, forKey: .isOffered) ?? true
        calendars = try values.decodeIfPresent(Set<String>.self, forKey: .calendars)
        saidRefusal = try values.decodeIfPresent(Bool.self, forKey: .saidRefusal) ?? false
    }
}
