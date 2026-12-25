import CryptoKit
import Foundation
import SelancarLanguage
import Testing

@testable import SelancarCore

/// Everything here is made up. No test opens a real browser or the Keychain.
struct SignInImportTests {
    private let folder: URL
    /// openssl locked these with the key "made-up" and sixteen spaces: the mark of "shop.example", then "harbour".
    private let key = ChromiumKey(secret: Data("made-up".utf8))

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let later = ChromiumSignIns.time(now.addingTimeInterval(86_400))

    @discardableResult
    private func chromium(
        version: Int = 24, _ rows: [(host: String, name: String, value: String, expires: Int64)], log: Bool = false
    ) throws -> Database {
        let data = try Database(path: folder.appending(path: "Cookies").path)
        if log { try data.run("PRAGMA journal_mode = WAL") }
        try data.run("CREATE TABLE meta (key, value)")
        try data.run("INSERT INTO meta VALUES ('version', '\(version)'), ('last_compatible_version', '\(version)')")
        try data.run(
            """
            CREATE TABLE cookies (creation_utc, host_key, top_frame_site_key, name, value, encrypted_value, path, expires_utc,
            is_secure, is_httponly, last_access_utc, priority, samesite, source_scheme, source_port, last_update_utc,
            source_type, has_cross_site_ancestor)
            """)
        for row in rows {
            try data.run(
                "INSERT INTO cookies VALUES (1, ?, '', ?, ?, x'', '/', ?, 1, 1, 1, 1, 0, 2, 443, 1, 1, 0)",
                [.text(row.host), .text(row.name), .text(row.value), .number(row.expires)])
        }
        return data
    }

    private func read() throws -> FoundSignIns { try ChromiumSignIns(folder: folder, key: key).read(at: Self.now) }

    @Test func `what is over does not come, and what ends with the session does`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium([("a.example", "sid", "one", Self.later), ("b.example", "sid", "two", 1), ("c.example", "sid", "three", 0)])
        let found = try read()
        #expect(found.cookies.map(\.domain) == ["a.example", "c.example"] && found.cookies.map(\.size) == [3, 5])
        #expect(String(decoding: found.values.bytes, as: UTF8.self) == "onethree")
    }

    @Test func `sites that are tied to the other browser are left out with all their parts, and named`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium([
            (".tied.example", "sid", "x", 0), ("mail.tied.example", "sid", "x", 0), ("untied.example", "sid", "x", 0),
        ])
        let data = try Database(path: folder.appending(path: "Device Bound Sessions").path)
        try data.run("CREATE TABLE dbsc_session_tbl (key TEXT, proto BLOB)")
        try data.run("INSERT INTO dbsc_session_tbl VALUES ('https://tied.example', x'00')")
        let found = try read()
        #expect(found.cookies.map(\.domain) == ["untied.example"] && found.needsAgain == ["tied.example"])
    }

    @Test func `a newer way of keeping them is refused, not guessed`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium(version: 25, [("a.example", "sid", "one", 0)])
        #expect(throws: FoundSignIns.Problem.tooNew) { try read() }
    }

    @Test func `what the other browser has not moved into the file yet counts too, and its files stay as they are`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let running = try chromium([("a.example", "sid", "one", 0)], log: true)
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(before.contains("Cookies-wal"))
        #expect(try read().cookies.map(\.domain) == ["a.example"])
        try running.run("UPDATE cookies SET host_key = 'b.example'")
        #expect(try read().cookies.map(\.domain) == ["b.example"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == before)
    }

    @Test func `a damaged log changes nothing`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium([("a.example", "sid", "one", 0)])
        for bytes in [Data(repeating: 0xff, count: 5_000), Data([0x37, 0x7f, 0x06, 0x82]) + Data(repeating: 0, count: 9_000)] {
            try bytes.write(to: folder.appending(path: "Cookies-wal"))
            #expect(try read().cookies.map(\.domain) == ["a.example"])
        }
    }

    @Test func `nothing of them prints`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium([("a.example", "sid", "harbour-secret", 0)])
        let found = try read()
        var dumped = ""
        dump(found, to: &dumped)
        #expect(!"\(found) \(String(reflecting: found)) \(dumped)".contains("harbour"))
        #expect(!String(decoding: found.list, as: UTF8.self).contains("harbour"))
    }

    @Test(arguments: [
        ("sessionid", true, true), ("auth_token", true, true), ("csrf_token", true, false), ("theme", true, false),
        ("sessionid", false, false),
    ]) func `a sign-in is known by its name`(name: String, isHTTPOnly: Bool, isOne: Bool) {
        let cookie = FoundSignIns.Cookie(
            name: name, domain: "a.example", path: "/", created: "1", expires: "0", used: "1", updated: "1", isSecure: true,
            isHTTPOnly: isHTTPOnly, sameSite: 0, priority: 1, scheme: 2, port: 443, source: 1, size: 0)
        #expect(FoundSignIns.isSignIn(cookie) == isOne)
    }

    @Test func `what only calls itself a list of cookies is refused, and does not go on forever`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try chromium([])
        try data.run("DROP TABLE cookies")
        try data.run(
            """
            CREATE VIEW cookies AS WITH RECURSIVE more(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM more)
            SELECT 'a.example' AS host_key, 'sid' AS name, x'' AS encrypted_value, '/' AS path, 0 AS expires_utc, 0 AS samesite FROM more
            """)
        #expect(throws: FoundSignIns.Problem.notReadable) { try read() }
    }

    @Test func `when it cannot be read which sites are tied, no sign-in comes`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try chromium([("a.example", "sid", "one", 0)])
        try Data("{half".utf8).write(to: folder.appending(path: "Preferences"))
        #expect(throws: (any Error).self) { try read() }
    }

    @Test func `a sign-in that its site renewed for years does not end on the way`() {
        let day: Int64 = 86_400 * 1_000_000, now = ChromiumSignIns.time(Self.now)
        func made(_ first: Int64, _ renewed: Int64, _ expires: Int64) -> Int64 {
            (ChromiumSignIns.made(now - first * day, renewed: now - renewed * day, expires: now + expires * day, now: now) - now)
                / day
        }
        #expect(made(500, 1, 365) == -1)
        #expect(made(390, 200, 100) == -200)
        #expect(made(10, 1, 300) == -10)
        // Nobody knows when, or it would still be too long.
        #expect(made(500, 450, 365) == 0 && made(-5, -5, 30) == 0)
        #expect(ChromiumSignIns.made(5, renewed: 5, expires: 0, now: now) == 5)
    }

    // MARK: Firefox

    /// Tools/demo/browsers.py locks them as NSS does, for one browser without a primary password and one with it.
    @Test func `passwords of Firefox and Zen are opened, and a wrong primary password is told`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let make = Process()
        make.executableURL = URL(filePath: "/usr/bin/python3")
        make.arguments = ["-B", sourceFile().appending(path: "../../../Tools/demo/browsers.py").standardized.path, folder.path]
        make.standardOutput = FileHandle.nullDevice
        try make.run()
        make.waitUntilExit()
        try #require(make.terminationStatus == 0)
        func read(_ browser: String, _ primary: String) throws -> (logins: [FoundLogin], failed: Int) {
            let place = "Application Support/\(browser)/Profiles/made.default-release"
            return try FirefoxPasswords.read(folder.appending(path: place), primary: primary)
        }
        for (browser, primary) in [("Firefox", ""), ("zen", "reef-made-up-secret")] {
            let found = try read(browser, primary)
            #expect(found.failed == 0 && found.logins.map(\.username) == ["ann", "ann"])
            #expect(found.logins.map(\.password) == ["fox-tides-made-up-secret", "fox-wind-made-up-secret"])
        }
        for primary in ["", "wrong"] {
            #expect(throws: FirefoxPasswords.Problem.needsPrimaryPassword) { try read("zen", primary) }
        }
    }

    @Test(arguments: [Int64.max, .min, 0, 253_402_300_799]) func `times nobody means do not end the app`(time: Int64) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try Database(path: folder.appending(path: "cookies.sqlite").path)
        try data.run(
            "CREATE TABLE moz_cookies (host, name, value, path, creationTime, expiry, lastAccessed, isSecure, isHttpOnly, originAttributes)"
        )
        try data.run(
            "INSERT INTO moz_cookies VALUES ('a.example', 'sid', 'one', '/', ?, ?, ?, 1, 1, '')",
            [.number(time), .number(time), .number(time)])
        let found = try FirefoxSignIns(folder: folder).read(at: Self.now)
        #expect(found.cookies.count == (time == 253_402_300_799 ? 1 : 0))
    }

    @Test func `cookies of containers and those Firefox keeps apart by itself stay there`() {
        #expect(FirefoxSignIns.top("", isPartitioned: false, host: "a.example")?.site == "")
        #expect(FirefoxSignIns.top("^userContextId=2", isPartitioned: false, host: "a.example") == nil)
        let part = "^partitionKey=%28https%2Charbour.example%29"
        #expect(FirefoxSignIns.top(part, isPartitioned: false, host: "a.example") == nil)
        for (host, hasAncestor) in [("a.example", true), (".harbour.example", false), ("my.harbour.example", false)] {
            let top = FirefoxSignIns.top(part, isPartitioned: true, host: host)
            #expect(top?.site == "https://harbour.example" && top?.hasAncestor == hasAncestor)
        }
        #expect(FirefoxSignIns.top(part + "&userContextId=2", isPartitioned: true, host: "a.example") == nil)
    }

    @Test(arguments: ["", "30", "3080", "3084ffffffff", "30820fff00", "040501", "308000", String(repeating: "3002", count: 40)])
    func `damaged lists of Firefox are not read past their end`(hex: String) {
        let data = Data(stride(from: 0, to: hex.count, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) })
        let made = DER(data)
        #expect(made?[5][3].content == nil)
    }
}
