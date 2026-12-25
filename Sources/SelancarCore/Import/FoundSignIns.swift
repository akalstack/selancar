import CryptoKit
import Foundation

/// The cookies of another browser, on their way into Chromium's own store. What is in them lies in `values` alone, which
/// never prints and is wiped at the end.
public struct FoundSignIns: Sendable, CustomStringConvertible, CustomReflectable {
    /// All that belongs to a cookie besides what is in it. The times and numbers are the ones of Chromium.
    public struct Cookie: Sendable, Encodable, Equatable {
        public var name: String
        /// With a dot at the front when parts of the site get it too.
        public var domain: String
        public var path: String
        /// The site it was kept for, when it belongs to a frame there.
        public var top = ""
        public var hasAncestor = false
        /// Microseconds since 1601. As text, because the number is too large for JSON.
        public var created: String
        /// "0" ends with the session.
        public var expires: String
        public var used: String
        public var updated: String
        public var isSecure: Bool
        public var isHTTPOnly: Bool
        public var sameSite: Int
        public var priority: Int
        public var scheme: Int
        public var port: Int
        public var source: Int
        /// How many bytes of `values` are its own. They follow each other.
        public var size: Int
    }

    public internal(set) var cookies: [Cookie] = []
    public internal(set) var values = SecretBytes()
    /// Sites that tied the sign-in to the other browser with a key of the Mac's chip. Nothing of them is in here.
    public internal(set) var bound: [String] = []
    /// Could not be opened.
    public internal(set) var failed = 0

    public enum Problem: Error, Equatable {
        /// The other browser is newer than what Selancar knows.
        case tooNew
        case notReadable
    }

    public var description: String { "\(cookies.count) cookies" }
    public var customMirror: Mirror { Mirror(self, children: []) }

    mutating func add(_ cookie: Cookie, _ value: UnsafeRawBufferPointer) {
        var cookie = cookie
        cookie.size = value.count
        cookies.append(cookie)
        values.append(value)
    }

    func isBound(_ domain: String) -> Bool {
        let host = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return bound.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Whether this looks like what keeps somebody signed in. Nobody can know it from outside, so it only helps to count.
    public static func isSignIn(_ cookie: Cookie) -> Bool {
        guard cookie.isHTTPOnly, cookie.top.isEmpty else { return false }
        let name = cookie.name.lowercased()
        guard !["csrf", "xsrf"].contains(where: name.contains) else { return false }
        return ["sess", "auth", "token", "sid", "login", "logged", "user", "jwt", "remember", "account"].contains(
            where: name.contains)
    }

    /// For the engine: everything but what is in them.
    public var list: Data {
        struct Row: Encodable {
            let cookie: Cookie
            func encode(to encoder: any Encoder) throws {
                try cookie.encode(to: encoder)
                var more = encoder.container(keyedBy: Key.self)
                try more.encode(FoundSignIns.isSignIn(cookie), forKey: .isSignIn)
            }
            enum Key: CodingKey { case isSignIn }
        }
        return (try? JSONEncoder().encode(cookies.map(Row.init))) ?? Data("[]".utf8)
    }

    /// Sites known to keep the sign-in somewhere else than in cookies.
    private static let elsewhere = ["discord.com"]

    /// Where the person has to sign in again, as far as it can be known.
    public var needsAgain: [String] {
        let others = Self.elsewhere.filter { site in cookies.contains { $0.domain == site || $0.domain.hasSuffix("." + site) } }
        return bound + others.filter { !bound.contains($0) }
    }
}

/// Reads the cookies of Chrome or a browser like it. They are locked with the same key as its passwords.
struct ChromiumSignIns {
    let folder: URL
    let key: ChromiumKey

    /// The way they are kept since 2024. A browser that needs a newer one says so in the file.
    private static let known = 24

    /// Slow. Never call it on the main thread.
    func read(at now: Date = .now) throws -> FoundSignIns {
        var found = FoundSignIns()
        found.bound = try bound()
        // Newer versions keep them in a folder of their own.
        let places = ["Network/Cookies", "Cookies"].map { folder.appending(path: $0) }
        let dated = places.compactMap { place in
            (try? FileManager.default.attributesOfItem(atPath: place.path)[.modificationDate] as? Date).map { (place, $0) }
        }
        guard let file = dated.max(by: { $0.1 < $1.1 })?.0 else { return found }
        try Database.inMemory(file) { try read($0, into: &found, at: now) }
        return found
    }

    private func read(_ database: Database, into found: inout FoundSignIns, at now: Date) throws {
        guard try !database.columns(of: "meta").isEmpty else { throw FoundSignIns.Problem.notReadable }
        let numbers = try database.rows("SELECT key, value FROM meta LIMIT 1000").reduce(into: [String: Int]()) { all, row in
            all[row[0].text] = Int(row[1].text) ?? Int(row[1].number)
        }
        guard let version = numbers["version"] else { throw FoundSignIns.Problem.notReadable }
        guard numbers["last_compatible_version"] ?? version <= Self.known else { throw FoundSignIns.Problem.tooNew }
        let columns = try database.columns(of: "cookies")
        guard columns.isSuperset(of: ["host_key", "name", "encrypted_value", "path", "expires_utc", "samesite"]) else {
            throw FoundSignIns.Problem.notReadable
        }
        // Older versions do not have all of them.
        func column(_ name: String, or usual: String) -> String { columns.contains(name) ? name : usual }
        let today = Self.time(now)
        try database.each(
            """
            SELECT host_key, name, path, encrypted_value, value, creation_utc, expires_utc, last_access_utc,
            \(column("last_update_utc", or: "0")), is_secure, is_httponly, samesite, priority,
            \(column("source_scheme", or: "0")), \(column("source_port", or: "-1")), \(column("source_type", or: "0")),
            \(column("top_frame_site_key", or: "''")), \(column("has_cross_site_ancestor", or: "1")) FROM cookies
            """
        ) { row in
            let host = row.text(0), expires = row.number(6)
            guard expires == 0 || expires > today, !found.isBound(host) else { return }
            let made = Self.made(row.number(5), renewed: row.number(8), expires: expires, now: today)
            let cookie = FoundSignIns.Cookie(
                name: row.text(1), domain: host, path: row.text(2), top: row.text(16), hasAncestor: row.number(17) != 0,
                created: String(made), expires: String(expires), used: String(row.number(7)),
                updated: String(row.number(8)), isSecure: row.number(9) != 0, isHTTPOnly: row.number(10) != 0,
                sameSite: Int(row.number(11)), priority: Int(row.number(12)), scheme: Int(row.number(13)),
                port: Int(row.number(14)), source: Int(row.number(15)), size: 0)
            let locked = row.bytes(3)
            // Some were never locked.
            guard !locked.isEmpty else { return found.add(cookie, row.bytes(4)) }
            guard var value = key.open(locked) else { return found.failed += 1 }
            defer { value.wipe() }
            var start = 0
            if version >= 24 {
                // The site it is for lies in front, so nobody can move one to another site.
                let mark = Array(SHA256.hash(data: Data(host.utf8)))
                guard value.starts(with: mark) else { return found.failed += 1 }
                start = mark.count
            }
            value.withUnsafeBytes { found.add(cookie, UnsafeRawBufferPointer(rebasing: $0[start...])) }
        }
    }

    /// Chromium lets no cookie live longer than 400 days from the day it was made. One that its site renewed again and again
    /// still has its first day, and would be over at once.
    static func made(_ first: Int64, renewed: Int64, expires: Int64, now: Int64) -> Int64 {
        let most: Int64 = 400 * 86_400 * 1_000_000
        // Times from a file can be anything.
        func isFine(_ day: Int64) -> Bool { day > 0 && day <= now && day > now - most && expires <= day + most }
        if expires == 0 || isFine(first) { return first }
        return isFine(renewed) ? renewed : now
    }

    static func time(_ date: Date) -> Int64 { time(date.timeIntervalSince1970) ?? 0 }

    /// Nil for a time nobody means. The number comes from a file, and one too large would end the app.
    static func time(_ seconds: Double) -> Int64? {
        guard seconds.isFinite, -11_644_473_600...400_000_000_000 ~= seconds else { return nil }
        return Int64((seconds + 11_644_473_600) * 1_000_000)
    }

    /// Only the names of the sites. The keys stay where they are.
    private func bound() throws -> [String] {
        var sites = Set<String>()
        for place in ["Network/Device Bound Sessions", "Device Bound Sessions"] {
            let file = folder.appending(path: place)
            let names = try Database.inMemory(file) { database in
                let columns = try database.columns(of: "dbsc_session_tbl")
                // What cannot be read is not the same as nothing. Then no sign-in comes at all.
                guard columns.contains("key") else { throw FoundSignIns.Problem.notReadable }
                return try database.rows("SELECT key FROM dbsc_session_tbl LIMIT 100000").map(\.[0].text)
            }
            sites.formUnion((names ?? []).compactMap { URL(string: $0)?.host()?.lowercased() })
        }
        // Google had a way of its own before.
        let file = folder.appending(path: "Preferences")
        if FileManager.default.fileExists(atPath: file.path) {
            guard let all = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else {
                throw FoundSignIns.Problem.notReadable
            }
            if let own = all["bound_session_credentials_bound_session_params"] {
                guard let own = own as? [String: Any] else { throw FoundSignIns.Problem.notReadable }
                sites.formUnion(own.keys.compactMap { URL(string: $0)?.host()?.lowercased() })
            }
        }
        return sites.sorted()
    }
}

/// Reads the cookies of Firefox or Zen. They are not locked there.
struct FirefoxSignIns {
    let folder: URL

    /// Slow. Never call it on the main thread.
    func read(at now: Date = .now) throws -> FoundSignIns {
        var found = FoundSignIns()
        try Database.inMemory(folder.appending(path: "cookies.sqlite")) { database in
            let columns = try database.columns(of: "moz_cookies")
            guard columns.isSuperset(of: ["host", "name", "value", "path", "expiry", "originAttributes"]) else {
                throw FoundSignIns.Problem.notReadable
            }
            func column(_ name: String, or usual: String) -> String { columns.contains(name) ? name : usual }
            let today = ChromiumSignIns.time(now)
            try database.each(
                """
                SELECT host, name, path, value, creationTime, expiry, lastAccessed, isSecure, isHttpOnly,
                \(column("sameSite", or: "256")), \(column("schemeMap", or: "0")), originAttributes,
                \(column("isPartitionedAttributeSet", or: "0")), \(column("updateTime", or: "0")) FROM moz_cookies
                """
            ) { row in
                // Containers have sign-ins of their own, which would mix here.
                guard let top = Self.top(row.text(11), isPartitioned: row.number(12) != 0, host: row.text(0)) else { return }
                // Seconds, and thousandths of them in newer versions. In those, everything of this century is larger.
                let expiry = Double(row.number(5)), seconds = expiry > 9.4e11 ? expiry / 1_000 : expiry
                guard let ends = ChromiumSignIns.time(seconds), let made = ChromiumSignIns.time(Double(row.number(4)) / 1e6),
                    let used = ChromiumSignIns.time(Double(row.number(6)) / 1e6)
                else { return found.failed += 1 }
                guard ends > today else { return }
                let renewed = ChromiumSignIns.time(Double(row.number(13)) / 1e6) ?? 0
                let first = ChromiumSignIns.made(made, renewed: renewed, expires: ends, now: today)
                let isSecure = row.number(7) != 0, schemes = row.number(10)
                // Firefox says "for all sites" also where the site said nothing. Chromium takes that only when it is secure.
                let sameSite =
                    switch row.number(9) {
                    case 0: isSecure ? 0 : -1;
                    case 1: 1;
                    case 2: 2;
                    default: -1
                    }
                found.add(
                    FoundSignIns.Cookie(
                        name: row.text(1), domain: row.text(0), path: row.text(2), top: top.site, hasAncestor: top.hasAncestor,
                        created: String(first), expires: String(ends),
                        used: String(used),
                        updated: String(max(first, renewed)), isSecure: isSecure, isHTTPOnly: row.number(8) != 0,
                        sameSite: sameSite,
                        priority: 1, scheme: schemes == 0 ? 0 : schemes & 2 != 0 ? 2 : 1, port: -1, source: 0, size: 0),
                    row.bytes(3))
            }
        }
        return found
    }

    /// Where the cookie counts, from words such as "^partitionKey=%28https%2Cexample.com%29".
    /// - Returns: Nil for one that has no place here: of a container, or one that Firefox only keeps apart by itself.
    static func top(_ attributes: String, isPartitioned: Bool, host: String) -> (site: String, hasAncestor: Bool)? {
        guard !attributes.isEmpty else { return ("", false) }
        guard isPartitioned, attributes.hasPrefix("^partitionKey="), !attributes.contains("&"),
            let key = attributes.dropFirst("^partitionKey=".count).removingPercentEncoding, key.hasPrefix("("), key.hasSuffix(")")
        else { return nil }
        let parts = key.dropFirst().dropLast().split(separator: ",")
        guard parts.count >= 2, parts[0] == "https", parts.count == 2 || parts.last == "f" && parts.count == 3 else { return nil }
        let site = String(parts[1]), own = host.hasPrefix(".") ? String(host.dropFirst()) : host
        // A page of the site itself, with nothing foreign above it.
        return ("https://\(site)", parts.count == 3 || !(own == site || own.hasSuffix("." + site)))
    }
}
