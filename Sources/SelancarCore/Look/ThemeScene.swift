import Foundation

/// The ready themes that change the whole browser, each with one scene: a tall picture for the sidebar and a wide one for
/// the new tab, by day and by night. Their paintings come with the app, in `Resources/Themes`.
public enum ThemeScene: String, CaseIterable, Sendable, Codable {
    case nightCity = "night-city", cherryBlossom = "cherry-blossom", rainyDay = "rainy-day", arcade, paper, deepSea = "deep-sea"

    /// The file of a painting, without its ending.
    public func painting(_ place: PicturePlace, isDark: Bool) -> String {
        "\(rawValue)-\(place == .newTab || place == .bar ? "wide" : "tall")-\(isDark ? "dark" : "light")"
    }

    /// What painted them, see the note beside the files.
    public var painters: [String] {
        switch self {
        case .nightCity, .cherryBlossom: ["Antigravity"]
        case .rainyDay, .arcade, .paper, .deepSea: ["Antigravity", "FLUX.2 Klein"]
        }
    }
}
