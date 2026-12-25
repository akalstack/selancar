import CommonCrypto
import Foundation

/// What Chrome and browsers like it lock passwords and cookies with. Only the Keychain has it, and macOS asks the person
/// before it gives that to us.
public struct ChromiumKey: Sendable, CustomStringConvertible, CustomReflectable {
    private let key: SecretBytes

    /// - Parameter secret: What the Keychain gave.
    public init(secret: Data) {
        // These numbers are the same in every such browser on a Mac.
        let salt = Array("saltysalt".utf8)
        key = SecretBytes(capacity: kCCKeySizeAES128)
        key.resize(to: kCCKeySizeAES128)
        _ = secret.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), bytes.bindMemory(to: CChar.self).baseAddress, bytes.count, salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                key.mutableBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), key.count)
        }
    }

    /// Nil when it was locked with another key, or in a newer way. Whoever calls it wipes what it gets.
    func open(_ locked: UnsafeRawBufferPointer) -> [UInt8]? {
        guard locked.starts(with: Array("v10".utf8)) else { return nil }
        return Self.unlock(
            UnsafeRawBufferPointer(rebasing: locked.dropFirst(3)), key.bytes,
            start: [UInt8](repeating: 0x20, count: kCCBlockSizeAES128))
    }

    /// AES or triple DES, block after block, filled up at the end.
    static func unlock(
        _ data: UnsafeRawBufferPointer, _ key: UnsafeRawBufferPointer, start: [UInt8], isDES: Bool = false
    ) -> [UInt8]? {
        let block = isDES ? kCCBlockSize3DES : kCCBlockSizeAES128
        // For half a block macOS reports success, and gives what happened to be in memory.
        guard !data.isEmpty, data.count.isMultiple(of: block), start.count == block else { return nil }
        var result = [UInt8](repeating: 0, count: data.count), count = 0
        defer { result.wipe() }
        let size = result.count
        let status = CCCrypt(
            CCOperation(kCCDecrypt), CCAlgorithm(isDES ? kCCAlgorithm3DES : kCCAlgorithmAES), CCOptions(0), key.baseAddress,
            key.count, start, data.baseAddress, data.count, &result, size, &count)
        // The end is filled up with bytes that say how many they are. macOS does not mind when they are wrong, which
        // is how another key shows.
        guard status == kCCSuccess, count == data.count, let filled = result.last.map(Int.init), 1...block ~= filled,
            result.suffix(filled).allSatisfy({ $0 == filled })
        else { return nil }
        return Array(result.dropLast(filled))
    }

    public var description: String { "•••" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
