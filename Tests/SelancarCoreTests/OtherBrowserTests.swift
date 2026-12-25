import Compression
import Foundation
import Testing

@testable import SelancarCore

private func page(_ text: String) -> URL { URL(string: text)! }

/// Everything here is made up, in the formats of the other browsers. No real browser is ever read by a test.
private struct Library {
    let folder = TestFolder()
    var url: URL { folder.url }

    func write(_ data: Data, _ path: String) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    func write(_ text: String, _ path: String) throws { try write(Data(text.utf8), path) }

    func database(_ path: String) throws -> Database {
        try write(Data(), path)
        return try Database(path: url.appending(path: path).path)
    }

    func read(_ browser: OtherBrowser, _ profile: OtherBrowser.Profile, _ kinds: Set<ImportKind>) -> ImportedData {
        var cursor = ImportCursor()
        return browser.read(profile, kinds, after: &cursor, in: url)
    }
}

private func browser(_ name: String) -> OtherBrowser { OtherBrowser.all.first { $0.name == name }! }

struct ArcImportTests {
    private let library = Library()
    private let arc = browser("Arc")

    private static func tab(_ id: String, _ url: String, _ title: String, own: String = "null") -> String {
        #""\#(id)",{"id":"\#(id)","title":\#(own),"childrenIds":[],"createdAt":700000000.5,"data":{"tab":{"savedTitle":"\#(title)","savedURL":"\#(url)"}}}"#
    }

    private static func list(_ id: String, _ children: [String], title: String = "null", data: String = #"{"itemContainer":{}}"#)
        -> String
    {
        let children = children.map { "\"\($0)\"" }.joined(separator: ",")
        return #""\#(id)",{"id":"\#(id)","title":\#(title),"childrenIds":[\#(children)],"data":\#(data)}"#
    }

    private static let items = [
        list("top", ["mail"]), list("top2", ["other"]), list("pins", ["wiki", "folder", "split"]), list("today", ["news"]),
        list("folder", ["deep", "folder"], title: "\"Plans\"", data: #"{"list":{}}"#),
        list("split", ["left", "right"], data: #"{"splitView":{}}"#), list("pins2", ["shop"]), list("today2", []),
        list("pins3", ["secret"]),
        tab("mail", "https://mail.example/", "Mail"), tab("other", "https://other.example/", "Not mine"),
        tab("wiki", "https://wiki.example/", "Wiki - long name", own: "\"Wiki\""), tab("deep", "https://deep.example/", "Deep"),
        tab("left", "https://left.example/", "Left"), tab("right", "https://right.example/", "Right"),
        tab("news", "https://news.example/", "News"), tab("shop", "https://shop.example/", "Shop"),
        tab("secret", "https://secret.example/", "Other person"),
    ].joined(separator: ",")

    private static let custom = #"{"custom":{"_0":{"directoryBasename":"Profile 1"}}}"#

    private func write(spaces: String) throws {
        try library.write(
            #"""
            {"version":1,"sidebar":{"containers":[{"global":{}},{
              "topAppsContainerIDs":[{"default":true},"top",\#(Self.custom),"top2"],
              "items":[\#(Self.items)],"spaces":[\#(spaces)]}]}}
            """#, "Application Support/Arc/StorableSidebar.json")
    }

    private static let work =
        #""s1",{"id":"s1","title":"Work","profile":{"default":true},"containerIDs":["unpinned","today","pinned","pins"]}"#
    private static let home =
        #""s2",{"id":"s2","title":"Home","profile":{"default":true},"newContainerIDs":[{"pinned":{}},"pins2",{"unpinned":{"_0":{"shared":{}}}},"today2"]}"#
    private static let foreign =
        #""s3",{"id":"s3","title":"Theirs","profile":\#(custom),"containerIDs":["pinned","pins3"]}"#

    private func read() -> ImportedData {
        library.read(arc, .init(id: "Default", name: "Me"), [.bookmarks, .tabs])
    }

    @Test func `favorites become Apps, and each space a group`() throws {
        try write(spaces: [Self.work, Self.home, Self.foreign].joined(separator: ","))
        let data = read()
        #expect(data.problems.isEmpty)
        #expect(data.tabs.map(\.title) == ["Mail", "Wiki", "Left", "Right", "News", "Shop"], "in order, without other people's")
        var list = TabList()
        list.add(data)
        #expect(list.pinned.map(\.home) == [page("https://mail.example/")])
        #expect(list.groups.map(\.name) == ["Work", "Home"] && list.groups.map(\.isFolded) == [false, true])
    }

    @Test func `pins are bookmarks too, with their folders`() throws {
        try write(spaces: [Self.work, Self.home, Self.foreign].joined(separator: ","))
        let marks = Bookmarks(read().bookmarks)
        #expect(marks.items.map(\.title) == ["Arc"])
        #expect(marks.items[0].children.map(\.title) == ["Favorites", "Work", "Home"])
        #expect(marks.items[0].children[1].children.map(\.title) == ["Wiki", "Plans", "Left", "Right"])
        #expect(marks.pages.contains { $0.title == "Deep" && $0.added.timeIntervalSinceReferenceDate == 700_000_000.5 })
        #expect(!marks.pages.contains { $0.title == "News" }, "what is only open today is not kept")
    }

    @Test func `a single space needs no group`() throws {
        try write(spaces: Self.work)
        var list = TabList()
        list.add(read())
        #expect(list.pinned.map(\.title) == ["Mail", "Wiki", "Left", "Right"] && list.groups.isEmpty)
        #expect(list.pinned.map(\.isApp) == [true, false, false, false] && list.tabs.last?.title == "News")
    }

    @Test func `another file is refused in words`() throws {
        for text in ["", "[]", "{}", #"{"sidebar":{"containers":[{"items":[1],"spaces":["a"]}]}}"#] {
            try library.write(text, "Application Support/Arc/StorableSidebar.json")
            let data = read()
            #expect(data.isEmpty && (text.contains("spaces") || data.problems == ["The sidebar of Arc could not be read."]))
        }
    }
}

struct FirefoxImportTests {
    private let library = Library()
    private let firefox = browser("Firefox")
    private static let folder = "Application Support/Firefox/"
    private let profile = OtherBrowser.Profile(id: "Profiles/abc.default-release", name: "default-release")

    /// Packed without making it smaller, which the format allows.
    private static func pack(_ json: String) -> Data {
        let text = Data(json.utf8)
        var data = Data("mozLz40\0".utf8) + withUnsafeBytes(of: UInt32(text.count).littleEndian) { Data($0) }
        data.append(UInt8(min(text.count, 15) << 4))
        if text.count >= 15 { data += Data(repeating: 255, count: (text.count - 15) / 255) + [UInt8((text.count - 15) % 255)] }
        return data + text
    }

    private func places() throws -> Database {
        let database = try library.database(Self.folder + profile.id + "/places.sqlite")
        try database.run("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, title TEXT, hidden INTEGER DEFAULT 0)")
        try database.run(
            "CREATE TABLE moz_historyvisits (id INTEGER PRIMARY KEY, place_id INTEGER, visit_date INTEGER, visit_type INTEGER)")
        try database.run(
            "CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, dateAdded INTEGER, guid TEXT)"
        )
        return database
    }

    @Test func `profiles come from the list of Firefox, the usual one first`() throws {
        _ = try places()
        _ = try library.database(Self.folder + "Profiles/old.default/places.sqlite")
        try library.write(
            """
            [Install123]
            Default=Profiles/abc.default-release
            Locked=1

            [Profile1]
            Name=default
            IsRelative=1
            Path=Profiles/old.default
            Default=1

            [Profile0]
            Name=default-release
            IsRelative=1
            Path=Profiles/abc.default-release

            [Profile2]
            Name=gone
            IsRelative=1
            Path=../../elsewhere
            """, Self.folder + "profiles.ini")
        #expect(firefox.profiles(in: library.url).map(\.name) == ["default-release", "default"])
    }

    @Test func `bookmarks keep order and folders, and tags stay out`() throws {
        let database = try places()
        try database.run(
            "INSERT INTO moz_places (id, url) VALUES (1,'https://a.example/'),(2,'https://b.example/'),(3,'place:sort=8'),(4,'https://c.example/')"
        )
        try database.run(
            """
            INSERT INTO moz_bookmarks VALUES (1,2,NULL,0,0,'','0','root________'), (2,2,NULL,1,0,'menu',0,'menu________'),
            (3,2,NULL,1,1,'toolbar',0,'toolbar_____'), (4,2,NULL,1,2,'tags',0,'tags________'),
            (5,1,1,3,1,'A',1700000000000000,'x'), (6,2,NULL,3,0,'Trip',0,'y'), (7,1,2,6,0,'B',0,'z'), (8,1,3,3,2,'Recent',0,'q'),
            (9,1,4,2,0,'C',0,'r'), (10,2,NULL,4,0,'tag',0,'s'), (11,1,1,10,0,'Tagged',0,'t')
            """)
        let marks = Bookmarks(library.read(firefox, profile, [.bookmarks]).bookmarks)
        #expect(marks.items.map(\.title) == ["Trip", "A", "Bookmarks Menu"] && marks.pages.map(\.title) == ["B", "A", "C"])
        #expect(marks.pages[1].added.timeIntervalSince1970 == 1_700_000_000)
    }

    @Test func `history leaves out downloads and hidden pages`() throws {
        let database = try places()
        try database.run(
            "INSERT INTO moz_places VALUES (1,'https://a.example/','A',0),(2,'https://b.example/file.zip',NULL,0),(3,'https://c.example/',NULL,1)"
        )
        try database.run(
            "INSERT INTO moz_historyvisits (place_id, visit_date, visit_type) VALUES (1,1000000,1),(1,3000000,2),(2,2000000,7),(3,1000000,1)"
        )
        #expect(
            library.read(firefox, profile, [.history]).history == [
                HistoryEntry(url: page("https://a.example/"), title: "A", visits: 2, last: Date(timeIntervalSince1970: 3))
            ])
    }

    @Test func `open tabs come with pins and groups, never private ones`() throws {
        _ = try places()
        let json = #"""
            {"selectedWindow":1,"windows":[{"selected":2,"groups":[{"id":"g","name":"Trip","color":"cyan","collapsed":true}],"tabs":[
            {"entries":[{"url":"https://mail.example/","title":"Mail"}],"index":1,"pinned":true},
            {"entries":[{"url":"https://old.example/"},{"url":"https://now.example/","title":"Now ü"},{"url":"https://next.example/"}],"index":2},
            {"entries":[{"url":"https://reef.example/","title":"Reef"}],"index":1,"groupId":"g"},
            {"entries":[{"url":"about:config"}],"index":1},{"entries":[]}]},
            {"isPrivate":true,"tabs":[{"entries":[{"url":"https://private.example/"}],"index":1}]}]}
            """#
        try library.write(Self.pack(json), Self.folder + profile.id + "/sessionstore-backups/recovery.jsonlz4")
        let data = library.read(firefox, profile, [.tabs])
        #expect(data.tabs.map(\.title) == ["Mail", "Now ü", "Reef"] && data.tabs.map(\.isActive) == [false, true, false])
        var list = TabList()
        list.add(data)
        #expect(list.pinned.map(\.title) == ["Mail"] && list.groups.map(\.color) == [.teal] && list.groups[0].isFolded)
    }

    @Test func `spaces of Zen become groups, and its essentials Apps`() throws {
        let json = #"""
            {"spaces":[{"uuid":"1","name":"Work"},{"uuid":"2","name":"Home"}],"tabs":[
            {"entries":[{"url":"https://mail.example/","title":"Mail"}],"pinned":true,"zenEssential":true,"zenWorkspace":null},
            {"entries":[{"url":"https://wiki.example/","title":"Wiki"}],"pinned":true,"zenWorkspace":"1"},
            {"entries":[{"url":"https://shop.example/","title":"Shop"}],"zenWorkspace":"2"},
            {"entries":[{"url":"https://none.example/"}],"zenIsEmpty":true}]}
            """#
        try library.write(Self.pack(json), "Application Support/zen/Profiles/z/zen-sessions.jsonlz4")
        var list = TabList()
        list.add(library.read(browser("Zen"), .init(id: "Profiles/z", name: "z"), [.tabs]))
        #expect(list.pinned.map(\.isApp) == [true] && list.groups.map(\.name) == ["Work", "Home"])
    }

    @Test func `packed text repeats itself, and a damaged file is no reason to crash`() {
        // "abc", then nine letters from three back, then "!".
        let packed: [UInt8] = [0x35, 0x61, 0x62, 0x63, 3, 0, 0x10, 0x21]
        func file(_ size: UInt8, _ body: [UInt8]) -> Data { Data("mozLz40\0".utf8) + [size, 0, 0, 0] + body }
        #expect(MozillaLZ4.unpack(file(13, packed)) == Data("abcabcabcabc!".utf8))
        for length in 0..<packed.count { #expect(MozillaLZ4.unpack(file(13, Array(packed.prefix(length)))) == nil) }
        #expect(MozillaLZ4.unpack(file(5, packed)) == nil, "more than it says")
        #expect(MozillaLZ4.unpack(file(13, [0x35, 0x61, 0x62, 0x63, 9, 0, 0x10, 0x21])) == nil, "from before the start")
        #expect(FirefoxSession(Data("nonsense".utf8)) == nil)
    }

    @Test func `what a real LZ4 packs comes out the same`() {
        let text = Data((0..<4_000).map { "{\"url\":\"https://site\($0 % 37).example/\($0 * 7919 % 1000)\"}" }.joined().utf8)
        var packed = Data(count: text.count)
        let size = packed.withUnsafeMutableBytes { to in
            text.withUnsafeBytes { from in
                compression_encode_buffer(
                    to.bindMemory(to: UInt8.self).baseAddress!, to.count, from.bindMemory(to: UInt8.self).baseAddress!,
                    from.count, nil, COMPRESSION_LZ4_RAW)
            }
        }
        #expect(size > 0 && size < text.count / 2)
        let length = withUnsafeBytes(of: UInt32(text.count).littleEndian) { Data($0) }
        #expect(MozillaLZ4.unpack(Data("mozLz40\0".utf8) + length + packed.prefix(size)) == text)
    }
}

struct SafariImportTests {
    private let library = Library()
    private let me = OtherBrowser.Profile(id: "", name: "Safari")

    @Test func `closed files are noticed`() throws {
        #expect(OtherBrowser.safari.access(in: library.url) == .missing)
        try library.write("x", "Safari/Bookmarks.plist")
        #expect(OtherBrowser.safari.access(in: library.url) == .open)
        let folder = library.url.appending(path: "Safari").path
        #expect(chmod(folder, 0) == 0)
        defer { chmod(folder, 0o700) }
        #expect(OtherBrowser.safari.access(in: library.url) == .refused)
        #expect(browser("Arc").access(in: library.url) == .missing)
    }

    @Test func `bookmarks, history and tabs are read when macOS allows it`() throws {
        func leaf(_ title: String, _ url: String) -> [String: Any] {
            ["WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": url, "URIDictionary": ["title": title]]
        }
        let marks: [String: Any] = [
            "Children": [
                ["Title": "History", "WebBookmarkType": "WebBookmarkTypeProxy"],
                ["Title": "BookmarksBar", "Children": [leaf("A", "https://a.example/")]],
                ["Title": "BookmarksMenu", "Children": [] as [Any]],
                ["Title": "Trip", "Children": [leaf("B", "https://b.example/")]],
                ["Title": "com.apple.ReadingList", "Children": [leaf("C", "https://c.example/")]],
            ]
        ]
        try library.write(
            PropertyListSerialization.data(fromPropertyList: marks, format: .binary, options: 0), "Safari/Bookmarks.plist")
        let history = try library.database("Safari/History.db")
        try history.run("CREATE TABLE history_items (id INTEGER PRIMARY KEY, url TEXT)")
        try history.run(
            "CREATE TABLE history_visits (id INTEGER PRIMARY KEY, history_item INTEGER, visit_time REAL, title TEXT)")
        try history.run("INSERT INTO history_items VALUES (1,'https://a.example/')")
        try history.run("INSERT INTO history_visits (history_item, visit_time, title) VALUES (1,20.5,'New'),(1,10,'Old')")
        let tabs = try library.database("Containers/com.apple.Safari/Data/Library/Safari/SafariTabs.db")
        try tabs.run(
            "CREATE TABLE windows (id INTEGER PRIMARY KEY, local_tab_group_id INTEGER, private_tab_group_id INTEGER, date_closed REAL)"
        )
        try tabs.run(
            "CREATE TABLE bookmarks (id INTEGER PRIMARY KEY, parent INTEGER, type INTEGER, subtype INTEGER, order_index INTEGER, title TEXT, url TEXT)"
        )
        try tabs.run("INSERT INTO windows VALUES (1,10,11,NULL),(2,13,14,5)")
        try tabs.run(
            """
            INSERT INTO bookmarks VALUES (10,1,1,0,0,'Local',''),(11,1,1,0,1,'Private',''),(12,1,1,0,2,'Reef trip',''),
            (13,1,1,0,3,'Local',''),(20,10,0,0,1,'Two','https://two.example/'),(21,10,0,0,0,'One','https://one.example/'),
            (22,11,0,0,0,'Hidden','https://hidden.example/'),(23,12,0,0,0,'Boats','https://boats.example/'),
            (24,13,0,0,0,'Closed','https://closed.example/')
            """)

        let data = library.read(.safari, me, Set(ImportKind.allCases))
        #expect(data.problems.isEmpty)
        #expect(Bookmarks(data.bookmarks).items.map(\.title) == ["A", "Trip", "Reading List"])
        #expect(
            data.history == [
                HistoryEntry(
                    url: page("https://a.example/"), title: "New", visits: 2, last: Date(timeIntervalSinceReferenceDate: 20.5))
            ])
        #expect(data.tabs.map(\.title) == ["One", "Two", "Boats"] && data.groups.values.map(\.name) == ["Reef trip"])
    }

    @Test func `the zip file of Safari is read as it is, without passwords`() throws {
        // Made with `zip`: Bookmarks.html, History.json (packed), History-Work.json, Passwords.csv and PaymentCards.json.
        let place = library.url.appending(path: "export")
        try library.write(
            "<!DOCTYPE NETSCAPE-Bookmark-file-1><DL><DT><A HREF=\"https://a.example/\">A</A></DL>", "export/Bookmarks.html")
        let entry = #"{"url":"https://NAME.example/","title":"H","time_usec":1700000000000000,"visits_count":3}"#
        let pages = (0..<50).map { entry.replacing("NAME", with: "h\($0)") }.joined(separator: ",")
        try library.write(#"{"metadata":{},"history":[\#(pages)]}"#, "export/History.json")
        try library.write(#"{"history":[\#(entry.replacing("NAME", with: "work"))]}"#, "export/History-Work.json")
        try library.write("Title,URL,Username,Password\nx,https://x.example,me,made-up", "export/Passwords.csv")
        try library.write(#"{"payment_cards":[{"card_number":"0"}]}"#, "export/PaymentCards.json")
        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/zip")
        zip.currentDirectoryURL = place
        zip.arguments = ["-q", "-r", "../Safari.zip", "."]
        try zip.run()
        zip.waitUntilExit()

        let file = library.url.appending(path: "Safari.zip")
        let data = try ExportedFiles.read(file)
        #expect(data.bookmarks.count == 1 && data.history.count == 51 && data.history[0].visits == 3)

        #expect(ExportedFiles.holdsPasswords(file) && ExportedFiles.holdsPasswords(place))
        #expect(!ExportedFiles.holdsPasswords(place.appending(path: "History.json")))

        // Cut off or damaged, it is refused.
        let whole = try Data(contentsOf: file)
        for length in stride(from: 0, to: whole.count, by: 7) { #expect(ZipFile(whole.prefix(length)) == nil) }
        var damaged = whole
        for place in stride(from: 40, to: whole.count, by: 11) { damaged[place] ^= 0x5A }
        _ = try? ExportedFiles.read(damaged, name: "a.zip")
    }
}
