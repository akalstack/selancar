import CryptoKit
import Foundation

/// Pairs with the helper program of Apple Passwords: macOS shows six digits, the person types them here, and both sides
/// prove that they know them without sending them. SRP-6a as in RFC 5054 and RFC 2945, with the group of 3072 bits.
///
/// Our own code. How the messages look was learned from two open projects, icloud-passwords-firefox (Aurélien Garnier,
/// Apache-2.0) and apwlib (MIT). Nothing of it comes from Apple's extension.
public struct ApplePairing: Sendable {
    public enum Problem: Error { case wrongAnswer }

    /// Also names the session in every message.
    public let name: String
    let usesBase64: Bool
    private let secret: BigNumber
    let publicKey: BigNumber

    /// - Parameter secret: Chosen only by tests.
    public init(usesBase64: Bool, secret: SymmetricKey = SymmetricKey(size: .bits256)) {
        self.usesBase64 = usesBase64
        self.secret = secret.withUnsafeBytes { BigNumber($0) }
        publicKey = Self.group.power(Self.generator, self.secret)
        let random = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        name = Self.text(random, usesBase64: usesBase64)
    }

    /// What is agreed on, and what proves it to the helper.
    public struct Agreement: Sendable {
        public let session: AppleSession
        let proof: Data
        fileprivate let expected: Data
        /// Only the real helper knows this.
        func accepts(_ answer: Data) -> Bool { BigNumber(answer) == BigNumber(expected) }
    }

    /// - Parameter code: The six digits.
    func agree(code: String, salt: Data, serverKey: Data) throws(Problem) -> Agreement {
        let group = Self.group, salt = BigNumber(salt).bytes, server = BigNumber(serverKey)
        guard !server.isZero, server < group.modulus else { throw .wrongAnswer }
        let both = Self.hash(publicKey.bytes(count: Self.size), server.bytes(count: Self.size))
        let multiplier = BigNumber(Self.hash(group.modulus.bytes, Self.generator.bytes(count: Self.size)))
        let password = BigNumber(Self.hash(salt, Self.hash(Data("\(name):\(code)".utf8))))
        let known = group.product(multiplier, group.power(Self.generator, password))
        let shared = group.power(group.difference(server, known), secret + BigNumber(both) * password)
        let key = Self.hash(shared.bytes)
        let groupHash = zip(Self.hash(group.modulus.bytes), Self.hash(Self.generator.bytes(count: Self.size))).map { $0 ^ $1 }
        let proof = Self.hash(Data(groupHash), Self.hash(Data(name.utf8)), salt, publicKey.bytes, server.bytes, key)
        return Agreement(
            session: AppleSession(name: name, usesBase64: usesBase64, key: SymmetricKey(data: key.prefix(16))),
            proof: proof, expected: Self.hash(publicKey.bytes, proof, key))
    }

    // MARK: Numbers

    private static let size = 384
    private static let generator = BigNumber([5])
    private static let group = Remainders(modulus: BigNumber(Data(hex: groupText)!))
    // RFC 5054, appendix A.
    private static let groupText = """
        FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B\
        302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE6\
        49286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D\
        670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718\
        3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7D\
        B3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C\
        BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF
        """

    private static func hash(_ parts: Data...) -> Data {
        var hash = SHA256()
        for part in parts { hash.update(data: part) }
        return Data(hash.finalize())
    }

    static func text(_ data: Data, usesBase64: Bool, isMarked: Bool = true) -> String {
        usesBase64 ? data.base64EncodedString() : (isMarked ? "0x" : "") + data.map { String(format: "%02x", $0) }.joined()
    }

    static func data(_ text: String, usesBase64: Bool) -> Data? {
        usesBase64 ? Data(base64Encoded: text) : Data(hex: text.hasPrefix("0x") ? String(text.dropFirst(2)) : text)
    }
}

/// What both sides agreed on. It is only ever in memory.
public struct AppleSession: Sendable, CustomStringConvertible, CustomReflectable {
    public let name: String
    let usesBase64: Bool
    private let key: SymmetricKey

    init(name: String, usesBase64: Bool, key: SymmetricKey) { (self.name, self.usesBase64, self.key) = (name, usesBase64, key) }

    public var description: String { "•••" }
    public var customMirror: Mirror { Mirror(self, children: []) }

    /// The random part goes last on the way there, and comes first on the way back.
    func seal(_ data: Data) throws -> String {
        let random = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let box = try AES.GCM.seal(data, using: key, nonce: AES.GCM.Nonce(data: random))
        return ApplePairing.text(box.ciphertext + box.tag + random, usesBase64: usesBase64)
    }

    func open(_ text: String) -> Data? {
        guard let data = ApplePairing.data(text, usesBase64: usesBase64), data.count > 32,
            let nonce = try? AES.GCM.Nonce(data: data.prefix(16)),
            let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: data.dropFirst(16).dropLast(16), tag: data.suffix(16))
        else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}

extension Data {
    fileprivate init?(hex: String) {
        let digits = hex.utf8.compactMap { Character(UnicodeScalar($0)).hexDigitValue }
        guard digits.count == hex.utf8.count, digits.count.isMultiple(of: 2) else { return nil }
        self.init(stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0] * 16 + digits[$0 + 1]) })
    }
}
