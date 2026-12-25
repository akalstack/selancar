import CommonCrypto
import CryptoKit
import Foundation
import Testing

@testable import SelancarCore

/// Everything here is made up. No test opens the Keychain.
struct PasskeyTests {
    private let site = "tides.example", user = Data("ann-1".utf8)

    @Test func `a site can check what a passkey signed, and what it says about itself`() throws {
        let key = PasskeyKey(site: site, user: user), hash = Data(SHA256.hash(data: Data("asked".utf8)))
        let signed = try key.sign(hash: hash)
        let known = try P256.Signing.PublicKey(derRepresentation: key.publicKey())
        let signature = try P256.Signing.ECDSASignature(derRepresentation: signed.signature)
        #expect(known.isValidSignature(signature, for: signed.data + hash))
        #expect(signed.data.count == 37 && signed.data.prefix(32) == Data(SHA256.hash(data: Data(site.utf8))))
        // There, asked who they are, can be moved. Not on another device by itself.
        #expect(Array(signed.data.suffix(5)) == [0x0D, 0, 0, 0, 0])
        #expect(throws: PasskeyKey.Problem.self) { try key.sign(hash: Data("short".utf8)) }
    }

    @Test func `what the Keychain gives back is the same key, and nothing that was changed`() throws {
        let key = PasskeyKey(site: site, user: user), kept = try key.kept()
        #expect(try PasskeyKey(kept: kept) == key)
        var parts = try #require(JSONSerialization.jsonObject(with: kept) as? [String: Any])
        parts["publicKey"] = Data(repeating: 1, count: 64).base64EncodedString()
        let changed = try JSONSerialization.data(withJSONObject: parts)
        #expect(throws: PasskeyKey.Problem.self) { try PasskeyKey(kept: changed) }
    }

    @Test func `a key belongs to one site, one ID and one account`() {
        let key = PasskeyKey(site: site, user: user)
        var passkey = Passkey(id: key.id, site: site, user: user, name: "ann", made: .now)
        #expect(key.belongs(to: passkey))
        passkey.site = "bank.example"
        #expect(!key.belongs(to: passkey))
        #expect(PasskeyKey(site: site, user: user).id != key.id)
    }

    @Test func `whoever prints a key sees nothing of it`() throws {
        let key = PasskeyKey(site: site, user: user), secret = try key.kept()
        var said = ""
        dump(key, to: &said)
        said += "\(key) \(String(reflecting: key)) \(MovedPasskey(key: key, name: "ann", made: .now))"
        let raw = try #require((JSONSerialization.jsonObject(with: secret) as? [String: Any])?["key"] as? String)
        #expect(!said.contains(raw) && !said.contains("32 bytes") && !said.contains(site))
    }

    @Test(arguments: [
        ("example.com", true), ("sub.example.com", true), ("localhost", true), ("xn--bcher-kva.example", true), ("", false),
        ("Example.com", false), ("https://example.com", false), ("example.com/in", false), ("example..com", false),
        ("com", false), ("127.0.0.1", false), ("exa mple.com", false), ("-a.example", false), ("bücher.example", false),
    ]) func `only a plain name can be a site`(site: String, isFine: Bool) { #expect(Passkey.canBeSite(site) == isFine) }

    @Test func `the one used last comes first, and a name of the person's own counts`() {
        func passkey(_ byte: UInt8, made: Double, used: Double? = nil) -> Passkey {
            Passkey(
                id: Data([byte]), site: site, user: user, name: "ann", made: Date(timeIntervalSince1970: made),
                used: used.map(Date.init(timeIntervalSince1970:)))
        }
        let sorted = [passkey(1, made: 5), passkey(2, made: 1, used: 9), passkey(3, made: 7)].sorted(by: Passkey.areInOrder)
        #expect(sorted.map(\.id) == [Data([2]), Data([3]), Data([1])])
        var named = passkey(1, made: 1)
        #expect(named.label == "ann")
        named.title = "Work"
        #expect(named.label == "Work")
    }

    // MARK: The file for Bitwarden

    /// Opens it again by the rules of the format, without the code that wrote it.
    private func open(_ file: Data, _ password: String) throws -> [String: Any]? {
        let locked = try #require(JSONSerialization.jsonObject(with: file) as? [String: Any])
        let salt = Array(try #require(locked["salt"] as? String).utf8), secret = Array(password.utf8).map(CChar.init(bitPattern:))
        var master = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            UInt32(try #require(locked["kdfIterations"] as? Int)), &master, 32)
        // The first block of HKDF: the name, and a one behind it.
        let whole = SymmetricKey(data: master)
        func part(_ name: String) -> SymmetricKey {
            SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data(name.utf8) + [1], using: whole)))
        }
        let parts = try #require(locked["data"] as? String).dropFirst(2).split(separator: "|").map {
            try #require(Data(base64Encoded: String($0)))
        }
        guard Data(HMAC<SHA256>.authenticationCode(for: parts[0] + parts[1], using: part("mac"))) == parts[2] else { return nil }
        var plain = [UInt8](repeating: 0, count: parts[1].count), count = 0
        let key = part("enc").withUnsafeBytes { Array($0) }, size = plain.count
        CCCrypt(
            CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), key, 32, Array(parts[0]),
            Array(parts[1]), parts[1].count, &plain, size, &count)
        return try JSONSerialization.jsonObject(with: Data(plain.prefix(count))) as? [String: Any]
    }

    @Test func `the file for Bitwarden is locked, and holds the password and the passkey`() throws {
        let key = PasskeyKey(site: site, user: user)
        let file = try BitwardenFile.write(
            [FoundLogin(url: "https://tides.example/in", username: "ann", password: "made-up \"ö\"", note: "two\nlines")],
            [MovedPasskey(key: key, name: "ann", display: "Ann", made: Date(timeIntervalSince1970: 1_800_000_000))],
            password: "twelve letters")
        let text = String(decoding: file, as: UTF8.self)
        #expect(!text.contains("tides") && !text.contains("made-up") && text.contains("\"kdfIterations\" : 600000"))
        #expect(try open(file, "twelve letterz") == nil)
        let items = try #require(try open(file, "twelve letters")?["items"] as? [[String: Any]])
        let first = try #require(items.first?["login"] as? [String: Any])
        #expect(first["password"] as? String == "made-up \"ö\"" && items.first?["notes"] as? String == "two\nlines")
        let login = try #require(items.last?["login"] as? [String: Any])
        let passkey = try #require((login["fido2Credentials"] as? [[String: Any]])?.first)
        #expect(passkey["rpId"] as? String == site && passkey["counter"] as? String == "0")
        #expect(
            UUID(uuidString: passkey["credentialId"] as? String ?? "").map { withUnsafeBytes(of: $0.uuid) { Data($0) } } == key.id
        )
        #expect(passkey["creationDate"] as? String == "2027-01-15T08:00:00Z")
        // As the web writes base64.
        let value = try #require(passkey["keyValue"] as? String)
        #expect(!value.contains { "+/=".contains($0) })
        var plain = value.replacing("-", with: "+").replacing("_", with: "/")
        plain += String(repeating: "=", count: (4 - plain.count % 4) % 4)
        let moved = try P256.Signing.PrivateKey(derRepresentation: #require(Data(base64Encoded: plain)))
        #expect(try moved.publicKey.derRepresentation == key.publicKey())
    }

    @Test func `a short password makes no file, and two files never have the same salt`() throws {
        #expect(throws: BitwardenFile.Problem.weakPassword) { try BitwardenFile.write([], [], password: "eleven char") }
        #expect(
            try BitwardenFile.write([], [], password: "twelve letters") != BitwardenFile.write([], [], password: "twelve letters")
        )
    }

    @Test func `a table can be read again by whoever reads tables`() throws {
        let logins = [
            FoundLogin(url: "https://tides.example/in", username: "ann", password: "a,\"b\"\nc", note: "x"),
            FoundLogin(url: "https://b.example", username: "", password: "ö"),
        ]
        #expect(try PasswordFile.read(PasswordFile.write(logins)) == logins)
    }
}

struct PrivateFileTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString)")
    private var files: PrivateFile { PrivateFile(notes: folder.appending(path: "notes.json")) }
    private var target: URL { folder.appending(path: "Moved.json") }
    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    @Test func `only the person can read the file, and nothing else is left`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // Somebody else's rights on the old one do not come along.
        try Data("old".utf8).write(to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        let data = Data(repeating: 7, count: 200_000)
        try files.write(data, to: target)
        #expect(try Data(contentsOf: target) == data)
        let rights = try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int
        #expect(rights == 0o600 && names == ["Moved.json"])
    }

    @Test func `a full disk leaves the old file and no rest`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("old".utf8).write(to: target)
        #expect(throws: PrivateFile.Problem.isFull) {
            try files.write(Data(repeating: 7, count: 200_000), to: target) {
                if $0 > 0 { throw CocoaError(.fileWriteOutOfSpace) }
            }
        }
        #expect(try Data(contentsOf: target) == Data("old".utf8) && names == ["Moved.json"])
    }

    @Test func `the next start removes what an end in the middle left, and no other file`() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // As it is in the middle: everything of it is there but the end.
        var middle: [PrivateFile.Note] = []
        let kept = folder.appending(path: "copy")
        try? files.write(Data("half".utf8), to: target) { _ in
            middle = files.all
            let half = try #require(middle.first?.path)
            #expect(link(half, kept.path) == 0)
            throw CocoaError(.fileWriteUnknown)
        }
        // The same file under the name that was noted.
        let note = try #require(middle.first)
        #expect(rename(kept.path, note.path) == 0)
        let other = folder.appending(path: "another")
        try Data("mine".utf8).write(to: other)
        // A note whose file is another one by now.
        let notes = [note, PrivateFile.Note(path: other.path, device: note.device, number: note.number)]
        try JSONEncoder().encode(notes).write(to: folder.appending(path: "notes.json"))
        files.cleanUp()
        #expect(names == ["another"])
    }
}
