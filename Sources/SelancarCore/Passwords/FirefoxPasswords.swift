import CommonCrypto
import CryptoKit
import Foundation

/// The passwords of Firefox or Zen. They are locked with a key that lies in a file beside them. That one is locked with
/// the primary password, or with nothing when the person has none.
public struct FirefoxPasswords {
    public enum Problem: Error, Equatable { case needsPrimaryPassword, notReadable }

    /// For triple DES, and for the AES of newer versions.
    private var des: [UInt8] = [], aes: [UInt8] = []

    /// Slow: the primary password is worked with many times over. Never call it on the main thread.
    /// - Parameter primary: The primary password. Empty when there is none.
    /// - Returns: One for each site and name. Also how many could not be opened.
    public static func read(_ folder: URL, primary: String) throws -> (logins: [FoundLogin], failed: Int) {
        guard let list = try DatabaseImage.read(folder.appending(path: "logins.json")) else { return ([], 0) }
        let file = withExtendedLifetime(list) {
            let data = Data(bytesNoCopy: list.mutableBytes.baseAddress!, count: list.count, deallocator: .none)
            return try? JSONDecoder().decode(File.self, from: data)
        }
        guard let file else { throw Problem.notReadable }
        guard 1...100_000 ~= file.logins.count else { return ([], 0) }
        var keys = FirefoxPasswords()
        defer { keys.wipe() }
        guard try Database.inMemory(folder.appending(path: "key4.db"), { try keys.open($0, primary) }) != nil else {
            throw Problem.notReadable
        }
        var logins: [FoundLogin] = [], failed = 0
        for login in file.logins {
            guard let username = keys.text(login.encryptedUsername), let password = keys.text(login.encryptedPassword) else {
                failed += 1
                continue
            }
            guard !password.isEmpty else { continue }
            logins.append(
                FoundLogin(url: login.hostname, username: username, password: password, changed: login.timePasswordChanged))
        }
        return (logins, failed)
    }

    private struct File: Decodable {
        struct Login: Decodable {
            var hostname: String
            var encryptedUsername: String
            var encryptedPassword: String
            var timePasswordChanged: Int64?
        }
        var logins: [Login]
    }

    private mutating func wipe() {
        des.wipe()
        aes.wipe()
    }

    private mutating func open(_ database: Database, _ primary: String) throws {
        guard try !database.columns(of: "metadata").isEmpty, try !database.columns(of: "nssPrivate").isEmpty else {
            throw Problem.notReadable
        }
        // Each one asks for work of its own, and there are two in a real file.
        var rounds = 0
        guard let row = try database.rows("SELECT item1, item2 FROM metadata WHERE id = 'password' LIMIT 1").first,
            let salt = row[0].data, let check = row[1].data
        else { throw Problem.notReadable }
        // Firefox turns the primary password into this form first, or "ü" could be two different things.
        var secret = Array(primary.precomposedStringWithCompatibilityMapping.utf8)
        defer { secret.wipe() }
        guard let known = try Self.unlock(check, salt, secret, &rounds) else { throw Problem.needsPrimaryPassword }
        guard known.starts(with: Array("password-check".utf8)) else { throw Problem.needsPrimaryPassword }
        // This name says that the key is the one for passwords.
        let name = Data([0xf8] + [UInt8](repeating: 0, count: 14) + [1])
        for row in try database.rows("SELECT a11 FROM nssPrivate WHERE a102 = ? LIMIT 8", [.blob(name)]) {
            guard let locked = row[0].data, var key = try Self.unlock(locked, salt, secret, &rounds) else { continue }
            // One of 24 bytes is for triple DES. Newer versions have both.
            if key.count >= 32 { aes = Array(key.prefix(32)) } else if key.count >= 24 { des = Array(key.prefix(24)) }
            key.wipe()
        }
        guard !des.isEmpty || !aes.isEmpty else { throw Problem.notReadable }
    }

    // MARK: How NSS, Mozilla's library, writes what it locks

    private static let pbes2 = Data(hexadecimal: "2a864886f70d01050d"), pbkdf2 = Data(hexadecimal: "2a864886f70d01050c")
    private static let aes256 = Data(hexadecimal: "60864801650304012a"), des3 = Data(hexadecimal: "2a864886f70d0307")
    private static let sha256 = Data(hexadecimal: "2a864886f70d0209"), oldWay = Data(hexadecimal: "2a864886f70d010c050103")

    /// Something locked with the primary password. Nil when it was another one.
    private static func unlock(_ locked: Data, _ salt: Data, _ secret: [UInt8], _ spent: inout Int) throws -> [UInt8]? {
        guard let all = DER(locked), all.parts.count == 2, all[0].parts.count == 2, let how = all[0][0].content,
            let content = all[1].content
        else { throw Problem.notReadable }
        let rules = all[0][1]
        var first = Self.hash(salt, secret)
        defer { first.wipe() }
        if how == oldWay {
            guard let own = rules[0].content else { throw Problem.notReadable }
            return oldUnlock(content, own, first)
        }
        let key = rules[0], cipher = rules[1], numbers = key[1]
        guard how == pbes2, key[0].content == pbkdf2, cipher[0].content == aes256, let own = numbers[0].content,
            let rounds = numbers[1].number, 1...10_000_000 ~= rounds, spent + rounds <= 20_000_000, let start = cipher[1].content,
            numbers.parts.count < 4 || numbers[3][0].content == sha256
        else { throw Problem.notReadable }
        spent += rounds
        var made = [UInt8](repeating: 0, count: 32)
        defer { made.wipe() }
        let status = first.withUnsafeBytes { first in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), first.bindMemory(to: CChar.self).baseAddress, first.count, Array(own), own.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &made, made.count)
        }
        guard status == kCCSuccess else { throw Problem.notReadable }
        // NSS takes these fourteen bytes with the two in front of them that say so.
        let begin = start.count == 14 ? [0x04, 0x0e] + Array(start) : Array(start)
        return content.withUnsafeBytes { data in made.withUnsafeBytes { ChromiumKey.unlock(data, $0, start: begin) } }
    }

    /// Of both, one after the other, without a copy that has them together.
    private static func hash(_ first: some DataProtocol, _ second: some DataProtocol) -> [UInt8] {
        var hash = Insecure.SHA1()
        hash.update(data: first)
        hash.update(data: second)
        return Array(hash.finalize())
    }

    /// The way before 2019. A key that was made then can still be in the file.
    private static func oldUnlock(_ content: Data, _ own: Data, _ first: [UInt8]) -> [UInt8]? {
        let padded = own + Data(count: max(0, 20 - own.count))
        var both = hash(first, own)
        defer { both.wipe() }
        let key = SymmetricKey(data: both)
        func code(_ data: Data) -> Data { Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: key)) }
        var made = Array(code(padded + own) + code(code(padded) + own))
        defer { made.wipe() }
        return content.withUnsafeBytes { data in
            made[..<24].withUnsafeBytes { ChromiumKey.unlock(data, $0, start: Array(made[32...]), isDES: true) }
        }
    }

    private func text(_ encoded: String) -> String? {
        guard let data = Data(base64Encoded: encoded), let all = DER(data), let content = all[2].content,
            let start = all[1][1].content
        else { return nil }
        let isDES = all[1][0].content == Self.des3
        guard isDES || all[1][0].content == Self.aes256 else { return nil }
        let key = isDES ? des : aes
        guard !key.isEmpty else { return nil }
        let opened = content.withUnsafeBytes { data in
            key.withUnsafeBytes { ChromiumKey.unlock(data, $0, start: Array(start), isDES: isDES) }
        }
        guard var opened else { return nil }
        defer { opened.wipe() }
        return String(bytes: opened, encoding: .utf8)
    }
}

/// The few kinds of "Distinguished Encoding Rules" that NSS uses. A place that is not there is empty.
struct DER {
    private(set) var content: Data?
    private(set) var parts: [DER] = []

    private init() {}

    init?(_ data: Data) {
        var rest = data[...]
        guard let one = Self.take(&rest, 0) else { return nil }
        self = one
    }

    subscript(_ index: Int) -> DER { parts.indices.contains(index) ? parts[index] : DER() }

    /// Nil when it is not one, or too large.
    var number: Int? {
        guard let content, 1...7 ~= content.count, content.first! < 0x80 else { return nil }
        return content.reduce(0) { $0 << 8 | Int($1) }
    }

    private static func take(_ rest: inout Data.SubSequence, _ depth: Int) -> DER? {
        guard depth < 12, let kind = rest.popFirst(), let first = rest.popFirst() else { return nil }
        var length = Int(first)
        if first >= 0x80 {
            let count = Int(first & 0x7f)
            guard 1...3 ~= count, rest.count >= count else { return nil }
            length = rest.prefix(count).reduce(0) { $0 << 8 | Int($1) }
            rest = rest.dropFirst(count)
        }
        guard length <= rest.count else { return nil }
        var body = rest.prefix(length)
        rest = rest.dropFirst(length)
        var made = DER()
        // Only a list has others in it.
        guard kind == 0x30 else {
            made.content = Data(body)
            return made
        }
        while !body.isEmpty {
            guard let next = take(&body, depth + 1) else { return nil }
            made.parts.append(next)
        }
        return made
    }
}

extension Data {
    fileprivate init(hexadecimal text: String) {
        self.init(
            stride(from: 0, to: text.count, by: 2).compactMap { place in
                UInt8(text.dropFirst(place).prefix(2), radix: 16)
            })
    }
}
