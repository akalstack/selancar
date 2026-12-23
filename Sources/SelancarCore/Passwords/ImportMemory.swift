import CryptoKit
import Foundation

/// What Import Again knows of the last time, to see which side changed since. It holds no password and nothing made from
/// one, because a short password could be guessed from that.
public struct ImportMemory: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        /// When it was changed there, as that browser counts.
        var changedThere: Int64
        /// When both sides last had the same password. Nil after the person kept another one here.
        var matched: Date?
    }

    var entries: [String: Entry] = [:]
    public private(set) var last: Date?

    public init() {}

    /// It was here once and is not any more, and nothing happened there since: the person deleted it.
    public func bringsBack(_ login: FoundLogin) -> Bool {
        guard let entry = entries[Self.key(login)] else { return true }
        return entry.changedThere != login.changed
    }

    public enum Choice: Equatable, Sendable { case takeTheirs, keepMine, ask }

    /// What to do with a password that differs. When in doubt the person decides, so that none is ever lost.
    /// - Parameter changedHere: Nil when it is not known.
    public func choice(for login: FoundLogin, changedHere: Date?) -> Choice {
        guard let entry = entries[Self.key(login)] else { return .ask }
        if entry.changedThere == login.changed { return .keepMine }
        guard let matched = entry.matched, let changedHere else { return .ask }
        return changedHere > matched ? .ask : .takeTheirs
    }

    /// Both sides have the same now.
    public mutating func match(_ logins: [FoundLogin], at now: Date) {
        for login in logins { set(login, matched: now) }
    }

    /// The person kept another one here.
    public mutating func keepApart(_ login: FoundLogin) { set(login, matched: nil) }

    /// Nothing is settled until the person answers, so the next time asks again.
    public mutating func forget(_ login: FoundLogin) { entries[Self.key(login)] = nil }

    public mutating func finish(at now: Date) { last = now }

    private mutating func set(_ login: FoundLogin, matched: Date?) {
        guard let changed = login.changed else { return }
        entries[Self.key(login)] = Entry(changedThere: changed, matched: matched)
    }

    private static func key(_ login: FoundLogin) -> String {
        SHA256.hash(data: Data(login.identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
