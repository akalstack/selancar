import Foundation
import SelancarAI
import SelancarCore
import Testing

@testable import Selancar

struct AnswerCardTests {
    private static func message(_ id: String, _ author: Author, _ parts: [MessagePart], card: String? = nil) -> CoreMessage {
        CoreMessage(
            id: id, author: author, parts: parts, attachments: [], at: 0, ai: nil, ending: author == .ai ? .done : nil, card: card
        )
    }

    private static func item(_ name: String, source: String? = nil) -> CardItem {
        CardItem(name: name, source: source, price: "$ 5", priceReadAt: nil, when: "", note: "", facts: [])
    }

    private static let card = ResultCard(
        id: "c", kind: .choose, title: "Which beach?",
        items: [item("North", source: "https://a.example/north"), item("South", source: "javascript:alert(1)")])

    private static func chat(_ messages: [CoreMessage]) -> Transcript {
        var transcript = Transcript()
        for message in messages { _ = transcript.apply(.messageAdded(message: message)) }
        return transcript
    }

    private static func shown(_ transcript: Transcript) -> AnswerCard? {
        transcript.entries.lazy.compactMap { if case .card(let card) = $0.content { card } else { nil } }.first
    }

    @Test func `a choice shows on its card, also when other messages came between`() throws {
        let first = [
            Self.message("1", .person, [.text(text: "Where?")]), Self.message("2", .ai, [.card(card: Self.card)]),
            Self.message("3", .person, [.text(text: "South")]), Self.message("4", .ai, [.text(text: "What about it?")]),
        ]
        #expect(try #require(Self.shown(Self.chat(first))).chosen == nil, "words that are the same are no choice")
        let chosen = Self.chat(first + [Self.message("5", .person, [.text(text: "South")], card: "c")])
        #expect(try #require(Self.shown(chosen)).chosen == "South")
    }

    @Test func `only an address of the web can be opened from a card`() throws {
        let card = try #require(Self.shown(Self.chat([Self.message("1", .ai, [.card(card: Self.card)])])))
        #expect(card.items.map(\.source) == [URL(string: "https://a.example/north"), nil])
    }

    @Test func `a price without a page that was read says so`() {
        #expect(AnswerCardView.read(AnswerCard.Item("A", price: "$ 5")) == "Not from a page AI read")
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(AnswerCardView.read(.init("A", priceReadAt: today), now: today).hasPrefix("Read at"))
        #expect(AnswerCardView.read(.init("A", priceReadAt: today), now: today + 200_000).hasPrefix("Read on"))
    }

    @Test func `the rows of a comparison come once and in order`() {
        let card = AnswerCard(
            id: "a", kind: .compare, title: "",
            items: [
                .init("A", facts: [.init("Size", "M"), .init("Fins", "2")]),
                .init("B", facts: [.init("Weight", "3"), .init("Size", "L")]),
            ])
        #expect(card.labels == ["Size", "Fins", "Weight"])
    }
}
