import Foundation

/// An App action as a small text file that anyone can read and write by hand:
///
///     Selancar App action
///     Name: Weekly report
///     Sites: github.com, linear.app
///
///     Turn the issues on this page into a short report.
///
/// There is nothing else in it. A line this version does not know is left out, so a file can never bring a permission.
extension SavedPrompt {
    public static let fileType = "selancaraction"
    /// More than anyone reads through before adding it.
    public static let longestFile = 20_000
    private static let firstLine = "Selancar App action", everywhere = "everywhere"

    public enum FileProblem: Error, Equatable {
        case noAction, tooLong, badSite(String)

        public var words: String {
            switch self {
            case .noAction: "This file is not an App action."
            case .tooLong: "This file is too long to read through, so it was not opened."
            case .badSite(let site): "“\(site)” in this file is not the name of a site."
            }
        }
    }

    public var file: String {
        """
        \(Self.firstLine)
        Name: \(Self.line(title))
        Sites: \(sites.isEmpty ? Self.everywhere : sites.joined(separator: ", "))

        \(text)

        """
    }

    /// A name for the file, without what a folder does not like.
    public var fileName: String {
        let name = Self.line(title).map { "/:\\".contains($0) ? "-" : $0 }.prefix(60)
        let start = name.drop { $0 == "." || $0 == " " }
        return (start.isEmpty ? "App action" : String(start)) + "." + Self.fileType
    }

    public init(file: String) throws(FileProblem) {
        guard file.utf8.count <= Self.longestFile else { throw .tooLong }
        // What cannot be seen could tell AI something that the person did not read.
        let lines = Self.visible(file).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == Self.firstLine else { throw .noAction }
        let head = lines.dropFirst().prefix { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        func field(_ name: String) -> String? {
            head.first { $0.lowercased().hasPrefix(name + ":") }.map {
                $0.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
            }
        }
        let text = lines.dropFirst(1 + head.count).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        // Without a line about sites it is unclear whether the maker forgot them.
        guard let title = field("name"), !title.isEmpty, let names = field("sites"), !names.isEmpty, !text.isEmpty else {
            throw .noAction
        }
        var sites: [String] = []
        if names.lowercased() != Self.everywhere {
            for word in names.split(whereSeparator: { $0 == "," || $0 == " " }) {
                guard let site = Self.site(String(word)) else { throw .badSite(String(word)) }
                if !sites.contains(site) { sites.append(site) }
            }
            guard !sites.isEmpty else { throw .noAction }
        }
        self.init(title: String(title.prefix(80)), text: text, sites: sites)
    }

    /// The name of a site from what someone wrote. Letters from other alphabets show as "xn--…", so no name can pass for
    /// another. "com" alone would stand for every site that ends in it.
    public static func site(_ word: String) -> String? {
        let known: URL? = if case .address(let url)? = AddressInput(word) { url } else { URL(string: "https://" + word) }
        guard let url = known, ["https", "http"].contains(url.scheme?.lowercased()),
            let host = url.host(percentEncoded: false)?.lowercased(), host == "localhost" || host.contains("."),
            !host.hasPrefix("."), !host.hasSuffix("."),
            host.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "." })
        else { return nil }
        return url.siteName.lowercased()
    }

    private static func line(_ text: String) -> String {
        visible(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func visible(_ text: String) -> String {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n")
        return String(
            String.UnicodeScalarView(
                text.unicodeScalars.filter {
                    switch $0.properties.generalCategory {
                    case .control: $0 == "\n" || $0 == "\t"
                    case .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: false
                    default: true
                    }
                }))
    }
}
