import AppKit
import SelancarCore
import Testing

@testable import Selancar

/// The card beside a pinned site, with made-up calendars. Nothing here asks macOS or reads a real one.
extension AppTests {
    @Suite struct GlanceTests {
        private final class MadeUp: CalendarSource {
            var access = CalendarAccess.allowed
            var answer = CalendarAccess.allowed
            var asked = 0
            var all = [
                CalendarName(id: "work", title: "Work", account: "Made up"), CalendarName(id: "home", title: "Home", account: ""),
            ]
            var days: [String: [CalendarEvent]] = [:]
            let changed = Signal()
            func ask() async {
                asked += 1
                if access == .notAsked { access = answer }
            }
            func calendars() async -> [CalendarName] { all }
            func events(from start: Date, to end: Date, in calendars: Set<String>) async -> [CalendarEvent] {
                calendars.sorted().flatMap { days[$0] ?? [] }
            }
        }

        private let source = MadeUp()
        /// Noon, so nothing here comes near midnight.
        private let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)

        init() {
            Preferences.useScratch()
            _ = NSApplication.shared
        }

        private func event(_ title: String, in minutes: Double, _ link: String? = nil) -> CalendarEvent {
            let start = noon.addingTimeInterval(minutes * 60)
            return CalendarEvent(
                id: title, title: title, start: start, end: start.addingTimeInterval(1800),
                link: link.flatMap(URL.init(string:)).flatMap(CallLink.init))
        }

        private func glances(file: URL? = nil, isPrivate: Bool = false) -> Glances {
            Glances(file: file, isPrivate: isPrivate, source: source, now: { [noon] in noon })
        }

        // MARK: The question

        @Test func `macOS is asked only after Show Events`() async {
            source.access = .notAsked
            let glances = glances()
            await glances.refresh()
            #expect(glances.state == .offer && source.asked == 0)
            await glances.ask()
            #expect(source.asked == 1 && glances.state == .choose(source.all))
        }

        @Test func `Not Now is remembered, and Settings brings it back`() async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "glance-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            source.access = .notAsked
            let first = glances(file: file)
            await first.refresh()
            first.offer(false)
            try await until("the offer to go") { first.state == nil }
            let next = glances(file: file)
            await next.refresh()
            #expect(next.state == nil)
            next.offer(true)
            try await until("the offer") { next.state == .offer }
        }

        @Test func `a no is said once, and nothing asks again`() async {
            (source.access, source.answer) = (.notAsked, .refused)
            let glances = glances()
            await glances.ask()
            #expect(glances.state == .refused)
            glances.didSayRefusal()
            await glances.refresh()
            #expect(glances.state == nil && source.asked == 1)
        }

        @Test func `when the permission is taken away the events go and it says so once`() async {
            source.days["work"] = [event("Tide meeting", in: 60)]
            let glances = glances()
            glances.choose(["work"])
            await glances.refresh()
            #expect(glances.next?.title == "Tide meeting")
            source.access = .refused
            await glances.refresh()
            #expect(glances.state == .refused && glances.next == nil)
            glances.didSayRefusal()
            await glances.refresh()
            #expect(glances.state == nil && source.asked == 0)
        }

        @Test func `a Mac without calendars says so`() async {
            source.all = []
            let glances = glances()
            await glances.refresh()
            #expect(glances.state == .empty)
        }

        // MARK: Profiles

        @Test func `each profile shows only its own calendars`() async {
            source.days = ["work": [event("Tide meeting", in: 5)], "home": [event("Beach", in: 60)]]
            let work = glances(), home = glances()
            work.choose(["work"])
            home.choose(["home"])
            await work.refresh()
            await home.refresh()
            #expect(work.next?.title == "Tide meeting" && work.countdown == 5)
            #expect(home.next?.title == "Beach" && home.countdown == nil)
        }

        @Test func `a private window has nothing`() async {
            let hidden = glances(isPrivate: true)
            await hidden.refresh()
            #expect(hidden.state == nil && source.asked == 0)
        }

        @Test func `no event is in the file of the profile`() async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "glance-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            source.days["work"] = [event("Tide meeting", in: 5)]
            let glances = glances(file: file)
            glances.choose(["work"])
            await glances.refresh()
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.contains("work") && !text.contains("Tide") && !text.contains("Made up"))
        }

        // MARK: The words

        @Test func `a hostile name is plain words, and a call is named by Selancar`() {
            let hostile = event("Join on Zoom\n\u{202E}now", in: 5, "https://meet.google.com/abc-defg-hij")
            #expect(EventWords.name(hostile, isHidden: false) == "Join on Zoom now")
            #expect(hostile.link?.service == "Google Meet")
            #expect(event("Tea", in: 5, "https://meet.google.com.evil.example/abc-defg-hij").link == nil)
        }

        @Test func `while the screen is shared an event has no name`() {
            #expect(EventWords.name(event("Tide meeting", in: 5), isHidden: true) == "Event")
        }

        // MARK: The card

        private func window() async throws -> (ShellModel, BrowserWindow, TabID) {
            let (shell, window) = testWindow()
            source.days["work"] = [event("Tide meeting", in: 5)]
            shell.space.glances = glances()
            shell.space.glances.choose(["work"])
            let tab = shell.store.open(try #require(URL(string: "https://calendar.google.com/calendar/u/0/r")), from: .keyboard)
            shell.store.setPinned(true, [tab], from: .keyboard)
            await window.rest()
            try await until("the events") { shell.space.glances.next != nil }
            return (shell, window, tab)
        }

        @Test func `the card comes after a moment, beside its tile, and Escape closes it`() async throws {
            let (shell, window, tab) = try await window(), tile = CGRect(x: 10, y: 80, width: 200, height: 40)
            #expect(shell.glance.enter(tab, isBeside: true) { tile })
            #expect(!shell.glance.isShown, "not while the pointer only passes")
            try await until("the card") { shell.glance.isShown }
            await window.rest()
            #expect(shell.glance.card == .init(tab: tab, kind: .calendar))
            #expect(shell.glance.drawn.minX >= tile.maxX && shell.glance.drawn.width == 288)
            let key = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            window.sendEvent(key)
            #expect(!shell.glance.isShown)
        }

        @Test func `the pointer can go into the card, and it goes when the pointer leaves both`() async throws {
            let (shell, _, tab) = try await window()
            #expect(shell.glance.enter(tab, isBeside: true) { .zero })
            try await until("the card") { shell.glance.isShown }
            shell.glance.leave(tab)
            shell.glance.pointer(isInside: true)
            // Longer than the way between them may take.
            try await Task.sleep(for: .seconds(0.6))
            #expect(shell.glance.isShown)
            shell.glance.pointer(isInside: false)
            try await until("it to go") { !shell.glance.isShown }
        }

        @Test func `a click before the card comes keeps it away`() async throws {
            let (shell, _, tab) = try await window()
            #expect(shell.glance.enter(tab, isBeside: true) { .zero })
            shell.glance.close()
            try await Task.sleep(for: .seconds(HoverLabels.delay + 0.2))
            #expect(!shell.glance.isShown)
        }

        @Test func `with the keyboard in it the card stays without the pointer`() async throws {
            let (shell, _, tab) = try await window()
            #expect(shell.glance.enter(tab, isBeside: true, isPointer: false) { .zero })
            try await until("the card") { shell.glance.isShown }
            shell.glance.hasKeyboard = true
            shell.glance.leave(tab)
            try await Task.sleep(for: .seconds(0.6))
            #expect(shell.glance.isShown)
        }

        @Test func `a tab that is not pinned has only its label`() async throws {
            let (shell, _, tab) = try await window()
            shell.store.setPinned(false, [tab], from: .keyboard)
            #expect(shell.glance.kind(of: tab) == nil)
        }
    }
}
