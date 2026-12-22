import CryptoKit
import Foundation

extension String {
    /// Always the same for the same text, and cannot be read back.
    public var fingerprint: String { SHA256.hash(data: Data(utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }
}
