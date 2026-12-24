import Foundation

/// Finds formulas among words. An amount of money is none, and while a line arrives the answer is the same as later.
enum FormulaFinder {
    enum Found {
        /// The formula and what follows.
        case formula(String, Substring)
        /// It may still become one.
        case maybe
        case none
    }

    /// Longer ones do not stand within a line.
    static let longest = 400

    /// Whether a formula begins here. `text` begins with a dollar sign or a backslash.
    static func find(in text: Substring, after before: Character?, isWhole: Bool) -> Found {
        let open =
            text.hasPrefix("$$")
            ? "$$" : text.hasPrefix("$") ? "$" : text.hasPrefix("\\(") ? "\\(" : text.hasPrefix("\\[") ? "\\[" : ""
        guard !open.isEmpty else { return .none }
        let isMoney = open == "$"
        if isMoney {
            if let before, before.isLetter || before.isNumber { return .none }
            if text.count == 1 { return isWhole ? .none : .maybe }
            if text.dropFirst().first?.isWhitespace == true { return .none }
        }
        let close = open == "\\(" ? "\\)" : open == "\\[" ? "\\]" : open
        let start = text.index(text.startIndex, offsetBy: open.count)
        var place = start, count = 0
        while place < text.endIndex {
            guard count <= longest else { return .none }
            let rest = text[place...]
            if rest.hasPrefix(close) {
                let inside = text[start..<place], after = rest.dropFirst(close.count)
                if inside.allSatisfy(\.isWhitespace) || isProse(inside) { return .none }
                // A note such as [1], written so that it is no link.
                if open == "\\[", inside.allSatisfy(\.isNumber) { return .none }
                if isMoney {
                    if inside.last?.isWhitespace == true { return .none }
                    if after.isEmpty, !isWhole { return .maybe }
                    if let next = after.first, next.isLetter || next.isNumber { return .none }
                }
                return .formula(String(inside).trimmingCharacters(in: .whitespaces), after)
            }
            // A sign after a backslash is not the end.
            let step = text[place] == "\\" ? min(2, rest.count) : 1
            place = text.index(place, offsetBy: step)
            count += step
        }
        return isWhole || isProse(text[start...]) ? .none : .maybe
    }

    /// Two words in a row before any sign of a formula are a sentence. What is true for the beginning stays true.
    private static func isProse(_ text: Substring) -> Bool {
        let begin = text.prefix { (sign: Character) in !"\\^_={}<>+".contains(sign) }
        let words = begin.split(whereSeparator: \.isWhitespace)
        // The last word may not be complete.
        let isCut = begin.endIndex == text.endIndex || begin.last?.isWhitespace != true
        let complete = isCut ? words.dropLast() : words[...]
        return complete.contains { word in word.filter(\.isLetter).count > 1 }
    }

    // MARK: Whole lines

    /// What ends a formula that stands alone, when a line begins one.
    static func end(for text: Substring) -> String? {
        if text.hasPrefix("$$") { return "$$" }
        if text.hasPrefix("\\[") { return "\\]" }
        guard text.hasPrefix("\\begin{"), let brace = text.firstIndex(of: "}") else { return nil }
        let name = text[text.index(text.startIndex, offsetBy: 7)..<brace]
        return FormulaReader.environments.contains(String(name.filter { $0 != "*" })) ? "\\end{\(name)}" : nil
    }

    /// Cuts a table's row at its lines, but not within a formula.
    static func cells(_ text: Substring) -> [Substring] {
        var cells: [Substring] = [], start = text.startIndex, place = start
        while place < text.endIndex {
            let character = text[place]
            if character == "|" {
                cells.append(text[start..<place])
                start = text.index(after: place)
            } else if character == "$" || character == "\\" {
                let before = place > text.startIndex ? text[text.index(before: place)] : nil
                if case .formula(_, let rest) = find(in: text[place...], after: before, isWhole: true) {
                    place = rest.startIndex
                    continue
                }
            }
            place = text.index(after: place)
        }
        return cells + [text[start...]]
    }
}
