import Foundation

/// A formula, read from the way of TeX to write one. What Selancar does not know is no formula, and stays text.
public struct Formula: Equatable, Sendable {
    /// What a sign does, for the room around it.
    public enum Kind: Sendable { case ordinary, large, binary, relation, open, close, punctuation, inner }

    /// How big a part is set.
    public enum Size: Int, Sendable { case display, text, script, small }

    public enum Grid: Equatable, Sendable {
        case matrix
        case cases
        /// Pairs of columns that meet at a sign.
        case aligned
        case centered
        /// One of l, c and r for each column.
        case columns(String)
        case small
    }

    public indirect enum Part: Equatable, Sendable {
        case sign(String, Kind)
        case words(String)
        case row([Part])
        /// A sum or an integral.
        case large(String, hasLimits: Bool)
        /// Such as sin or lim.
        case name(String, hasLimits: Bool)
        case scripts(Part, below: Part?, above: Part?)
        case fraction(Part, Part, hasLine: Bool, size: Size?)
        case root(Part, degree: Part?)
        case fence(String, Part, String)
        /// A bracket of a size of its own, in parts of the size of letters.
        case bracket(String, Double, Kind)
        /// A line within a fence that gets its height.
        case middle(String)
        case grid([[Part]], Grid)
        /// A small sign over a letter.
        case accent(Part, String, isWide: Bool)
        /// A line, a brace or an arrow as wide as what it belongs to.
        case line(Part, String, isAbove: Bool)
        case stack(Part, above: Part?, below: Part?)
        case arrow(String, above: Part?, below: Part?)
        case space(Double)
        case sized(Part, Size)
        case boxed(Part)
        case struck(Part)
    }

    public enum Problem: Error, Equatable, Sendable {
        case unknown(String)
        case unfinished
        case tooLarge
    }

    /// Longer ones, deeper ones and those with more parts are not set.
    public static let longest = 4_000, deepest = 30, mostParts = 1_500

    public let source: String
    public let part: Part

    public init(reading source: String) throws(Problem) {
        self.source = source
        guard source.utf8.count <= Self.longest else { throw .tooLarge }
        var reader = FormulaReader(source)
        part = try reader.all()
    }

    /// What VoiceOver says.
    public var words: String { Self.words(part).split(separator: " ").joined(separator: " ") }

    private static func words(_ part: Part) -> String {
        switch part {
        case .sign(let sign, _): spoken[sign] ?? FormulaSigns.plain(sign)
        case .words(let text): text
        case .row(let parts): parts.map(words).joined(separator: " ")
        case .large(let sign, _): spoken[sign] ?? sign
        case .name(let name, _): name
        case .scripts(.large(let sign, _), let below, let above), .scripts(.name(let sign, _), let below, let above):
            [spoken[sign] ?? sign, below.map { "from \(words($0))" }, above.map { "to \(words($0))" }]
                .compactMap { $0 }.joined(separator: " ") + " of"
        case .scripts(let base, let below, let above): words(base) + (below.map { " sub \(words($0))" } ?? "") + power(above)
        case .fraction(let top, let bottom, let hasLine, _):
            isShort(top) && isShort(bottom)
                ? "\(words(top)) \(hasLine ? "over" : "choose") \(words(bottom))"
                : "fraction \(words(top)) over \(words(bottom)) end of fraction"
        case .root(let part, nil): "square root of \(words(part))" + (isShort(part) ? "" : " end of root")
        case .root(let part, let degree?): "root \(words(degree)) of \(words(part))" + (isShort(part) ? "" : " end of root")
        case .fence(let left, let part, let right): "\(spoken[left] ?? left) \(words(part)) \(spoken[right] ?? right)"
        case .bracket(let sign, _, _), .middle(let sign): spoken[sign] ?? sign
        case .grid(let rows, let grid):
            (grid == .matrix || grid == .small ? "matrix with \(rows.count) rows: " : "")
                + rows.map { $0.map(words).joined(separator: ", ") }.joined(separator: "; ")
        case .accent(let part, let sign, _), .line(let part, let sign, _): "\(words(part)) \(spoken[sign] ?? "")"
        case .stack(let part, let above, let below):
            [words(part), above.map { "with \(words($0)) above" }, below.map { "with \(words($0)) below" }]
                .compactMap { $0 }.joined(separator: " ")
        case .arrow(let sign, let above, let below):
            [spoken[sign] ?? "arrow", above.map(words), below.map(words)].compactMap { $0 }.joined(separator: " ")
        case .space: " "
        case .sized(let part, _), .boxed(let part): words(part)
        case .struck(let part): "crossed out \(words(part))"
        }
    }

    private static func power(_ part: Part?) -> String {
        guard let part else { return "" }
        let text = words(part).trimmingCharacters(in: .whitespaces)
        switch text {
        case "2": return " squared"
        case "3": return " cubed"
        case "prime", "prime prime", "degrees": return " \(text)"
        default: return " to the power of \(text)"
        }
    }

    private static func isShort(_ part: Part) -> Bool {
        switch part {
        case .sign, .words: true
        case .row(let parts):
            parts.count < 2 || parts.allSatisfy { if case .sign(let sign, _) = $0 { sign.allSatisfy(\.isNumber) } else { false } }
        default: false
        }
    }

    private static let spoken: [String: String] = [
        "−": "minus", "+": "plus", "=": "equals", "±": "plus or minus", "∓": "minus or plus", "×": "times", "⋅": "times",
        "÷": "divided by", "/": "over", "≠": "is not", "≤": "is at most", "≥": "is at least", "<": "is less than",
        ">": "is greater than", "≈": "is about", "≡": "is equivalent to", "∼": "is like", "∝": "is proportional to",
        "∈": "in", "∉": "not in", "⊂": "is a subset of", "⊆": "is a subset of or equals", "∪": "union",
        "∩": "intersected with", "∅": "empty set", "∞": "infinity", "→": "to", "↦": "maps to", "⇒": "implies",
        "⟹": "implies", "⇔": "exactly when", "⟺": "exactly when", "∀": "for all", "∃": "there is", "¬": "not",
        "∧": "and", "∨": "or", "∂": "partial", "∇": "nabla", "∑": "sum", "∏": "product", "∫": "integral",
        "∬": "double integral", "∭": "triple integral", "∮": "contour integral", "⋃": "union", "⋂": "intersection",
        "′": "prime", "∘": "degrees", "…": "and so on", "⋯": "and so on", "(": "(", ")": ")", "|": "bar", "‖": "norm", "": "",
        "\u{302}": "hat", "\u{303}": "tilde", "\u{304}": "bar", "\u{305}": "bar", "\u{307}": "dot", "\u{308}": "double dot",
        "\u{20D7}": "vector", "\u{332}": "underlined", "⏞": "", "⏟": "",
    ]
}
