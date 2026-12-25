import Foundation

/// The title of a page as it stands beside its domain in the address bar. The page writes it, so nothing in it may
/// change what is around it, and it says something the domain does not.
public enum AddressTitle {
    /// Longer than any bar.
    private static let longest = 200
    /// They look like nothing, but are letters.
    private static let empty: Set<Unicode.Scalar> = ["\u{115F}", "\u{1160}", "\u{2800}", "\u{3164}", "\u{FFA0}"]

    /// One line without signs that turn the direction of text or cannot be seen. Nil when nothing is left, or only the
    /// domain or an address of it.
    /// - Parameter site: The domain, as it is written before the title.
    public static func shown(_ title: String, beside site: String) -> String? {
        var line = ""
        for scalar in title.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: line.unicodeScalars.append(" ")
            // Persian and some pictures of people need these two. The others turn text around or hide.
            case .format: if scalar == "\u{200C}" || scalar == "\u{200D}" { line.unicodeScalars.append(scalar) }
            case .privateUse, .surrogate, .unassigned: break
            default: line.unicodeScalars.append(empty.contains(scalar) ? " " : scalar)
            }
        }
        line = String(line.split(separator: " ").joined(separator: " ").prefix(longest))
        guard line.contains(where: { !$0.isWhitespace && $0 != "\u{200C}" && $0 != "\u{200D}" }) else { return nil }
        return isAddress(line, of: site) ? nil : line
    }

    /// Until a page has a title, its address stands there.
    private static func isAddress(_ line: String, of site: String) -> Bool {
        var rest = Substring(line.lowercased())
        for start in ["https://", "http://", "www."] where rest.hasPrefix(start) { rest = rest.dropFirst(start.count) }
        let site = site.lowercased()
        guard !site.isEmpty, rest.hasPrefix(site), !rest.contains(" ") else { return false }
        return rest.dropFirst(site.count).first.map { "/?#:".contains($0) } ?? true
    }
}
