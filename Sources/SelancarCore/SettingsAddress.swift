import Foundation

/// Settings is a tab like the others, so it has an address: "selancar:settings/tabs". It has no host, so nothing that is
/// kept for sites, such as history, zoom or permissions, can take it for one.
public enum SettingsAddress {
    private static let start = "selancar:settings"

    public static func of(_ page: String) -> URL { URL(string: "\(start)/\(page)")! }

    /// The name of the page, or an empty one. Nil when it is not Settings.
    public static func page(in url: URL?) -> String? {
        guard let text = url?.absoluteString.lowercased(), text == start || text.hasPrefix(start + "/") else { return nil }
        return String(text.dropFirst(start.count + 1))
    }
}

/// The pages of Chromium for the rare settings. They open in a tab beside Selancar's Settings.
public enum EngineSettingsAddress {
    /// What Selancar does itself is hidden there. A link that still leads to it goes to Selancar's own Settings.
    public static func place(in url: URL?) -> SettingsPlace? {
        guard let url, url.scheme == "chrome", let host = url.host() else { return nil }
        switch host {
        case "extensions": return .extensions
        case "password-manager": return .passwords
        case "settings": break
        default: return nil
        }
        return switch url.pathComponents.dropFirst().first {
        case "passwords", "autofill", "payments", "addresses", "yourSavedInfo": .passwords
        case "search", "searchEngines": .search
        case "defaultBrowser": .defaultBrowser
        case "downloads": .downloads
        case "onStartup": .start
        case "people", "syncSetup", "manageProfile": .profiles
        case "clearBrowserData": .privacy
        case "performance": .sleep
        case "ai": .ai
        case "help": .updates
        default: nil
        }
    }
}

extension URL {
    public var isSettings: Bool { SettingsAddress.page(in: self) != nil }
    public var isEngineSettings: Bool { scheme == "chrome" && ["settings", "certificate-manager"].contains(host()) }
}
