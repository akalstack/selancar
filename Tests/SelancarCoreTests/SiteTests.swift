import Foundation
import Testing

@testable import SelancarCore

private func page(_ text: String) -> URL { URL(string: text)! }

struct SiteRulesTests {
    @Test func `a permission belongs to one site with its port, and one no is enough`() {
        var rules = SiteRules()
        let site = SiteRules.origin(page("https://meet.example:443/room"))!
        #expect(
            site == "https://meet.example" && SiteRules.origin(page("http://meet.example:8080/")) == "http://meet.example:8080")
        #expect(rules.answer(site, [.camera]) == nil)
        rules.set(true, [.camera], for: site)
        #expect(rules.answer(site, [.camera]) == true && rules.answer(site, [.camera, .microphone]) == nil)
        rules.set(false, [.microphone], for: site)
        #expect(rules.answer(site, [.camera, .microphone]) == false)
        #expect(rules.answer("http://meet.example", [.camera]) == nil)
        rules.set(nil, [.camera, .microphone], for: site)
        #expect(rules.permissions.isEmpty)
    }

    @Test func `a site keeps its own camera, also in the file, and older files still open`() throws {
        var rules = SiteRules()
        let site = "https://meet.example", desk = SiteDevice(id: "a1", name: "Desk Camera")
        rules.choose(desk, .camera, for: site)
        let saved = try JSONDecoder().decode(SiteRules.self, from: JSONEncoder().encode(rules))
        #expect(saved.devices == [site: [.camera: desk]])
        rules.choose(nil, .camera, for: site)
        #expect(rules.devices.isEmpty)
        let older = try JSONDecoder().decode(SiteRules.self, from: Data(#"{"permissions":{},"zooms":{},"awake":[]}"#.utf8))
        #expect(older.devices.isEmpty)
    }

    @Test func `questions read like a sentence`() {
        #expect(SitePermission.phrase([.camera, .microphone]) == "use your camera and microphone")
        #expect(SitePermission.phrase([.location]) == "know where you are")
    }

    @Test func `zoom goes in steps, stops at the ends and forgets the usual size`() {
        var rules = SiteRules()
        let url = page("https://news.example/a")
        let next = rules.changeZoom(of: url, 1)
        #expect(next == 1.1)
        #expect(rules.zoom(of: page("https://NEWS.example/b")) == 1.1 && rules.zoom(of: page("https://other.example")) == 1)
        for _ in 0..<20 { rules.changeZoom(of: url, 1) }
        #expect(rules.zoom(of: url) == 3)
        for _ in 0..<20 { rules.changeZoom(of: url, -1) }
        #expect(rules.zoom(of: url) == 0.5)
        rules.changeZoom(of: url, 0)
        let none = rules.changeZoom(of: nil, 1)
        #expect(rules.zooms.isEmpty && none == nil)
    }

    @Test func `an engine that keeps the zoom gets the old choices once, and they stay for the other engine`() throws {
        var rules = SiteRules()
        rules.changeZoom(of: page("https://news.example"), 1)
        let first = rules.takeZooms()
        rules = try JSONDecoder().decode(SiteRules.self, from: JSONEncoder().encode(rules))
        let second = rules.takeZooms()
        #expect(first == ["news.example": 1.1] && second.isEmpty && rules.zoom(of: page("https://news.example")) == 1.1)
    }

    @Test func `rules from before an engine kept the zoom can be read`() throws {
        let old = Data(#"{"permissions": {}, "zooms": {"news.example": 1.5}, "awake": []}"#.utf8)
        var rules = try JSONDecoder().decode(SiteRules.self, from: old)
        #expect(rules.takeZooms() == ["news.example": 1.5])
    }

    @Test func `a site stays awake with all of its parts`() {
        var rules = SiteRules()
        let answers = [rules.keepAwake("www.Music.example.com"), rules.keepAwake("two words")]
        #expect(answers == [true, false])
        #expect(rules.awake == ["music.example.com"])
        #expect(
            rules.staysAwake(page("https://play.music.example.com/x")) && !rules.staysAwake(page("https://notmusic.example.com")))
        rules.allowSleep("music.example.com")
        #expect(!rules.staysAwake(page("https://music.example.com")))
    }

    @Test func `rules can be written and read`() throws {
        var rules = SiteRules()
        rules.set(true, [.camera], for: "https://a.example")
        rules.changeZoom(of: page("https://a.example"), 1)
        #expect(try JSONDecoder().decode(SiteRules.self, from: JSONEncoder().encode(rules)) == rules)
    }
}

struct SleepTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// The person reads these, and Chromium's cannot be changed.
    @Test func `settings say the times that are true for the engine`() {
        #expect(MemorySaving.balanced.summary(byChromium: false) == "Tabs sleep after 1 hour")
        #expect(MemorySaving.balanced.summary(byChromium: true) == "Tabs sleep after 4 hours")
        #expect(MemorySaving.maximum.summary(byChromium: false) == "Tabs sleep after 10 minutes")
        #expect(MemorySaving.off.summary(byChromium: true) == "Tabs never sleep")
    }

    /// Tab 0 is the oldest, and every next one was used a minute later.
    private func tabs(_ count: Int) -> (TabList, [TabID]) {
        var list = TabList()
        let ids = (0..<count).map {
            list.open(url: page("https://site\($0).example/"), at: start.addingTimeInterval(Double($0) * 60))
        }
        return (list, ids)
    }

    private func plan(
        _ list: TabList, _ ids: [TabID], _ saving: MemorySaving = .balanced, after minutes: Double,
        rules: SiteRules = SiteRules(),
        _ pressure: MemoryPressure = .normal
    ) -> [TabID] {
        SleepPlan.tabs(
            in: list, loaded: Set(ids), saving: saving, rules: rules, pressure: pressure,
            now: start.addingTimeInterval(minutes * 60)
        ).flatMap { $0 }
    }

    @Test func `unused tabs sleep after their time, the oldest first, and never the one in view`() {
        let (list, ids) = tabs(5)
        #expect(plan(list, ids, after: 59).isEmpty)
        #expect(plan(list, ids, after: 62.5) == [ids[0], ids[1]])
        #expect(plan(list, ids, after: 10_000) == Array(ids.dropLast()))
        #expect(plan(list, ids, .maximum, after: 11.5) == [ids[0]])
        #expect(plan(list, ids, .off, after: 10_000, .critical).isEmpty)
    }

    @Test func `pinned tabs, chosen sites and tabs that sleep already are left alone`() {
        var (list, ids) = tabs(5)
        list.setPinned(true, ids[0])
        var rules = SiteRules()
        rules.keepAwake("site1.example")
        #expect(plan(list, [ids[0], ids[1], ids[2]], after: 10_000, rules: rules) == [ids[2]])
    }

    @Test func `a split view sleeps as a whole, and only when none of it is in view`() {
        var (list, ids) = tabs(5)
        list.openSideBySide([ids[1], ids[4]])
        #expect(plan(list, ids, after: 10_000) == [ids[0], ids[2], ids[3]])
        list.select(ids[3], at: start.addingTimeInterval(20 * 60))
        #expect(plan(list, ids, after: 75) == [ids[0], ids[2]], "one of the pages was just used")
        #expect(Set(plan(list, ids, after: 10_000)) == Set([ids[0], ids[2], ids[1], ids[4]]))
    }

    @Test func `when memory is short a few sleep sooner, and all of them when it is critical`() {
        let (list, ids) = tabs(9)
        #expect(plan(list, ids, after: 15, .short) == Array(ids.prefix(4)))
        #expect(plan(list, ids, after: 15, .critical) == Array(ids.dropLast()))
        #expect(plan(list, ids, after: 15).isEmpty)
    }

    @Test func `sleep other tabs takes everything but what is in view`() {
        var (list, ids) = tabs(4)
        list.setPinned(true, ids[0])
        #expect(SleepPlan.others(in: list, loaded: Set(ids)) == [ids[1], ids[2]])
    }
}

struct DownloadTests {
    @Test(arguments: [
        ("../../etc/passwd", "-..-etc-passwd"), (".hidden", "hidden"), ("", "Download"), ("...", "Download"),
        ("photo\u{202E}gpj.exe", "photogpj.exe"), ("a/b:c.pdf", "a-b-c.pdf"),
    ]) func `names cannot leave the folder, hide or lie`(_ name: String, _ safe: String) {
        #expect(Downloads.safeName(name) == safe)
    }

    @Test func `long names keep their ending`() {
        let name = Downloads.safeName(String(repeating: "ü", count: 300) + ".pdf")
        #expect(name.utf8.count <= 230 && name.hasSuffix("ü.pdf"))
    }

    @Test func `a taken name gets a number before its ending`() {
        let taken: Set = ["a.pdf", "a 2.pdf", "b.tar.gz", "c"]
        #expect(Downloads.freeName("a.pdf", isTaken: taken.contains) == "a 3.pdf")
        #expect(Downloads.freeName("b.tar.gz", isTaken: taken.contains) == "b 2.tar.gz")
        #expect(Downloads.freeName("c", isTaken: taken.contains) == "c 2")
    }

    @Test func `progress counts what is known, and clearing leaves what is running`() {
        var list = Downloads()
        var half = Download(name: "half", source: nil), unknown = Download(name: "unknown", source: nil)
        (half.received, half.total) = (50, 100)
        unknown.received = 10
        list.add(half)
        list.add(unknown)
        #expect(list.progress == 0.5 && list.all.map(\.name) == ["unknown", "half"])
        list.update(half.id) { $0.state = .done }
        #expect(list.progress == nil)
        list.removeFinished()
        list.remove([unknown.id])
        #expect(list.all.map(\.name) == ["unknown"])
        list.endAll()
        #expect(list.running.isEmpty)
    }
}
