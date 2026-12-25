import Foundation

/// A few sites that many people keep at hand. Setup offers them as pinned tabs, and nothing else knows of them.
public struct KnownSite: Hashable, Sendable, Identifiable {
    public let name: String
    public let url: URL
    public var id: URL { url }

    private init?(_ name: String, _ address: String) {
        guard let url = URL(string: "https://\(address)/") else { return nil }
        (self.name, self.url) = (name, url)
    }

    public static let all = [
        KnownSite("Gmail", "mail.google.com"), KnownSite("Google Calendar", "calendar.google.com"),
        KnownSite("WhatsApp", "web.whatsapp.com"), KnownSite("YouTube", "www.youtube.com"),
        KnownSite("Instagram", "www.instagram.com"), KnownSite("Spotify", "open.spotify.com"),
        KnownSite("GitHub", "github.com"), KnownSite("Notion", "www.notion.so"),
    ].compactMap(\.self)
}
