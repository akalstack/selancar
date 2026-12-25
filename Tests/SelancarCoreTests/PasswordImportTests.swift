import Foundation
import Testing

@testable import SelancarCore

/// Everything here is made up. No test opens a real browser or the Keychain.
struct PasswordImportTests {
    private func read(_ text: String) throws -> [FoundLogin] { try PasswordFile.read(Data(text.utf8)) }

    @Test func `a file of Chrome is read, with commas, quotes and lines inside a password`() throws {
        let found = try read(
            "name,url,username,password,note\r\nTides,https://tides.example/login,ann,\"a,\"\"b\"\"\nc\",\"two\nlines\"\r\n")
        #expect(
            found == [
                FoundLogin(url: "https://tides.example/login", username: "ann", password: "a,\"b\"\nc", note: "two\nlines")
            ])
    }

    @Test(arguments: [
        "Title,URL,Username,Password,Notes,OTPAuth\nTides,https://tides.example/,ann,made-up,,",
        "\u{FEFF}\"url\",\"username\",\"password\",\"httpRealm\"\n\"https://tides.example/\",\"ann\",\"made-up\",",
        "folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n"
            + ",,login,Tides,,,0,\"https://tides.example/,https://b.example\",ann,made-up,",
    ]) func `files of Apple, Firefox and Bitwarden are read too`(file: String) throws {
        #expect(try read(file) == [FoundLogin(url: "https://tides.example/", username: "ann", password: "made-up")])
    }

    @Test func `a line without a password is left out, and an address without a scheme is taken as https`() throws {
        let found = try read("url,username,password\nhttps://a.example,ann,\nb.example,ben,made-up\n")
        #expect(found == [FoundLogin(url: "https://b.example", username: "ben", password: "made-up")])
    }

    @Test(arguments: ["", "name,phone\nann,1", "just words"]) func `any other file is refused`(text: String) {
        #expect(throws: PasswordFile.Problem.self) { try read(text) }
    }

    @Test(arguments: [
        ("name,url,username,password\nTides,https://a.example,ann,made-up", true),
        ("\u{FEFF}\"Title\";\"Password\"\nTides;made-up", true),
        ("{\"items\": [{\"login\": {\"password\": \"made-up\"}}]}", true),
        ("harbor,high tide,low tide\nTides,3.1,0.4", false), ("How to choose a password\nTake a long one.", false),
        ("{\"harbor\": \"Tides\"}", false),
    ]) func `an export of passwords is known as one, so AI does not get it`(text: String, isOne: Bool) {
        #expect(PasswordFile.isOne(text) == isOne)
    }

    @Test func `a printed password shows nothing`() {
        let login = FoundLogin(url: "https://a.example", username: "ann", password: "made-up", note: "also secret")
        var dumped = ""
        dump(login, to: &dumped)
        for text in ["\(login)", String(reflecting: login), dumped, "\([login])"] {
            #expect(!text.contains("made-up") && !text.contains("secret"))
        }
    }

    // MARK: Chrome on this Mac

    /// Locked by openssl with the key "made-up", so our own code is not tested with itself.
    private static let locked = Data(hex: "7631304237f573bf97867acd7351fae33708e1")
    private static let lockedNote = Data(hex: "763130dfb21205001fa526a7e731d7e4fdd4c4")

    private static let lockedNewer = Data(hex: "76313085db2668d816ea96f92a699b688e068a")

    /// Chrome with the passwords of this Mac in one file, and those of a Google account in another.
    private func madeUpChromeWithAccount(mac: [(String, Data, Int64)], account: [(String, Data, Int64)]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (file, rows) in [("Login Data", mac), ("Login Data For Account", account)] where !rows.isEmpty {
            let data = try Database(path: folder.appending(path: file).path)
            try data.run(
                """
                CREATE TABLE logins (id INTEGER PRIMARY KEY, origin_url, username_value, password_value, blacklisted_by_user,
                date_created, date_password_modified)
                """)
            for (name, password, changed) in rows {
                try data.run(
                    "INSERT INTO logins VALUES (NULL, 'https://tides.example/login', ?, ?, 0, 1, ?)",
                    [.text(name), .blob(password), .number(changed)])
            }
        }
        return folder
    }

    @Test(arguments: [(10, 20, "newer horse"), (20, 10, "correct horse")] as [(Int64, Int64, String)])
    func `passwords of this Mac and of the Google account come together, and the newest counts`(
        mac: Int64, account: Int64, newest: String
    ) throws {
        let folder = try madeUpChromeWithAccount(
            mac: [("ann", Self.locked, mac), ("ben", Self.locked, 5)],
            account: [("ann", Self.lockedNewer, account), ("cleo", Self.locked, 6)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let (logins, failed) = try ChromePasswords(key: ChromiumKey(secret: Data("made-up".utf8))).read(folder)
        #expect(logins.map(\.username) == ["ann", "ben", "cleo"] && logins.map(\.changed) == [20, 5, 6] && failed == 0)
        #expect(logins.first?.password == newest)
    }

    @Test func `the ones of the Google account come alone too`() throws {
        let folder = try madeUpChromeWithAccount(mac: [], account: [("cleo", Self.locked, 6)])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(
            try ChromePasswords(key: ChromiumKey(secret: Data("made-up".utf8))).read(folder).logins.map(\.username) == ["cleo"])
    }

    // MARK: Import Again

    private static func login(_ password: String, changed: Int64?) -> FoundLogin {
        FoundLogin(url: "https://tides.example/login", username: "ann", password: password, changed: changed)
    }
    private static let start = Date(timeIntervalSince1970: 1_000)

    /// Both had the same at `start`, when Chrome's was from 1.
    @Test(
        arguments: [
            (2, -10, .takeTheirs), (1, 10, .keepMine), (2, 10, .ask), (2, nil, .ask),
        ] as [(Int64, Double?, ImportMemory.Choice)])
    func `who changed a password alone wins, and both together are asked`(
        there: Int64, here: Double?, choice: ImportMemory.Choice
    ) {
        var memory = ImportMemory()
        memory.match([Self.login("old", changed: 1)], at: Self.start)
        let mine = here.map { Self.start.addingTimeInterval($0) }
        #expect(memory.choice(for: Self.login("new", changed: there), changedHere: mine) == choice)
    }

    @Test func `what the person kept is not asked again until it changes there, and never replaced silently`() {
        var memory = ImportMemory()
        let old = Self.start.addingTimeInterval(-10)
        #expect(memory.choice(for: Self.login("theirs", changed: 1), changedHere: old) == .ask, "never seen before")
        memory.keepApart(Self.login("theirs", changed: 1))
        #expect(memory.choice(for: Self.login("theirs", changed: 1), changedHere: old) == .keepMine)
        #expect(memory.choice(for: Self.login("later", changed: 2), changedHere: old) == .ask)
    }

    @Test func `what was deleted here only comes back when it changes there`() {
        var memory = ImportMemory()
        #expect(memory.bringsBack(Self.login("a", changed: 1)) && memory.bringsBack(Self.login("a", changed: nil)))
        memory.match([Self.login("a", changed: 1)], at: Self.start)
        #expect(!memory.bringsBack(Self.login("a", changed: 1)) && memory.bringsBack(Self.login("b", changed: 2)))
    }

    @Test func `the memory on the disk has no password, site or name`() throws {
        var memory = ImportMemory()
        memory.match([Self.login("made-up", changed: 1)], at: Self.start)
        let data = try JSONEncoder().encode(memory), text = String(decoding: data, as: UTF8.self)
        #expect(try JSONDecoder().decode(ImportMemory.self, from: data) == memory)
        for word in ["made-up", "tides", "ann"] { #expect(!text.contains(word)) }
        var other = ImportMemory()
        other.match([Self.login("another", changed: 1)], at: Self.start)
        #expect(other == memory, "nothing in it depends on the password")
    }

    private func madeUpChrome() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try Database(path: folder.appending(path: "Login Data").path)
        try data.run(
            "CREATE TABLE logins (id INTEGER PRIMARY KEY, origin_url, username_value, password_value, blacklisted_by_user)")
        try data.run("CREATE TABLE password_notes (id INTEGER PRIMARY KEY, parent_id, value)")
        let rows: [(String, String, Data, Int64)] = [
            ("https://tides.example/login", "ann", Self.locked, 0), ("https://never.example/", "", Data(), 1),
            ("https://other.example/", "ben", Data("v10nonsense".utf8), 0),
        ]
        for row in rows {
            try data.run(
                "INSERT INTO logins (origin_url, username_value, password_value, blacklisted_by_user) VALUES (?, ?, ?, ?)",
                [.text(row.0), .text(row.1), .blob(row.2), .number(row.3)])
        }
        try data.run("INSERT INTO password_notes (parent_id, value) VALUES (1, ?)", [.blob(Self.lockedNote)])
        return folder
    }

    @Test func `passwords of Chrome open with its key, and what does not open is counted`() throws {
        let folder = try madeUpChrome()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (logins, failed) = try ChromePasswords(key: ChromiumKey(secret: Data("made-up".utf8))).read(folder)
        #expect(
            logins == [
                FoundLogin(url: "https://tides.example/login", username: "ann", password: "correct horse", note: "ünïcode 🔑")
            ])
        #expect(failed == 1)
    }

    @Test func `another key opens nothing`() throws {
        let folder = try madeUpChrome()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (logins, failed) = try ChromePasswords(key: ChromiumKey(secret: Data("wrong".utf8))).read(folder)
        #expect(logins.isEmpty && failed == 2)
    }

    /// Checked many times, because what macOS gives for these is sometimes text by chance.
    @Test(arguments: ["v10", "v10nonsense", "v11nonsensenonsense", "v10nonsensenonsense"])
    func `what is not a whole password never opens`(locked: String) {
        for number in 0..<300 {
            #expect(ChromePasswords(key: ChromiumKey(secret: Data("key \(number)".utf8))).open(Data(locked.utf8)) == nil)
        }
    }
}

extension Data {
    fileprivate init(hex: String) {
        self = Data(stride(from: 0, to: hex.count, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) })
    }
}
