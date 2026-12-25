import Foundation

/// Which picture stands for a service. The one place that knows, for every list, label, card and step.
public enum ServiceMark: Hashable, Sendable {
    /// The service's own icon, which ships with the app: "github".
    case service(String)
    /// The picture a connector sent. The id is that of the connector.
    case own(String)
    case letter(String)

    /// Files in Resources/Services. A test checks that each is there.
    public static let services: Set<String> = [
        "asana", "atlassian", "clickup", "cloudflare", "context7", "dropbox", "figma", "github", "gitlab", "gmail",
        "google-calendar", "google-chat", "google-drive", "hubspot", "linear", "loom", "miro", "notion", "outlook", "sentry",
        "slack", "stripe", "todoist", "trello", "zoom",
    ]

    private static let sites = [
        "github.com": "github", "mail.google.com": "gmail", "calendar.google.com": "google-calendar", "notion.so": "notion",
        "notion.com": "notion", "outlook.office365.com": "outlook",
        "app.slack.com": "slack", "slack.com": "slack", "outlook.live.com": "outlook", "outlook.office.com": "outlook",
        "linear.app": "linear", "stripe.com": "stripe", "sentry.io": "sentry", "todoist.com": "todoist",
        "atlassian.net": "atlassian", "home.atlassian.com": "atlassian", "app.todoist.com": "todoist",
        "cloudflare.com": "cloudflare", "asana.com": "asana", "clickup.com": "clickup", "dropbox.com": "dropbox",
        "figma.com": "figma", "gitlab.com": "gitlab", "chat.google.com": "google-chat", "drive.google.com": "google-drive",
        "hubspot.com": "hubspot", "loom.com": "loom", "miro.com": "miro", "trello.com": "trello", "zoom.us": "zoom",
    ]

    /// Only for the address of the service itself. Two companies at the same service are two sites.
    static func service(ofSite site: String) -> String? { sites[site] }

    /// As people write it.
    static func name(_ service: String) -> String {
        let written = [
            "github": "GitHub", "gmail": "Gmail", "google-calendar": "Google Calendar", "atlassian": "Jira and Confluence",
            "clickup": "ClickUp", "gitlab": "GitLab", "google-chat": "Google Chat", "google-drive": "Google Drive",
            "hubspot": "HubSpot",
        ]
        return written[service] ?? service.capitalized
    }

    /// Of a skill that is made for this site. Every site it works on has to belong to that service.
    public static func service(ofSites all: [String]) -> String? {
        let found = Set(all.map { site in sites.first { site == $0.key || site.hasSuffix("." + $0.key) }?.value })
        return found.count == 1 ? found.first ?? nil : nil
    }

    /// Of an entry in the Gallery.
    public static func service(ofItem id: String) -> String? {
        let name = id == "cloudflare-docs" ? "cloudflare" : id
        return services.contains(name) ? name : nil
    }

    /// Of a connector the person has. A name says nothing: whoever is called GitHub gets the icon of GitHub only when the
    /// address is letter for letter the one in the reviewed list.
    /// - Parameter known: The address of each connector in the Gallery, and its id.
    public static func connector(
        id: String, name: String, address: String?, known: [String: String], hasPicture: Bool
    ) -> ServiceMark {
        if let service = address.flatMap({ known[$0] }).flatMap(service(ofItem:)) { return .service(service) }
        return hasPicture ? .own(id) : .letter(name)
    }

    /// For a skill that belongs to no service, or to several: a symbol for what it does.
    public static func symbol(ofSkill id: String, hasSites: Bool = false) -> String {
        switch id {
        case "mail-reply", "mail-unread", "mail-waiting": "envelope"
        case "calendar-day", "calendar-free": "calendar"
        case "check-claim": "checkmark.seal"
        case "standup": "person.wave.2"
        case "review-pull": "arrow.triangle.pull"
        case "waits-for-me": "tray.full"
        case "error-look": "ladybug"
        case "ticket-write", "notes-to-tasks": "checklist"
        case "release-notes": "megaphone"
        case "feedback-sum": "bubble.left.and.text.bubble.right"
        case "spec-short": "doc.text"
        case "project-status": "chart.bar"
        case "compare-competitors": "rectangle.split.2x1"
        case "my-morning": "sun.max"
        case "meeting-prepare": "person.2"
        case "page-notes": "note.text"
        case "check-offer": "checkmark.shield"
        case "clearer-text": "pencil.line"
        case "compare-options": "rectangle.split.2x1"
        case "explain-simply": "lightbulb"
        case "page-to-table": "tablecells"
        case "quiz-me": "graduationcap"
        case "recipe-list": "fork.knife"
        case "small-print": "doc.text.magnifyingglass"
        case "summarize-page": "text.alignleft"
        case "translate": "character.bubble"
        case "trip-plan": "map"
        default: hasSites ? "globe" : "text.book.closed"
        }
    }
}
