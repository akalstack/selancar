import Foundation

/// Files a browser saves for others: bookmarks as a web page, as every browser can, and the history of Safari.
public enum ExportedFiles {
    public enum Problem: Error, Equatable { case notKnown, passwords }

    /// Slow for large files. Never call it on the main thread.
    /// - Parameter file: Also a folder with several of them, as Safari makes one.
    public static func read(_ file: URL) throws -> ImportedData {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) else { throw Problem.notKnown }
        guard isFolder.boolValue else { return try read(Data(contentsOf: file), name: file.lastPathComponent) }
        let names = try FileManager.default.contentsOfDirectory(atPath: file.path).sorted()
        return try gather(names.filter { !$0.hasPrefix(".") }.map { name in { try read(file.appending(path: name)) } })
    }

    private static func gather(_ parts: [() throws -> ImportedData]) throws -> ImportedData {
        var all = ImportedData()
        for part in parts {
            guard let part = try? part() else { continue }
            all.bookmarks += part.bookmarks
            all.history += part.history
        }
        if all.isEmpty { throw Problem.notKnown }
        return all
    }

    /// Safari puts everything into one zip file. Its passwords are in there too, and are not opened.
    private static func unzip(_ data: Data) throws -> ImportedData {
        guard let zip = ZipFile(data) else { throw Problem.notKnown }
        let wanted = zip.entries.filter { entry in
            ["html", "json"].contains((entry.name as NSString).pathExtension.lowercased())
                && !entry.name.hasPrefix("__MACOSX")
        }
        return try gather(
            wanted.map { entry in
                {
                    guard let content = zip.content(of: entry) else { throw Problem.notKnown }
                    return try read(content, name: entry.name)
                }
            })
    }

    /// The passwords in what Safari exported. Only for a person who chose to bring them.
    public static func passwords(in file: URL) -> [FoundLogin] {
        func isOne(_ name: String) -> Bool {
            (name as NSString).pathExtension.lowercased() == "csv" && !name.hasPrefix("__MACOSX")
        }
        if let names = try? FileManager.default.contentsOfDirectory(atPath: file.path) {
            return names.filter(isOne).flatMap { (try? PasswordFile.read(file.appending(path: $0))) ?? [] }
        }
        guard let zip = (try? Data(contentsOf: file, options: .mappedIfSafe)).flatMap(ZipFile.init) else { return [] }
        return zip.entries.filter { isOne($0.name) }.flatMap { entry in
            zip.content(of: entry).flatMap { try? PasswordFile.read($0) } ?? []
        }
    }

    /// Whether passwords lie in there too, readable by anyone who finds the file. Only names are looked at.
    public static func holdsPasswords(_ file: URL) -> Bool {
        let names =
            (try? FileManager.default.contentsOfDirectory(atPath: file.path))
            ?? (try? Data(contentsOf: file, options: .mappedIfSafe)).flatMap(ZipFile.init)?.entries.map(\.name) ?? []
        return names.contains { $0.lowercased().hasSuffix(".csv") }
    }

    static func read(_ data: Data, name: String) throws -> ImportedData {
        var result = ImportedData()
        switch (name as NSString).pathExtension.lowercased() {
        case "html", "htm":
            let text = String(decoding: data, as: UTF8.self)
            // Any other web page is not one.
            guard text.prefix(600).localizedCaseInsensitiveContains("NETSCAPE-Bookmark-file") else { throw Problem.notKnown }
            result.bookmarks = bookmarks(text)
        case "json": result.history = try history(data)
        case "zip": return try unzip(data)
        // Passwords wait for the engine that keeps them. They are not even read.
        case "csv": throw Problem.passwords
        default: throw Problem.notKnown
        }
        return result
    }

    // MARK: Bookmarks

    /// `<DT><H3>` is a folder, the `<DL>` after it is what it holds, and `<DT><A HREF>` is a page.
    static func bookmarks(_ html: String) -> [Bookmark] {
        var stack: [(name: String, items: [Bookmark])] = [("", [])]
        var nextFolder: String?
        var rest = Substring(html)

        func text(until end: String) -> String {
            guard let close = rest.range(of: end, options: .caseInsensitive) else { return "" }
            defer { rest = rest[close.upperBound...] }
            return plain(rest[..<close.lowerBound])
        }

        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let tag = rest[rest.index(after: open)..<close]
            rest = rest[rest.index(after: close)...]
            let name = tag.prefix { !$0.isWhitespace }.lowercased()
            switch name {
            case "h3": nextFolder = text(until: "</h3>")
            case "dl":
                stack.append((nextFolder ?? "", []))
                nextFolder = nil
            case "/dl":
                guard stack.count > 1, let done = stack.popLast() else { continue }
                // The list around everything has no name.
                if done.name.isEmpty {
                    stack[stack.count - 1].items += done.items
                } else if !done.items.isEmpty {
                    stack[stack.count - 1].items.append(Bookmark(folder: done.name, done.items))
                }
            case "a":
                let title = text(until: "</a>")
                guard let address = attribute("href", in: tag), let url = URL(string: address), History.remembers(url) else {
                    continue
                }
                let added = attribute("add_date", in: tag).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? .now
                stack[stack.count - 1].items.append(Bookmark(title, url: url, added: added))
            default: continue
            }
        }
        // A file that was cut off still gives what it has.
        while stack.count > 1, let done = stack.popLast() {
            if done.name.isEmpty {
                stack[stack.count - 1].items += done.items
            } else if !done.items.isEmpty {
                stack[stack.count - 1].items.append(Bookmark(folder: done.name, done.items))
            }
        }
        return stack[0].items
    }

    private static func attribute(_ name: String, in tag: Substring) -> String? {
        guard let start = tag.range(of: name + "=\"", options: .caseInsensitive),
            let end = tag[start.upperBound...].firstIndex(of: "\"")
        else { return nil }
        return plain(tag[start.upperBound..<end])
    }

    /// Without tags, and with "&amp;" as "&".
    private static func plain(_ text: Substring) -> String {
        var result = text.replacing(/<[^>]*>/, with: "")
        for (code, sign) in [
            ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " "), ("&amp;", "&"),
        ] {
            result = result.replacing(code, with: sign)
        }
        return String(result).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: History of Safari

    private struct SafariHistory: Decodable {
        struct Page: Decodable {
            var url: String
            var title: String?
            var time_usec: Double?
            /// The name Apple describes.
            var visits_count: Int?
        }
        var history: [Page]
    }

    private static func history(_ data: Data) throws -> [HistoryEntry] {
        guard let pages = try? JSONDecoder().decode(SafariHistory.self, from: data).history else { throw Problem.notKnown }
        return pages.compactMap { page in
            guard let url = URL(string: page.url), History.remembers(url) else { return nil }
            return HistoryEntry(
                url: url, title: page.title ?? "", visits: page.visits_count ?? 1,
                last: Date(timeIntervalSince1970: (page.time_usec ?? 0) / 1_000_000))
        }
    }
}

/// Passwords another browser wrote into a file. Nothing in the app uses this yet: it waits for the engine that keeps them,
/// and is only tried with made-up ones.
struct ExportedPassword: Equatable {
    var url: URL
    var name: String
    var password: String

    /// Chrome, Edge, Brave, Safari and Firefox all write a table with a line of titles, but in another order.
    static func read(_ text: String) -> [ExportedPassword] {
        var rows = table(text)
        guard !rows.isEmpty else { return [] }
        let titles = rows.removeFirst().map { $0.lowercased() }
        guard let url = titles.firstIndex(of: "url"), let name = titles.firstIndex(of: "username"),
            let password = titles.firstIndex(of: "password")
        else { return [] }
        return rows.compactMap { row in
            guard row.count > max(url, name, password), let address = URL(string: row[url]), !row[password].isEmpty else {
                return nil
            }
            return ExportedPassword(url: address, name: row[name], password: row[password])
        }
    }

    /// Commas between values, and quotes around those that hold a comma, a quote or a new line.
    private static func table(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], value = "", isQuoted = false
        // "\r\n" is one character in Swift.
        var characters = text.replacing("\r\n", with: "\n").makeIterator()
        var next = characters.next()
        while let character = next {
            next = characters.next()
            switch character {
            case "\"" where isQuoted && next == "\"":
                value.append("\"")
                next = characters.next()
            case "\"": isQuoted.toggle()
            case "," where !isQuoted:
                row.append(value)
                value = ""
            case "\n" where !isQuoted:
                rows.append(row + [value])
                (row, value) = ([], "")
            default: value.append(character)
            }
        }
        if !value.isEmpty || !row.isEmpty { rows.append(row + [value]) }
        return rows.filter { $0 != [""] }
    }
}
