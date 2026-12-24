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

extension URL {
    public var isSettings: Bool { SettingsAddress.page(in: self) != nil }
}
