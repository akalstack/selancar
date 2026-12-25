import Foundation

/// Pictures from Wikimedia Commons that may be changed and shared. The words of the search are sent there, so nothing is
/// asked before the person chose this. Maker, license and address stay with each picture.
public struct FreePicture: Equatable, Sendable {
    public let title: String, maker: String, license: String
    /// Its page there, which tells everything about it.
    public let page: URL
    /// A copy that is large enough for a screen.
    public let file: URL
    public let width: Int, height: Int

    public static let host = "commons.wikimedia.org"
    static let fileHost = "upload.wikimedia.org"

    public var credit: BrowserTheme.Credit {
        BrowserTheme.Credit(title: title, maker: maker, license: license, address: page.absoluteString)
    }

    /// One request for each search. Their rules ask for few at a time.
    public static func search(_ words: String) -> URL? {
        let plain = words.split { !$0.isLetter && !$0.isNumber }.prefix(8).joined(separator: " ")
        guard !plain.isEmpty else { return nil }
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.path) = ("https", host, "/w/api.php")
        parts.queryItems = [
            "action": "query", "format": "json", "formatversion": "2", "generator": "search",
            "gsrsearch": "\(plain) filetype:bitmap", "gsrnamespace": "6", "gsrlimit": "30",
            "prop": "imageinfo", "iiprop": "url|size|mime|extmetadata", "iiurlwidth": "2560",
            "iiextmetadatafilter": "LicenseShortName|License|Artist|Restrictions|ObjectName",
        ].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url
    }

    /// Those that fit a place, the best match first. A picture without a clear license is left out.
    public static func read(_ data: Data, isWide: Bool) -> [FreePicture] {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return [] }
        return (answer.query?.pages ?? []).compactMap(\.value).sorted { ($0.index ?? .max) < ($1.index ?? .max) }.compactMap {
            page in
            guard let info = page.imageinfo?.first, let more = info.extmetadata,
                ["image/jpeg", "image/png", "image/webp"].contains(info.mime ?? ""),
                let width = info.width, let height = info.height, min(width, height) >= 900,
                isWide ? width * 10 >= height * 12 : height * 10 >= width * 9,
                let license = License(code: more["License"]?.text, name: more["LicenseShortName"]?.text),
                // Rights of persons in it, trademarks and the like.
                (more["Restrictions"]?.text ?? "").isEmpty,
                let file = (info.thumburl ?? info.url).flatMap(URL.init), file.scheme == "https", file.host() == fileHost,
                let place = info.descriptionurl.flatMap(URL.init), place.scheme == "https", place.host() == host
            else { return nil }
            let maker = plain(more["Artist"]?.text ?? "")
            guard !maker.isEmpty || !license.namesMaker else { return nil }
            let title = page.title.replacing("File:", with: "", maxReplacements: 1)
            return FreePicture(
                title: String((title.lastIndex(of: ".").map { String(title[..<$0]) } ?? title).prefix(80)),
                maker: maker.isEmpty ? say("Unknown") : maker, license: license.name, page: place, file: file,
                width: width, height: height)
        }
    }

    /// Only those that let everybody change and share it, also for money.
    struct License {
        let name: String
        let namesMaker: Bool

        init?(code: String?, name: String?) {
            let code = (code ?? "").lowercased()
            if ["pd", "cc0", "cc-zero"].contains(code) {
                (self.name, namesMaker) = (code == "pd" ? say("Public domain") : "CC0", false)
            } else if let name, code.wholeMatch(of: /cc-by(-sa)?-[1-4]\.[05](-[a-z]{2,3})?/) != nil, name.count <= 40 {
                (self.name, namesMaker) = (name, true)
            } else {
                return nil
            }
        }
    }

    /// The name of a maker comes as a piece of a web page. Only its letters are kept.
    static func plain(_ text: String) -> String {
        var clean = "", isInside = false
        for letter in text.prefix(4000) {
            if letter == "<" {
                isInside = true
            } else if letter == ">" {
                isInside = false; clean += " "
            } else if !isInside {
                clean.append(letter)
            }
        }
        for (code, letter) in ["&amp;": "&", "&quot;": "\"", "&#039;": "'", "&nbsp;": " "] {
            clean = clean.replacing(code, with: letter)
        }
        return String(clean.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80))
    }

    private struct Answer: Decodable {
        struct Query: Decodable { let pages: [Lenient<Page>] }
        let query: Query?
    }
    private struct Page: Decodable {
        let title: String
        let index: Int?
        let imageinfo: [Info]?
    }
    private struct Info: Decodable {
        let url: String?, thumburl: String?, descriptionurl: String?, mime: String?
        let width: Int?, height: Int?
        let extmetadata: [String: Value]?
    }
    /// Numbers and texts stand there side by side.
    private struct Value: Decodable {
        let text: String?
        private enum Key: String, CodingKey { case value }
        init(from decoder: any Decoder) throws {
            text = try? decoder.container(keyedBy: Key.self).decode(String.self, forKey: .value)
        }
    }
}
