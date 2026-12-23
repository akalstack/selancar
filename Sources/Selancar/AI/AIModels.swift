import Foundation
import SelancarAI
import SelancarCore

/// Someone who can answer: an AI app with one of its logins, or an API.
nonisolated struct AISource: Codable, Identifiable, Equatable, Sendable {
    struct Model: Codable, Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var efforts: [String] = []
        var fast = false
        var readsPictures = false
        var canAct = true
    }

    struct Usage: Codable, Equatable, Sendable {
        var name: String
        var percent: Double
        var resetsAt: Date?
    }

    var provider: AIProvider
    /// An extra login, or an API that was added.
    var connection: String?
    var name: String
    var version: String?
    var isReady = false
    /// One line on how to fix it.
    var problem: String?
    /// Where its words go: "On this Mac".
    var place: String?
    var models: [Model] = []
    var usage: [Usage] = []
    var isUsedUp = false

    var id: String { provider.rawValue + (connection.map { ":\($0)" } ?? "") }
    var kind: AiKind { AIModels.kind(of: provider) }

    /// The names the core uses are short already, but they repeat the name of the AI.
    func title(of model: Model) -> String {
        model.name.hasPrefix(name + " ") ? String(model.name.dropFirst(name.count + 1)) : model.name
    }
}

nonisolated enum AIModels {
    static func kind(of provider: AIProvider) -> AiKind {
        switch provider {
        case .claude: .claudeCode
        case .codex: .codex
        case .openCode: .openCode
        case .other, .demo: .api
        }
    }

    static func provider(of kind: AiKind) -> AIProvider {
        switch kind {
        case .claudeCode: .claude
        case .codex: .codex
        case .openCode: .openCode
        case .api: .other
        }
    }

    /// "Claude · Haiku", without asking anyone.
    static func name(of choice: AiChoice) -> String {
        let name = provider(of: choice.kind).title
        guard let model = choice.model else { return name }
        let short = model.split(separator: "/").last.map(String.init) ?? model
        return choice.kind == .api ? short : "\(name) · \(short)"
    }

    static func effortTitle(_ effort: String) -> String {
        switch effort.lowercased() {
        case "xhigh": "Very high"
        case "none": "None"
        default: effort.prefix(1).uppercased() + effort.dropFirst()
        }
    }
}
