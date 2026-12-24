import Foundation
import Testing

@testable import SelancarCore

@Suite struct ReaderLookTests {
    @Test func `the size of the text ends at both sides`() {
        var look = ReaderLook()
        look.change(by: -20)
        #expect(!look.canShrink && look.canGrow)
        look.change(by: 20)
        #expect(look.canShrink && !look.canGrow)
    }

    @Test func `a file with unknown words keeps what is known`() throws {
        let look = try JSONDecoder().decode(ReaderLook.self, from: Data(#"{"size":99,"width":"huge","font":"sans"}"#.utf8))
        #expect(look.size == ReaderLook.sizes.count - 1)
        #expect(look.width == .medium && look.font == .sans)
    }

    @Test func `warm paper is the same in every theme`() {
        var look = ReaderLook()
        look.colors = .paper
        #expect(look.values(.selancar) == look.values(ReadyTheme.allCases[1].palette))
        look.colors = .theme
        #expect(look.values(.selancar) != look.values(ReadyTheme.allCases[1].palette))
    }

    @Test func `always use it here is for one host`() throws {
        var rules = SiteRules()
        let page = try #require(URL(string: "https://news.example.com/a")),
            other = try #require(URL(string: "https://example.com/a"))
        rules.setAlwaysReads(true, page)
        #expect(rules.alwaysReads(page) && !rules.alwaysReads(other) && !rules.alwaysReads(nil))
        rules.setAlwaysReads(false, page)
        #expect(!rules.alwaysReads(page))
    }
}
