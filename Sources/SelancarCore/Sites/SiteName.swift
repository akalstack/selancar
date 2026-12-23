import Foundation

/// The names of sites that a skill or a routine keeps to.
public enum SiteName {
    /// "example.com" also stands for "mail.example.com", and never for "badexample.com" or "example.com.bad.net".
    public static func isInside(_ url: URL, _ sites: [String]) -> Bool {
        guard ["https", "http"].contains(url.scheme?.lowercased()), let host = url.host(percentEncoded: false)?.lowercased()
        else { return false }
        return sites.contains { site in
            let parts = site.lowercased().split(separator: ":", maxSplits: 1)
            guard let name = parts.first, host == name || host.hasSuffix("." + name) else { return false }
            return parts.count == 1 || Int(parts[1]) == url.port
        }
    }

    /// The name of a site from what someone wrote. Letters from other alphabets show as "xn--…", so no name can pass for
    /// another. "com" alone would stand for every site that ends in it.
    public static func of(_ word: String) -> String? {
        let known: URL? = if case .address(let url)? = AddressInput(word) { url } else { URL(string: "https://" + word) }
        guard let url = known, ["https", "http"].contains(url.scheme?.lowercased()),
            let host = url.host(percentEncoded: false)?.lowercased(), host == "localhost" || host.contains("."),
            !host.hasPrefix("."), !host.hasSuffix("."),
            host.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "." })
        else { return nil }
        return url.siteName.lowercased()
    }

    /// Nil when one of the words is no site.
    public static func all(in text: String) -> [String]? {
        let words = text.split { $0 == "," || $0.isWhitespace }
        let found = words.compactMap { of(String($0)) }
        return found.count == words.count ? found : nil
    }
}
