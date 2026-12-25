import Foundation
import Testing

@testable import SelancarCore

private func page(_ text: String) -> URL { URL(string: text)! }

/// A made-up Chrome, written in its formats. No real browser is ever read by a test.
private final class MadeUpChrome {
    private let folder = TestFolder()
    var library: URL { folder.url }
    private var root: URL { library.appending(path: "Application Support/Google/Chrome") }
    var profile: URL { root.appending(path: "Profile 1") }

    init() throws {
        let files = FileManager.default
        try files.createDirectory(at: profile.appending(path: "Sessions"), withIntermediateDirectories: true)
        try files.createDirectory(at: root.appending(path: "Default"), withIntermediateDirectories: true)
        try write(
            #"{"profile":{"last_used":"Profile 1","info_cache":{"Default":{"name":"Home"},"Profile 1":{"name":"Work"},"Gone":{"name":"Old"},"../..":{"name":"Bad"}}}}"#,
            to: root.appending(path: "Local State"))
    }

    func write(_ text: String, to url: URL) throws { try Data(text.utf8).write(to: url) }

    static func time(_ seconds: Double) -> Int64 { Int64((seconds + 11_644_473_600) * 1_000_000) }

    func setBookmarks(_ bar: String, other: String = "") throws {
        try write(
            #"{"version":1,"roots":{"bookmark_bar":{"type":"folder","name":"Bookmarks bar","children":[\#(bar)]},"other":{"type":"folder","name":"Other","children":[\#(other)]}}}"#,
            to: profile.appending(path: "Bookmarks"))
    }

    static func mark(_ name: String, _ url: String) -> String {
        #"{"type":"url","guid":"\#(name)","name":"\#(name)","url":"\#(url)","date_added":"\#(time(1_700_000_000))"}"#
    }

    /// Adds visits to the history. The same address again is one more visit.
    func visit(_ pages: [(String, String, Double)]) throws {
        let database = try Database(path: profile.appending(path: "History").path)
        try database.run(
            "CREATE TABLE IF NOT EXISTS urls (id INTEGER PRIMARY KEY AUTOINCREMENT, url LONGVARCHAR UNIQUE, title LONGVARCHAR, visit_count INTEGER, hidden INTEGER DEFAULT 0)"
        )
        try database.run(
            "CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY AUTOINCREMENT, url INTEGER, visit_time INTEGER)")
        for (url, title, time) in pages {
            try database.run("INSERT OR IGNORE INTO urls (url, title) VALUES (?, ?)", [.text(url), .text(title)])
            try database.run(
                "INSERT INTO visits (url, visit_time) SELECT id, ? FROM urls WHERE url = ?",
                [.number(Self.time(time)), .text(url)])
        }
    }
}

/// Writes the file Chrome keeps its open tabs in.
private struct SessionWriter {
    var data = Data("SNSS".utf8) + bytes(Int32(3))

    static func bytes(_ value: some FixedWidthInteger) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func filled(_ data: Data) -> Data { data + Data(count: (4 - data.count % 4) % 4) }

    mutating func add(_ kind: UInt8, _ body: Data) { data += Self.bytes(UInt16(body.count + 1)) + [kind] + body }
    mutating func add(_ kind: UInt8, _ values: Int32...) { add(kind, values.reduce(Data()) { $0 + Self.bytes($1) }) }

    mutating func page(tab: Int32, index: Int32, _ url: String, _ title: String) {
        let text = Array(title.utf16)
        let body =
            Self.bytes(tab) + Self.bytes(index) + Self.bytes(Int32(url.utf8.count)) + Self.filled(Data(url.utf8))
            + Self.bytes(Int32(text.count)) + Self.filled(text.reduce(Data()) { $0 + Self.bytes($1) }) + Self.bytes(Int32(0))
        add(6, Self.bytes(Int32(body.count)) + body)
    }

    mutating func group(tab: Int32, _ id: UInt64) {
        add(25, Self.bytes(tab) + Data(count: 4) + Self.bytes(id) + Self.bytes(UInt64(7)) + [1] + Data(count: 7))
    }

    mutating func look(_ id: UInt64, _ name: String, color: Int32) {
        let text = Array(name.utf16)
        let body =
            Self.bytes(id) + Self.bytes(UInt64(7)) + Self.bytes(Int32(text.count))
            + Self.filled(text.reduce(Data()) { $0 + Self.bytes($1) }) + Self.bytes(color)
        add(27, Self.bytes(Int32(body.count)) + body)
    }
}

struct ChromeImportTests {
    private let chrome: MadeUpChrome
    private var reader: ChromiumReader { ChromiumReader(folder: chrome.profile) }

    init() throws { chrome = try MadeUpChrome() }

    @Test func `profiles are listed by name, the last used first, and only real folders below Chrome`() {
        let browser = OtherBrowser.chrome
        #expect(browser.profiles(in: chrome.library).map(\.name) == ["Work", "Home"])
        #expect(browser.folder(of: browser.profiles(in: chrome.library)[0], in: chrome.library).lastPathComponent == "Profile 1")
        #expect(OtherBrowser.all[5].profiles(in: chrome.library).isEmpty, "not installed")
    }

    @Test func `bookmarks keep their folders, and scripts are left out`() throws {
        try chrome.setBookmarks(
            MadeUpChrome.mark("Tides", "https://tides.example/") + "," + MadeUpChrome.mark("Script", "javascript:alert(1)")
                + #",{"type":"folder","name":"Work","children":[\#(MadeUpChrome.mark("Wiki", "https://wiki.example/"))]},{"type":"folder","name":"Empty","children":[]}"#,
            other: MadeUpChrome.mark("Later", "https://later.example/"))
        var cursor = ImportCursor()
        let marks = Bookmarks(reader.read([.bookmarks], after: &cursor).bookmarks)
        #expect(marks.items.map(\.title) == ["Tides", "Work", "Other Bookmarks"])
        #expect(marks.pages.map(\.title) == ["Tides", "Wiki", "Later"])
        #expect(marks.pages[0].added == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func `an update brings only what is new, and a bookmark deleted here stays deleted`() throws {
        try chrome.setBookmarks(MadeUpChrome.mark("One", "https://one.example/"))
        try chrome.visit([("https://a.example/", "A", 1_000), ("https://a.example/", "A", 2_000)])
        var cursor = ImportCursor()
        let first = reader.read([.bookmarks, .history], after: &cursor)
        #expect(
            first.history == [
                HistoryEntry(url: page("https://a.example/"), title: "A", visits: 2, last: Date(timeIntervalSince1970: 2_000))
            ])
        var marks = Bookmarks(first.bookmarks)
        marks.remove([marks.items[0].id])

        try chrome.setBookmarks(
            MadeUpChrome.mark("One", "https://one.example/") + "," + MadeUpChrome.mark("Two", "https://two.example/"))
        // Chrome gets visits of other devices later, with an earlier time.
        try chrome.visit([("https://b.example/", "B", 500)])
        let second = reader.read([.bookmarks, .history], after: &cursor)
        marks.merge(second.bookmarks)
        #expect(marks.pages.map(\.title) == ["Two"] && second.history.map(\.title) == ["B"])
        #expect(reader.read([.bookmarks, .history], after: &cursor).isEmpty)
    }

    @Test func `the other browser is not changed`() throws {
        try chrome.visit([("https://a.example/", "A", 1_000)])
        func state() throws -> [String: Date?] {
            try FileManager.default.contentsOfDirectory(atPath: chrome.profile.path).reduce(into: [:]) {
                $0[$1] =
                    try FileManager.default.attributesOfItem(atPath: chrome.profile.appending(path: $1).path)[.modificationDate]
                    as? Date
            }
        }
        let before = try state()
        var cursor = ImportCursor()
        _ = reader.read(Set(ImportKind.allCases), after: &cursor)
        #expect(try state() == before)
    }

    @Test func `open tabs come with pins, groups and order, and without what was closed`() throws {
        var file = SessionWriter()
        for (tab, place) in [(1, 1), (2, 0), (3, 2), (4, 3), (5, 4)] as [(Int32, Int32)] {
            file.add(0, 100, tab)
            file.add(2, tab, place)
        }
        file.page(tab: 1, index: 0, "https://old.example/", "Old")
        file.page(tab: 1, index: 1, "https://now.example/", "Now ü 🌊")
        file.add(7, 1, 1)
        file.page(tab: 2, index: 0, "https://mail.example/", "Mail")
        file.add(12, SessionWriter.bytes(Int32(2)) + [1, 0, 0, 0])
        file.page(tab: 3, index: 0, "https://closed.example/", "Closed")
        file.add(16, SessionWriter.bytes(Int32(3)) + Data(count: 12))
        file.page(tab: 4, index: 0, "https://doc.example/", "Doc")
        file.group(tab: 4, 9)
        file.look(9, "Trip", color: 7)
        file.page(tab: 5, index: 0, "chrome://settings/", "Settings")
        file.add(8, 100, 1)
        file.add(99, 1, 2, 3)
        try file.data.write(to: chrome.profile.appending(path: "Sessions/Session_13300000000000000"))

        var cursor = ImportCursor()
        let data = reader.read([.tabs], after: &cursor)
        #expect(data.tabs.map(\.title) == ["Mail", "Now ü 🌊", "Doc"] && data.problems.isEmpty)
        #expect(data.tabs.map(\.isPinned) == [true, false, false] && data.tabs.map(\.isActive) == [false, true, false])

        var list = TabList()
        list.open(url: page("https://doc.example/"))
        let active = list.activeID
        let added = list.add(data)
        #expect(added.count == 2, "what is open already is not opened again")
        #expect(list.pinned.map(\.title) == ["Mail"] && list.activeID == active)
        var fresh = TabList()
        fresh.add(data)
        #expect(fresh.groups.map(\.name) == ["Trip"] && fresh.groups[0].color == .teal)
    }

    @Test func `a cut off or foreign tab file is no reason to crash`() throws {
        var file = SessionWriter()
        file.add(0, 100, 1)
        file.page(tab: 1, index: 0, "https://a.example/", "A")
        for length in 0..<file.data.count { _ = ChromiumSession(file.data.prefix(length)) }
        // A text that says it is longer than the file, and a negative length.
        for length in [Int32.max, -1] {
            var bad = SessionWriter()
            bad.add(6, 12, 1, 0, length)
            #expect(ChromiumSession(bad.data)?.tabs.isEmpty == true)
        }
        #expect(ChromiumSession(Data("SNSS".utf8) + SessionWriter.bytes(Int32(2))) == nil, "locked content")

        try chrome.write("nonsense", to: chrome.profile.appending(path: "Sessions/Session_1"))
        try chrome.write("nonsense", to: chrome.profile.appending(path: "Bookmarks"))
        try chrome.write("nonsense", to: chrome.profile.appending(path: "History"))
        var cursor = ImportCursor()
        let data = reader.read(Set(ImportKind.allCases), after: &cursor)
        #expect(data.isEmpty && data.problems.count == 3 && cursor == ImportCursor())
    }

    @Test func `icons come for tabs and bookmarks only`() throws {
        try chrome.setBookmarks(MadeUpChrome.mark("Tides", "https://tides.example/"))
        let database = try Database(path: chrome.profile.appending(path: "Favicons").path)
        try database.run("CREATE TABLE icon_mapping (page_url TEXT, icon_id INTEGER)")
        try database.run("CREATE TABLE favicon_bitmaps (icon_id INTEGER, image_data BLOB, width INTEGER)")
        try database.run("INSERT INTO icon_mapping VALUES ('https://tides.example/', 1), ('https://secret.example/', 2)")
        try database.run("INSERT INTO favicon_bitmaps VALUES (1, x'01', 16), (1, x'0202', 32), (2, x'03', 32)")
        var cursor = ImportCursor()
        #expect(reader.read([.bookmarks], after: &cursor).icons == ["tides.example": Data([2, 2])])
    }
}

struct ExportedFileTests {
    private let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <TITLE>Bookmarks</TITLE><H1>Bookmarks</H1>
        <DL><p>
          <DT><A HREF="https://a.example/?x=1&amp;y=2" ADD_DATE="1700000000">Fish &amp; <b>chips</b></A>
          <DT><H3 FOLDED>Travel</H3>
          <DL><p>
            <DT><A HREF="https://b.example/">B</A>
            <DT><H3>Empty</H3><DL><p></DL><p>
          </DL><p>
          <DT><A HREF="javascript:alert(1)">Script</A>
          <DT><A HREF="https://c.example/">C</A>
        </DL><p>
        """

    @Test func `bookmarks of every browser keep their folders`() throws {
        let marks = Bookmarks(try ExportedFiles.read(Data(html.utf8), name: "bookmarks.html").bookmarks)
        #expect(marks.items.map(\.title) == ["Fish & chips", "Travel", "C"])
        #expect(
            marks.pages[0].url == page("https://a.example/?x=1&y=2")
                && marks.pages[0].added.timeIntervalSince1970 == 1_700_000_000)
        #expect(marks.found[1].folder == "Travel")
        let half = Bookmarks(try ExportedFiles.read(Data(html.prefix(330).utf8), name: "x.html").bookmarks)
        #expect(!half.isEmpty, "a file that was cut off still gives what it has")
    }

    @Test func `a folder of Safari is read, without its passwords`() throws {
        let folder = TestFolder()
        try Data(html.utf8).write(to: folder.url.appending(path: "Bookmarks.html"))
        try Data(
            #"{"metadata":{},"history":[{"url":"https://h.example/","title":"H","time_usec":1700000000000000,"visits_count":3}]}"#
                .utf8
        )
        .write(to: folder.url.appending(path: "History.json"))
        try Data("Title,URL,Username,Password\nx,https://x.example,me,made-up".utf8).write(
            to: folder.url.appending(path: "Passwords.csv"))
        let data = try ExportedFiles.read(folder.url)
        #expect(data.bookmarks.count == 3 && data.history.map(\.visits) == [3])
        #expect(throws: ExportedFiles.Problem.passwords) { try ExportedFiles.read(folder.url.appending(path: "Passwords.csv")) }
    }

    @Test func `any other file is refused`() {
        #expect(throws: ExportedFiles.Problem.notKnown) { try ExportedFiles.read(Data("<html>Hi</html>".utf8), name: "a.html") }
        #expect(throws: ExportedFiles.Problem.notKnown) { try ExportedFiles.read(Data("{}".utf8), name: "a.json") }
        #expect(throws: ExportedFiles.Problem.notKnown) { try ExportedFiles.read(Data(), name: "a.exe") }
    }

    @Test func `password files are understood, with made-up ones`() {
        let text =
            "name,url,username,password,note\r\n\"A, B\",https://a.example/,me,\"with \"\"quotes\"\", and comma\",\r\nx,https://b.example/,you,,\r\n"
        #expect(
            ExportedPassword.read(text) == [
                .init(url: page("https://a.example/"), name: "me", password: "with \"quotes\", and comma")
            ])
        #expect(ExportedPassword.read("a,b\n1,2").isEmpty)
    }

    @Test func `the summary reads like a sentence`() {
        #expect(
            ImportedData.summary(bookmarks: 240, history: 3_120, tabs: 1) == "240 bookmarks, 3120 pages of history, and 1 tab")
        #expect(ImportedData.summary(bookmarks: 1, history: 0, tabs: 0) == "1 bookmark")
        #expect(ImportedData.summary(bookmarks: 0, history: 0, tabs: 0) == "Nothing new")
    }
}
