import Foundation

/// A password another browser or password app gave us, on its way into our own store.
public struct FoundLogin: Equatable, Sendable, CustomStringConvertible, CustomReflectable {
    public var url: String
    public var username: String
    public var password: String
    public var note: String
    /// When it was changed there, as that browser counts. Only good for comparing. A file does not say it.
    public var changed: Int64?

    public init(url: String, username: String, password: String, note: String = "", changed: Int64? = nil) {
        (self.url, self.username, self.password, self.note, self.changed) = (url, username, password, note, changed)
    }

    /// The site and the name. One of them has one password.
    var identity: String {
        let parts = URLComponents(string: url)
        let port = parts?.port.map { ":\($0)" } ?? ""
        let site = parts?.host.map { "\(parts?.scheme ?? "")://\($0)\(port)".lowercased() } ?? url
        return site + "\n" + username
    }

    /// Whoever prints one, or puts it into an error, does not give it away.
    public var description: String { "a password" }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// The file browsers and password apps export: one line for each password, readable by everyone who finds it.
public enum PasswordFile {
    public enum Problem: Error { case notKnown }

    /// Slow for large files. Never call it on the main thread.
    public static func read(_ file: URL) throws -> [FoundLogin] { try read(Data(contentsOf: file)) }

    public static func read(_ data: Data) throws -> [FoundLogin] {
        guard let text = String(data: data, encoding: .utf8) else { throw Problem.notKnown }
        var rows = rows(text)[...]
        guard let head = rows.popFirst()?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }) else {
            throw Problem.notKnown
        }
        // Chrome, Google and Firefox, Apple, Bitwarden, 1Password: the same things with other names.
        func column(_ names: String...) -> Int? { names.lazy.compactMap { head.firstIndex(of: $0) }.first }
        guard let url = column("url", "login_uri", "website", "web site", "login_url"),
            let password = column("password", "login_password")
        else { throw Problem.notKnown }
        let username = column("username", "login_username", "login", "email"), note = column("note", "notes", "comments")
        return rows.compactMap { row in
            func value(_ column: Int?) -> String { column.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? "" }
            guard !value(password).isEmpty else { return nil }
            // Bitwarden puts several addresses into one field.
            var address = value(url).split(separator: ",").first.map(String.init) ?? ""
            if !address.isEmpty, !address.contains("://") { address = "https://" + address }
            return FoundLogin(url: address, username: value(username), password: value(password), note: value(note))
        }
    }

    /// Fields may be in quotes, and then hold commas, line breaks and doubled quotes.
    /// Whether a text looks like the export of any password app, which nobody but the person may read. It rather says
    /// yes once too often.
    public static func isOne(_ text: String) -> Bool {
        let start = text.drop { $0.isWhitespace || $0 == "\u{FEFF}" }
        if start.first == "{" || start.first == "[" {
            return text.range(
                of: #""(password|passwd|login_password|totp)"\s*:"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
        let columns = start.prefix { !$0.isNewline }.split { ",;\t".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" '")).lowercased() }
        return columns.count > 1
            && columns.contains { $0.contains("password") || $0 == "passwd" || $0.contains("totp") || $0 == "otpauth" }
    }

    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", isQuoted = false
        // One mark in front says how the file is written. Swift counts "\r\n" as one character.
        var rest = Substring(text.first == "\u{FEFF}" ? text.dropFirst() : text[...])
        func endRow() {
            row.append(field)
            if row != [""] { rows.append(row) }
            (row, field) = ([], "")
        }
        while let next = rest.popFirst() {
            switch next {
            case "\"" where isQuoted:
                if rest.first == "\"" { field.append(rest.removeFirst()) } else { isQuoted = false }
            case "\"" where field.isEmpty: isQuoted = true
            case "," where !isQuoted:
                row.append(field)
                field = ""
            case _ where next.isNewline && !isQuoted: endRow()
            default: field.append(next)
            }
        }
        endRow()
        return rows
    }
}

extension PasswordFile {
    /// As Chrome and most password apps write and read it. Everybody who opens it can read it.
    public static func write(_ logins: [FoundLogin]) -> Data {
        func field(_ text: String) -> String {
            text.contains { ",\"".contains($0) || $0.isNewline } ? "\"" + text.replacing("\"", with: "\"\"") + "\"" : text
        }
        let rows = logins.map { [URL(string: $0.url)?.host() ?? $0.url, $0.url, $0.username, $0.password, $0.note] }
        return Data(
            ([["name", "url", "username", "password", "note"]] + rows).map { $0.map(field).joined(separator: ",") + "\r\n" }
                .joined().utf8)
    }
}
