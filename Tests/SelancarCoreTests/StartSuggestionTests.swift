import Foundation
import Testing

@testable import SelancarCore

struct StartSuggestionTests {
    private func tab(_ address: String) -> BrowserTab {
        BrowserTab(id: TabID(), url: URL(string: "https://\(address)")!, title: address, isPinned: false)
    }
    private let samples = ["One", "Two", "Three", "Four"]

    @Test func `an empty browser offers samples, marked as such`() {
        let made = StartSuggestion.make(tabs: [], chats: [], samples: samples)
        #expect(made.map(\.title) == ["One", "Two", "Three"])
        let one = StartSuggestion.make(tabs: [tab("a.com")], chats: [], samples: samples)
        #expect((made + one).filter { !$0.isSample }.isEmpty)
    }

    @Test func `open tabs and earlier chats come first`() {
        let tabs = [tab("shop.com/1"), tab("shop.com/2"), tab("other.com")]
        let chat = ChatID()
        let made = StartSuggestion.make(tabs: tabs, chats: [(chat, "Bali in March")], samples: samples)
        #expect(made.map(\.title) == ["Summarize my 3 open tabs", "Compare my 2 tabs from shop.com", "Continue “Bali in March”"])
        #expect(made[1].action == .ask("Compare my 2 tabs from shop.com", sharing: [tabs[0].id, tabs[1].id]))
        #expect(made[2].action == .openChat(chat))
    }

    @Test func `the greeting follows the clock`() {
        #expect(Greeting(hour: 7).text == "Good morning. Where to?")
        #expect(Greeting(hour: 15).hello.contains("afternoon"))
        #expect(Greeting(hour: 22).hello.contains("evening") && Greeting(hour: 2).hello.contains("evening"))
    }
}
