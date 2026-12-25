import Foundation

/// The Replay of a chat is a page in a tab, with an address of its own: "selancar:replay/" and the name of the chat. So it
/// comes back after a restart and can stand beside the chat. Like Settings it has no host.
public enum ReplayAddress {
    private static let start = "selancar:replay/"

    /// - Parameter chat: Its name in the core.
    public static func of(_ chat: String) -> URL {
        URL(string: start + (chat.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))!
    }

    public static func chat(in url: URL?) -> String? {
        guard let text = url?.absoluteString, text.lowercased().hasPrefix(start) else { return nil }
        let name = String(text.dropFirst(start.count)).removingPercentEncoding ?? ""
        return name.isEmpty || name.contains("/") ? nil : name
    }
}

extension URL {
    public var isReplay: Bool { ReplayAddress.chat(in: self) != nil }
}
