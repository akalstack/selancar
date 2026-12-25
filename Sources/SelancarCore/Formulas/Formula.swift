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
            switch (spoken[sign] ?? sign, below.map(words), above.map(words)) {
            case (let sign, let low?, let high?): say("\(sign) from \(low) to \(high) of")
            case (let sign, let low?, nil): say("\(sign) from \(low) of")
            case (let sign, nil, let high?): say("\(sign) to \(high) of")
            case (let sign, nil, nil): say("\(sign) of")
            }
        case .scripts(let base, let below, let above):
            power(above, of: below.map { say("\(words(base)) sub \(words($0))") } ?? words(base))
        case .fraction(let top, let bottom, let hasLine, _):
            isShort(top) && isShort(bottom)
                ? hasLine ? say("\(words(top)) over \(words(bottom))") : say("\(words(top)) choose \(words(bottom))")
                : say("fraction \(words(top)) over \(words(bottom)) end of fraction")
        case .root(let part, nil):
            isShort(part) ? say("square root of \(words(part))") : say("square root of \(words(part)) end of root")
        case .root(let part, let degree?):
            isShort(part)
                ? say("root \(words(degree)) of \(words(part))") : say("root \(words(degree)) of \(words(part)) end of root")
        case .fence(let left, let part, let right): "\(spoken[left] ?? left) \(words(part)) \(spoken[right] ?? right)"
        case .bracket(let sign, _, _), .middle(let sign): spoken[sign] ?? sign
        case .grid(let rows, let grid):
            (grid == .matrix || grid == .small ? say("matrix with \(rows.count) rows:") + " " : "")
                + rows.map { $0.map(words).joined(separator: ", ") }.joined(separator: "; ")
        case .accent(let part, let sign, _), .line(let part, let sign, _): "\(words(part)) \(spoken[sign] ?? "")"
        case .stack(let part, let above, let below):
            [words(part), above.map { say("with \(words($0)) above") }, below.map { say("with \(words($0)) below") }]
                .compactMap { $0 }.joined(separator: " ")
        case .arrow(let sign, let above, let below):
            [spoken[sign] ?? say("arrow"), above.map(words), below.map(words)].compactMap { $0 }.joined(separator: " ")
        case .space: " "
        case .sized(let part, _), .boxed(let part): words(part)
        case .struck(let part): say("crossed out \(words(part))")
        }
    }

    private static func power(_ part: Part?, of base: String) -> String {
        guard let part else { return base }
        let text = words(part).trimmingCharacters(in: .whitespaces)
        switch text {
        case "2": return say("\(base) squared")
        case "3": return say("\(base) cubed")
        case say("prime"), "\(say("prime")) \(say("prime"))", say("degrees"): return "\(base) \(text)"
        default: return say("\(base) to the power of \(text)")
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
        "−": say("minus"), "+": say("plus"), "=": say("equals"), "±": say("plus or minus"), "∓": say("minus or plus"),
        "×": say("times"), "⋅": say("times"),
        "÷": say("divided by"), "/": say("over", meaning: "divided by"), "≠": say("is not"), "≤": say("is at most"),
        "≥": say("is at least"), "<": say("is less than"),
        ">": say("is greater than"), "≈": say("is about"), "≡": say("is equivalent to"), "∼": say("is like"),
        "∝": say("is proportional to"),
        "∈": say("in", meaning: "is a member of"), "∉": say("not in"), "⊂": say("is a subset of"),
        "⊆": say("is a subset of or equals"), "∪": say("union"),
        "∩": say("intersected with"), "∅": say("empty set"), "∞": say("infinity"), "→": say("to", meaning: "goes towards"),
        "↦": say("maps to"), "⇒": say("implies"),
        "⟹": say("implies"), "⇔": say("exactly when"), "⟺": say("exactly when"), "∀": say("for all"), "∃": say("there is"),
        "¬": say("not"),
        "∧": say("and"), "∨": say("or"), "∂": say("partial"), "∇": say("nabla"), "∑": say("sum"), "∏": say("product"),
        "∫": say("integral"),
        "∬": say("double integral"), "∭": say("triple integral"), "∮": say("contour integral"), "⋃": say("union"),
        "⋂": say("intersection"),
        "′": say("prime"), "∘": say("degrees"), "…": say("and so on"), "⋯": say("and so on"), "(": "(", ")": ")", "|": say("bar"),
        "‖": say("norm"), "": "",
        "\u{302}": say("hat"), "\u{303}": say("tilde"), "\u{304}": say("bar"), "\u{305}": say("bar"), "\u{307}": say("dot"),
        "\u{308}": say("double dot"),
        "\u{20D7}": say("vector"), "\u{332}": say("underlined"), "⏞": "", "⏟": "",
    ]
}
