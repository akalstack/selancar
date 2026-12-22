import Foundation

/// A question the person uses again and again. Only words and a list of sites, so anyone can read all of it first.
public struct SavedPrompt: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var text: String
    /// It is offered on these only, and AI cannot leave them while it works on it. Empty means everywhere.
    public var sites: [String]
    /// The App that a ready one is for.
    public var app: String?

    public init(id: String = UUID().uuidString, title: String, text: String, sites: [String] = [], app: String? = nil) {
        (self.id, self.title, self.text, self.sites, self.app) = (id, title, text, sites, app)
    }

    public func fits(_ url: URL?) -> Bool { sites.isEmpty || url.map { Self.isInside($0, sites) } == true }

    /// "example.com" also stands for "mail.example.com", and never for "badexample.com" or "example.com.bad.net".
    public static func isInside(_ url: URL, _ sites: [String]) -> Bool {
        guard ["https", "http"].contains(url.scheme?.lowercased()), let host = url.host(percentEncoded: false)?.lowercased()
        else { return false }
        return sites.contains { site in
            let parts = site.lowercased().split(separator: ":", maxSplits: 1)
            guard let name = parts.first, host == name || host.hasSuffix("." + name) else { return false }
            return parts.count == 1 || Int(parts[1]) == url.port
        }
    }

    /// Ready ones for a few popular Apps.
    public static let ready: [SavedPrompt] = apps.flatMap { app, sites, prompts in
        prompts.map { SavedPrompt(id: "ready.\(app).\($0.0)", title: $0.0, text: $0.1, sites: sites, app: app) }
    }

    private static let apps: [(String, [String], [(String, String)])] = [
        ("Gmail", ["mail.google.com"], mail),
        ("Outlook", ["outlook.live.com", "outlook.office.com", "outlook.office365.com"], mail),
        (
            "Google Calendar", ["calendar.google.com"],
            [
                (
                    "Plan my day",
                    "Read today in my calendar. List what is coming in order, where I have to be, and the free time in between. Change nothing."
                ),
                (
                    "Find free time",
                    "Look through this week and next week in my calendar and list the free stretches of an hour or more on workdays. Change nothing."
                ),
            ]
        ),
        (
            "GitHub", ["github.com"],
            [
                (
                    "Summarize this",
                    "Summarize the issue, pull request or repository on this page: what it is about, what was decided and what is still open."
                ),
                (
                    "What needs me",
                    "Look through my notifications and review requests on GitHub. List what waits for me, the most important first, with links. Change nothing."
                ),
                (
                    "Draft a comment",
                    "Draft a short, friendly comment for this issue or pull request. Write it into the comment field, but do not send it."
                ),
            ]
        ),
        (
            "Notion", ["notion.so", "notion.com", "notion.site"],
            [
                (
                    "Summarize this page",
                    "Summarize this Notion page in a few points, with open tasks and who they belong to. Change nothing."
                ),
                (
                    "Find the to-dos",
                    "List every open task on this page, with its owner and date when they are there. Change nothing."
                ),
            ]
        ),
        (
            "Slack", ["app.slack.com"],
            [
                (
                    "Catch me up",
                    "Read the unread messages in the open Slack channel. Tell me what was decided, what was asked of me and what I can skip. Send nothing."
                ),
                (
                    "Draft a reply",
                    "Draft a reply to the last messages in the open Slack conversation, in my tone and the language they use. Write it into the message field, but do not send it."
                ),
            ]
        ),
    ]

    private static let mail: [(String, String)] = [
        (
            "Summarize unread mail",
            "Summarize my unread mail from the last days. Start with what needs an answer from me, then the rest in one line each. Do not reply, delete or archive anything."
        ),
        (
            "Draft a reply",
            "Draft a reply to the open mail, in my tone and in the language of the mail. Write it into the reply field, but do not send it."
        ),
        (
            "Find what waits for me",
            "Look through my inbox and list the mails that wait for an answer or a decision from me, the oldest first. Change nothing."
        ),
    ]
}
