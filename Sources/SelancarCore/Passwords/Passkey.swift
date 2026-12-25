import CryptoKit
import Foundation

/// What Selancar may know of a passkey without asking the person. Never the private key.
public struct Passkey: Codable, Equatable, Sendable, Identifiable {
    /// What the site calls it.
    public var id: Data
    /// The site it is for, such as "example.com".
    public var site: String
    /// What the site calls the person. Often only bytes.
    public var user: Data
    /// The name of the account.
    public var name: String
    /// The name of the person there.
    public var display: String
    /// A name of the person's own for it.
    public var title: String?
    public var made: Date
    public var used: Date?

    public init(
        id: Data, site: String, user: Data, name: String, display: String = "", title: String? = nil, made: Date,
        used: Date? = nil
    ) {
        (self.id, self.site, self.user, self.name, self.display) = (id, site, user, name, display)
        (self.title, self.made, self.used) = (title, made, used)
    }

    /// What a list says. The name of the account, when the person gave no other.
    public var label: String { [title, name, display].compactMap(\.self).first { !$0.isEmpty } ?? "" }

    /// The newest first, because the others may be known to the site no more.
    public static func areInOrder(_ first: Passkey, _ second: Passkey) -> Bool {
        (first.used ?? first.made, first.id.base64EncodedString()) > (second.used ?? second.made, second.id.base64EncodedString())
    }

    /// Whether this can be the site of a passkey: a plain name such as "example.com".
    public static func canBeSite(_ text: String) -> Bool {
        guard (1...253).contains(text.utf8.count), text == text.lowercased() else { return false }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1 || text == "localhost" else { return false }
        // Not an address of numbers.
        guard labels.last?.contains(where: \.isLetter) == true else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                && label.utf8.allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D }
        }
    }
}

/// A passkey with its private key. macOS gives it out only after Touch ID or the password of the Mac.
///
/// It holds the site, the ID and the account once more: whoever could change the part that is readable cannot make the key sign
/// for another site.
public struct PasskeyKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let id: Data
    public let site: String
    public let user: Data
    private let key: Data

    public enum Problem: Error { case notKnown }

    /// A new one.
    public init(site: String, user: Data) {
        (self.site, self.user) = (site, user)
        id = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        key = P256.Signing.PrivateKey().rawRepresentation
    }

    private struct Kept: Codable {
        var id: Data, site: String, user: Data, key: Data, publicKey: Data
    }

    /// As the Keychain gave it back.
    public init(kept: Data) throws {
        guard let all = try? JSONDecoder().decode(Kept.self, from: kept),
            let key = try? P256.Signing.PrivateKey(rawRepresentation: all.key),
            key.publicKey.rawRepresentation == all.publicKey
        else { throw Problem.notKnown }
        (id, site, user, self.key) = (all.id, all.site, all.user, all.key)
    }

    /// For the Keychain only.
    public func kept() throws -> Data {
        try JSONEncoder().encode(Kept(id: id, site: site, user: user, key: key, publicKey: signer().publicKey.rawRepresentation))
    }

    private func signer() throws -> P256.Signing.PrivateKey { try P256.Signing.PrivateKey(rawRepresentation: key) }

    public func belongs(to passkey: Passkey) -> Bool { id == passkey.id && site == passkey.site && user == passkey.user }

    /// As sites get it, in the form of X.509.
    public func publicKey() throws -> Data { try signer().publicKey.derRepresentation }

    /// Only for a file that the person moves out.
    public func pkcs8() throws -> Data { try signer().derRepresentation }

    /// - Parameter hash: The fingerprint of what the page asked, from the engine.
    public func sign(hash: Data) throws -> (data: Data, signature: Data) {
        guard hash.count == 32 else { throw Problem.notKnown }
        let data = Self.facts(site: site)
        return (data, try signer().signature(for: data + hash).derRepresentation)
    }

    /// The person was there and was asked who they are. The passkey can be moved, and is on no other device by itself.
    static func facts(site: String) -> Data {
        let isThere: UInt8 = 0x01, isKnown: UInt8 = 0x04, canMove: UInt8 = 0x08
        var data = Data(SHA256.hash(data: Data(site.utf8)))
        data.append(isThere | isKnown | canMove)
        // Whoever has one key in two places cannot count, so nobody does.
        data.append(contentsOf: [0, 0, 0, 0])
        return data
    }

    public var description: String { "a passkey" }
    public var debugDescription: String { "a passkey" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
