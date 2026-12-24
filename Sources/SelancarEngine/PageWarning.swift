import Foundation

/// Why the engine stopped a page before the person saw anything of it.
public struct PageWarning: Equatable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        /// Known for taking passwords or cards.
        case phishing
        /// Known for programs that do harm.
        case harmful
        /// Known for charging without saying so.
        case billing
        /// Its name is almost that of a well-known site.
        case lookalike
        /// It could not be made sure that this is the real site.
        case notPrivate
        /// Everybody on the way can read and change what is sent.
        case notEncrypted
        /// The time of this Mac is wrong, so nothing can be made sure.
        case clock
        /// The network has a page of its own that comes first.
        case networkSignIn
    }

    public let kind: Kind
    /// Whether the person may open it anyway.
    public let canOpen: Bool

    public init(_ kind: Kind, canOpen: Bool) {
        self.kind = kind
        self.canOpen = canOpen
    }
}

/// Which pages without encryption the engine asks about. It tries the encrypted way first, whatever is chosen.
public enum SecureFirst: Int, CaseIterable, Sendable {
    case never, unusual, always
}

/// Google's lists of dangerous sites and files. They come to this Mac, and the addresses of pages stay here.
public enum SafeBrowsing {
    /// From the settings of the build. Empty when it has none, and then nothing can be warned of.
    public static let key = Bundle.main.object(forInfoDictionaryKey: "SelancarSafeBrowsingKey") as? String ?? ""
    public static var hasKey: Bool { !key.isEmpty }
}
