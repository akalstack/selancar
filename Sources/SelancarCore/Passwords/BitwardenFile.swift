import CommonCrypto
import CryptoKit
import Foundation

/// A passkey on its way into a file.
public struct MovedPasskey: Equatable, Sendable {
    public var key: PasskeyKey
    public var name: String
    public var display: String
    public init(key: PasskeyKey, name: String, display: String = "") {
        (self.key, self.name, self.display) = (key, name, display)
    }
}

/// The JSON file that Bitwarden brings in, with passwords and passkeys. Written after what it exports itself and what its help
/// pages say, without its code.
public enum BitwardenFile {
    public enum Problem: Error, Equatable {
        /// The password for the file is too short.
        case weakPassword
        case failed
    }

    static let rounds = 600_000
    public static let shortestPassword = 12

    private struct Locked: Encodable {
        var encrypted = true
        var passwordProtected = true
        var salt: String
        var kdfType: Int
        var kdfIterations: Int
        var check: String
        var data: String
        enum CodingKeys: String, CodingKey {
            case encrypted, passwordProtected, salt, kdfType, kdfIterations, data
            case check = "encKeyValidation_DO_NOT_EDIT"
        }
    }

    private struct Vault: Encodable {
        var encrypted: Bool? = false
        var folders: [Folder]? = []
        var items: [Item]
    }
    private struct Folder: Encodable {}

    private struct Item: Encodable {
        var id: String?
        var type: Int
        var reprompt: Int? = 0
        var name: String?
        var notes: String?
        var favorite: Bool? = false
        var login: Login?
        var deletedDate: String?
    }
    private struct Login: Encodable {
        var uris: [Address]?
        var username: String?
        var password: String?
        var totp: String?
        var fido2Credentials: [Credential]?
    }
    private struct Address: Encodable {
        var match: Int?
        var uri: String?
    }
    /// All of it is text, also numbers and yes or no.
    private struct Credential: Encodable {
        var credentialId: String?
        var keyType: String?
        var keyAlgorithm: String?
        var keyCurve: String?
        var keyValue: String?
        var rpId: String?
        var userHandle: String?
        var userName: String?
        var counter: String?
        var rpName: String?
        var userDisplayName: String?
        var discoverable: String?
        var creationDate: String?
    }

    /// Sixteen bytes are written like the number of a thing, all others as text with a mark.
    private static func text(id: Data) -> String {
        guard id.count == 16 else { return "b64." + id.webBase64 }
        let bytes = Array(id)
        return NSUUID(uuidBytes: bytes).uuidString.lowercased()
    }

    /// Always locked. There is no way here to write passkeys that everybody could read.
    /// Slow for many. Never call it on the main thread.
    public static func write(
        _ logins: [FoundLogin], _ passkeys: [MovedPasskey], password: String, at date: Date = .now
    ) throws -> Data {
        guard password.count >= shortestPassword else { throw Problem.weakPassword }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        var plain = try encoder.encode(Vault(items: items(logins, passkeys, at: date)))
        defer { plain.resetBytes(in: plain.startIndex..<plain.endIndex) }
        // Its text is the salt, not what it stands for.
        let salt = Data(try random(16)).base64EncodedString()
        let keys = try Keys(password: password, salt: salt, rounds: rounds)
        let locked = Locked(
            salt: salt, kdfType: 0, kdfIterations: rounds, check: try keys.lock(Data(UUID().uuidString.utf8)),
            data: try keys.lock(plain))
        encoder.outputFormatting = [.withoutEscapingSlashes, .prettyPrinted, .sortedKeys]
        return try encoder.encode(locked)
    }

    private static func items(_ logins: [FoundLogin], _ passkeys: [MovedPasskey], at date: Date) -> [Item] {
        let day = date.formatted(.iso8601)
        func item(_ name: String, _ note: String, _ login: Login) -> Item {
            Item(id: UUID().uuidString.lowercased(), type: 1, name: name, notes: note.isEmpty ? nil : note, login: login)
        }
        let logins = logins.map { login in
            item(
                URL(string: login.url)?.host() ?? login.url, login.note,
                Login(uris: [Address(uri: login.url)], username: login.username, password: login.password))
        }
        let passkeys = passkeys.compactMap { passkey -> Item? in
            guard let key = try? passkey.key.pkcs8() else { return nil }
            let credential = Credential(
                credentialId: text(id: passkey.key.id), keyType: "public-key", keyAlgorithm: "ECDSA", keyCurve: "P-256",
                keyValue: key.webBase64, rpId: passkey.key.site, userHandle: passkey.key.user.webBase64, userName: passkey.name,
                counter: "0", rpName: passkey.key.site, userDisplayName: passkey.display,
                discoverable: "true", creationDate: day)
            return item(
                passkey.key.site, "",
                Login(uris: [Address(uri: "https://" + passkey.key.site)], username: passkey.name, fido2Credentials: [credential])
            )
        }
        return logins + passkeys
    }

    private static func random(_ count: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { throw Problem.failed }
        return bytes
    }

    // MARK: Locking

    /// Two keys out of one password: one locks, one proves that nobody changed anything.
    private struct Keys {
        let locks: SymmetricKey
        let proves: SymmetricKey

        init(password: String, salt: String, rounds: Int) throws {
            let secret = Array(password.utf8), salt = Array(salt.utf8)
            var master = [UInt8](repeating: 0, count: 32)
            defer { master.wipe() }
            let size = master.count
            let status = secret.withUnsafeBytes { bytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), bytes.bindMemory(to: CChar.self).baseAddress, bytes.count, salt, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &master, size)
            }
            guard status == kCCSuccess else { throw Problem.failed }
            func part(_ name: String) -> SymmetricKey {
                HKDF<SHA256>.expand(pseudoRandomKey: master, info: Data(name.utf8), outputByteCount: 32)
            }
            (locks, proves) = (part("enc"), part("mac"))
        }

        /// "2.<start>|<locked>|<proof>": AES with 256 bits, block after block, and HMAC with SHA-256.
        func lock(_ data: Data) throws -> String {
            let start = Data(try random(kCCBlockSizeAES128))
            guard let locked = encrypt(data, start: start) else { throw Problem.failed }
            let proof = Data(HMAC<SHA256>.authenticationCode(for: start + locked, using: proves))
            return "2." + [start, locked, proof].map { $0.base64EncodedString() }.joined(separator: "|")
        }

        private func encrypt(_ data: Data, start: Data) -> Data? {
            var result = Data(count: data.count + kCCBlockSizeAES128), count = 0
            let room = result.count
            let status = result.withUnsafeMutableBytes { result in
                data.withUnsafeBytes { data in
                    start.withUnsafeBytes { start in
                        locks.withUnsafeBytes { key in
                            CCCrypt(
                                CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                key.baseAddress, key.count, start.baseAddress, data.baseAddress, data.count,
                                result.baseAddress, room, &count)
                        }
                    }
                }
            }
            guard status == kCCSuccess else { return nil }
            result.resetBytes(in: count..<room)
            return result.prefix(count)
        }
    }
}

extension Data {
    /// Base64 as the web writes it: with - and _, and nothing at the end.
    var webBase64: String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
