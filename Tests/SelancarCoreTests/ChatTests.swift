import Foundation
import Testing
@testable import SelancarCore

struct ChatTests {
    private let wave = URL(string: "https://example.com/wave")!

    @Test func `an answer grows in place`() {
        var chat = Chat(question: "how do waves form", at: .now)
        #expect(chat.title == "How do waves form" && chat.isRunning)
        chat.apply(.step(.read, "Wave", on: wave), at: .now)
        chat.apply(.step(.find, "Formation", on: wave), at: .now)
        chat.apply(.text("Wind "), at: .now)
        chat.apply(.text("pushes."), at: .now)
        #expect(chat.entries.count == 3)
        #expect(chat.entries.last?.content == .answer("Wind pushes.") && chat.lastAnswer == "Wind pushes.")
        guard case .work(let work) = chat.entries[1].content else { Issue.record("No steps"); return }
        #expect(work.steps.count == 2 && work.steps.allSatisfy { $0.state == .done } && work.isSettled)
        chat.finish(at: .now)
        #expect(!chat.isRunning)
    }

    @Test func `stopping keeps the answer so far and ignores what comes late`() {
        var chat = Chat(question: "q", at: .now)
        chat.apply(.text("Half"), at: .now)
        chat.stop(at: .now)
        chat.apply(.text(" more"), at: .now)
        chat.stop(at: .now)
        #expect(chat.entries.map(\.content) == [.question("q"), .answer("Half"), .stopped])
    }

    @Test func `asking again interrupts`() {
        var chat = Chat(question: "one", at: .now)
        chat.apply(.text("Half"), at: .now)
        chat.ask("two", at: .now)
        #expect(chat.entries.map(\.content) == [.question("one"), .answer("Half"), .stopped, .question("two")])
        #expect(chat.isRunning)
    }

    @Test func `chats follow their tabs and outlive them`() {
        var book = ChatBook()
        let a = TabID(), b = TabID(), other = TabID()
        let chat = book.ask("one", in: a, at: Date(timeIntervalSince1970: 1))
        #expect(book.ask("more", in: a, at: Date(timeIntervalSince1970: 2)) == chat)
        book.attach(b, to: chat)
        let second = book.ask("two", in: other, at: Date(timeIntervalSince1970: 3))
        #expect(book.chat(of: b)?.id == chat && book.tabs(of: chat) == [a, b])
        book.detach(a)
        book.detach(b)
        #expect(book.tabs(of: chat).isEmpty && book.chat(of: b) == nil)
        #expect(book.recent.map(\.id) == [second, chat])
    }

    @Test func `AI waits while the person is using the transcript`() {
        #expect(AttentionGuard().allowsSwitch)
        #expect(!AttentionGuard(hasDraft: true).allowsSwitch)
        #expect(!AttentionGuard(isSelectingText: true).allowsSwitch)
        #expect(!AttentionGuard(isScrolledBack: true).allowsSwitch)
    }
}

struct TabPlaceTests {
    @Test func `from the input through the chat to the page, and back`() {
        var place = TabPlace.newTab
        #expect(place.back == nil && place.forward == nil)
        place.startChat()
        place.addPage()
        #expect(place.view == .chat && place.back == .start && place.forward == .page)
        place.show(.page)
        #expect(place.back == .chat && place.forward == nil)
        place.show(.chat)
        place.show(.start)
        #expect(place.view == .start && place.forward == .chat)
    }

    @Test func `an address from the input begins again`() {
        var place = TabPlace.newTab
        place.startChat()
        place.show(.start)
        place.openPage()
        #expect(place.view == .page && !place.isFromChat && place.back == .start)
        #expect(TabPlace.page.back == nil)
    }

    @Test func `a chat beside a page fills the tab and returns`() {
        var place = TabPlace.page
        place.show(.chat)
        #expect(place.view == .chat && place.back == .page && place.forward == nil)
        place.show(.start)
        #expect(place.view == .chat)
    }

    @Test func `turning chat off leaves the page or the input`() {
        var alone = TabPlace.newTab
        alone.startChat()
        alone.removeChat()
        #expect(alone.view == .start && alone.forward == nil)
        var beside = TabPlace.newTab
        beside.startChat()
        beside.addPage()
        beside.removeChat()
        #expect(beside.view == .page && beside.back == .start)
    }
}
