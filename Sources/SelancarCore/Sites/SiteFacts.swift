import Foundation

/// How a page came here, in words for someone who does not know what a certificate is.
public enum SiteConnection: Equatable, Sendable {
    case encrypted, open, thisMac, file, ofExtension, failed, none

    /// - Parameter hasFailed: What is in view is our own message, so nothing can be said about the site.
    public init(_ url: URL?, hasFailed: Bool = false) {
        self =
            switch hasFailed ? "failed" : url?.scheme?.lowercased() {
            case "failed": .failed
            case "https": .encrypted
            case "http": url?.isInsecure == true ? .open : .thisMac
            case "file": .file
            case "chrome-extension": .ofExtension
            default: .none
            }
    }

    public var title: String {
        switch self {
        case .encrypted: "Secure connection"
        case .open: "Not secure"
        case .thisMac: "From this Mac"
        case .file: "A file on this Mac"
        case .ofExtension: "A page of an extension"
        case .failed: "The page did not open"
        case .none: "Not a website"
        }
    }

    public var detail: String {
        switch self {
        case .encrypted: "What you send and see here is encrypted on its way. It does not say who runs the site."
        case .open: "Others on the network can read and change what you send and see here. Do not type a password."
        case .thisMac: "A program on this Mac shows this page. Nothing goes over the network."
        case .file: "It was opened from your disk."
        case .ofExtension: "It comes with an extension you installed, not from a website."
        case .failed: "So there is no connection to check."
        case .none: "Nothing was loaded from the network."
        }
    }

    public var symbol: String {
        switch self {
        case .encrypted: "lock"
        case .open: "lock.slash"
        case .thisMac: "desktopcomputer"
        case .file: "doc"
        case .ofExtension: "puzzlepiece.extension"
        case .failed: "exclamationmark.triangle"
        case .none: "info.circle"
        }
    }

    public var isWarning: Bool { self == .open }
}

/// What a site keeps on this Mac.
public struct KeptData: Equatable, Sendable {
    public var cookies: Int
    /// Without the cookies, which are tiny. Nil when the engine could not say.
    public var bytes: Int64?

    public init(cookies: Int, bytes: Int64? = nil) {
        self.cookies = cookies
        self.bytes = bytes
    }

    public var isEmpty: Bool { cookies == 0 && (bytes ?? 0) == 0 }

    public var text: String {
        guard !isEmpty else { return "Nothing kept" }
        let count = cookies == 0 ? nil : cookies == 1 ? "1 cookie" : "\(cookies) cookies"
        let size = bytes.flatMap { $0 > 0 ? $0.formatted(.byteCount(style: .file)) : nil }
        return [count, size].compactMap { $0 }.joined(separator: ", ")
    }
}
