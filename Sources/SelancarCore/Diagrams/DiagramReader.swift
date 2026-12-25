import Foundation

/// Reads the common kinds of Mermaid. It forgives what AIs often get wrong, such as brackets in a label without quotes, and
/// says which line it could not read.
struct DiagramReader {
    typealias Problem = Diagram.Problem

    static func read(_ text: String) throws(Problem) -> Diagram {
        guard text.utf8.count <= Diagram.mostText else { throw Problem(say("The diagram is too long.")) }
        var title: String?
        var lines: [(number: Int, text: String)] = []
        var isInFront = false, isInSetup = false, isInDescription = false
        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var line = String(raw)
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == "---", lines.isEmpty {
                isInFront.toggle()
                continue
            }
            if isInFront {
                if trimmed.hasPrefix("title:") { title = Self.label(String(trimmed.dropFirst(6))) }
                continue
            }
            if isInSetup || trimmed.hasPrefix("%%{") {
                isInSetup = !trimmed.contains("}%%")
                continue
            }
            if isInDescription || trimmed.hasPrefix("accDescr") || trimmed.hasPrefix("accTitle") {
                isInDescription = isInDescription ? !trimmed.contains("}") : trimmed.contains("{") && !trimmed.contains("}")
                continue
            }
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            if let comment = line.range(of: " %%") { line = String(line[..<comment.lowerBound]) }
            lines.append((index + 1, line))
        }
        guard let first = lines.first else { throw Problem(say("The diagram is empty.")) }
        let head = first.text.trimmingCharacters(in: .whitespaces)
        let kind = String(head.prefix { !$0.isWhitespace && $0 != ";" })
        lines.removeFirst()
        // Some write the first statement behind the kind.
        let rest = head.dropFirst(kind.count).trimmingCharacters(in: CharacterSet(charactersIn: "; \t"))
        var diagram: Diagram
        switch kind {
        case "graph", "flowchart", "flowchart-elk":
            var reader = GraphReader(kind: say("Flow"))
            let direction = String(rest.prefix { $0.isLetter })
            var statements = lines
            if let known = GraphReader.direction(direction) {
                reader.graph.direction = known
                let more = rest.dropFirst(direction.count).trimmingCharacters(in: CharacterSet(charactersIn: "; \t"))
                if !more.isEmpty { statements.insert((first.number, more), at: 0) }
            } else if !rest.isEmpty {
                statements.insert((first.number, rest), at: 0)
            }
            try reader.readFlow(statements)
            diagram = Diagram(content: .graph(try reader.finished()))
        case "stateDiagram", "stateDiagram-v2":
            var reader = GraphReader(kind: say("States"))
            try reader.readStates(lines)
            diagram = Diagram(content: .graph(try reader.finished()))
        case "classDiagram", "classDiagram-v2":
            var reader = GraphReader(kind: say("Structure"))
            try reader.readClasses(lines)
            diagram = Diagram(content: .graph(try reader.finished()))
        case "erDiagram":
            var reader = GraphReader(kind: say("Data"))
            try reader.readTables(lines)
            diagram = Diagram(content: .graph(try reader.finished()))
        case "sequenceDiagram":
            diagram = Diagram(content: .sequence(try Self.sequence(lines, &title)))
        case "timeline":
            diagram = Diagram(content: .timeline(try Self.timeline(lines, &title)))
        case "mindmap":
            diagram = Diagram(content: .tree(try Self.tree(lines)))
        default:
            throw Problem(say("\(kind.prefix(30)) is a kind of diagram that cannot be drawn here."))
        }
        diagram.title = title.flatMap { $0.isEmpty ? nil : $0 }
        return diagram
    }

    static func unreadable(_ number: Int, _ line: some StringProtocol) -> Problem {
        Problem(say("Line \(number) could not be read: \(line.trimmingCharacters(in: .whitespaces).prefix(80))"))
    }

    // MARK: Words

    /// The words of a label, without quotes, tags and symbols that only mean something to Mermaid.
    static func label(_ text: some StringProtocol) -> String {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.count >= 2, let mark = words.first, mark == "\"" || mark == "'", words.last == mark {
            words = String(words.dropFirst().dropLast())
        }
        if words.count >= 2, words.first == "`", words.last == "`" { words = String(words.dropFirst().dropLast()) }
        words = words.replacingOccurrences(of: "\\n", with: "\n")
        var plain = "", rest = Substring(words)
        while let next = rest.first {
            if next == "<", let end = rest.firstIndex(of: ">"), isTag(rest[rest.index(after: rest.startIndex)..<end]) {
                let tag = rest[rest.index(after: rest.startIndex)..<end].lowercased()
                if tag.hasPrefix("br") || tag.hasPrefix("/p") || tag.hasPrefix("/div") || tag.hasPrefix("/li") { plain += "\n" }
                rest = rest[rest.index(after: end)...]
            } else if next == "&" || next == "#", let end = rest.prefix(9).firstIndex(of: ";"),
                let sign = sign(rest[rest.index(after: rest.startIndex)..<end])
            {
                plain.append(sign)
                rest = rest[rest.index(after: end)...]
            } else if next == "*", rest.hasPrefix("**") {
                rest = rest.dropFirst(2)
            } else {
                plain.append(next)
                rest = rest.dropFirst()
            }
        }
        // The names of icons from a font that is not here.
        for part in plain.split(separator: " ") where part.contains(":fa-") && part.hasPrefix("fa") {
            plain = plain.replacingOccurrences(of: part, with: "")
        }
        let lines = plain.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return joined.count > Diagram.mostLabel ? joined.prefix(Diagram.mostLabel) + "…" : joined
    }

    private static func isTag(_ inside: Substring) -> Bool {
        let name = inside.hasPrefix("/") ? inside.dropFirst() : inside
        return name.first?.isASCII == true && name.first?.isLetter == true && !inside.contains("<")
    }

    private static func sign(_ name: Substring) -> Character? {
        let known: [Substring: Character] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "colon": ":", "semi": ";", "num": "#",
        ]
        if let sign = known[name] { return sign }
        let number = name.drop { $0 == "#" }
        let value = number.first == "x" ? UInt32(number.dropFirst(), radix: 16) : UInt32(number)
        return value.flatMap(Unicode.Scalar.init).flatMap { $0.value >= 32 ? Character($0) : nil }
    }

    // MARK: Who talks to whom

    private static let arrows: [(sign: String, isDashed: Bool, head: DiagramGraph.Head)] = [
        ("<<-->>", true, .arrow), ("<<->>", false, .arrow), ("-->>", true, .arrow), ("->>", false, .arrow), ("--x", true, .cross),
        ("--)", true, .arrow), ("-->", true, .none), ("-x", false, .cross), ("-)", false, .arrow), ("->", false, .none),
    ]
    private static let frames: [String: String] = [
        "loop": say("Repeats"), "alt": say("If"), "opt": say("Maybe"), "par": say("At the same time"),
        "critical": say("Must happen"), "break": say("Stops"),
        "rect": "",
    ]

    private static func sequence(_ lines: [(number: Int, text: String)], _ title: inout String?) throws(Problem)
        -> DiagramSequence
    {
        var sequence = DiagramSequence()
        /// What an "end" closes. A box around people has no steps.
        var open: [Bool] = []
        func person(_ id: Substring) throws(Problem) -> Int {
            let id = label(id)
            guard !id.isEmpty else { throw Problem(say("A message has no sender or receiver.")) }
            if let index = sequence.people.firstIndex(where: { $0.id == id }) { return index }
            sequence.people.append(.init(id: id, label: id))
            return sequence.people.count - 1
        }
        for (number, raw) in lines {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "; \t\r"))
            var word = String(line.prefix { $0.isLetter })
            // Someone may be called "End" or "Loop", so a word counts only when it stands alone.
            if line.dropFirst(word.count).first.map({ !$0.isWhitespace && $0 != ":" }) == true { word = "" }
            let rest = Substring(line.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            switch word {
            case "participant", "actor":
                let name = rest.range(of: " as ")
                let id = label(name.map { rest[..<$0.lowerBound] } ?? rest[...])
                    .prefix { $0 != "@" }.trimmingCharacters(in: .whitespaces)
                let shown = name.map { label(rest[$0.upperBound...]) } ?? id
                let index = try person(id[...])
                sequence.people[index].label = shown
            case "create", "destroy":
                let id = rest.split(separator: " ")
                if word == "create", id.count > 1 { _ = try person(id[1]) }
            case "autonumber": sequence.isNumbered = true
            case "title": title = label(rest.drop { $0 == ":" })
            case "activate", "deactivate", "links", "link", "properties", "details": continue
            case "box": open.append(false)
            case "loop", "alt", "opt", "par", "critical", "break", "rect":
                open.append(true)
                sequence.steps.append(.begin(kind: frames[word] ?? "", text: word == "rect" ? "" : label(rest)))
            case "else", "and", "option": sequence.steps.append(.otherwise(text: label(rest)))
            case "end" where rest.isEmpty:
                if open.popLast() == true { sequence.steps.append(.end) }
            case "Note", "note":
                guard let colon = rest.firstIndex(of: ":") else { throw unreadable(number, line) }
                var place = rest[..<colon]
                let text = label(rest[rest.index(after: colon)...])
                var side = 0
                for (start, value) in [("right of", 1), ("left of", -1), ("over", 0)] where place.lowercased().hasPrefix(start) {
                    place = place.dropFirst(start.count)
                    side = value
                    break
                }
                var ends: [Int] = []
                for id in place.split(separator: ",").prefix(2) { ends.append(try person(id)) }
                guard let first = ends.min(), let last = ends.max() else { throw unreadable(number, line) }
                sequence.steps.append(.note(from: first, to: last, side: side, text: text))
            default:
                // The arrow that comes first, and at the same place the longest one.
                var found: (range: Range<String.Index>, isDashed: Bool, head: DiagramGraph.Head)?
                let head = line.firstIndex(of: ":").map { line[..<$0] } ?? line[...]
                for arrow in arrows {
                    guard let range = head.range(of: arrow.sign), range.lowerBound > head.startIndex else { continue }
                    if let best = found, best.range.lowerBound <= range.lowerBound { continue }
                    found = (range, arrow.isDashed, arrow.head)
                }
                guard let found else { throw unreadable(number, line) }
                let to = head[found.range.upperBound...].drop { "+- ".contains($0) }
                let from = try person(head[..<found.range.lowerBound]), target = try person(to)
                let text = line.firstIndex(of: ":").map { label(line[line.index(after: $0)...]) } ?? ""
                sequence.steps.append(.message(from: from, to: target, text: text, isDashed: found.isDashed, head: found.head))
            }
            guard sequence.people.count <= 20, sequence.steps.count <= Diagram.mostEdges else {
                throw Problem(say("The diagram has too many parts."))
            }
        }
        while let last = open.popLast() { if last { sequence.steps.append(.end) } }
        guard !sequence.people.isEmpty else { throw Problem(say("The diagram is empty.")) }
        return sequence
    }

    // MARK: Timeline

    private static func timeline(_ lines: [(number: Int, text: String)], _ title: inout String?) throws(Problem)
        -> DiagramTimeline
    {
        var timeline = DiagramTimeline()
        var section: String?
        for (number, raw) in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("title ") {
                title = label(line.dropFirst(6))
            } else if line.hasPrefix("section ") {
                section = label(line.dropFirst(8))
            } else {
                // A time of day has colons too. Between a time and what happened stands a space.
                let parts = split(line)
                if line.hasPrefix(":") {
                    guard !timeline.moments.isEmpty else { throw unreadable(number, line) }
                    timeline.moments[timeline.moments.count - 1].events += parts.map { label($0) }.filter { !$0.isEmpty }
                } else {
                    let events = parts.dropFirst().map { label($0) }.filter { !$0.isEmpty }
                    timeline.moments.append(.init(section: section, time: label(parts.first ?? ""), events: events))
                }
            }
            guard timeline.moments.count <= Diagram.mostNodes else { throw Problem(say("The diagram has too many parts.")) }
        }
        guard !timeline.moments.isEmpty else { throw Problem(say("The diagram is empty.")) }
        return timeline
    }

    private static func split(_ line: String) -> [String] {
        let signs = Array(line)
        var parts = [""]
        for (index, sign) in signs.enumerated() {
            let isInTime =
                index > 0 && index + 1 < signs.count && !signs[index - 1].isWhitespace && !signs[index + 1].isWhitespace
            if sign == ":", !isInTime { parts.append("") } else { parts[parts.count - 1].append(sign) }
        }
        return parts
    }

    // MARK: Mind map

    private static func tree(_ lines: [(number: Int, text: String)]) throws(Problem) -> DiagramTree {
        var tree = DiagramTree()
        var open: [(indent: Int, index: Int)] = []
        for (number, raw) in lines {
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("::icon") { continue }
            var tint: DiagramTint?
            if let mark = line.range(of: ":::") {
                tint = DiagramTint(rawValue: line[mark.upperBound...].trimmingCharacters(in: .whitespaces))
                if !tree.branches.isEmpty, mark.lowerBound == line.startIndex {
                    tree.branches[tree.branches.count - 1].tint = tint
                    continue
                }
                line = String(line[..<mark.lowerBound])
            }
            while let last = open.last, last.indent >= indent { open.removeLast() }
            let parent = open.last?.index
            // Two roots would be two maps. AIs do this when their spaces are not even.
            guard parent != nil || tree.branches.isEmpty else { throw unreadable(number, line) }
            var words = line
            let shape = line.firstIndex { "([{)".contains($0) }
            if let shape, let last = line.last, ")]}(".contains(last), line.index(after: shape) < line.endIndex {
                let id = line[..<shape]
                if !id.contains(" ") {
                    words = String(line[shape...]).trimmingCharacters(in: CharacterSet(charactersIn: "()[]{}"))
                }
            }
            tree.branches.append(.init(label: label(words), parent: parent, tint: tint))
            open.append((indent, tree.branches.count - 1))
            guard tree.branches.count <= Diagram.mostNodes else { throw Problem(say("The diagram has too many parts.")) }
        }
        guard !tree.branches.isEmpty else { throw Problem(say("The diagram is empty.")) }
        return tree
    }
}
