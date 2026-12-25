import Foundation
import SelancarAI
import SelancarCore

/// Someone who can answer: an AI app with one of its logins, or an API.
nonisolated struct AISource: Codable, Identifiable, Equatable, Sendable {
    struct Model: Codable, Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var efforts: [String] = []
        /// How long it thinks when nobody chose. Nil when its AI does not say.
        var defaultEffort: String?
        var fast = false
        var readsPictures = false
        var canAct = true
        /// What its AI uses for this login until the person picks one.
        var isDefault = false
        /// Behind More models.
        var isOlder = false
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
    /// Nil when nobody has looked since an older Selancar.
    var isInstalled: Bool?
    var isReady = false
    /// One line on how to fix it.
    var problem: String?
    /// What one press can do about it. Nil for everything else.
    enum Trouble: String, Codable, Sendable { case signedOut, notAvailable, needsOpenCode }
    var trouble: Trouble?
    /// Where its words go: "On this Mac".
    var place: String?
    var models: [Model] = []
    var usage: [Usage] = []
    var isUsedUp = false

    enum Way: String, Codable, Sendable { case signIn, key, off }
    /// How the person uses it. Nil, as an older Selancar remembered it, is with its login.
    var way: Way?
    /// There is a key, whether it is used or not.
    var hasKey: Bool?

    var isOff: Bool { way == .off }
    var isByKey: Bool { way == .key }
    /// Its program is not on this Mac, and nothing else does its work.
    var isMissing: Bool { isInstalled == false && !isReady }
    var id: String { provider.rawValue + (connection.map { ":\($0)" } ?? "") }
    var kind: AiKind { AIModels.kind(of: provider) }

    var defaultModel: Model? { models.first(where: \.isDefault) }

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
        case .grokBuild: .grokBuild
        case .antigravity: .antigravity
        case .muse: .muse
        case .other, .demo: .api
        }
    }

    static func provider(of kind: AiKind) -> AIProvider {
        switch kind {
        case .claudeCode: .claude
        case .codex: .codex
        case .openCode: .openCode
        case .grokBuild: .grokBuild
        case .antigravity: .antigravity
        case .muse: .muse
        case .api: .other
        }
    }

    /// The model a person picked. An older Selancar also saved "default", which nobody picked.
    static func picked(in choice: AiChoice) -> String? {
        choice.kind != .api && choice.model == "default" ? nil : choice.model
    }

    /// "Claude · Haiku", without asking anyone.
    static func name(of choice: AiChoice) -> String {
        let name = provider(of: choice.kind).title
        guard let model = picked(in: choice) else { return name }
        let short = readable(model)
        return choice.kind == .api ? short : "\(name) · \(short)"
    }

    /// "opus" is "Opus" and "claude-opus-5-6" is "Opus 5.6", for a model that is in no list.
    static func readable(_ id: String) -> String {
        let id = id.split(separator: "/").last.map(String.init) ?? id
        if !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isLowercase }) { return id.capitalized }
        guard id.hasPrefix("claude-") else { return id }
        let parts = id.dropFirst(7).split(separator: "-").filter { $0.count != 8 || Int($0) == nil }
        return parts.indices.reduce(into: "") { name, index in
            let joins = index > 0 && Int(parts[index]) != nil && Int(parts[index - 1]) != nil
            name += (name.isEmpty ? "" : joins ? "." : " ") + parts[index].prefix(1).uppercased() + parts[index].dropFirst()
        }
    }

    static func effortTitle(_ effort: String) -> String {
        switch effort.lowercased() {
        case "xhigh": say("Very high")
        case "none": say("None")
        case "minimal": say("Minimal")
        case "low": say("Low")
        case "medium": say("Medium")
        case "high": say("High")
        case "max": say("Max")
        default: effort.prefix(1).uppercased() + effort.dropFirst()
        }
    }
}

// What was remembered by an older Selancar does not have everything yet.
nonisolated extension AISource.Model {
    init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        id = try saved.decode(String.self, forKey: .id)
        name = try saved.decode(String.self, forKey: .name)
        efforts = try saved.decodeIfPresent([String].self, forKey: .efforts) ?? []
        defaultEffort = try saved.decodeIfPresent(String.self, forKey: .defaultEffort)
        fast = try saved.decodeIfPresent(Bool.self, forKey: .fast) ?? false
        readsPictures = try saved.decodeIfPresent(Bool.self, forKey: .readsPictures) ?? false
        canAct = try saved.decodeIfPresent(Bool.self, forKey: .canAct) ?? true
        isDefault = try saved.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        isOlder = try saved.decodeIfPresent(Bool.self, forKey: .isOlder) ?? false
    }
}
