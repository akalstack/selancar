import Foundation

/// Reads the kinds of Mermaid that are boxes with lines between them.
struct GraphReader {
    typealias Problem = Diagram.Problem
    typealias Line = (number: Int, text: String)

    var graph = DiagramGraph()
    private var nodes: [String: Int] = [:]
    private var groups: [String: Int] = [:]
    /// The groups around the line that is read.
    private var open: [Int] = []
    /// Edges as they were written, because a name may turn out to be a group later.
    private var edges: [(from: String, to: String, edge: DiagramGraph.Edge)] = []

    init(kind: String) { graph.kind = kind }

    static func direction(_ word: String) -> DiagramGraph.Direction? {
        ["TB": .down, "TD": .down, "BT": .up, "LR": .right, "RL": .left][word]
    }

    // MARK: Parts

    @discardableResult private mutating func node(_ id: String, isMention: Bool = false) throws(Problem) -> Int {
        if let index = nodes[id] {
            if graph.nodes[index].group == nil { graph.nodes[index].group = open.last }
            return index
        }
        guard graph.nodes.count < Diagram.mostNodes else { throw Problem(say("The diagram has too many parts.")) }
        graph.nodes.append(.init(id: id, label: DiagramReader.label(id), group: open.last))
        nodes[id] = graph.nodes.count - 1
        return graph.nodes.count - 1
    }

    private mutating func begin(group id: String, title: String) throws(Problem) {
        guard graph.groups.count < 20, open.count < 5 else { throw Problem(say("The diagram has too many groups.")) }
        if let known = groups[id] {
            open.append(known)
            return
        }
        graph.groups.append(.init(id: id, title: title, parent: open.last))
        groups[id] = graph.groups.count - 1
        open.append(graph.groups.count - 1)
    }

    private mutating func connect(_ from: String, _ to: String, _ edge: DiagramGraph.Edge) throws(Problem) {
        guard edges.count < Diagram.mostEdges else { throw Problem(say("The diagram has too many lines.")) }
        edges.append((from, to, edge))
    }

    mutating func finished() throws(Problem) -> DiagramGraph {
        // A name that is a group and was only used in lines is no box of its own.
        for (from, to, written) in edges {
            var edge = written
            guard let start = try end(from, isStart: true), let end = try end(to, isStart: false) else { continue }
            (edge.from, edge.fromGroup) = start
            (edge.to, edge.toGroup) = end
            // Between a group and something in it there is no line to draw.
            if let group = edge.fromGroup, isIn(edge.to, group) { continue }
            if let group = edge.toGroup, isIn(edge.from, group) { continue }
            graph.edges.append(edge)
        }
        guard !graph.nodes.isEmpty else { throw Problem(say("The diagram is empty.")) }
        dropEmptyGroups()
        return graph
    }

    private func isIn(_ node: Int, _ group: Int) -> Bool {
        var next = graph.nodes[node].group
        while let at = next {
            if at == group { return true }
            next = graph.groups[at].parent
        }
        return false
    }

    /// The box at the end of a line. For a group it is the one where one would come in or go out.
    private mutating func end(_ id: String, isStart: Bool) throws(Problem) -> (Int, Int?)? {
        if let index = nodes[id] { return (index, nil) }
        guard let group = groups[id] else { return (try node(id), nil) }
        let inside = graph.nodes.indices.filter { isIn($0, group) }
        let inner = edges.compactMap { edge -> (Int, Int)? in
            guard let a = nodes[edge.from], let b = nodes[edge.to], inside.contains(a), inside.contains(b) else { return nil }
            return (a, b)
        }
        let free = inside.filter { node in !inner.contains { isStart ? $0.0 == node : $0.1 == node } }
        return ((isStart ? free.last ?? inside.last : free.first ?? inside.first)).map { ($0, group) }
    }

    private mutating func dropEmptyGroups() {
        let used = graph.groups.indices.filter { group in graph.nodes.indices.contains { isIn($0, group) } }
        guard used.count < graph.groups.count else { return }
        let next = Dictionary(uniqueKeysWithValues: used.enumerated().map { ($1, $0) })
        for index in graph.nodes.indices { graph.nodes[index].group = graph.nodes[index].group.flatMap { next[$0] } }
        for index in graph.edges.indices {
            graph.edges[index].fromGroup = graph.edges[index].fromGroup.flatMap { next[$0] }
            graph.edges[index].toGroup = graph.edges[index].toGroup.flatMap { next[$0] }
        }
        graph.groups = used.map { index in
            var group = graph.groups[index]
            group.parent = group.parent.flatMap { next[$0] }
            return group
        }
    }

    // MARK: Steps

    mutating func readFlow(_ lines: [Line]) throws(Problem) {
        for (number, text) in lines {
            for statement in Self.statements(text) {
                let words = statement.trimmingCharacters(in: .whitespaces)
                let first = words.prefix { !$0.isWhitespace }
                let rest = words.dropFirst(first.count).trimmingCharacters(in: .whitespaces)
                switch first {
                case "": continue
                case "classDef", "style", "linkStyle", "click", "direction", "href", "call": continue
                case "class": paint(rest)
                case "subgraph":
                    var id = rest, title = rest
                    if let bracket = rest.firstIndex(of: "["), rest.last == "]" {
                        id = rest[..<bracket].trimmingCharacters(in: .whitespaces)
                        title = String(rest[rest.index(after: bracket)...].dropLast())
                    }
                    title = DiagramReader.label(title)
                    id = DiagramReader.label(id)
                    try begin(group: id.isEmpty ? "group \(graph.groups.count)" : id, title: title)
                case "end" where rest.isEmpty: _ = open.popLast()
                default:
                    var scanner = FlowScanner(words)
                    guard try readChain(&scanner) else { throw DiagramReader.unreadable(number, words) }
                }
            }
        }
        // Lines may name a group before it is there, and then it is no box.
        for id in groups.keys where nodes[id] != nil { forget(id) }
    }

    /// A box that is the group with the same name.
    private mutating func forget(_ id: String) {
        guard let index = nodes[id], let group = groups[id], graph.groups.indices.contains(group) else { return }
        guard graph.nodes[index].label == DiagramReader.label(id), graph.nodes.indices.contains(where: { isIn($0, group) }) else {
            return
        }
        graph.nodes.remove(at: index)
        nodes[id] = nil
        for (name, place) in nodes where place > index { nodes[name] = place - 1 }
    }

    private mutating func paint(_ words: String) {
        let parts = words.split(separator: " ")
        guard let last = parts.last, let tint = DiagramTint(rawValue: String(last)) else { return }
        for id in parts.dropLast().joined().split(separator: ",") {
            if let index = nodes[String(id)] { graph.nodes[index].tint = tint }
        }
    }

    private mutating func readChain(_ scanner: inout FlowScanner) throws(Problem) -> Bool {
        guard var before = try readNodes(&scanner) else { return false }
        while !scanner.isAtEnd {
            guard let link = scanner.link(), let next = try readNodes(&scanner) else { return false }
            for from in before { for to in next { try connect(from, to, link) } }
            before = next
        }
        return true
    }

    private mutating func readNodes(_ scanner: inout FlowScanner) throws(Problem) -> [String]? {
        var ids: [String] = []
        repeat {
            guard let found = scanner.node() else { return nil }
            ids.append(found.id)
            // Only a name, and it is a group: the line goes to all of it.
            if found.label == nil, groups[found.id] != nil, nodes[found.id] == nil { continue }
            let index = try node(found.id)
            if let label = found.label {
                graph.nodes[index].label = label.isEmpty ? graph.nodes[index].label : label
                graph.nodes[index].look = found.look
            }
            if let tint = found.tint { graph.nodes[index].tint = tint }
        } while scanner.take("&")
        return ids
    }

    /// Statements may stand on one line with a semicolon between them.
    static func statements(_ line: String) -> [Substring] {
        guard line.contains(";") else { return [line[...]] }
        var parts: [Substring] = [], start = line.startIndex, isQuoted = false, depth = 0
        for index in line.indices {
            switch line[index] {
            case "\"": isQuoted.toggle()
            case "[", "(", "{": depth += isQuoted ? 0 : 1
            case "]", ")", "}": depth -= isQuoted ? 0 : 1
            case ";" where !isQuoted && depth <= 0:
                parts.append(line[start..<index])
                start = line.index(after: index)
            default: break
            }
        }
        return parts + [line[start...]]
    }

    // MARK: States

    mutating func readStates(_ lines: [Line]) throws(Problem) {
        var note: (id: String, words: [String])?
        func scope() -> String { open.last.map { "\($0)" } ?? "" }
        for (number, raw) in lines {
            var line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "; \t\r"))
            if note != nil {
                if line == "end note" {
                    try addNote(note?.words.joined(separator: "\n") ?? "", to: note?.id ?? "")
                    note = nil
                } else {
                    note?.words.append(line)
                }
                continue
            }
            if line == "}" {
                _ = open.popLast()
                continue
            }
            if line == "--" || line.isEmpty { continue }
            let first = line.prefix { !$0.isWhitespace }
            switch first {
            case "classDef", "style", "click", "scale", "hide": continue
            case "class":
                paint(String(line.dropFirst(6)))
                continue
            case "direction":
                if open.isEmpty, let known = Self.direction(line.dropFirst(9).trimmingCharacters(in: .whitespaces)) {
                    graph.direction = known
                }
                continue
            case "note", "Note":
                let words = line.dropFirst(4).trimmingCharacters(in: .whitespaces)
                let place = words.replacingOccurrences(of: "right of ", with: "").replacingOccurrences(of: "left of ", with: "")
                if let colon = place.firstIndex(of: ":") {
                    let id = place[..<colon].trimmingCharacters(in: .whitespaces)
                    try addNote(String(place[place.index(after: colon)...]), to: id)
                } else {
                    note = (place.trimmingCharacters(in: .whitespaces), [])
                }
                continue
            case "state":
                line = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                let opens = line.hasSuffix("{")
                if opens { line = line.dropLast().trimmingCharacters(in: .whitespaces) }
                var look: DiagramGraph.Look?
                if let mark = line.range(of: "<<"), let close = line.range(of: ">>") {
                    let kind = line[mark.upperBound..<close.lowerBound]
                    look = kind == "choice" ? .decision : .bar
                    line = line[..<mark.lowerBound].trimmingCharacters(in: .whitespaces)
                }
                var id = line, label = line
                if let name = line.range(of: " as ") {
                    (label, id) = (
                        String(line[..<name.lowerBound]), line[name.upperBound...].trimmingCharacters(in: .whitespaces)
                    )
                }
                id = DiagramReader.label(id)
                if opens {
                    try begin(group: id, title: DiagramReader.label(label))
                } else {
                    let index = try node(id)
                    graph.nodes[index].look = look ?? .round
                    graph.nodes[index].label = look == nil ? DiagramReader.label(label) : ""
                }
                continue
            default: break
            }
            if let arrow = line.range(of: "-->") {
                let from = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
                var rest = line[arrow.upperBound...], label = ""
                let place = rest.range(of: ":::")?.upperBound ?? rest.startIndex
                if let colon = rest[place...].firstIndex(of: ":") {
                    label = DiagramReader.label(rest[rest.index(after: colon)...])
                    rest = rest[..<colon]
                }
                let to = rest.trimmingCharacters(in: .whitespaces)
                guard !from.isEmpty, !to.isEmpty else { throw DiagramReader.unreadable(number, line) }
                let start = try state(from, isStart: true, scope()), end = try state(to, isStart: false, scope())
                try connect(start, end, .init(from: 0, to: 0, label: label))
            } else if let colon = line.firstIndex(of: ":"), !line.contains(":::") {
                let id = line[..<colon].trimmingCharacters(in: .whitespaces)
                let index = try node(id)
                graph.nodes[index].look = .round
                graph.nodes[index].label = DiagramReader.label(line[line.index(after: colon)...])
            } else {
                _ = try state(line, isStart: true, scope())
            }
        }
        for id in groups.keys where nodes[id] != nil { forget(id) }
    }

    private mutating func state(_ text: String, isStart: Bool, _ scope: String) throws(Problem) -> String {
        if text.hasPrefix("[*]") {
            let id = "\(isStart ? "start" : "end") of \(scope)"
            let index = try node(id)
            graph.nodes[index].look = isStart ? .begin : .end
            graph.nodes[index].label = ""
            return id
        }
        var id = text, tint: DiagramTint?
        if let mark = text.range(of: ":::") {
            id = String(text[..<mark.lowerBound])
            tint = DiagramTint(rawValue: String(text[mark.upperBound...]))
        }
        id = id.trimmingCharacters(in: .whitespaces)
        if groups[id] != nil { return id }
        let isNew = nodes[id] == nil
        let index = try node(id)
        if isNew { graph.nodes[index].look = .round }
        if let tint { graph.nodes[index].tint = tint }
        return id
    }

    private mutating func addNote(_ text: String, to id: String) throws(Problem) {
        let name = "note \(graph.nodes.count)"
        let group = nodes[id].map { graph.nodes[$0].group } ?? open.last
        let index = try node(name)
        graph.nodes[index].look = .note
        graph.nodes[index].label = DiagramReader.label(text)
        graph.nodes[index].group = group
        try connect(id, name, .init(from: 0, to: 0, line: .dashed, end: .none))
    }

    // MARK: Classes

    private static let relations: [(sign: String, start: DiagramGraph.Head, end: DiagramGraph.Head, isDashed: Bool)] = {
        let starts: [(String, DiagramGraph.Head)] = [
            ("<|", .triangle), ("*", .diamond), ("o", .openDiamond), ("<", .arrow), ("()", .dot), ("", .none),
        ]
        let ends: [(String, DiagramGraph.Head)] = [
            ("|>", .triangle), ("*", .diamond), ("o", .openDiamond), (">", .arrow), ("()", .dot), ("", .none),
        ]
        var all: [(sign: String, start: DiagramGraph.Head, end: DiagramGraph.Head, isDashed: Bool)] = []
        for start in starts {
            for line in ["--", ".."] {
                for end in ends { all.append((start.0 + line + end.0, start.1, end.1, line == "..")) }
            }
        }
        return all.sorted { $0.sign.count > $1.sign.count }
    }()

    mutating func readClasses(_ lines: [Line]) throws(Problem) {
        var inside: Int?
        for (number, raw) in lines {
            var line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "; \t\r"))
            if let index = inside {
                if line.hasPrefix("}") { inside = nil } else { addMember(line, to: index) }
                continue
            }
            if line == "}" {
                _ = open.popLast()
                continue
            }
            let first = line.prefix { !$0.isWhitespace }
            switch first {
            case "": continue
            case "classDef", "style", "click", "link", "callback", "note", "cssClass": continue
            case "direction":
                if let known = Self.direction(line.dropFirst(9).trimmingCharacters(in: .whitespaces)) { graph.direction = known }
                continue
            case "namespace":
                let name = DiagramReader.label(line.dropFirst(9).drop { $0 == " " }.prefix { $0 != "{" })
                try begin(group: name, title: name)
                continue
            case "class":
                line = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                let body = line.firstIndex(of: "{")
                var name = body.map { line[..<$0].trimmingCharacters(in: .whitespaces) } ?? line
                var label: String?
                if let bracket = name.firstIndex(of: "["), name.last == "]" {
                    label = DiagramReader.label(name[name.index(after: bracket)...].dropLast())
                    name = String(name[..<bracket])
                }
                let index = try thing(name)
                if let label { graph.nodes[index].label = label }
                if let body {
                    var rest = line[line.index(after: body)...].trimmingCharacters(in: .whitespaces)
                    if rest.hasSuffix("}") {
                        rest = String(rest.dropLast())
                        for member in rest.split(separator: ";") { addMember(String(member), to: index) }
                    } else {
                        if !rest.isEmpty { addMember(rest, to: index) }
                        inside = index
                    }
                }
                continue
            default: break
            }
            if line.hasPrefix("<<"), let close = line.range(of: ">>") {
                let index = try thing(line[close.upperBound...].trimmingCharacters(in: .whitespaces))
                addMember(String(line[..<close.upperBound]), to: index)
                continue
            }
            if let (from, to, edge) = Self.relation(line) {
                let start = try thing(from), end = try thing(to)
                try connect(graph.nodes[start].id, graph.nodes[end].id, edge)
            } else if let colon = line.firstIndex(of: ":") {
                addMember(String(line[line.index(after: colon)...]), to: try thing(String(line[..<colon])))
            } else if !line.contains(" ") {
                _ = try thing(line)
            } else {
                throw DiagramReader.unreadable(number, line)
            }
        }
    }

    private static func generic(_ text: some StringProtocol) -> String {
        var isOpen = false
        return String(
            text.map { sign -> Character in
                guard sign == "~" else { return sign }
                isOpen.toggle()
                return isOpen ? "<" : ">"
            })
    }

    private mutating func thing(_ name: some StringProtocol) throws(Problem) -> Int {
        var id = name.trimmingCharacters(in: CharacterSet(charactersIn: " `\t\""))
        var tint: DiagramTint?
        if let mark = id.range(of: ":::") {
            tint = DiagramTint(rawValue: String(id[mark.upperBound...]))
            id = String(id[..<mark.lowerBound])
        }
        let short = String(id.prefix { $0 != "~" })
        let isNew = nodes[short] == nil
        let index = try node(short)
        if isNew || id.contains("~") { graph.nodes[index].label = Self.generic(id) }
        if let tint { graph.nodes[index].tint = tint }
        if graph.nodes[index].rows.isEmpty { graph.nodes[index].rows = [[], []] }
        return index
    }

    private mutating func addMember(_ text: String, to index: Int) {
        let words = Self.generic(text.trimmingCharacters(in: .whitespaces)).prefix(120)
        guard !words.isEmpty, graph.nodes[index].rows.joined().count < 30 else { return }
        if words.hasPrefix("<<"), words.hasSuffix(">>") {
            graph.nodes[index].label = String(words.dropFirst(2).dropLast(2)) + "\n" + graph.nodes[index].label
        } else {
            graph.nodes[index].rows[words.contains("(") ? 1 : 0].append(String(words.filter { $0 != "$" && $0 != "*" }))
        }
    }

    private static func relation(_ line: String) -> (String, String, DiagramGraph.Edge)? {
        var label = "", body = line
        // The colon after the two names, not one in quotes.
        if let colon = line.range(of: " :") ?? line.range(of: ":") {
            label = DiagramReader.label(line[colon.upperBound...])
            body = String(line[..<colon.lowerBound])
        }
        for relation in relations {
            guard let range = body.range(of: relation.sign) else { continue }
            var from = String(body[..<range.lowerBound]), to = String(body[range.upperBound...])
            // An o or a star belongs to the arrow only when it stands alone.
            if relation.sign.first == "o", from.last?.isWhitespace != true { continue }
            if relation.sign.last == "o", to.first?.isWhitespace != true { continue }
            let many = [cut(&from), cut(&to)]
            guard !from.trimmingCharacters(in: .whitespaces).isEmpty, !to.trimmingCharacters(in: .whitespaces).isEmpty else {
                return nil
            }
            let count =
                many[0].isEmpty && many[1].isEmpty
                ? "" : "\(many[0].isEmpty ? "1" : many[0]) – \(many[1].isEmpty ? "1" : many[1])"
            let edge = DiagramGraph.Edge(
                from: 0, to: 0, label: [label, count].filter { !$0.isEmpty }.joined(separator: "\n"),
                line: relation.isDashed ? .dashed : .plain, start: relation.start, end: relation.end)
            return (from, to, edge)
        }
        return nil
    }

    /// Takes how many there are, in quotes, out of the end of a line.
    private static func cut(_ text: inout String) -> String {
        guard let first = text.firstIndex(of: "\""), let last = text.lastIndex(of: "\""), first < last else { return "" }
        let count = String(text[text.index(after: first)..<last])
        text.removeSubrange(first...last)
        return count.replacingOccurrences(of: "..", with: "…")
    }

    // MARK: Tables

    private static let counts: [(sign: String, words: String)] = [
        ("|o", "0…1"), ("o|", "0…1"), ("||", "1"), ("}o", "0…n"), ("o{", "0…n"), ("}|", "1…n"), ("|{", "1…n"),
    ]

    mutating func readTables(_ lines: [Line]) throws(Problem) {
        var inside: Int?
        for (number, raw) in lines {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "; \t\r"))
            if let index = inside {
                if line.hasPrefix("}") {
                    inside = nil
                } else {
                    addField(line, to: index)
                }
                continue
            }
            if line.hasPrefix("classDef") || line.hasPrefix("style ") { continue }
            if line.hasPrefix("class ") {
                paint(String(line.dropFirst(6)))
                continue
            }
            if line.hasPrefix("direction") {
                if let known = Self.direction(line.dropFirst(9).trimmingCharacters(in: .whitespaces)) { graph.direction = known }
                continue
            }
            if let line = Self.link(line) {
                let from = try table(line.from), to = try table(line.to)
                try connect(graph.nodes[from].id, graph.nodes[to].id, line.edge)
            } else if let brace = line.firstIndex(of: "{") {
                let index = try table(String(line[..<brace]))
                let rest = line[line.index(after: brace)...]
                if rest.contains("}") {
                    for field in rest.prefix(while: { $0 != "}" }).split(separator: ";") { addField(String(field), to: index) }
                } else {
                    inside = index
                }
            } else if !line.contains(" ") || line.hasPrefix("\"") {
                _ = try table(line)
            } else {
                throw DiagramReader.unreadable(number, line)
            }
        }
    }

    private mutating func table(_ name: String) throws(Problem) -> Int {
        var id = name.trimmingCharacters(in: .whitespaces), label: String?
        if let bracket = id.firstIndex(of: "["), id.last == "]" {
            label = DiagramReader.label(id[id.index(after: bracket)...].dropLast())
            id = String(id[..<bracket])
        }
        var tint: DiagramTint?
        if let mark = id.range(of: ":::") {
            tint = DiagramTint(rawValue: String(id[mark.upperBound...]))
            id = String(id[..<mark.lowerBound])
        }
        let index = try node(DiagramReader.label(id))
        if let label { graph.nodes[index].label = label }
        if let tint { graph.nodes[index].tint = tint }
        if graph.nodes[index].rows.isEmpty { graph.nodes[index].rows = [[]] }
        return index
    }

    private mutating func addField(_ line: String, to index: Int) {
        guard graph.nodes[index].rows[0].count < 30 else { return }
        let words = line.prefix { $0 != "\"" }.split(separator: " ").map(String.init)
        guard let type = words.first else { return }
        // The name first: that is what one looks for.
        let name = words.count > 1 ? words[1] : type
        let keys = words.dropFirst(2).joined(separator: " ")
        graph.nodes[index].rows[0].append(
            String((name + (words.count > 1 ? "  \(type)" : "") + (keys.isEmpty ? "" : "  \(keys)")).prefix(80)))
    }

    private static func link(_ line: String) -> (from: String, to: String, edge: DiagramGraph.Edge)? {
        for sign in ["--", ".."] {
            guard let range = line.range(of: sign), line.distance(from: line.startIndex, to: range.lowerBound) >= 3,
                line.distance(from: range.upperBound, to: line.endIndex) >= 3
            else { continue }
            let left = line[line.index(range.lowerBound, offsetBy: -2)..<range.lowerBound]
            let right = line[range.upperBound..<line.index(range.upperBound, offsetBy: 2)]
            guard let first = counts.first(where: { $0.sign == left }), let second = counts.first(where: { $0.sign == right })
            else { continue }
            let from = String(line[..<line.index(range.lowerBound, offsetBy: -2)])
            var to = line[line.index(range.upperBound, offsetBy: 2)...], label = ""
            if let colon = to.firstIndex(of: ":") {
                label = DiagramReader.label(to[to.index(after: colon)...])
                to = to[..<colon]
            }
            let count = "\(first.words) – \(second.words)"
            let edge = DiagramGraph.Edge(
                from: 0, to: 0, label: label.isEmpty ? count : "\(label)\n\(count)", line: sign == ".." ? .dashed : .plain,
                end: .none)
            return (from, String(to), edge)
        }
        return nil
    }
}

/// Goes through one line of a flow: a box, an arrow, a box.
private struct FlowScanner {
    private var rest: Substring

    init(_ text: String) { rest = text[...] }

    var isAtEnd: Bool { rest.allSatisfy(\.isWhitespace) }

    private mutating func skipSpaces() { rest = rest.drop(while: \.isWhitespace) }

    mutating func take(_ sign: String) -> Bool {
        skipSpaces()
        guard rest.hasPrefix(sign) else { return false }
        rest = rest.dropFirst(sign.count)
        return true
    }

    private static let shapes: [(open: String, close: [String], look: DiagramGraph.Look)] = [
        ("(((", [")))"], .round), ("((", ["))"], .round), ("([", ["])"], .round), ("[[", ["]]"], .box), ("[(", [")]"], .store),
        ("{{", ["}}"], .decision), ("[/", ["/]", "\\]"], .box), ("[\\", ["\\]", "/]"], .box), ("[", ["]"], .box),
        ("(", [")"], .box), ("{", ["}"], .decision), (">", ["]"], .box),
    ]

    mutating func node() -> (id: String, label: String?, look: DiagramGraph.Look, tint: DiagramTint?)? {
        skipSpaces()
        var id = ""
        while let sign = rest.first {
            let next = rest.dropFirst().first
            if sign.isLetter || sign.isNumber || sign == "_" || sign == "$"
                || sign.unicodeScalars.first.map({ $0.value > 0x2FF }) == true
            {
                id.append(sign)
            } else if "-./:*#'".contains(sign), !id.isEmpty, let next, next.isLetter || next.isNumber,
                !(sign == "." && rest.hasPrefix(".-")), !rest.hasPrefix("::")
            {
                id.append(sign)
            } else {
                break
            }
            rest = rest.dropFirst()
        }
        guard !id.isEmpty else { return nil }
        var label: String?, look = DiagramGraph.Look.box, tint: DiagramTint?
        if rest.hasPrefix("@{"), let end = rest.firstIndex(of: "}") {
            let inside = rest[rest.index(rest.startIndex, offsetBy: 2)..<end]
            rest = rest[rest.index(after: end)...]
            label = Self.value("label", in: inside).map { DiagramReader.label($0) } ?? ""
            switch Self.value("shape", in: inside) ?? "" {
            case "diam", "diamond", "decision", "question", "hex", "hexagon", "prepare": look = .decision
            case "cyl", "cylinder", "database", "db", "disk", "das", "lin-cyl": look = .store
            case "stadium", "terminal", "pill", "circle", "circ", "dbl-circ", "rounded", "event": look = .round
            case "comment", "brace", "text", "notch-rect", "card": look = .note
            default: break
            }
        } else if let shape = Self.shapes.first(where: { rest.hasPrefix($0.open) }), let words = text(shape.open, shape.close) {
            label = DiagramReader.label(words)
            look = shape.look
        }
        if rest.hasPrefix(":::") {
            rest = rest.dropFirst(3)
            let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" || ($0 == "-" && !rest.hasPrefix("--")) }
            let word = name.prefix { $0 != "-" }
            tint = DiagramTint(rawValue: String(word))
            rest = rest.dropFirst(word.count)
        }
        return (id, label, look, tint)
    }

    private static func value(_ key: String, in text: Substring) -> String? {
        guard let start = text.range(of: key + ":") else { return nil }
        let rest = text[start.upperBound...].drop { $0 == " " }
        if rest.first == "\"" { return String(rest.dropFirst().prefix { $0 != "\"" }) }
        return rest.prefix { $0 != "," }.trimmingCharacters(in: .whitespaces)
    }

    /// What stands in the brackets of a box. Brackets of the same kind inside belong to it.
    private mutating func text(_ open: String, _ close: [String]) -> Substring? {
        let inside = rest.dropFirst(open.count)
        if inside.drop(while: \.isWhitespace).first == "\"" {
            let start = inside.drop(while: \.isWhitespace)
            if let quote = start.dropFirst().firstIndex(of: "\"") {
                let after = start[start.index(after: quote)...].drop(while: \.isWhitespace)
                if let end = close.first(where: { after.hasPrefix($0) }) {
                    rest = after.dropFirst(end.count)
                    return start[...quote]
                }
            }
        }
        guard let first = open.last(where: { "([{>".contains($0) }), let last = close.first?.first(where: { ")]}".contains($0) })
        else {
            return nil
        }
        var depth = 0, place = inside.startIndex
        while place < inside.endIndex {
            let here = inside[place...]
            if depth == 0, let end = close.first(where: { here.hasPrefix($0) }) {
                rest = here.dropFirst(end.count)
                return inside[..<place]
            }
            if inside[place] == first { depth += 1 }
            if inside[place] == last { depth = max(0, depth - 1) }
            place = inside.index(after: place)
        }
        return nil
    }

    mutating func link() -> DiagramGraph.Edge? {
        skipSpaces()
        var edge = DiagramGraph.Edge(from: 0, to: 0, end: .none)
        // The name of a line, which is only there to be styled.
        if let at = rest.firstIndex(of: "@"), rest[..<at].allSatisfy({ $0.isLetter || $0.isNumber }),
            rest[rest.index(after: at)...].first.map({ "<-=xo".contains($0) }) == true
        {
            rest = rest[rest.index(after: at)...]
        }
        if let first = rest.first, let head = Self.head(first == "<" ? ">" : first),
            rest.dropFirst().first.map({ "-=".contains($0) }) == true
        {
            edge.start = head
            rest = rest.dropFirst()
        }
        if rest.hasPrefix("~~~") {
            rest = rest.drop { $0 == "~" }
            edge.line = .hidden
        } else if rest.hasPrefix("-.") {
            edge.line = .dashed
            rest = rest.dropFirst().drop { $0 == "." }
            if rest.first == "-" {
                rest = rest.dropFirst()
            } else {
                guard let end = rest.range(of: ".-") else { return nil }
                edge.label = DiagramReader.label(rest[..<end.lowerBound])
                rest = rest[end.upperBound...]
            }
            edge.end = takeHead()
        } else if let sign = rest.first, sign == "-" || sign == "=" {
            edge.line = sign == "=" ? .thick : .plain
            let count = rest.prefix { $0 == sign }.count
            guard count >= 2 else { return nil }
            rest = rest.dropFirst(count)
            edge.end = takeHead()
            if edge.end == .none, count == 2 {
                guard let end = rest.range(of: "\(sign)\(sign)") else { return nil }
                edge.label = DiagramReader.label(rest[..<end.lowerBound])
                rest = rest[end.upperBound...].drop { $0 == sign }
                edge.end = takeHead()
            }
        } else {
            return nil
        }
        skipSpaces()
        if rest.first == "|", let end = rest.dropFirst().firstIndex(of: "|") {
            edge.label = DiagramReader.label(rest[rest.index(after: rest.startIndex)..<end])
            rest = rest[rest.index(after: end)...]
        }
        return edge
    }

    private static func head(_ sign: Character) -> DiagramGraph.Head? { [">": .arrow, "x": .cross, "o": .dot][sign] }

    private mutating func takeHead() -> DiagramGraph.Head {
        guard let sign = rest.first, let head = Self.head(sign) else { return .none }
        // "A --- only" has a word after its line and no round end.
        if sign != ">", let next = rest.dropFirst().first, next.isLetter || next.isNumber { return .none }
        rest = rest.dropFirst()
        return head
    }
}
