import Foundation

/// Turns what a person did on a page into a list of steps.
public struct MacroMaker: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case click, type, choose, enter, escape }
    public enum Privacy: Sendable { case plain, personal, secret }

    public struct Event: Sendable {
        public var kind: Kind
        /// The same thing on the page has the same number.
        public var thing: UInt64
        public var target: MacroTarget?
        public var text: String
        public var privacy: Privacy
        public init(kind: Kind, thing: UInt64 = 0, target: MacroTarget? = nil, text: String = "", privacy: Privacy = .plain) {
            (self.kind, self.thing, self.target, self.text, self.privacy) = (kind, thing, target, text, privacy)
        }
    }

    public private(set) var steps: [MacroStep] = []
    public private(set) var blanks: [Macro.Blank] = []
    public private(set) var sites: [String] = []
    /// Something private was typed. It is in none of the steps.
    public private(set) var leftSomethingOut = false
    private var things: [UInt64] = []
    private let start: URL

    public init(on start: URL) {
        self.start = start
        sites = [Macro.site(start.absoluteString)]
    }

    public mutating func add(_ event: Event) {
        guard steps.count < MacroRules.mostSteps else { return }
        switch event.kind {
        case .escape: put(.key(.escape), 0)
        case .enter:
            if case .type(let target, let text, _)? = steps.last?.act, things.last == event.thing {
                steps[steps.count - 1].act = .type(target, text: text, sends: true)
            } else if event.privacy != .secret {
                put(.key(.enter), 0)
            }
        case .click: if let target = event.target, !target.isEmpty { put(.click(target), event.thing) }
        case .choose:
            if let target = event.target, !target.isEmpty { put(.choose(target, option: Self.plain(event.text)), event.thing) }
        case .type:
            guard let target = event.target, !target.isEmpty else { return }
            // Neither the words nor that there were some.
            guard event.privacy != .secret else {
                leftSomethingOut = true
                return
            }
            let isAgain = things.last == event.thing && steps.last?.act.target != nil
            var text = Self.plain(event.text)
            if event.privacy == .personal {
                let name = blankName(for: target)
                if !blanks.contains(where: { $0.name == name }) { blanks.append(Macro.Blank(name: name)) }
                text = "{\(name)}"
            }
            let act = MacroAct.type(target, text: text, sends: false)
            if isAgain, case .type? = steps.last?.act { steps[steps.count - 1].act = act } else { put(act, event.thing) }
        }
    }

    /// The page went on to another one.
    /// - Parameter isByHand: The person typed the address, and no step led there.
    public mutating func arrived(at url: URL, isByHand: Bool) {
        let site = Macro.site(url.absoluteString)
        guard !site.isEmpty else { return }
        if !SiteName.isInside(url, sites), sites.count < MacroRules.mostSites { sites.append(site) }
        // What stands behind "?" is often about the person or this visit.
        if isByHand, steps.count < MacroRules.mostSteps, let plain = Self.short(url) { put(.open(plain), 0) }
    }

    public mutating func removeLast() {
        guard !steps.isEmpty else { return }
        steps.removeLast()
        things.removeLast()
    }

    public func macro() -> Macro {
        Macro(
            name: "", sites: sites, steps: steps,
            blanks: blanks.filter { blank in
                steps.contains { $0.act.texts.contains { MacroText.names(in: $0).contains(blank.name) } }
            })
    }

    private mutating func put(_ act: MacroAct, _ thing: UInt64) {
        steps.append(MacroStep(act))
        things.append(thing)
    }

    /// Two fields can have the same name, and mean the same then.
    private func blankName(for target: MacroTarget) -> String { Self.blank(target.title) }

    public static func blank(_ title: String) -> String {
        let name = title.filter { !"{}\n".contains($0) }.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        return name.isEmpty ? "Text" : String(name.prefix(40))
    }

    /// Braces mean a blank, and nobody who types them on a page means one.
    private static func plain(_ text: String) -> String {
        String(text.replacing("{", with: "(").replacing("}", with: ")").prefix(MacroRules.mostText))
    }

    private static func short(_ url: URL) -> String? {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        parts?.fragment = nil
        parts?.user = nil
        parts?.password = nil
        return parts?.string
    }
}
