import Foundation

/// The passwords Chrome, or a browser like it, keeps on this Mac.
public struct ChromePasswords {
    private let key: ChromiumKey

    public init(key: ChromiumKey) { self.key = key }

    /// The ones that are only on this Mac, and the ones of the Google account Chrome is signed in to.
    private static let files = ["Login Data", "Login Data For Account"]

    /// Slow. Never call it on the main thread.
    /// - Parameter folder: Of one profile.
    /// - Returns: One for each site and name, the newest. Also how many could not be opened.
    public func read(_ folder: URL) throws -> (logins: [FoundLogin], failed: Int) {
        var logins: [FoundLogin] = [], failed = 0, places: [String: Int] = [:]
        for file in Self.files {
            let found = try read(file: folder.appending(path: file))
            failed += found.failed
            for login in found.logins {
                if let place = places[login.identity] {
                    if (login.changed ?? 0) > (logins[place].changed ?? 0) { logins[place] = login }
                } else {
                    places[login.identity] = logins.count
                    logins.append(login)
                }
            }
        }
        return (logins, failed)
    }

    private func read(file: URL) throws -> (logins: [FoundLogin], failed: Int) {
        var logins: [FoundLogin] = [], failed = 0
        try Database.inMemory(file) { database in
            // Older versions do not know when a password was changed.
            let columns = try database.columns(of: "logins")
            guard !columns.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            let dates = ["date_created", "date_password_modified"].filter(columns.contains)
            let changed = dates.isEmpty ? "0" : dates.count == 1 ? dates[0] : "max(\(dates.joined(separator: ", ")))"
            // Sites that never save have a row too, without a password.
            let rows = try database.rows(
                """
                SELECT id, origin_url, username_value, password_value, \(changed) FROM logins
                WHERE blacklisted_by_user = 0 AND length(password_value) > 0 ORDER BY id
                """)
            // Older versions have no notes.
            let noted =
                (try? database.columns(of: "password_notes"))?.isEmpty == false
                ? (try? database.rows("SELECT parent_id, value FROM password_notes ORDER BY id")) ?? [] : []
            let notes = Dictionary(noted.map { ($0[0].number, $0[1].data) }, uniquingKeysWith: { first, _ in first })
            for row in rows {
                guard let password = row[3].data.flatMap(open) else {
                    failed += 1
                    continue
                }
                let note = notes[row[0].number].flatMap { $0 }.flatMap(open) ?? ""
                logins.append(
                    FoundLogin(
                        url: row[1].text, username: row[2].text, password: password, note: note,
                        changed: dates.isEmpty ? nil : row[4].number))
            }
        }
        return (logins, failed)
    }

    /// Nil when it was locked with another key.
    func open(_ locked: Data) -> String? {
        guard var bytes = locked.withUnsafeBytes(key.open) else { return nil }
        defer { bytes.wipe() }
        return String(bytes: bytes, encoding: .utf8)
    }
}
