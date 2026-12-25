import Foundation

/// Steps that Selancar repeats on a site, without AI. A list that a person can read and change.
public struct Macro: Codable, Identifiable, Equatable, Sendable {
    public typealias ID = UUID

    public enum Trigger: String, Codable, CaseIterable, Sendable {
        case byHand, appears, opens
        /// Nobody clicked anything for it.
        public var isByItself: Bool { self != .byHand }
    }
    public enum Origin: Codable, Equatable, Sendable {
        case own, ai
        /// One that comes with Selancar.
        case ready(String)
    }
    /// Something that is asked for before it begins.
    public struct Blank: Codable, Equatable, Sendable {
        public var name: String
        /// What stands in it at first.
        public var usual: String
        public init(name: String, usual: String = "") { (self.name, self.usual) = (name, usual) }
    }

    public var id: ID
    public var name: String
    /// The only ones it works on, such as "youtube.com". Parts of them count as well.
    public var sites: [String]
    /// How the pages begin that it is for, such as "/watch". Empty for all of the site.
    public var path: String
    public var trigger: Trigger
    public var steps: [MacroStep]
    public var blanks: [Blank]
    public var origin: Origin
    /// Keys that start it, as `Shortcut` writes them.
    public var keys: String?

    public init(
        id: ID = ID(), name: String, sites: [String], path: String = "", trigger: Trigger = .byHand, steps: [MacroStep] = [],
        blanks: [Blank] = [], origin: Origin = .own
    ) {
        (self.id, self.name, self.sites, self.path) = (id, name, sites.map(Self.site), path)
        (self.trigger, self.steps, self.blanks, self.origin) = (trigger, steps, blanks, origin)
    }

    /// "https://WWW.Example.com/a" and "example.com" are the same site.
    public static func site(_ text: String) -> String { SiteName.of(text) ?? "" }

    public func covers(_ url: URL?) -> Bool { url.map { SiteName.isInside($0, sites) } ?? false }

    /// Covers the page, and the page is of the kind it is for.
    public func fits(_ url: URL?) -> Bool {
        guard covers(url) else { return false }
        return path.isEmpty || url?.path().hasPrefix(path) == true
    }

    /// What it waits for. Only one that starts when something appears waits.
    public var awaited: MacroTarget? {
        guard trigger == .appears else { return nil }
        return steps.first?.act.target
    }
    public var needsAI: Bool { steps.contains { if case .ask = $0.act { true } else { false } } }
    public var others: [ID] { steps.compactMap { if case .run(let id, _) = $0.act { id } else { nil } } }
}

public struct MacroStep: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var act: MacroAct
    public init(id: UUID = UUID(), _ act: MacroAct) { (self.id, self.act) = (id, act) }
}

public enum MacroAct: Codable, Equatable, Sendable {
    public enum Key: String, Codable, CaseIterable, Sendable { case enter, escape }
    public enum Way: String, Codable, CaseIterable, Sendable { case down, up, top, bottom }

    case click(MacroTarget)
    /// Text can hold blanks, such as "{Date}".
    case type(MacroTarget, text: String, sends: Bool)
    case choose(MacroTarget, option: String)
    case key(Key)
    case scroll(Way)
    case wait(MacroTarget)
    case pause(seconds: Double)
    case open(String)
    /// Closes a page that this run opened, never another one.
    case close
    /// Until the page is loaded again.
    case hide(MacroTarget)
    case copy(MacroTarget, into: String)
    /// AI gets the question and what the question names, and nothing else. Its answer is text.
    case ask(String, into: String)
    case run(Macro.ID, values: [String: String])
    /// What the whole macro gives back.
    case give(String)

    public var target: MacroTarget? {
        get {
            switch self {
            case .click(let target), .type(let target, _, _), .choose(let target, _), .wait(let target), .hide(let target),
                .copy(let target, _):
                target
            default: nil
            }
        }
        set {
            guard let newValue else { return }
            switch self {
            case .click: self = .click(newValue)
            case .type(_, let text, let sends): self = .type(newValue, text: text, sends: sends)
            case .choose(_, let option): self = .choose(newValue, option: option)
            case .wait: self = .wait(newValue)
            case .hide: self = .hide(newValue)
            case .copy(_, let name): self = .copy(newValue, into: name)
            default: break
            }
        }
    }
    public var blanksUsed: [String] { texts.flatMap(MacroText.names) }
    public var made: String? { makes }
    /// Text in it that can name blanks.
    var texts: [String] {
        switch self {
        case .type(_, let text, _), .choose(_, let text), .open(let text), .ask(let text, _), .give(let text): [text]
        case .run(_, let values): Array(values.values)
        default: []
        }
    }
    /// What a macro inside this one gave back.
    public static let result = "Result"
    /// A name for something that later steps can use.
    var makes: String? {
        switch self {
        case .copy(_, let name), .ask(_, let name): name
        case .run: Self.result
        default: nil
        }
    }
}

/// A thing on a page, described the way people find it: by what it is and what it says, then by what is around it.
public struct MacroTarget: Codable, Equatable, Sendable {
    /// As the page script names them, such as "button" or "textField".
    public var role: String
    /// What it can be called. A site in another language, or one that changed a word, has another name for the same thing.
    public var names: [String]
    /// The heading or the words around it.
    public var near: String
    /// Which one, when several on the page have the same name, from 0.
    public var place: Int

    public init(role: String, names: [String], near: String = "", place: Int = 0) {
        (self.role, self.names, self.near, self.place) = (role, names, near, place)
    }

    public var isEmpty: Bool { names.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } && near.isEmpty }
    /// The words a person knows it by.
    public var title: String { names.first { !$0.isEmpty }?.components(separatedBy: " | ").first ?? "" }
    var isField: Bool { ["textField", "textArea", "searchField", "select"].contains(role) }
}

extension MacroStep {
    /// The step as a sentence.
    public func words(names: (Macro.ID) -> String? = { _ in nil }) -> String { act.words(names: names) }
}

extension MacroAct {
    public func words(names: (Macro.ID) -> String? = { _ in nil }) -> String {
        switch self {
        case .click(let target): say("Press \(target.quoted)")
        case .type(let target, let text, false): say("Type “\(text)” into \(target.quoted)")
        case .type(let target, let text, true): say("Type “\(text)” into \(target.quoted) and press Return")
        case .choose(let target, let option): say("Choose “\(option)” in \(target.quoted)")
        case .key(.enter): say("Press the Return key")
        case .key(.escape): say("Press the Escape key")
        case .scroll(.down): say("Scroll down")
        case .scroll(.up): say("Scroll up")
        case .scroll(.top): say("Scroll to the top")
        case .scroll(.bottom): say("Scroll to the end")
        case .wait(let target): say("Wait until \(target.quoted) is there")
        case .pause(let seconds): say(Int(seconds.rounded(.up)), "Wait 1 second", "Wait \(seconds.formatted()) seconds")
        case .open(let address): say("Open \(address)")
        case .close: say("Close the page that it opened")
        case .hide(let target): say("Hide \(target.quoted)")
        case .copy(let target, let name): say("Copy \(target.quoted) as {\(name)}")
        case .ask(let question, let name): say("Ask AI “\(question)” and keep the answer as {\(name)}")
        case .run(let id, _): names(id).map { say("Run the macro “\($0)”") } ?? say("Run a macro that was removed")
        case .give(let text): say("Give back “\(text)”")
        }
    }
}

extension MacroTarget {
    var quoted: String { title.isEmpty ? say("what is beside “\(near.prefix(40))”") : "“\(title.prefix(80))”" }
}
