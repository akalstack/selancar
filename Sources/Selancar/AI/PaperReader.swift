import Foundation
import SelancarAI
import SelancarEngine

/// How AI reads a PDF. Each page begins with its number, so an answer can name the page and lead there.
nonisolated enum PaperReader {
    struct Found: Equatable {
        var count = 0
        /// The first page with it at or after the one in view.
        var page: Int?
        var near: [String] = []
    }

    /// Waits for a PDF that is still loading, but not for its password.
    /// - Returns: Nil for a page that is no PDF.
    @MainActor static func read(_ page: any PageEngine, withText: Bool = true) async throws -> PaperText? {
        guard let page = page as? any PaperPage else { return nil }
        let start = ContinuousClock.now
        while let paper = await page.paper(withText: withText) {
            if paper.isReady { return paper }
            guard ContinuousClock.now - start < .seconds(10) else {
                throw BrowserError.NotPossible(reason: "This PDF is still loading, or it waits for its password.")
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    @concurrent static func parts(_ paper: PaperText) async -> [PagePart] {
        paper.pages.enumerated().flatMap { index, text -> [PagePart] in
            [.heading(level: 2, text: "Page \(index + 1)")]
                + text.split(whereSeparator: \.isNewline).map { .text(text: String($0)) }
        }
    }

    static func note(_ paper: PaperText) -> String {
        let size =
            "This is a PDF with \(paper.pages.count) \(paper.pages.count == 1 ? "page" : "pages"). Page \(paper.now) is in view."
        guard isScan(paper) else { return size }
        return size + " It has no text, so it is most likely a scan. Tell the person. A picture shows the page in view, and"
            + " scrolling goes one page up or down."
    }

    static func isScan(_ paper: PaperText) -> Bool { paper.pages.allSatisfy { $0.allSatisfy(\.isWhitespace) } }

    @concurrent static func find(_ words: String, in paper: PaperText) async -> Found {
        var found = Found()
        let words = line(words)
        guard !words.isEmpty else { return found }
        var first: Int?
        for (index, text) in paper.pages.enumerated() {
            // A line can end in the middle of what is looked for.
            let text = line(text)
            var from = text.startIndex
            while let place = text.range(
                of: words, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex), !place.isEmpty
            {
                found.count += 1
                first = first ?? index + 1
                if index + 1 >= paper.now { found.page = found.page ?? index + 1 }
                if found.near.count < 5 {
                    let start = text.index(place.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
                    let end = text.index(place.upperBound, offsetBy: 40, limitedBy: text.endIndex) ?? text.endIndex
                    found.near.append("page \(index + 1): " + text[start..<end])
                }
                from = place.upperBound
            }
        }
        found.page = found.page ?? first
        return found
    }

    /// The page that an address such as "report.pdf#page=5" names, when it is one of `document`.
    static func page(in url: URL, of document: URL) -> Int? {
        guard let place = url.fragment(), place.hasPrefix("page="), let number = Int(place.dropFirst(5)), number > 0,
            withoutPlace(url) == withoutPlace(document)
        else { return nil }
        return number
    }

    private static func withoutPlace(_ url: URL) -> String {
        String(url.absoluteString.prefix { $0 != "#" })
    }

    private static func line(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
