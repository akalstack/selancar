import Foundation
import Testing

@testable import SelancarCore

/// Made-up days, at a time that each test chooses.
@Suite struct DayGlanceTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jakarta") ?? .gmt
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private func event(_ id: String, _ start: Date, minutes: Double = 30, isAllDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: start, end: start.addingTimeInterval(minutes * 60), isAllDay: isAllDay)
    }

    private func glance(_ events: [CalendarEvent], _ now: Date) -> DayGlance { DayGlance(events, at: now, in: calendar) }

    @Test func `a free day has nothing, and is looked at again at midnight`() {
        let day = glance([], at(9))
        #expect(day.next == nil && day.rest.isEmpty && day.countdown == nil && day.changes == at(0, day: 11))
    }

    @Test func `the one that is going on counts until another begins in a few minutes`() {
        let events = [event("now", at(9), minutes: 60), event("soon", at(10))]
        #expect(glance(events, at(9, 30)).next?.id == "now")
        #expect(glance(events, at(9, 51)).next?.id == "soon")
        #expect(glance(events, at(9, 51)).countdown == 9)
    }

    @Test func `the tile counts from ten minutes before and at no other time`() {
        let events = [event("a", at(10))]
        #expect(glance(events, at(9, 49)).countdown == nil)
        #expect(glance(events, at(9, 49)).changes == at(9, 50))
        #expect(glance(events, at(9, 50)).countdown == 10)
        #expect(glance(events, at(10)).countdown == nil)
    }

    @Test func `an event of the whole day comes after those with a time`() {
        let day = glance([event("holiday", at(0), minutes: 1440, isAllDay: true), event("a", at(15))], at(9))
        #expect(day.next?.id == "a" && day.rest.map(\.id) == ["holiday"] && day.countdown == nil)
        #expect(glance([event("holiday", at(0), minutes: 1440, isAllDay: true)], at(9)).next?.id == "holiday")
    }

    @Test func `of twenty events four more are named and the rest counted`() {
        let day = glance((0..<20).map { event("e\($0)", at(10, $0 * 5)) }, at(9))
        #expect(day.next?.id == "e0" && day.rest.map(\.id) == ["e1", "e2", "e3", "e4"] && day.more == 15)
    }

    @Test func `one that repeats is there once for each time`() {
        let day = glance([event("daily", at(10)), event("daily", at(14)), event("daily", at(14))], at(9))
        #expect(day.next?.start == at(10) && day.rest.map(\.start) == [at(14)])
    }

    @Test func `midnight cuts the day, but not one that begins right after it`() {
        let events = [
            event("late", at(23), minutes: 120), event("early", at(0, 5, day: 11), minutes: 15), event("morning", at(9, day: 11)),
        ]
        #expect(glance(events, at(23, 30)).next?.id == "late" && glance(events, at(23, 30)).rest.isEmpty)
        #expect(glance(events, at(23, 56)).next?.id == "early")
        #expect(glance(events, at(0, 30, day: 11)).next?.id == "late")
    }

    @Test func `in another time zone the same moment belongs to another day`() {
        var far = calendar
        far.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        // 8 in the morning in Jakarta is the evening before in Los Angeles.
        let events = [event("a", at(8))]
        #expect(DayGlance(events, at: at(1), in: calendar).next?.id == "a")
        #expect(DayGlance(events, at: at(1), in: far).next?.id == "a")
        #expect(DayGlance([event("b", at(16))], at: at(1), in: far).next == nil)
    }

    @Test func `the name of an event is one line without signs that turn it around`() {
        var hostile = event("x", at(10))
        hostile.title = "Tea\n\n\u{202E}moc.live\u{2066}\u{0007}"
        #expect(hostile.name == "Tea moc.live")
        hostile.title = "\u{200B}\u{202E}"
        #expect(hostile.name == nil)
    }

    @Test func `only calendars and GitHub have something at a glance`() {
        #expect(GlanceSite(URL(string: "https://calendar.google.com/calendar/u/0/r")) == .calendar)
        #expect(GlanceSite(URL(string: "https://outlook.office.com/calendar/view")) == .calendar)
        #expect(GlanceSite(URL(string: "https://outlook.office.com/mail/")) == nil)
        #expect(GlanceSite(URL(string: "https://github.com/notifications")) == .gitHub)
        #expect(GlanceSite(URL(string: "https://calendar.google.com.evil.example/")) == nil)
        #expect(GlanceSite(nil) == nil)
    }
}
