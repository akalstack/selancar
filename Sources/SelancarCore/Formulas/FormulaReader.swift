import Foundation

struct FormulaReader {
    typealias Part = Formula.Part
    private enum Stop: Equatable { case end, brace, bracket, column, row, right, environment }

    private let text: [Character]
    private var place = 0
    private var depth = 0
    private var count = 0
    private var face = FormulaSigns.Face.italic

    init(_ source: String) { text = Array(source) }

    mutating func all() throws(Formula.Problem) -> Part {
        // Lines without anything around them stand at their signs.
        let rows = try cells(until: .end)
        let part = rows.count == 1 && rows[0].count == 1 ? rows[0][0] : .grid(rows, .aligned)
        guard !Self.isEmpty(part) else { throw .unfinished }
        return part
    }

    private static func isEmpty(_ part: Part) -> Bool { if case .row(let parts) = part { parts.isEmpty } else { false } }

    // MARK: Rows

    private mutating func cells(until end: Stop) throws(Formula.Problem) -> [[Part]] {
        var rows: [[Part]] = [[]]
        while true {
            let (part, stop) = try row()
            rows[rows.count - 1].append(part)
            switch stop {
            case .column: continue
            case .row: rows.append([])
            case end:
                // A line break at the end begins no line.
                if rows.count > 1, let last = rows.last, last.allSatisfy(Self.isEmpty) { rows.removeLast() }
                return rows
            default: throw .unfinished
            }
        }
    }

    private mutating func inner(until end: Stop) throws(Formula.Problem) -> Part {
        let (part, stop) = try row(inBracket: end == .bracket)
        guard stop == end else { throw .unfinished }
        return part
    }

    /// Everything until something that does not belong to it.
    private mutating func row(inBracket: Bool = false) throws(Formula.Problem) -> (Part, Stop) {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Formula.deepest else { throw .tooLarge }
        let outer = face
        defer { face = outer }
        var parts: [Part] = []
        var size: Formula.Size?, sizeStart = 0
        func done() -> Part {
            guard let size else { return parts.count == 1 ? parts[0] : .row(parts) }
            return .row(parts[..<sizeStart] + [.sized(.row(Array(parts[sizeStart...])), size)])
        }
        while place < text.count {
            let character = text[place]
            switch character {
            case "}":
                place += 1
                return (done(), .brace)
            case "]" where inBracket:
                place += 1
                return (done(), .bracket)
            case "&":
                place += 1
                return (done(), .column)
            case "^", "_":
                place += 1
                try attach(try argument(), isAbove: character == "^", to: &parts)
            case "'", "’", "′":
                var primes = ""
                while place < text.count, "'’′".contains(text[place]) {
                    primes += "′"
                    place += 1
                }
                try attach(.sign(primes, .ordinary), isAbove: true, to: &parts)
            case "\\":
                let command = name(at: place + 1)
                switch command {
                case "\\", "cr", "newline":
                    place += 1 + command.count
                    // A space between lines may follow.
                    if place < text.count, text[place] == "[", let end = text[place...].firstIndex(of: "]") { place = end + 1 }
                    return (done(), .row)
                case "right":
                    place += 6
                    return (done(), .right)
                case "end":
                    place += 4
                    return (done(), .environment)
                case "displaystyle", "textstyle", "scriptstyle", "scriptscriptstyle", "limits", "nolimits":
                    place += 1 + command.count
                    if command.hasSuffix("limits") {
                        guard let last = parts.popLast() else { throw .unfinished }
                        switch last {
                        case .large(let sign, _): parts.append(.large(sign, hasLimits: command == "limits"))
                        case .name(let name, _): parts.append(.name(name, hasLimits: command == "limits"))
                        default: parts.append(last)
                        }
                        continue
                    }
                    let first = done()
                    parts = size == nil ? parts : [first]
                    sizeStart = parts.count
                    size =
                        switch command {
                        case "displaystyle": .display
                        case "textstyle": .text
                        case "scriptstyle": .script
                        default: .small
                        }
                default: if let part = try one() { parts.append(part) }
                }
            default: if let part = try one() { parts.append(part) }
            }
        }
        return (done(), .end)
    }

    private mutating func attach(_ part: Part, isAbove: Bool, to parts: inout [Part]) throws(Formula.Problem) {
        let last = parts.popLast() ?? .row([])
        guard case .scripts(let base, let below, let above) = last else {
            parts.append(.scripts(last, below: isAbove ? nil : part, above: isAbove ? part : nil))
            return
        }
        if isAbove, let above {
            // Primes come before a power.
            guard case .sign(let sign, _) = above, sign.first == "′" else { throw .unfinished }
            parts.append(.scripts(base, below: below, above: .row([above, part])))
        } else if !isAbove, below != nil {
            throw .unfinished
        } else {
            parts.append(.scripts(base, below: isAbove ? below : part, above: isAbove ? part : above))
        }
    }

    // MARK: One part

    private func name(at start: Int) -> String {
        guard start < text.count else { return "" }
        let letters = text[start...].prefix { $0.isASCII && $0.isLetter }
        return letters.isEmpty ? String(text[start]) : String(letters)
    }

    private mutating func skipSpaces() { while place < text.count, text[place].isWhitespace { place += 1 } }

    /// What a command is given: a group, or only the next sign.
    private mutating func argument() throws(Formula.Problem) -> Part {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Formula.deepest else { throw .tooLarge }
        skipSpaces()
        while place < text.count {
            if "}&^_".contains(text[place]) { break }
            if let part = try one() { return part }
        }
        throw .unfinished
    }

    private mutating func option() throws(Formula.Problem) -> Part? {
        skipSpaces()
        guard place < text.count, text[place] == "[" else { return nil }
        place += 1
        return try inner(until: .bracket)
    }

    /// The letters between two braces as they are.
    private mutating func raw() throws(Formula.Problem) -> String {
        skipSpaces()
        guard place < text.count, text[place] == "{" else { throw .unfinished }
        var level = 0, found = ""
        while place < text.count {
            let character = text[place]
            place += 1
            if character == "\\", place < text.count, "{}$%&#_ ".contains(text[place]) {
                found.append(text[place])
                place += 1
                continue
            }
            if character == "{" { level += 1 }
            if character == "}" { level -= 1 }
            if level == 0 { return found }
            if character != "{", character != "}" { found.append(character == "~" ? " " : character) }
        }
        throw .unfinished
    }

    private mutating func one() throws(Formula.Problem) -> Part? {
        count += 1
        guard count <= Formula.mostParts else { throw .tooLarge }
        let character = text[place]
        place += 1
        switch character {
        case _ where character.isWhitespace: return nil
        case "{":
            let part = try inner(until: .brace)
            if case .row = part { return part }
            return .row([part])
        case "\\": return try command()
        case "%":
            // The rest of the line is a note.
            while place < text.count, !text[place].isNewline { place += 1 }
            return nil
        case "~": return .space(0.25)
        case "$", "#": throw .unknown(String(character))
        case "0"..."9":
            var number = FormulaSigns.letter(character, face)
            while place < text.count, text[place].isASCII, text[place].isNumber || Self.isPoint(text, at: place) {
                number += FormulaSigns.letter(text[place], face)
                place += 1
            }
            return .sign(number, .ordinary)
        case "-", "−": return .sign("−", .binary)
        case "+", "±", "×", "÷", "·", "⋅", "∪", "∩", "∧", "∨", "⊕", "⊗", "∘": return .sign(String(character), .binary)
        case "*": return .sign("∗", .binary)
        case "=", "<", ">", ":", "≤", "≥", "≠", "≈", "→", "⇒", "∈", "≡", "∼", "⇔", "↔", "⊂", "⊆", "∝", "∉", "←":
            return .sign(String(character), .relation)
        case "(", "[": return .sign(String(character), .open)
        case ")", "]", "!", "?": return .sign(String(character), .close)
        case ",", ";": return .sign(String(character), .punctuation)
        case "∑", "∏", "∫": return .large(String(character), hasLimits: character != "∫")
        default:
            if character.isASCII || character.isLetter {
                let sign = FormulaSigns.letter(character, face)
                // Letters of other writings are words.
                return character.isASCII || sign != String(character) || Self.isGreek(character)
                    ? .sign(sign, .ordinary) : .words(sign)
            }
            return .sign(String(character), .ordinary)
        }
    }

    private static func isGreek(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0x370...0x3FF).contains($0.value) } ?? false
    }

    /// A point or a comma between two digits belongs to the number. After a comma three of them have to come.
    private static func isPoint(_ text: [Character], at place: Int) -> Bool {
        func isDigit(_ index: Int) -> Bool { index < text.count && text[index].isASCII && text[index].isNumber }
        if text[place] == "." { return isDigit(place + 1) }
        guard text[place] == "," else { return false }
        return (1...3).allSatisfy { isDigit(place + $0) } && !isDigit(place + 4)
    }

    // MARK: Commands

    private mutating func command() throws(Formula.Problem) -> Part? {
        let name = name(at: place)
        guard !name.isEmpty else { throw .unfinished }
        place += name.count
        if let (sign, kind) = FormulaSigns.signs[name] {
            return .sign(sign.count == 1 && kind == .ordinary ? FormulaSigns.letter(Character(sign), face) : sign, kind)
        }
        if let (sign, hasLimits) = FormulaSigns.large[name] { return .large(sign, hasLimits: hasLimits) }
        if FormulaSigns.names.contains(name) { return .name(name, hasLimits: false) }
        if let shown = FormulaSigns.namesWithLimits[name] { return .name(shown, hasLimits: true) }
        if let space = FormulaSigns.spaces[name] { return .space(space) }
        if FormulaSigns.ignored.contains(name) { return nil }
        if let (sign, isWide) = FormulaSigns.accents[name] { return .accent(try argument(), sign, isWide: isWide) }
        if let (sign, isAbove) = FormulaSigns.lines[name] { return .line(try argument(), sign, isAbove: isAbove) }
        if FormulaSigns.texts.contains(name) { return .words(try raw()) }
        if let new = FormulaSigns.faces[name] {
            let old = face
            face = new
            // The old short ones have no braces and count until the group ends.
            if name == "bf" || name == "rm" { return nil }
            defer { face = old }
            return try argument()
        }
        if let sign = FormulaSigns.arrows[name] {
            let below = try option()
            return .arrow(sign, above: try argument(), below: below)
        }
        switch name {
        case "{": return .sign("{", .open)
        case "}": return .sign("}", .close)
        case "|": return .sign("‖", .ordinary)
        case "%", "$", "#", "&", "_": return .sign(name, .ordinary)
        case "frac", "dfrac", "tfrac", "cfrac":
            let top = try argument()
            return .fraction(
                top, try argument(), hasLine: true, size: name == "frac" ? nil : name == "tfrac" ? .text : .display)
        case "binom", "dbinom", "tbinom":
            let top = try argument()
            let size: Formula.Size? = name == "binom" ? nil : name == "tbinom" ? .text : .display
            return .fence("(", .fraction(top, try argument(), hasLine: false, size: size), ")")
        case "sqrt":
            let degree = try option()
            return .root(try argument(), degree: degree)
        case "left":
            let left = try delimiter()
            let part = try inner(until: .right)
            return .fence(left, part, try delimiter())
        case "middle": return .middle(try delimiter())
        case "operatorname":
            let hasLimits = place < text.count && text[place] == "*"
            if hasLimits { place += 1 }
            return .name(try raw(), hasLimits: hasLimits)
        case "begin": return try environment()
        case "not":
            guard case .sign(let sign, let kind) = try argument() else { throw .unfinished }
            return .sign(FormulaSigns.negated[sign] ?? sign + "\u{338}", kind)
        case "overset", "stackrel":
            let above = try argument()
            return .stack(try argument(), above: above, below: nil)
        case "underset":
            let below = try argument()
            return .stack(try argument(), above: nil, below: below)
        case "substack":
            skipSpaces()
            guard place < text.count, text[place] == "{" else { throw .unfinished }
            place += 1
            return .grid(try cells(until: .brace), .small)
        case "pmod":
            return .row([.space(1), .sign("(", .open), .name("mod", hasLimits: false), try argument(), .sign(")", .close)])
        case "bmod", "mod": return .row([.space(0.22), .words("mod"), .space(0.22)])
        case "color":
            _ = try raw()
            return nil
        case "textcolor":
            _ = try raw()
            return try argument()
        case "boxed", "fbox": return .boxed(try argument())
        case "cancel", "bcancel", "xcancel": return .struck(try argument())
        case "mathop", "mathrel", "mathbin", "mathord", "mathopen", "mathclose", "smash", "ensuremath": return try argument()
        case "label":
            _ = try raw()
            return nil
        case "tag":
            if place < text.count, text[place] == "*" { place += 1 }
            return .row([.space(2), .words("(\(try raw()))")])
        case "hspace", "kern", "mspace", "hskip", "mkern": throw .unknown(name)
        default: break
        }
        for (begins, size) in [("bigg", 2.4), ("Bigg", 3.0), ("big", 1.2), ("Big", 1.8)] where name.hasPrefix(begins) {
            let kinds: [String: Formula.Kind] = ["": .ordinary, "l": .open, "r": .close, "m": .relation]
            if let kind = kinds[String(name.dropFirst(begins.count))] { return .bracket(try delimiter(), size, kind) }
        }
        throw .unknown(name)
    }

    private static let delimiters: [Character: String] = [
        "(": "(", ")": ")", "[": "[", "]": "]", "|": "|", "/": "/", ".": "", "<": "⟨", ">": "⟩",
    ]

    private mutating func delimiter() throws(Formula.Problem) -> String {
        skipSpaces()
        guard place < text.count else { throw .unfinished }
        if text[place] != "\\" {
            defer { place += 1 }
            guard let sign = Self.delimiters[text[place]] else { throw .unknown(String(text[place])) }
            return sign
        }
        let name = name(at: place + 1)
        place += 1 + name.count
        switch name {
        case "{", "lbrace": return "{"
        case "}", "rbrace": return "}"
        case "|", "Vert", "lVert", "rVert": return "‖"
        case "vert": return "|"
        default:
            guard let (sign, kind) = FormulaSigns.signs[name], kind == .open || kind == .close || "↑↓↕⇑⇓\\".contains(sign) else {
                throw .unknown(name)
            }
            return sign
        }
    }

    // MARK: Lines and columns

    static let environments: Set<String> = [
        "equation", "align", "aligned", "alignat", "split", "gather", "gathered", "multline", "eqnarray", "matrix", "pmatrix",
        "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "smallmatrix", "cases", "dcases", "rcases", "array", "displaymath", "math",
    ]

    private mutating func environment() throws(Formula.Problem) -> Part {
        var name = try raw()
        let written = name
        if name.hasSuffix("*") { name.removeLast() }
        guard Self.environments.contains(name) else { throw .unknown(name) }
        var columns = ""
        if name == "array" { columns = try raw().filter { "lcr".contains($0) } }
        if name == "alignat" { _ = try raw() }
        let outer = face
        face = .italic
        let rows = try cells(until: .environment)
        face = outer
        guard try raw() == written else { throw .unfinished }
        switch name {
        case "matrix": return .grid(rows, .matrix)
        case "pmatrix": return .fence("(", .grid(rows, .matrix), ")")
        case "bmatrix": return .fence("[", .grid(rows, .matrix), "]")
        case "Bmatrix": return .fence("{", .grid(rows, .matrix), "}")
        case "vmatrix": return .fence("|", .grid(rows, .matrix), "|")
        case "Vmatrix": return .fence("‖", .grid(rows, .matrix), "‖")
        case "smallmatrix": return .grid(rows, .small)
        case "cases", "dcases": return .fence("{", .grid(rows, .cases), "")
        case "rcases": return .fence("", .grid(rows, .cases), "}")
        case "array": return .grid(rows, .columns(columns))
        case "gather", "gathered", "multline": return .grid(rows, .centered)
        default: return .grid(rows, .aligned)
        }
    }
}
