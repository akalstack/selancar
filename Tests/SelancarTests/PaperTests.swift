import AppKit
import SelancarAI
import SelancarEngine
import Testing

@testable import Selancar

/// A PDF, read page by page.
@MainActor struct PaperTests {
    private let paper = PaperText(
        now: 2, pages: ["Tides of the bay", "High water\nat noon", "", "The next high\nwater is at midnight"])

    @Test func `each page begins with its number`() async {
        let parts = await PaperReader.parts(paper)
        #expect(parts.first == .heading(level: 2, text: "Page 1"))
        #expect(parts.contains(.heading(level: 2, text: "Page 4")))
        #expect(parts.contains(.text(text: "at noon")))
    }

    @Test func `text that goes over the end of a line is found with its page`() async {
        let found = await PaperReader.find("HIGH water", in: paper)
        #expect(found.count == 2)
        #expect(found.page == 2)
        #expect(found.near.last?.hasPrefix("page 4: ") == true)
    }

    @Test func `the search goes on from the page in view and begins again at the end`() async {
        var last = paper
        last.now = 4
        #expect(await PaperReader.find("tides", in: last).page == 1)
        #expect(await PaperReader.find("storm", in: last) == PaperReader.Found())
        #expect(await PaperReader.find(" ", in: last) == PaperReader.Found())
    }

    @Test func `a scan says that it has no text`() {
        #expect(PaperReader.note(PaperText(pages: ["", " \n"])).contains("no text"))
        #expect(!PaperReader.note(paper).contains("no text"))
    }

    @Test func `a link leads to a page of the same PDF only`() throws {
        let open = try #require(URL(string: "https://example.com/tides.pdf"))
        func page(_ link: String) throws -> Int? { PaperReader.page(in: try #require(URL(string: link)), of: open) }
        #expect(try page("https://example.com/tides.pdf#page=5") == 5)
        #expect(try page("https://example.com/other.pdf#page=5") == nil)
        #expect(try page("https://example.com/tides.pdf#page=0") == nil)
        #expect(try page("https://example.com/tides.pdf#top") == nil)
    }

    @Test func `a page that is no PDF is read as before`() async throws {
        #expect(try await PaperReader.read(BlankPage()) == nil)
        #expect(try await PaperReader.read(PaperBlank(nil)) == nil)
        #expect(try await PaperReader.read(PaperBlank(paper)) == paper)
    }
}

private final class PaperBlank: BlankPage, @MainActor PaperPage {
    private let text: PaperText?
    init(_ text: PaperText?) {
        self.text = text
        super.init()
    }
    func paper(withText: Bool) async -> PaperText? { text }
    func showPaper(page: Int) {}
}
