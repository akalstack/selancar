import Foundation

/// What holds for every macro, wherever it comes from.
public enum MacroRules {
    public static let mostSteps = 60
    public static let mostNames = 12
    public static let mostText = 2000
    public static let mostSites = 12
    /// A macro in a macro in a macro.
    public static let depth = 3
    /// Of one run, with the macros in it.
    public static let mostDone = 200
    public static let longest: Duration = .seconds(300)

    public enum Problem: Error, Equatable, Sendable {
        case name, site, steps, tooLong
        /// A step has nothing to work with.
        case target(Int)
        /// A step opens a page of a site that the macro does not name.
        case leaves(Int, String)
        /// A blank that nothing fills in.
        case blank(Int, String)
        /// Runs itself, or too many inside each other.
        case circle
        case waitsForNothing
        /// Would have to ask before each run.
        case asksByItself
        /// It would use the person's plan while nobody looks.
        case thinksByItself

        public var text: String {
            switch self {
            case .name: say("Give it a name.")
            case .site: say("Say on which site it works, such as example.com.")
            case .steps: say("Add a step.")
            case .tooLong: say("This is too long for one macro. Make two, and let one run the other.")
            case .target(let step): say("Step \(step + 1) does not say what it means on the page.")
            case .leaves(let step, let site): say("Step \(step + 1) opens \(site). Add this site, or change the step.")
            case .blank(let step, let name): say("Step \(step + 1) uses {\(name)}, which nothing fills in.")
            case .circle: say("It runs itself, or too many macros run inside each other.")
            case .waitsForNothing:
                say("It starts when something appears, so its first step has to press, hide or copy something.")
            case .asksByItself: say("It asks for something before it runs, so it can only be started by hand.")
            case .thinksByItself: say("A macro with an Ask AI step only starts when you, AI or a routine starts it.")
            }
        }
    }

    /// - Parameter other: The macros that this one runs.
    public static func problem(of macro: Macro, other: (Macro.ID) -> Macro?) -> Problem? {
        if macro.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .name }
        if macro.sites.isEmpty || macro.sites.contains("") { return .site }
        if macro.steps.isEmpty { return .steps }
        if macro.steps.count > mostSteps || macro.sites.count > mostSites || macro.blanks.count > mostNames { return .tooLong }
        if macro.trigger.isByItself, macro.blanks.contains(where: { $0.usual.isEmpty }) { return .asksByItself }
        if macro.trigger.isByItself, macro.needsAI { return .thinksByItself }
        if macro.trigger == .appears, macro.awaited?.isEmpty != false { return .waitsForNothing }
        var known = Set(macro.blanks.map(\.name))
        for (index, step) in macro.steps.enumerated() {
            if let target = step.act.target, target.isEmpty { return .target(index) }
            if step.act.target.map({ $0.names.count > mostNames }) == true { return .tooLong }
            for text in step.act.texts {
                if text.count > mostText { return .tooLong }
                if let name = MacroText.names(in: text).first(where: { !known.contains($0) }) { return .blank(index, name) }
            }
            if case .open(let address) = step.act {
                // What stands in for a blank must not decide where it goes.
                guard let page = MacroText.site(of: address) else { return .target(index) }
                if !macro.covers(page) { return .leaves(index, page.siteName) }
            }
            if let name = step.act.makes { known.insert(name) }
        }
        return isDeep(macro, 1, other) ? .circle : nil
    }

    private static func isDeep(_ macro: Macro, _ level: Int, _ other: (Macro.ID) -> Macro?) -> Bool {
        macro.others.contains { id in level >= depth || other(id).map { isDeep($0, level + 1, other) } == true }
    }
}

/// Text with blanks, such as "Report for {Month}".
public enum MacroText {
    private static var blank: Regex<(Substring, Substring)> { /\{([^{}\n]{1,40})\}/ }

    public static func names(in text: String) -> [String] { text.matches(of: blank).map { String($0.1) } }

    /// Braces mean a blank, and nobody who types them on a page means one.
    static func plain(_ text: String) -> String {
        String(text.replacing("{", with: "(").replacing("}", with: ")").prefix(MacroRules.mostText))
    }

    public static func fill(_ text: String, _ values: [String: String]) -> String {
        text.replacing(blank) { values[String($0.1)] ?? String($0.0) }
    }

    /// Nothing that is filled in can lead elsewhere or add a part to the address.
    public static func address(_ text: String, _ values: [String: String]) -> URL? {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let filled = text.replacing(blank) { found in
            values[String(found.1)]?.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
        }
        guard let url = URL(string: filled), let site = site(of: text), url.scheme == site.scheme, url.host() == site.host(),
            url.port == site.port, url.user() == nil, url.password() == nil
        else { return nil }
        return url
    }

    /// The site of an address, when no blank is in that part of it.
    static func site(of address: String) -> URL? {
        guard let match = address.wholeMatch(of: /((?i:https?):\/\/[^\/?#{}@\s]+)(?:[\/?#].*)?/),
            let url = URL(string: match.1.lowercased() + "/"), url.host() != nil
        else { return nil }
        return url
    }
}

/// Keeps macros that start by themselves from running wild on a page.
public struct MacroPace: Equatable, Sendable {
    public static let mostInAMinute = 4
    public static let mostTogether = 8
    public static let mostFailures = 3

    private var runs: [(id: Macro.ID, at: Date)] = []
    private var failures: [Macro.ID: Int] = [:]

    public init() {}

    public static func == (a: Self, b: Self) -> Bool {
        a.failures == b.failures && a.runs.elementsEqual(b.runs) { $0 == $1 }
    }

    public enum Answer: Equatable, Sendable {
        case go
        /// Until enough time went by.
        case later(TimeInterval)
        /// Not on this page any more.
        case never
    }

    public mutating func mayRun(_ id: Macro.ID, now: Date) -> Answer {
        if failures[id, default: 0] >= Self.mostFailures { return .never }
        runs.removeAll { now.timeIntervalSince($0.at) >= 60 }
        let mine = runs.filter { $0.id == id }
        let first = mine.count >= Self.mostInAMinute ? mine.first : runs.count >= Self.mostTogether ? runs.first : nil
        if let first { return .later(60 - now.timeIntervalSince(first.at)) }
        runs.append((id, now))
        return .go
    }

    /// - Returns: True when it stops for this page because of that.
    public mutating func ended(_ id: Macro.ID, well: Bool) -> Bool {
        guard !well else {
            failures[id] = nil
            return false
        }
        failures[id, default: 0] += 1
        return failures[id] == Self.mostFailures
    }
}
