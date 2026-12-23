import CommonCrypto
import Foundation

/// The passwords Chrome keeps on this Mac. They are locked with a key that only the Keychain has, and macOS asks the
/// person before it gives that to us.
public struct ChromePasswords {
    /// Where the Keychain has the key.
    public static let service = "Chrome Safe Storage"
    public static let account = "Chrome"

    private let key: [UInt8]

    /// - Parameter secret: What the Keychain gave.
    public init(secret: Data) {
        // These numbers are the same in every Chrome on a Mac.
        let salt = Array("saltysalt".utf8)
        var key = [UInt8](repeating: 0, count: kCCKeySizeAES128)
        _ = secret.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), bytes.bindMemory(to: CChar.self).baseAddress, bytes.count, salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, &key, key.count)
        }
        self.key = key
    }

    /// Slow. Never call it on the main thread.
    /// - Parameter folder: Of one profile of Chrome.
    /// - Returns: Also how many could not be opened.
    public func read(_ folder: URL) throws -> (logins: [FoundLogin], failed: Int) {
        var logins: [FoundLogin] = [], failed = 0
        try Database.withCopy(of: folder.appending(path: "Login Data")) { database in
            // Sites that never save have a row too, without a password.
            let rows = try database.rows(
                """
                SELECT id, origin_url, username_value, password_value FROM logins
                WHERE blacklisted_by_user = 0 AND length(password_value) > 0 ORDER BY id
                """)
            // Older versions have no notes.
            let noted = (try? database.rows("SELECT parent_id, value FROM password_notes ORDER BY id")) ?? []
            let notes = Dictionary(noted.map { ($0[0].number, $0[1].data) }, uniquingKeysWith: { first, _ in first })
            for row in rows {
                guard let password = row[3].data.flatMap(open) else {
                    failed += 1
                    continue
                }
                let note = notes[row[0].number].flatMap { $0 }.flatMap(open) ?? ""
                logins.append(FoundLogin(url: row[1].text, username: row[2].text, password: password, note: note))
            }
        }
        return (logins, failed)
    }

    /// Nil when it was locked with another key.
    func open(_ locked: Data) -> String? {
        guard locked.starts(with: Array("v10".utf8)) else { return nil }
        let data = Array(locked.dropFirst(3)), block = kCCBlockSizeAES128
        // For half a block macOS reports success, and gives what happened to be in memory.
        guard !data.isEmpty, data.count.isMultiple(of: block) else { return nil }
        let start = [UInt8](repeating: 0x20, count: block)
        var result = [UInt8](repeating: 0, count: data.count), count = 0
        let status = CCCrypt(
            CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(0), key, key.count, start, data, data.count,
            &result, result.count, &count)
        // The end is filled up with bytes that say how many they are. macOS does not mind when they are wrong, which
        // is how another key shows.
        guard status == kCCSuccess, count == data.count, let filled = result.last.map(Int.init), 1...block ~= filled,
            result.suffix(filled).allSatisfy({ $0 == filled })
        else { return nil }
        return String(bytes: result.dropLast(filled), encoding: .utf8)
    }
}
