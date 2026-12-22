import Foundation
import SelancarCore
import SelancarEngine

/// Whether the person is signed in on a site. A browser cannot really know that, so the answer is "yes" unless
/// there is a good reason to say no.
final class SignIns {
    /// Sites that had nothing stored here before AI came to them for the first time. Nobody can be signed in there
    /// until the person does something on them.
    private var strangers: Set<String> = []

    /// Before AI opens a site.
    /// - Parameter isKnown: The person was there before.
    func willOpen(_ url: URL, in page: (any PageEngine)?, isKnown: Bool) async {
        guard !isKnown, let page = page as? any PageActions, await page.cookies(for: url).isEmpty else { return }
        strangers.insert(url.siteName)
    }

    /// The person clicked or typed on this site.
    func personUsed(_ url: URL?) { if let url { strangers.remove(url.siteName) } }

    /// - Parameter pageSaysSo: The page's own store has names such as "auth_token".
    func isSignedIn(_ url: URL, in page: (any PageEngine)?, pageSaysSo: Bool = false) async -> Bool {
        guard url.scheme == "http" || url.scheme == "https" else { return false }
        if strangers.contains(url.siteName) { return false }
        guard !pageSaysSo, let page = page as? any PageActions else { return true }
        // Servers keep a sign-in where scripts cannot read it. Many use such cookies for less, and then the answer is
        // only more careful than it had to be.
        return await page.cookies(for: url).contains { $0.isHTTPOnly || Self.isAboutPeople($0.name) }
    }

    nonisolated static func isAboutPeople(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["sess", "sid", "auth", "token", "login", "user", "account", "jwt", "logged"].contains { name.contains($0) }
    }
}
