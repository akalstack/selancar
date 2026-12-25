import Foundation

/// Puts one entry into the settings file of another app and takes it out again. The rest of the file stays letter for
/// letter: its order, its comments, its spaces. Nil means that the file is not understood, and then nobody touches it.
public enum JSONSettings {
    /// - Parameters:
    ///   - value: The entry as JSON.
    ///   - path: The objects around it, from the outside. Those that are missing are made.
    public static func adding(_ name: String, _ value: String, under path: [String], to text: String) -> String? {
        let text = text.allSatisfy(\.isWhitespace) ? "{}\n" : text
        var scan = Scan(text)
        guard var object = scan.whole() else { return nil }
        var entry = (name: name, value: value), rest = path[...]
        while let next = rest.first, let member = object.members.last(where: { $0.name == next }) {
            guard let inner = scan.object(at: member.value.lowerBound) else { return nil }
            object = inner
            rest.removeFirst()
        }
        guard rest.isEmpty == false || !object.members.contains(where: { $0.name == name }) else { return nil }
        for key in rest.reversed() { entry = (key, "{\(quoted(entry.name)): \(entry.value)}") }

        // The same distance from the edge as the entries that are there.
        let first = object.members.first.map { $0.start }
        let gap = first.map { String(scan.text[object.open + 1..<$0]) }.flatMap { $0.allSatisfy(\.isWhitespace) ? $0 : nil }
        let edge = gap ?? "\n" + String(repeating: "  ", count: path.count - rest.count + 1)
        let close = object.members.isEmpty ? "\n" + String(repeating: "  ", count: path.count - rest.count) : ""
        let new = edge + "\(quoted(entry.name)): \(entry.value)" + (object.members.isEmpty ? close : ",")
        var result = scan.text
        // An empty object may hold spaces or a comment. They stay behind the entry.
        result.insert(contentsOf: Array(new), at: object.open + 1)
        let done = String(result)
        return JSONSettings.holds(name, under: path, in: done) ? done : nil
    }

    /// - Parameter marker: Only an entry with these words in it is ours.
    public static func removing(_ name: String, with marker: String, under path: [String], from text: String) -> String? {
        var scan = Scan(text)
        guard var object = scan.whole() else { return nil }
        for key in path {
            guard let member = object.members.last(where: { $0.name == key }),
                let inner = scan.object(at: member.value.lowerBound)
            else { return nil }
            object = inner
        }
        guard let index = object.members.lastIndex(where: { $0.name == name }) else { return nil }
        let member = object.members[index]
        guard String(scan.text[member.value]).replacing("\\/", with: "/").contains(marker) else { return nil }
        var result = scan.text
        if let comma = member.comma {
            // Up to the next one, or up to the end.
            let end = object.members.indices.contains(index + 1) ? object.members[index + 1].start : comma + 1
            result.removeSubrange(member.start..<end)
        } else {
            // The last one, so the comma before it goes too.
            let start = index > 0 ? object.members[index - 1].comma ?? member.start : member.start
            result.removeSubrange(start..<member.value.upperBound)
        }
        return String(result)
    }

    public static func holds(_ name: String, under path: [String], in text: String) -> Bool {
        var scan = Scan(text)
        guard var object = scan.whole() else { return false }
        for key in path {
            guard let member = object.members.last(where: { $0.name == key }),
                let inner = scan.object(at: member.value.lowerBound)
            else { return false }
            object = inner
        }
        return object.members.contains { $0.name == name }
    }

    public static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    private struct Object {
        /// Of the brace.
        var open: Int
        var members: [Member] = []
        var end = 0
    }
    private struct Member {
        var name: String
        var start: Int
        var value: Range<Int>
        var comma: Int?
    }

    /// Reads JSON as people write it by hand, with comments and a comma at the end.
    private struct Scan {
        let text: [Character]
        init(_ text: String) { self.text = Array(text) }

        mutating func whole() -> Object? {
            guard let start = skip(0), text.indices.contains(start), let object = object(at: start) else { return nil }
            guard let end = skip(object.end), end == text.count else { return nil }
            return object
        }

        func skip(_ start: Int) -> Int? {
            var at = start
            while at < text.count {
                if text[at].isWhitespace || text[at] == "\u{FEFF}" {
                    at += 1
                } else if text[at] == "/", at + 1 < text.count, text[at + 1] == "/" {
                    while at < text.count, !text[at].isNewline { at += 1 }
                } else if text[at] == "/", at + 1 < text.count, text[at + 1] == "*" {
                    at += 2
                    while at + 1 < text.count, !(text[at] == "*" && text[at + 1] == "/") { at += 1 }
                    guard at + 1 < text.count else { return nil }
                    at += 2
                } else {
                    break
                }
            }
            return at
        }

        func string(at start: Int) -> (words: String, end: Int)? {
            guard start < text.count, text[start] == "\"" else { return nil }
            var at = start + 1
            while at < text.count, text[at] != "\"" { at += text[at] == "\\" ? 2 : 1 }
            guard at < text.count else { return nil }
            let raw = String(text[start...at])
            guard let words = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) else { return nil }
            return (words, at + 1)
        }

        func object(at start: Int) -> Object? {
            guard start < text.count, text[start] == "{" else { return nil }
            var object = Object(open: start), at = start + 1
            while true {
                guard let next = skip(at), next < text.count else { return nil }
                if text[next] == "}" {
                    object.end = next + 1
                    return object
                }
                guard object.members.isEmpty || object.members.last?.comma != nil, let name = string(at: next),
                    let colon = skip(name.end), colon < text.count, text[colon] == ":", let begin = skip(colon + 1),
                    let end = value(at: begin), let after = skip(end), after < text.count
                else { return nil }
                let hasComma = text[after] == ","
                object.members.append(
                    Member(name: name.words, start: next, value: begin..<end, comma: hasComma ? after : nil))
                at = hasComma ? after + 1 : after
            }
        }

        private func value(at start: Int) -> Int? {
            guard start < text.count else { return nil }
            switch text[start] {
            case "{": return object(at: start)?.end
            case "\"": return string(at: start)?.end
            case "[":
                var at = start + 1, needsComma = false
                while let next = skip(at), next < text.count {
                    if text[next] == "]" { return next + 1 }
                    if needsComma {
                        guard text[next] == "," else { return nil }
                        (at, needsComma) = (next + 1, false)
                    } else {
                        guard let end = value(at: next) else { return nil }
                        (at, needsComma) = (end, true)
                    }
                }
                return nil
            default:
                var at = start
                while at < text.count, text[at].isLetter || text[at].isNumber || "+-.".contains(text[at]) { at += 1 }
                return at > start ? at : nil
            }
        }
    }
}

/// The same for a TOML file. A table of its own at the end is always right, so nothing else has to be read.
public enum TOMLSettings {
    private static func header(_ table: String) -> String { "[\(table)]" }

    /// - Parameter lines: What stands in the table.
    public static func adding(_ table: String, _ lines: [String], to text: String) -> String? {
        guard !holds(table, in: text), !hasOpenText(text) else { return nil }
        let gap = text.isEmpty ? "" : text.hasSuffix("\n\n") ? "" : text.hasSuffix("\n") ? "\n" : "\n\n"
        return text + gap + ([header(table)] + lines).joined(separator: "\n") + "\n"
    }

    public static func removing(_ table: String, with marker: String, from text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { isHeader($0, of: table) }) else { return nil }
        let end = lines[(start + 1)...].firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("[") } ?? lines.count
        guard lines[start..<end].contains(where: { $0.contains(marker) }) else { return nil }
        lines.removeSubrange(start..<end)
        // The empty line that came with it.
        if start > 0, start == lines.count || end == lines.count + (end - start), lines[start - 1].isEmpty {
            lines.remove(at: start - 1)
        }
        let rest = lines.joined(separator: "\n")
        return rest.isEmpty || rest.hasSuffix("\n") ? rest : rest + "\n"
    }

    /// Also when it is written in another way, such as with quotes, or has tables below it.
    public static func holds(_ table: String, in text: String) -> Bool {
        text.components(separatedBy: "\n").contains { isHeader($0, of: table) }
    }

    private static func isHeader(_ line: String, of table: String) -> Bool {
        let plain = line.split(separator: "#").first.map(String.init) ?? ""
        return plain.filter { !$0.isWhitespace && $0 != "\"" && $0 != "'" } == header(table)
    }

    /// A text over several lines that never ends would swallow what comes after it.
    private static func hasOpenText(_ text: String) -> Bool {
        ["\"\"\"", "'''"].contains { !(text.components(separatedBy: $0).count - 1).isMultiple(of: 2) }
    }

    /// Between single quotes nothing has a second meaning, but there is no single quote in it.
    public static func quoted(_ text: String) -> String { text.contains("'") ? JSONSettings.quoted(text) : "'\(text)'" }
}
