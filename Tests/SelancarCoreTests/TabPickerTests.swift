import Foundation
import Testing

@testable import SelancarCore

struct TabPickerTests {
    private func tab(_ address: String, title: String? = nil, isPinned: Bool = false) -> BrowserTab {
        BrowserTab(id: TabID(), url: URL(string: "https://\(address)")!, title: title ?? address, isPinned: isPinned)
    }
    private func rows(_ tabs: [BrowserTab], active: Int? = nil, recent: [Int] = [], query: String = "") -> [TabPicker.Row] {
        TabPicker.rows(tabs: tabs, active: active.map { tabs[$0].id }, recent: recent.map { tabs[$0].id }, query: query)
    }

    @Test func `the tab in view comes first, then those used last, then the rest`() {
        let tabs = (0..<10).map { tab("site\($0).com", isPinned: $0 < 2) }
        let made = rows(tabs, active: 4, recent: [4, 7, 1, 9])
        #expect(made.map(\.title) == [4, 7, 1, 9, 0, 2, 3, 5, 6, 8].map { "site\($0).com" })
        #expect(made.compactMap(\.heading) == ["Current tab", "Used last", "Pinned", "Other tabs"])
        #expect(Set(made.map(\.id)).count == tabs.count)
    }

    @Test func `a short list has one part, and a tab without a page is not in it`() {
        let empty = BrowserTab(id: TabID(), url: nil, title: "", isPinned: false)
        let made = rows([tab("a.com"), empty, tab("b.com")], active: 1, recent: [2, 0])
        #expect(made.map(\.title) == ["a.com", "b.com"])
        #expect(made.compactMap(\.heading) == ["Tabs"])
        #expect(rows([empty], active: 0).isEmpty)
    }

    @Test func `a search looks at names and addresses, without headings`() {
        let tabs = [tab("en.wikipedia.org/wiki/Reef", title: "Reef"), tab("shop.com/boards", title: "Boards"), tab("a.com")]
        #expect(rows(tabs, query: "boards").first?.title == "Boards")
        #expect(rows(tabs, query: " wikipedia ").map(\.title) == ["Reef"])
        #expect(rows(tabs, query: "boards").allSatisfy { $0.heading == nil })
        #expect(rows(tabs, query: "zzz").isEmpty)
        #expect(rows(tabs)[0].address == "en.wikipedia.org/wiki/Reef")
    }

    @Test func `three hundred tabs all stay reachable`() {
        let tabs = (0..<300).map { tab("site\($0).com") }
        #expect(rows(tabs, active: 200, recent: Array(100..<200)).count == 300)
        #expect(rows(tabs, query: "site299").first?.title == "site299.com")
    }

    @Test func `an @ starts a search only where a word starts`() {
        #expect(Mention(in: "compare @bo", cursor: 11) == Mention(in: "compare @bo and", cursor: 11))
        #expect(Mention(in: "compare @bo", cursor: 11)?.query == "bo")
        #expect(Mention(in: "compare @bo", cursor: 11)?.range == 8..<11)
        #expect(Mention(in: "@", cursor: 1)?.query == "")
        #expect(Mention(in: "🌊 @é", cursor: 5)?.query == "é")
        #expect(Mention(in: "me@mail.com", cursor: 11) == nil)
        #expect(Mention(in: "@bo and", cursor: 7) == nil)
        #expect(Mention(in: "ab", cursor: 2) == nil)
        #expect(Mention(in: "compare @bo", cursor: 11)?.kind == .tab)
    }

    @Test func `a slash lists skills where a word starts, and not in an address`() {
        #expect(Mention(in: "/che", cursor: 4)?.kind == .skill && Mention(in: "/che", cursor: 4)?.query == "che")
        #expect(Mention(in: "with /", cursor: 6)?.kind == .skill)
        #expect(Mention(in: "https://a.com/b", cursor: 15) == nil)
        #expect(Mention(in: "and/or", cursor: 6) == nil)
    }

    @Test(arguments: [CGSize(width: 1200, height: 800), CGSize(width: 760, height: 480), CGSize(width: 480, height: 300)])
    func `the list stays inside the window and off the input`(window: CGSize) {
        let layout = ShellLayout(window: window, isSidebarOpen: true, isAssistantOpen: true)
        for y in stride(from: 60, to: window.height - 60, by: 40) {
            for x in [0, window.width / 2, window.width - 40] {
                let input = CGRect(x: x, y: y, width: 300, height: 60)
                let list = layout.picker(at: input, size: CGSize(width: 360, height: 420))
                #expect(CGRect(origin: .zero, size: window).contains(list) && !list.intersects(input))
            }
        }
    }
}
