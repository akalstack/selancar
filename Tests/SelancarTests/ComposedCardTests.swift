import Foundation
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

struct ComposedCardTests {
    private static func card(_ words: String, changes: UInt32 = 0, gone: Bool = false, answer: String? = nil) -> MadeCard {
        MadeCard(
            id: "c", maker: "Tables", surface: "s",
            parts: [
                .column(children: [1, 2, 3]), .text(text: words, style: .title),
                .link(text: "Your bank", url: "javascript:alert(1)"),
                .button(label: "Pay", event: "{}"),
            ], changes: changes, gone: gone, answer: answer)
    }

    private static func message(_ id: String, _ author: Author, _ parts: [MessagePart], card: String? = nil) -> CoreMessage {
        CoreMessage(
            id: id, author: author, parts: parts, attachments: [], at: 0, ai: nil, ending: author == .ai ? .done : nil, card: card
        )
    }

    private static func shown(_ transcript: Transcript) -> ComposedCard? {
        transcript.entries.lazy.compactMap { if case .composed(let card) = $0.content { card } else { nil } }.first
    }

    @Test func `a card changes where it stands, and keeps its place in the chat`() throws {
        var chat = Transcript()
        _ = chat.apply(.messageAdded(message: Self.message("1", .ai, [.made(card: Self.card("One")), .text(text: "Look")])))
        _ = chat.apply(.messageAdded(message: Self.message("2", .person, [.text(text: "Hm")])))
        let before = chat.entries.map(\.id)
        let changed = chat.apply(.cardChanged(card: Self.card("Two", changes: 1)))
        #expect(changed)
        #expect(chat.entries.map(\.id) == before)
        #expect(Self.shown(chat)?.title == "Two")
        _ = chat.apply(.cardChanged(card: Self.card("Two", changes: 1, answer: "{}")))
        _ = chat.apply(.messageAdded(message: Self.message("3", .person, [.text(text: "Pay")], card: "c")))
        let answered = try #require(Self.shown(chat))
        #expect(answered.isAnswered)
        #expect(answered.said == "Pay")
        _ = chat.apply(.cardChanged(card: Self.card("Two", gone: true)))
        #expect(Self.shown(chat) == nil)
    }

    @Test func `a link that is no page is only its words`() throws {
        var chat = Transcript()
        _ = chat.apply(.messageAdded(message: Self.message("1", .ai, [.made(card: Self.card("One"))])))
        let card = try #require(Self.shown(chat))
        #expect(card.parts.contains(.text("Your bank", .body)))
    }

    @Test(arguments: [("2026-12-30", true, false), ("18:05", false, true), ("2026-01-02T03:04", true, true)])
    func `a day and a time stay as they are`(_ text: String, _ hasDate: Bool, _ hasTime: Bool) throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try #require(CardDate.read(text, calendar: calendar))
        #expect(CardDate.text(date, hasDate: hasDate, hasTime: hasTime, calendar: calendar) == text)
    }

    @Test(arguments: ["", "soon", "2026-13-45", "T", "12"]) func `what is no day is none`(_ text: String) {
        #expect(CardDate.read(text) == nil)
    }
}
