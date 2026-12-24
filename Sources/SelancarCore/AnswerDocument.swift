import Foundation

/// The parts of an answer. Text that is still arriving never shows its symbols, and what is on screen keeps its form
/// when more arrives.
public struct AnswerDocument: Equatable, Sendable {
    public struct Style: OptionSet, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1)
        public static let italic = Style(rawValue: 2)
        public static let code = Style(rawValue: 4)
    }

    public struct Run: Equatable, Sendable {
        public var text: String
        public var style: Style = []
        public var link: URL?
        /// A formula, without the signs around it. `text` has them, for copying.
        public var formula: String?
    }

    public struct Block: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case paragraph
            case heading(Int)
            case item(marker: String, level: Int)
            case quote
            case code(Code)
            case row(cells: [[Run]], isHeader: Bool, table: Int)
        }

        public var kind: Kind
        public var runs: [Run]
        public var text: String {
            if case .code(let code) = kind { return code.lines.joined(separator: "\n") }
            return runs.map(\.text).joined()
        }
    }

    /// What stands between two fences. It grows line by line, and what it has does not change.
    public struct Code: Equatable, Sendable {
        /// Which one of the answer it is, from 0.
        public var id: Int
        /// As AI wrote it, in small letters. Empty when it said none.
        public var language: String
        public var lines: [String] = []
        /// Nothing comes any more.
        public var isClosed = false

        public init(id: Int, language: String, lines: [String] = [], isClosed: Bool = false) {
            (self.id, self.language, self.lines, self.isClosed) = (id, language, lines, isClosed)
        }
    }

    /// How a line of code was begun, so only the same fence ends it.
    private struct Fence: Equatable {
        var mark: Character, count: Int, indent: Int
        /// The end of a formula.
        var end: String?
    }

    /// The language of a formula that stands alone.
    public static let formula = "math"

    public private(set) var blocks: [Block] = []
    /// How many blocks came from complete lines. They do not change any more.
    private var finished = 0
    private var source = ""
    private var usedBytes = 0
    private var fence: Fence?
    private var codes = 0
    /// The code before a last line that may still change was added to it.
    private var kept: Block?
    private var tables = 0

    public init(_ text: String = "", isComplete: Bool = true) { update(to: text, isComplete: isComplete) }

    /// Reads only what is new when `text` continues the text before.
    public mutating func update(to text: String, isComplete: Bool) {
        if !text.utf8.starts(with: source.utf8.prefix(usedBytes)) { self = AnswerDocument() }
        blocks.removeLast(blocks.count - finished)
        if let kept { blocks[finished - 1] = kept }
        kept = nil
        let bytes = text.utf8
        var rest = text[bytes.index(bytes.startIndex, offsetBy: usedBytes)...]
        while let end = rest.firstIndex(where: \.isNewline) {
            add(line: rest[..<end], isWhole: true)
            rest = rest[rest.index(after: end)...]
        }
        usedBytes = bytes.distance(from: bytes.startIndex, to: rest.startIndex)
        finished = blocks.count
        source = text
        guard isComplete || !rest.isEmpty else { return }
        let state = (fence, tables, codes)
        if case .code? = blocks.last?.kind { kept = blocks.last }
        if !rest.isEmpty { add(line: rest, isWhole: isComplete) }
        if isComplete, fence != nil { closeCode() }
        (fence, tables, codes) = state
    }

    private mutating func add(line: Substring, isWhole: Bool) {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.count
        let text = line.dropFirst(indent)
        if let fence, let end = fence.end {
            guard isWhole else { return }
            return addFormula(text, until: end)
        }
        if let fence {
            // Code and tables come line by line.
            guard isWhole else { return }
            let marks = text.prefix { $0 == fence.mark }.count
            if marks >= fence.count, text.dropFirst(marks).allSatisfy(\.isWhitespace) { return closeCode() }
            return addCode(line.dropFirst(min(indent, fence.indent)))
        }
        if let first = text.first, first == "`" || first == "~" {
            let marks = text.prefix { $0 == first }.count
            let info = text.dropFirst(marks)
            if marks >= 3, !info.contains("`") {
                guard isWhole else { return }
                fence = Fence(mark: first, count: marks, indent: indent)
                let language = info.split(whereSeparator: { $0.isWhitespace || "{},".contains($0) }).first ?? ""
                blocks.append(Block(kind: .code(Code(id: codes, language: language.lowercased())), runs: []))
                codes += 1
                return
            }
        }
        if text.isEmpty { return }
        if let end = FormulaFinder.end(for: text), text.count < Formula.longest {
            guard isWhole else { return }
            // The name of an environment belongs to the formula.
            let inside = end.hasPrefix("\\end") ? text : text.dropFirst(end.count)
            // What has more words after it is a formula within a line.
            let after = inside.range(of: end).map { inside[$0.upperBound...] }
            if after?.allSatisfy({ $0.isWhitespace || $0.isPunctuation }) ?? true {
                fence = Fence(mark: "$", count: end.count, indent: indent, end: end)
                blocks.append(Block(kind: .code(Code(id: codes, language: Self.formula)), runs: []))
                codes += 1
                return addFormula(inside, until: end)
            }
        }
        if !isWhole, text.count < 40, text.hasPrefix("\\begin{") || text == "\\" || "\\begin{".hasPrefix(text) { return }
        if text.hasPrefix("|") {
            if isWhole { addRow(text) }
            return
        }
        // Too short to say what it will be.
        if !isWhole, Self.couldBecomeMarker(text) { return }

        if let level = Self.heading(text) {
            let runs = Self.runs(in: text.dropFirst(level + 1), isWhole: isWhole)
            if !runs.isEmpty { blocks.append(Block(kind: .heading(level), runs: runs)) }
        } else if let marker = Self.marker(text) {
            let runs = Self.runs(in: text.dropFirst(marker.count + 1), isWhole: isWhole)
            let shown = marker.first?.isNumber == true ? marker : "•"
            if !runs.isEmpty { blocks.append(Block(kind: .item(marker: shown, level: min(indent / 2, 3)), runs: runs)) }
        } else if text.hasPrefix("> ") {
            let runs = Self.runs(in: text.dropFirst(2), isWhole: isWhole)
            if !runs.isEmpty { blocks.append(Block(kind: .quote, runs: runs)) }
        } else {
            let runs = Self.runs(in: text, isWhole: isWhole)
            if !runs.isEmpty { blocks.append(Block(kind: .paragraph, runs: runs)) }
        }
    }

    private mutating func addCode(_ line: Substring) {
        guard case .code(var code)? = blocks.last?.kind else { return }
        // Out of the block first, so its lines are not copied for each new one.
        blocks[blocks.count - 1].kind = .paragraph
        code.lines.append(String(line))
        blocks[blocks.count - 1].kind = .code(code)
    }

    private mutating func addFormula(_ line: Substring, until end: String) {
        let isEnvironment = end.hasPrefix("\\end")
        guard let found = line.range(of: end) else {
            if !line.allSatisfy(\.isWhitespace) { addCode(line) }
            return
        }
        let last = isEnvironment ? line[..<found.upperBound] : line[..<found.lowerBound]
        if !last.allSatisfy(\.isWhitespace) { addCode(last) }
        closeCode()
    }

    private mutating func closeCode() {
        fence = nil
        guard case .code(var code)? = blocks.last?.kind else { return }
        code.isClosed = true
        blocks[blocks.count - 1].kind = .code(code)
    }

    private mutating func addRow(_ text: Substring) {
        var cells = FormulaFinder.cells(text).dropFirst()
        if cells.last?.allSatisfy(\.isWhitespace) == true { cells = cells.dropLast() }
        let trimmed = cells.map { $0.drop(while: \.isWhitespace) }
        if !trimmed.isEmpty, trimmed.allSatisfy({ cell in cell.allSatisfy { "-: ".contains($0) } && cell.contains("-") }) {
            return
        }
        var isHeader = true
        if case .row(_, _, let table)? = blocks.last?.kind { isHeader = table != tables }
        if isHeader { tables += 1 }
        let runs = trimmed.map { cell in
            let end = cell.lastIndex { !$0.isWhitespace }.map { cell.index(after: $0) } ?? cell.startIndex
            return Self.runs(in: cell[..<end], isWhole: true)
        }
        blocks.append(Block(kind: .row(cells: runs, isHeader: isHeader, table: tables), runs: []))
    }

    // MARK: The start of a line

    private static func heading(_ text: Substring) -> Int? {
        let level = text.prefix { $0 == "#" }.count
        return (1...4).contains(level) && text.dropFirst(level).first == " " ? level : nil
    }

    private static func marker(_ text: Substring) -> String? {
        if let first = text.first, "-*+".contains(first), text.dropFirst().first == " " { return String(first) }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let rest = text.dropFirst(digits.count)
        return rest.hasPrefix(". ") ? digits + "." : nil
    }

    private static func couldBecomeMarker(_ text: Substring) -> Bool {
        if text.allSatisfy({ "#`~-*+>".contains($0) }) { return true }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        return digits.count == text.count || (digits.count < 4 && !digits.isEmpty && text.dropFirst(digits.count) == ".")
    }

    // MARK: Inside a line

    /// Bold, italic, code, links and formulas. While the line is still arriving, an open mark already counts and an unfinished one
    /// waits, so no symbol shows and later words change nothing before them.
    static func runs(in text: Substring, isWhole: Bool) -> [Run] {
        var runs: [Run] = []
        var style: Style = []
        var rest = text
        func add(_ part: some StringProtocol, _ style: Style, link: URL? = nil) {
            guard !part.isEmpty else { return }
            if let last = runs.last, last.style == style, last.link == link, last.formula == nil {
                runs[runs.count - 1].text += part
            } else {
                runs.append(Run(text: String(part), style: style, link: link))
            }
        }
        while let first = rest.first {
            if first == "$" || first == "\\" {
                let before = rest.startIndex > text.startIndex ? text[text.index(before: rest.startIndex)] : nil
                switch FormulaFinder.find(in: rest, after: before, isWhole: isWhole) {
                case .formula(let formula, let next):
                    runs.append(Run(text: String(rest[..<next.startIndex]), style: style, formula: formula))
                    rest = next
                    continue
                case .maybe: return runs
                case .none: break
                }
            }
            switch first {
            case "\\" where rest.count == 1 && !isWhole: rest = ""
            case "\\" where rest.count > 1:
                let next = rest[rest.index(after: rest.startIndex)]
                add(next.isPunctuation || next.isSymbol ? String(next) : "\\\(next)", style)
                rest = rest.dropFirst(2)
            case "`":
                let inside = rest.dropFirst()
                if let end = inside.firstIndex(of: "`") {
                    add(inside[..<end], style.union(.code))
                    rest = inside[inside.index(after: end)...]
                } else if isWhole {
                    add("`", style)
                    rest = inside
                } else {
                    add(inside, style.union(.code))
                    rest = ""
                }
            case "*":
                let count = min(rest.prefix { $0 == "*" }.count, 3)
                let mark: Style = count == 1 ? .italic : count == 2 ? .bold : [.bold, .italic]
                let after = rest.dropFirst(count)
                if style.isSuperset(of: mark) {
                    style.subtract(mark)
                } else if after.isEmpty, !isWhole {
                    // More stars may come.
                } else if after.first?.isWhitespace != false {
                    add(rest.prefix(count), style)
                } else if isWhole, !after.contains(String(repeating: "*", count: count)) {
                    add(rest.prefix(count), style)
                } else {
                    style.formUnion(mark)
                }
                rest = after
            case "[":
                if let (label, url, next) = link(in: rest) {
                    for run in Self.runs(in: label, isWhole: true) {
                        if run.formula != nil { runs.append(run) } else { add(run.text, style.union(run.style), link: url) }
                    }
                    rest = next
                } else if !isWhole, couldBecomeLink(rest) {
                    rest = ""
                } else {
                    add("[", style)
                    rest = rest.dropFirst()
                }
            default:
                let end = rest.firstIndex { "\\`*[$".contains($0) } ?? rest.endIndex
                if end == rest.startIndex {
                    add(rest.prefix(1), style)
                    rest = rest.dropFirst()
                } else {
                    add(rest[..<end], style)
                    rest = rest[end...]
                }
            }
        }
        return runs
    }

    private static func link(in text: Substring) -> (Substring, URL?, Substring)? {
        guard let close = text.firstIndex(of: "]") else { return nil }
        let after = text[text.index(after: close)...]
        guard after.first == "(", let end = closing(after) else { return nil }
        let address = after[after.index(after: after.startIndex)..<end]
        let url = URL(string: String(address)).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil }
        return (text[text.index(after: text.startIndex)..<close], url, after[after.index(after: end)...])
    }

    private static func couldBecomeLink(_ text: Substring) -> Bool {
        guard text.count < 400 else { return false }
        guard let close = text.firstIndex(of: "]") else { return true }
        let after = text[text.index(after: close)...]
        return after.isEmpty || (after.first == "(" && closing(after) == nil)
    }

    /// Where the bracket that `text` starts with closes. Addresses may hold brackets too, as many of Wikipedia's do.
    private static func closing(_ text: Substring) -> Substring.Index? {
        var depth = 0
        return text.indices.first { index in
            if text[index] == "(" { depth += 1 }
            if text[index] == ")" { depth -= 1 }
            return depth == 0
        }
    }
}
