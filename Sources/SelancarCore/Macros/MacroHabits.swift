import Foundation

/// Notices that AI did the same steps again and again. It keeps marks that nobody can read back: no words, names or
/// addresses. They never leave this Mac.
public struct MacroHabits: Codable, Equatable, Sendable {
    public static let enough = 3
    public static let fewest = 3
    static let most = 60

    /// One step as it was done.
    public struct Did: Equatable, Sendable {
        public var act: MacroAct
        public var site: String
        public var isPersonal: Bool
        public init(_ act: MacroAct, on site: String, isPersonal: Bool = false) {
            (self.act, self.site, self.isPersonal) = (act, site, isPersonal)
        }
    }

    private struct Seen: Codable, Equatable, Sendable {
        var shape: String
        var texts: [String?]
        /// Which texts were not the same each time.
        var differs: Set<Int> = []
        var times = 1
        /// It was offered, and is not again.
        var isOver = false
    }
    /// So the marks of one profile say nothing about those of another.
    private let salt: String
    private var seen: [Seen] = []

    public init() { salt = UUID().uuidString }

    /// A task that is over.
    /// - Returns: The macro it could be, once it was done often enough.
    public mutating func add(_ steps: [Did], named name: String) -> Macro? {
        let steps = Self.tidy(steps)
        guard (Self.fewest...MacroRules.mostSteps).contains(steps.count) else { return nil }
        let shape = mark(steps.map(Self.shape).joined(separator: "\n")), texts = steps.map { Self.text($0.act).map(mark) }
        var one = Seen(shape: shape, texts: texts)
        if let index = seen.firstIndex(where: { $0.shape == shape }) {
            one = seen.remove(at: index)
            one.times += 1
            for (place, pair) in zip(one.texts, texts).enumerated() where pair.0 != pair.1 { one.differs.insert(place) }
        }
        seen.append(one)
        if seen.count > Self.most { seen.removeFirst() }
        guard one.times >= Self.enough, !one.isOver else { return nil }
        return Self.macro(steps, one.differs, name)
    }

    /// It was offered, whatever the person said to it.
    public mutating func end(_ steps: [Did]) {
        let shape = mark(Self.tidy(steps).map(Self.shape).joined(separator: "\n"))
        for index in seen.indices where seen[index].shape == shape { seen[index].isOver = true }
    }

    private func mark(_ text: String) -> String { (salt + text).fingerprint }

    /// Typing again into the same field, or opening the page that is there already, is one step.
    private static func tidy(_ steps: [Did]) -> [Did] {
        steps.reduce(into: []) { all, step in
            if case .type(let target, _, _) = step.act, case .type(target, _, _)? = all.last?.act { all.removeLast() }
            if all.last != step || !step.act.isOpening { all.append(step) }
        }
    }

    private static func shape(_ step: Did) -> String {
        let target = step.act.target.map { "\($0.role) \($0.names.first ?? $0.near)" } ?? ""
        return switch step.act {
        case .click: "click \(step.site) \(target)"
        case .type(_, _, let sends): "type \(step.site) \(target) \(sends)"
        case .choose: "choose \(step.site) \(target)"
        case .open(let address): "open \(address.prefix { $0 != "?" && $0 != "#" })"
        case .key(let key): "key \(key)"
        default: "other"
        }
    }

    private static func text(_ act: MacroAct) -> String? {
        switch act {
        case .type(_, let text, _), .choose(_, let text), .open(let text): text
        default: nil
        }
    }

    /// Steps that the person picked, as one macro. Nil when no macro could do them.
    public static func macro(_ steps: [Did], named name: String) -> Macro? {
        let steps = tidy(steps)
        guard (fewest...MacroRules.mostSteps).contains(steps.count) else { return nil }
        return macro(steps, [], name)
    }

    private static func macro(_ steps: [Did], _ differs: Set<Int>, _ name: String) -> Macro? {
        var macro = Macro(name: String(name.prefix(80)), sites: [], origin: .ai)
        for (index, step) in steps.enumerated() {
            if !step.site.isEmpty, !macro.sites.contains(step.site) { macro.sites.append(step.site) }
            var act = step.act
            let changes = differs.contains(index) || step.isPersonal
            switch act {
            case .open(let address): if changes { act = .open(String(address.prefix { $0 != "?" && $0 != "#" })) }
            case .type(let target, let text, let sends):
                act = .type(target, text: changes ? blank(target, &macro) : MacroText.plain(text), sends: sends)
            case .choose(let target, let option):
                act = .choose(target, option: changes ? blank(target, &macro) : MacroText.plain(option))
            default: break
            }
            macro.steps.append(MacroStep(act))
        }
        return MacroRules.problem(of: macro) { _ in nil } == nil ? macro : nil
    }

    private static func blank(_ target: MacroTarget, _ macro: inout Macro) -> String {
        let title = MacroMaker.blank(target.title)
        var name = title, number = 2
        while macro.blanks.contains(where: { $0.name == name }) {
            name = "\(title.prefix(36)) \(number)"
            number += 1
        }
        macro.blanks.append(.init(name: name))
        return "{\(name)}"
    }
}

extension MacroAct {
    fileprivate var isOpening: Bool { if case .open = self { true } else { false } }
}
