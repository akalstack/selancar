import Foundation
import SelancarCore

/// What Selancar filled in for AI since it was started, so that nobody hears it back. Only in memory. It is one for the
/// whole app, because a page can say it in a window of any profile.
@MainActor final class SignInMemory {
    static let shared = SignInMemory()

    /// Passwords in all the ways a page could say them. The longest first.
    private(set) var secrets: [String] = []
    /// The same with the names, for the site they belong to. A name is often an address that is used elsewhere too.
    private var sites: [String: Set<String>] = [:]

    var isEmpty: Bool { sites.isEmpty }

    func learn(_ password: String, name: String, at origin: String) {
        let forms = SignInRules.forms(of: password, username: name)
        secrets = Array(Set(secrets + forms)).sorted { ($0.count, $0) > ($1.count, $1) }
        sites[origin, default: []].formUnion(forms + [name, name.lowercased(), name.uppercased()].filter { $0.count > 3 })
    }

    /// Everything to hide on a page of this address.
    func words(on url: URL?) -> Set<String> {
        guard let url else { return [] }
        return sites.reduce(into: []) { all, site in
            if URL(string: site.key)?.isSameSite(as: url) == true { all.formUnion(site.value) }
        }
    }

    func hide(_ text: String, on url: URL? = nil) -> String {
        guard !isEmpty, !text.isEmpty else { return text }
        var clean = SignInRules.hide(secrets, in: text)
        // Names come in small and in large letters.
        for word in words(on: url ?? URL(string: text)).sorted(by: { $0.count > $1.count }) {
            clean = clean.replacingOccurrences(of: word, with: "(hidden)", options: .caseInsensitive)
            if let coded = word.addingPercentEncoding(withAllowedCharacters: .alphanumerics), coded != word {
                clean = clean.replacingOccurrences(of: coded, with: "(hidden)", options: .caseInsensitive)
            }
        }
        return clean
    }

    /// An address or a title with it is not written down anywhere.
    func isClean(_ text: String, _ url: URL) -> Bool {
        isEmpty
            || SignInRules.hide(secrets, in: text) == text
                && SignInRules.hide(secrets, in: url.absoluteString) == url.absoluteString
    }
}
