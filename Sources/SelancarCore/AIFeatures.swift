/// The parts of AI that can be turned off.
public enum AIFeature: String, CaseIterable, Codable, Sendable, Identifiable {
    case chat, suggestions, browsing, writing, tidy, memory, connectors, routines
    public var id: Self { self }

    public var title: String {
        switch self {
        case .chat: say("AI chat")
        case .suggestions: say("Suggestions")
        case .browsing: say("AI browsing")
        case .writing: say("Writing help")
        case .tidy: say("Tidy tabs")
        case .memory: say("Memory")
        case .connectors: say("Connectors")
        case .routines: say("Routines")
        }
    }

    public var summary: String {
        switch self {
        case .chat: say("Ask in the bar or beside a page")
        case .suggestions: say("Skills and a question for the page, above the input")
        case .browsing: say("Let chat open pages and work on them")
        case .writing: say("Explain or rewrite selected text")
        case .tidy: say("Group loose tabs by topic")
        case .memory: say("Remember what you tell it, for later chats")
        case .connectors: say("Let chats use other apps you add")
        case .routines: say("Tasks AI does by itself at the times you set")
        }
    }

    /// What it cannot work without.
    public var needs: AIFeature? { self == .tidy || self == .chat ? nil : .chat }
}

/// Decides which AI is on. Every AI item in the interface asks this and nothing else.
public struct AIFeatures: Equatable, Sendable {
    /// What the person chose. A part that needs another one keeps its own choice while that one is off.
    public private(set) var chosen: Set<AIFeature>

    public init(_ chosen: Set<AIFeature>) { self.chosen = chosen }

    /// What was saved, and which parts existed then. A part that is new is on like the others were, and stays off
    /// for a person who turned all of AI off.
    public init(saved: [String], known: [String]) {
        chosen = Set(saved.compactMap(AIFeature.init))
        if !chosen.isEmpty { chosen.formUnion(AIFeature.allCases.filter { !known.contains($0.rawValue) }) }
    }

    public static let all = AIFeatures(Set(AIFeature.allCases))
    public static let none = AIFeatures([])

    public func isOn(_ feature: AIFeature) -> Bool {
        chosen.contains(feature) && (feature.needs.map(isOn) ?? true)
    }

    public var isAllOff: Bool { !AIFeature.allCases.contains(where: isOn) }

    public mutating func set(_ feature: AIFeature, _ isOn: Bool) {
        if isOn { chosen.insert(feature) } else { chosen.remove(feature) }
    }
}
