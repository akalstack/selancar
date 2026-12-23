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
        let (logins, failed) = try ChromePasswords(secret: Data("made-up".utf8)).read(folder)
        #expect(
            logins == [
                FoundLogin(url: "https://tides.example/login", username: "ann", password: "correct horse", note: "ünïcode 🔑")
            ])
        #expect(failed == 1)
    }

    @Test func `another key opens nothing`() throws {
        let folder = try madeUpChrome()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (logins, failed) = try ChromePasswords(secret: Data("wrong".utf8)).read(folder)
        #expect(logins.isEmpty && failed == 2)
    }

    /// Checked many times, because what macOS gives for these is sometimes text by chance.
    @Test(arguments: ["v10", "v10nonsense", "v11nonsensenonsense", "v10nonsensenonsense"])
    func `what is not a whole password never opens`(locked: String) {
        for number in 0..<300 {
            #expect(ChromePasswords(secret: Data("key \(number)".utf8)).open(Data(locked.utf8)) == nil)
        }
    }
}

extension Data {
    fileprivate init(hex: String) {
        self = Data(stride(from: 0, to: hex.count, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) })
    }
}
