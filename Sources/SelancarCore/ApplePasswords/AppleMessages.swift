import Foundation

/// One saved name, as Apple Passwords lists it.
public struct AppleLogin: Equatable, Sendable {
    public let username: String
    /// Only the host, such as "example.com".
    public let sites: [String]
    public init(username: String, sites: [String]) { (self.username, self.sites) = (username, sites) }

    /// Apple also offers what was saved for relatives of a site. Selancar only fills in where it was saved.
    public func belongs(to host: String) -> Bool { sites.contains { Self.host($0) == host.lowercased() } }

    private static func host(_ site: String) -> String? {
        URL(string: site.contains("://") ? site : "https://\(site)")?.host()?.lowercased()
    }
}

/// A one-time code for signing in.
public struct AppleCode: Equatable, Sendable {
    public let username: String
    /// Nil in the list, which only says that there is one.
    public let code: String?
    public let site: String
}

/// The messages to the helper program of Apple Passwords. Errors never carry any of their contents.
public enum AppleMessages {
    public enum Problem: Error, Equatable {
        case unreadable
        /// The six digits were wrong.
        case wrongCode
        /// Pair again.
        case sessionEnded
        case refused
    }

    enum Command: Int {
        case end = 0, handshake = 2, names = 4, password = 5, save = 6, disabled = 9, pairAgain = 10, capabilities = 14
        case codes = 16, code = 17
    }

    /// From Chrome's documentation: the length in four bytes, then the text.
    public static func frame(_ message: Data) -> Data {
        withUnsafeBytes(of: UInt32(message.count)) { Data($0) } + message
    }

    // MARK: Asking

    public static var capabilities: Data { message(.capabilities) }

    public static func hello(_ pairing: ApplePairing, browser: String) -> Data {
        let pake: [String: Any] = [
            "TID": pairing.name, "MSG": 0, "VER": "1.0", "PROTO": [1],
            "A": ApplePairing.text(pairing.publicKey.bytes, usesBase64: pairing.usesBase64),
        ]
        return message(.handshake, ["msg": ["QID": "m0", "PAKE": json(pake).base64EncodedString(), "HSTBRSR": browser]])
    }

    public static func proof(_ agreement: ApplePairing.Agreement) -> Data {
        let session = agreement.session
        let pake: [String: Any] = [
            "TID": session.name, "MSG": 2,
            "M": ApplePairing.text(agreement.proof, usesBase64: session.usesBase64, isMarked: false),
        ]
        return message(.handshake, ["msg": ["QID": "m2", "PAKE": json(pake).base64EncodedString()]])
    }

    public static func names(for host: String, _ session: AppleSession) throws -> Data {
        try sealed(.names, "CmdGetLoginNames4URL", url: host, ["ACT": 5, "URL": host], session)
    }

    public static func password(of login: AppleLogin, for host: String, _ session: AppleSession) throws -> Data {
        try sealed(
            .password, "CmdGetPassword4LoginName", url: login.sites.first ?? host,
            ["ACT": 2, "URL": host, "USR": login.username], session)
    }

    /// Apple Passwords asks the person itself.
    public static func save(_ username: String, _ password: String, for host: String, _ session: AppleSession) throws -> Data {
        try sealed(
            .save, "CmdSetPassword4LoginName_URL", url: host,
            ["ACT": 4, "URL": "", "USR": "", "PWD": "", "NURL": host, "NUSR": username, "NPWD": password], session)
    }

    /// - Parameter site: With "https://".
    public static func codes(for site: String, _ session: AppleSession) throws -> Data {
        try sealed(.codes, "CmdDidFillOneTimeCode", url: site, ["ACT": 5, "TYPE": "oneTimeCodes", "frameURLs": [site]], session)
    }

    public static func code(for site: String, _ session: AppleSession) throws -> Data {
        try sealed(.code, "CmdDidFillOneTimeCode", url: site, ["ACT": 2, "TYPE": "oneTimeCodes", "frameURLs": [site]], session)
    }

    private static func sealed(
        _ command: Command, _ name: String, url: String, _ body: [String: Any], _ session: AppleSession
    ) throws -> Data {
        let secret = json(["TID": session.name, "SDATA": try session.seal(json(body))])
        return message(
            command,
            ["tabId": 1, "frameId": 0, "url": url, "payload": ["QID": name, "SMSG": String(decoding: secret, as: UTF8.self)]])
    }

    private static func message(_ command: Command, _ more: [String: Any] = [:]) -> Data {
        json(more.merging(["cmd": command.rawValue]) { $1 })
    }

    private static func json(_ value: [String: Any]) -> Data {
        // Only text, numbers and lists of them are ever in it, which always works.
        (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }
}

/// What the helper says. It is a program of macOS, and still nothing in it is taken for granted.
public struct AppleReply: @unchecked Sendable {
    private let fields: [String: Any]
    let command: AppleMessages.Command?

    public init?(_ data: Data) {
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let number = fields["cmd"] as? Int
        else { return nil }
        (self.fields, command) = (fields, AppleMessages.Command(rawValue: number))
    }

    /// It speaks of its own accord: the person has to type a new code.
    public var endsSession: Bool { command == .pairAgain || command == .disabled }

    /// Whether this answers `message`. Saving is answered like a list of names.
    public func answers(_ message: Data) -> Bool {
        guard let asked = AppleReply(message)?.command, let command else { return false }
        return command == asked || asked == .save && command == .names
    }

    /// Whether texts are written in Base64. Nil when this helper wants another way to pair.
    public var usesBase64: Bool? {
        guard let all = fields["capabilities"] as? [String: Any] else { return nil }
        if let version = all["secretSessionVersion"] as? Int, version != 1 { return nil }
        return all["shouldUseBase64"] as? Bool ?? false
    }

    private func pake(_ kind: Int, _ name: String) throws(AppleMessages.Problem) -> [String: Any] {
        guard let payload = fields["payload"] as? [String: Any], let text = payload["PAKE"] as? String,
            let data = Data(base64Encoded: text), let pake = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            pake["TID"] as? String == name, "\(pake["MSG"] ?? "")" == "\(kind)"
        else { throw .unreadable }
        return pake
    }

    /// The first answer of the pairing, with the digits the person typed.
    public func agree(_ pairing: ApplePairing, code: String) throws(AppleMessages.Problem) -> ApplePairing.Agreement {
        let pake = try pake(1, pairing.name)
        guard pake["ErrCode"] == nil || pake["ErrCode"] as? Int == 0, pake["PROTO"] as? Int == 1,
            let key = (pake["B"] as? String).flatMap({ ApplePairing.data($0, usesBase64: pairing.usesBase64) }),
            let salt = (pake["s"] as? String).flatMap({ ApplePairing.data($0, usesBase64: pairing.usesBase64) })
        else { throw .refused }
        do { return try pairing.agree(code: code, salt: salt, serverKey: key) } catch { throw .refused }
    }

    /// The second one. It also proves that this is who showed the digits.
    public func session(_ agreement: ApplePairing.Agreement) throws(AppleMessages.Problem) -> AppleSession {
        let session = agreement.session, pake = try pake(3, session.name)
        switch pake["ErrCode"] as? Int {
        case 0: break
        case 1: throw .wrongCode
        default: throw .refused
        }
        guard let answer = (pake["HAMK"] as? String).flatMap({ ApplePairing.data($0, usesBase64: session.usesBase64) }),
            agreement.accepts(answer)
        else { throw .refused }
        return session
    }

    private func entries(_ session: AppleSession) throws(AppleMessages.Problem) -> [[String: Any]] {
        guard let payload = fields["payload"] as? [String: Any] else { throw .unreadable }
        let secret =
            payload["SMSG"] as? [String: Any]
            ?? (payload["SMSG"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
        guard let secret, secret["TID"] as? String == session.name, let text = secret["SDATA"] as? String,
            let data = session.open(text), let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { throw .unreadable }
        switch body["STATUS"] as? Int {
        case 0: return body["Entries"] as? [[String: Any]] ?? []
        case 3: return []
        case 9: throw .sessionEnded
        default: throw .refused
        }
    }

    public func logins(_ session: AppleSession) throws(AppleMessages.Problem) -> [AppleLogin] {
        try entries(session).map(Self.login)
    }

    /// Nil when the person said no, or it is gone.
    public func password(of login: AppleLogin, _ session: AppleSession) throws(AppleMessages.Problem) -> String? {
        let entry = try entries(session).first { Self.login($0).username == login.username }
        guard let password = entry?["PWD"] as? String, !password.isEmpty, password != "Not Included" else { return nil }
        return password
    }

    public func codes(_ session: AppleSession) throws(AppleMessages.Problem) -> [AppleCode] {
        try entries(session).map { entry in
            AppleCode(
                username: entry["username"] as? String ?? "", code: entry["code"] as? String,
                site: entry["domain"] as? String ?? "")
        }
    }

    private static func login(_ entry: [String: Any]) -> AppleLogin {
        AppleLogin(username: entry["USR"] as? String ?? "", sites: entry["sites"] as? [String] ?? [])
    }
}

/// Puts the answers together again from the pieces a pipe gives.
public struct AppleFrames {
    /// Chrome takes no longer ones either.
    private static let most = 1024 * 1024
    private var rest = Data()
    public init() {}

    /// - Returns: Nil when it makes no sense any more.
    public mutating func add(_ data: Data) -> [Data]? {
        rest += data
        var found: [Data] = []
        while rest.count >= 4 {
            let length = Int(Data(rest.prefix(4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard length <= Self.most else { return nil }
            guard rest.count >= 4 + length else { break }
            found.append(Data(rest.dropFirst(4).prefix(length)))
            rest = Data(rest.dropFirst(4 + length))
        }
        return found
    }
}
