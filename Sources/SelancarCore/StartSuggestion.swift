import Foundation

/// What the new tab offers below its input. Made on this Mac with simple rules, from open tabs and recent chats.
/// Nothing is sent to AI until one is chosen.
public struct StartSuggestion: Equatable, Sendable, Identifiable {
    public enum Action: Hashable, Sendable {
        case ask(String, sharing: [TabID])
        case openChat(ChatID)
    }

    public var title: String
    public var action: Action
    /// Prepared for the demo, not taken from what is open.
    public var isSample = false
    public var id: Action { action }

    public static let limit = 3

    /// Something to begin with, when nothing is open yet.
    public static let first = ["What can you do in this browser?", "Help me plan a weekend by the sea", "Make Selancar dark"]

    /// - Parameters:
    ///   - tabs: Open tabs that show a page.
    ///   - chats: Newest first, without the ones a tab still shows.
    ///   - samples: Fill what is left.
    public static func make(tabs: [BrowserTab], chats: [(id: ChatID, title: String)], samples: [String], areDemo: Bool = true)
        -> [StartSuggestion]
    {
        var result: [StartSuggestion] = []
        let pages = tabs.filter { $0.url?.host() != nil }

        // Several pages of one site are often a choice between things.
        let bySite = Dictionary(grouping: pages) { $0.url!.siteName }.filter { (2...6).contains($0.value.count) }
        if let (site, same) = bySite.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }), same.count < pages.count {
            result.append(
                StartSuggestion(
                    title: "Compare my \(same.count) tabs from \(site)",
                    action: .ask("Compare my \(same.count) tabs from \(site)", sharing: same.map(\.id))))
        }
        if pages.count > 1 {
            let title = "Summarize my \(pages.count) open tabs"
            result.insert(StartSuggestion(title: title, action: .ask(title, sharing: pages.map(\.id))), at: 0)
        }
        if let chat = chats.first {
            result.append(StartSuggestion(title: "Continue “\(chat.title)”", action: .openChat(chat.id)))
        }
        let known = Set(chats.map(\.title))
        for sample in samples where !known.contains(sample) {
            result.append(StartSuggestion(title: sample, action: .ask(sample, sharing: []), isSample: areDemo))
        }
        return Array(result.prefix(limit))
    }
}

public struct Greeting: Equatable, Sendable {
    public let hello: String
    public let question = "Where to?"
    /// Both parts as one sentence, for VoiceOver.
    public var text: String { "\(hello) \(question)" }

    public init(hour: Int) {
        let part = (4..<11).contains(hour) ? "morning" : (11..<18).contains(hour) ? "afternoon" : "evening"
        hello = "Good \(part)."
    }
}
