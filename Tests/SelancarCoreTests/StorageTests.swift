import Foundation
import Testing

@testable import SelancarCore

/// A folder of its own for each test, gone afterwards.
final class TestFolder {
    let url = FileManager.default.temporaryDirectory.appending(
        path: "selancar-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    init() { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

private func page(_ text: String) -> URL { URL(string: text)! }

struct HistoryTests {
    private let folder = TestFolder()
    private var file: URL { folder.url.appending(path: "history.sqlite") }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func `a page is listed once, at its last visit, with its newest title`() async {
        let history = History(file: file)
        await history.visit(page("https://a.example/"), title: "Old", at: now)
        await history.visit(page("https://b.example/"), title: "B", at: now.addingTimeInterval(10))
        await history.visit(page("https://a.example/"), title: "", at: now.addingTimeInterval(20))
        await history.setTitle("New", of: page("https://a.example/"))
        let pages = await history.pages()
        #expect(pages.map(\.title) == ["New", "B"])
        #expect(pages[0].visits == 2 && pages[0].last == now.addingTimeInterval(20))
    }

    @Test func `a page that was only passed keeps its line and loses that visit`() async {
        let history = History(file: file)
        await history.visit(page("https://a.example/"), title: "A", at: now)
        await history.passed(page("https://a.example/"))
        await history.passed(page("https://a.example/"))
        #expect(await history.pages().map(\.visits) == [0])
        await history.visit(page("https://a.example/"), title: "A", at: now)
        #expect(await history.pages().map(\.visits) == [1])
    }

    @Test func `it is still there after a restart, and what is not of the web never gets in`() async {
        await History(file: file).add([
            HistoryEntry(url: page("https://a.example/"), title: "A", last: now),
            HistoryEntry(url: page("file:///etc/hosts"), title: "File", last: now),
            HistoryEntry(url: page("about:blank"), title: "", last: now),
        ])
        #expect(await History(file: file).pages().map(\.title) == ["A"])
    }

    @Test func `every word is searched in title and address, and signs of the database are only signs`() async {
        let history = History(file: file)
        await history.visit(page("https://surf.example/tide_table"), title: "Tide tables for 100% of the coast", at: now)
        await history.visit(page("https://surf.example/tideXtable"), title: "Other", at: now)
        #expect(await history.pages(matching: "coast surf").count == 1)
        #expect(await history.pages(matching: "tide_table").count == 1)
        #expect(await history.pages(matching: "100%").count == 1)
        #expect(await history.pages(matching: "'; DROP TABLE pages; --").isEmpty)
        #expect(await history.count == 2)
    }

    @Test func `deleting takes single pages, a site, a time or everything, also out of the file`() async throws {
        let history = History(file: file)
        for (index, site) in ["one", "two", "three", "four"].enumerated() {
            await history.visit(
                page("https://\(site).example/secretword\(index)"), title: site, at: now.addingTimeInterval(Double(index) * 100))
        }
        await history.delete([page("https://one.example/secretword0")])
        await history.deleteSite("two.example")
        #expect(await history.pages().map(\.title) == ["four", "three"])
        await history.delete(since: now.addingTimeInterval(250))
        #expect(await history.pages().map(\.title) == ["three"])
        await history.delete(since: nil)
        #expect(await history.count == 0)
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.url.path) {
            let bytes = try Data(contentsOf: folder.url.appending(path: name))
            #expect(bytes.range(of: Data("secretword".utf8)) == nil, "\(name) still holds a deleted address")
        }
    }

    @Test func `suggestions prefer what is used often and lately`() async {
        let history = History(file: file)
        await history.add([
            HistoryEntry(
                url: page("https://old.example/"), title: "Old", visits: 20, last: now.addingTimeInterval(-300 * 86_400)),
            HistoryEntry(url: page("https://daily.example/"), title: "Daily", visits: 12, last: now.addingTimeInterval(-86_400)),
            HistoryEntry(url: page("https://once.example/"), title: "Once", visits: 1, last: now),
        ])
        #expect(await history.suggestions(for: "", now: now).map(\.title) == ["Daily", "Once", "Old"])
        #expect(await history.frequentSites() == ["old.example", "daily.example"])
    }

    @Test func `a private window keeps nothing`() async {
        let history = History(file: nil)
        await history.visit(page("https://a.example/"), title: "A")
        #expect(await history.pages().isEmpty)
    }

    @Test func `a broken file is put aside and history begins again`() async throws {
        try Data("this is not a database, but it is long enough to be taken for one by mistake".utf8).write(to: file)
        let history = History(file: file)
        await history.visit(page("https://a.example/"), title: "A")
        #expect(await history.count == 1)
        #expect(FileManager.default.fileExists(atPath: file.path + ".broken"))
    }

    @Test func `days begin at midnight`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        let midnight = calendar.startOfDay(for: now)
        let entries = [midnight.addingTimeInterval(60), midnight.addingTimeInterval(1), midnight.addingTimeInterval(-1)].map {
            HistoryEntry(url: page("https://a.example/\($0.timeIntervalSince1970)"), title: "", last: $0)
        }
        #expect(HistoryDay.days(entries, calendar: calendar).map(\.entries.count) == [2, 1])
    }
}

struct BookmarkTests {
    private let a = Bookmark("A", url: page("https://a.example/"))
    private let b = Bookmark("B", url: page("https://b.example/"))

    @Test func `folders hold pages, and moving keeps them whole`() {
        let folder = Bookmark(folder: "Recipes", [b]), inner = Bookmark(folder: "Cakes")
        var marks = Bookmarks([a, folder])
        marks.insert([inner], in: folder.id)
        marks.move([a.id], to: inner.id)
        #expect(marks.found.map(\.folder) == ["Recipes", "Cakes"])
        #expect(marks.parent(of: a.id) == inner.id && marks.folders.map(\.depth) == [0, 1])
        let before = marks
        marks.move([folder.id], to: inner.id)
        #expect(marks == before, "a folder cannot go into itself")
        marks.move([a.id, b.id], to: nil)
        #expect(marks.items.map(\.title) == ["Recipes", "B", "A"])
    }

    @Test func `removing a folder removes what is in it, and gives it back for Undo`() {
        let folder = Bookmark(folder: "Recipes", [b])
        var marks = Bookmarks([a, folder])
        let removed = marks.remove([folder.id])
        #expect(marks.pages == [a] && removed == [folder])
        marks.insert(removed)
        #expect(marks.bookmark(of: b.url!) == b)
    }

    @Test func `an import joins folders of the same name and adds nothing twice`() {
        var marks = Bookmarks([a, Bookmark(folder: "Work", [b])])
        let other = [
            Bookmark("A again", url: a.url!),
            Bookmark(folder: "Work", [Bookmark("B again", url: b.url!), Bookmark("C", url: page("https://c.example/"))]),
        ]
        let added = marks.merge(other)
        #expect(added == 1)
        #expect(marks.items.count == 2 && marks.pages.map(\.title) == ["A", "B", "C"])
        let again = marks.merge(other)
        #expect(again == 0)
    }
}

struct SavedFileTests {
    private let folder = TestFolder()

    @Test func `only the last of many changes is written, and flush does not wait for the delay`() async {
        let url = folder.url.appending(path: "deep/value.json")
        let file = SavedFile<[Int]>(url, delay: 60)
        for number in 0..<50 { file.save([number]) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(await file.load() == [49], "what waits counts already")
        await file.flush()
        #expect(await SavedFile<[Int]>(url).load() == [49])
    }

    @Test func `a broken file is put aside, and nothing is written without a place`() async throws {
        let url = folder.url.appending(path: "value.json")
        try Data("{".utf8).write(to: url)
        #expect(await SavedFile<[Int]>(url).load() == nil)
        #expect(FileManager.default.fileExists(atPath: url.path + ".broken"))
        let nowhere = SavedFile<[Int]>(nil)
        nowhere.save([1])
        await nowhere.flush()
        #expect(await nowhere.load() == nil)
    }
}

struct SessionTests {
    private let profile = Profile.ID()

    private func list() -> (TabList, [TabID]) {
        var list = TabList()
        let ids = (0..<6).map { list.open(url: page("https://site\($0).example/"), title: "\($0)") }
        list.setPinned(true, ids[0])
        list.group([ids[1], ids[2]], name: "Work", color: .teal)
        list.openSideBySide([ids[3], ids[4]])
        list.select(ids[4])
        return (list, ids)
    }

    @Test func `groups, split views, pins and the tab in view survive the way through the file`() throws {
        let (list, ids) = list()
        let session = SavedSession(windows: [
            SavedWindow(profile: profile, tabs: list, frame: CGRect(x: 1, y: 2, width: 900, height: 600))
        ])
        let back = try JSONDecoder().decode(SavedSession.self, from: JSONEncoder().encode(session))
        #expect(back == session)
        let tabs = back.windows[0].tabs
        #expect(tabs.activeID == ids[4] && tabs.pinned.map(\.id) == [ids[0]])
        #expect(tabs.groups.map(\.name) == ["Work"] && tabs.split(of: ids[3])?.panes == [ids[3], ids[4]])
    }

    @Test func `profiles that share a window come back together, each in its place, also from an older file`() throws {
        let other = Profile.ID()
        var front = SavedWindow(profile: profile, tabs: TabList()), away = SavedWindow(profile: other, tabs: TabList())
        (front.place, away.place, away.isAway) = (0, 0, true)
        let alone = SavedWindow(profile: other, tabs: TabList())
        let session = SavedSession(windows: [away, front, alone])
        let back = try JSONDecoder().decode(SavedSession.self, from: JSONEncoder().encode(session))
        #expect(SavedSession.byWindow(back.windows).map(\.count) == [2, 1])
        #expect(SavedSession.byWindow([alone, alone]).map(\.count) == [1, 1], "older files have no place")
    }

    @Test func `an empty new tab is not kept, one with a draft is`() {
        var (list, _) = list()
        let empty = list.open(url: nil), draft = list.open(url: nil)
        let saved = list.saved(drafts: [draft: "half a thought", empty: ""])
        #expect(saved[empty] == nil && saved[draft] != nil && saved.tabs.count == 7)
        #expect(!saved.canReopen)
    }

    @Test func `whoever starts with a new tab keeps only pinned tabs, but a crash brings back everything`() {
        let (list, ids) = list()
        var session = SavedSession(windows: [SavedWindow(profile: profile, tabs: list)])
        let calm = session.start(.newTab)
        #expect(calm.windows[0].tabs.tabs.map(\.id) == [ids[0]] && calm.opensNewTab && calm.crashes == 0)
        session.endedWell = false
        let crashed = session.start(.newTab)
        #expect(crashed.windows[0].tabs.tabs.count == 6 && !crashed.opensNewTab && crashed.crashes == 1)
        var updated = SavedSession(windows: session.windows)
        updated.isRestarting = true
        #expect(updated.start(.newTab).windows[0].tabs.tabs.count == 6, "a restart for an update loses nothing")
        #expect(!updated.start(.newTab).opensNewTab)
        session.crashes = 1
        #expect(session.start(.lastTabs).opensNewTab, "the page that crashes twice stays asleep")
    }
}

struct ProfileTests {
    @Test func `there is always one profile, and every new one has its own color`() throws {
        var list = ProfileList()
        let isGone = list.remove(list.first.id)
        #expect(!isGone)
        let work = list.add(name: " Work ")
        #expect(work.name == "Work" && work.color != list.first.color && work.letter == "W")
        list.remove(list.first.id)
        #expect(list.all == [work])
        #expect(try JSONDecoder().decode(ProfileList.self, from: Data(#"{"all":[]}"#.utf8)).all.count == 1)
    }

    @Test func `a site opens in its profile, unless the person is on it or signs in for another site`() throws {
        var list = ProfileList()
        let home = list.first.id, work = list.add(name: "Work")
        list.setHome(of: "tracker.example", work.id)
        let site = page("https://tracker.example/board")
        #expect(list.home(of: site, in: home) == work && list.home(of: site, in: work.id) == nil)
        #expect(list.home(of: page("https://other.example/"), in: home) == nil)
        #expect(list.home(of: site, in: home, from: page("https://mail.example/")) == work)
        #expect(list.home(of: site, in: home, from: page("https://tracker.example/")) == nil)
        for query in ["client_id=1&redirect_uri=https://other.example", "SAMLRequest=x"] {
            #expect(list.home(of: page("https://tracker.example/login?\(query)"), in: home) == nil)
        }
        #expect(ProfileList.site(of: page("file:///etc/hosts")) == nil && ProfileList.site(of: page("about:blank")) == nil)
        #expect(try JSONDecoder().decode(ProfileList.self, from: JSONEncoder().encode(list)) == list)
        list.remove(work.id)
        #expect(list.sites.isEmpty, "the rules of a profile go with it")
    }

    @Test func `a list from before sites had a profile can still be read`() throws {
        struct Old: Encodable { let all: [Profile] }
        let old = Old(all: [Profile(name: "Personal", color: .blue)])
        let list = try JSONDecoder().decode(ProfileList.self, from: JSONEncoder().encode(old))
        #expect(list.all == old.all && list.sites.isEmpty)
    }

    @Test func `the first profile keeps the folder Apple's list names, and no other one ever gets it`() throws {
        var list = ProfileList()
        let first = list.first.id, work = list.add(name: "Work").id
        #expect(list.engineFolder(of: first) == "Default" && list.engineFolder(of: work) != "Default")
        let folder = list.engineFolder(of: work)
        list.remove(first)
        let read = try JSONDecoder().decode(ProfileList.self, from: JSONEncoder().encode(list))
        #expect(read.first.id == work && read.engineFolder(of: work) == folder)
        struct Old: Encodable { let all: [Profile] }
        let old = Old(all: [Profile(name: "Personal", color: .blue), Profile(name: "Work", color: .green)])
        let before = try JSONDecoder().decode(ProfileList.self, from: JSONEncoder().encode(old))
        #expect(before.all.map { before.engineFolder(of: $0.id) == "Default" } == [true, false])
    }
}
