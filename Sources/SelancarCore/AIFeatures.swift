/// The parts of AI that can be turned off. Routines and connectors join when they exist (Stage 4B).
public enum AIFeature: String, CaseIterable, Codable, Sendable, Identifiable {
    case chat, browsing, writing, tidy
    public var id: Self { self }

    public var title: String {
        switch self {
        case .chat: "AI chat"
        case .browsing: "AI browsing"
        case .writing: "Writing help"
        case .tidy: "Tidy tabs"
        }
    }

    public var summary: String {
        switch self {
        case .chat: "Ask in the bar or beside a page"
        case .browsing: "Lets chat open pages and work on them"
        case .writing: "Explain or rewrite selected text"
        case .tidy: "Group loose tabs by topic"
        }
    }

    /// What it cannot work without.
    public var needs: AIFeature? { self == .browsing ? .chat : nil }

    /// False while the switch is only remembered for a later stage.
    public var isBuilt: Bool { self == .chat || self == .browsing }
}

/// Decides which AI is on. Every AI item in the interface asks this and nothing else.
public struct AIFeatures: Equatable, Sendable {
    /// What the person chose. A part that needs another one keeps its own choice while that one is off.
    public private(set) var chosen: Set<AIFeature>

    public init(_ chosen: Set<AIFeature>) { self.chosen = chosen }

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
