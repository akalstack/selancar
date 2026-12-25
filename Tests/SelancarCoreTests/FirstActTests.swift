import Foundation
import Testing

@testable import SelancarCore

struct FirstActTests {
    private let one = ChatID(), two = ChatID()

    @Test func `the card stands below the row that was the last one, and what comes later goes below it`() {
        var first = FirstAct(isKnown: false)
        first.begins(in: one, after: 3)
        first.begins(in: one, after: 9)
        #expect(first.row(in: one, rows: [1, 3, 4, 9], isNewest: true) == 3)
        #expect(first.row(in: one, rows: [10, 11], isNewest: true) == nil, "not again with the next question")
        #expect(first.row(in: two, rows: [1, 3], isNewest: true) == nil)
        #expect(first.row(in: one, rows: [1, 2, 4], isNewest: false) == 2, "its row became a part of another one")
    }

    @Test func `it is said in one chat, and never again once somebody read it`() {
        var first = FirstAct(isKnown: false)
        first.begins(in: one, after: 1)
        first.begins(in: two, after: 1)
        #expect(first.place?.chat == two, "nobody saw it in the first")
        first.wasSeen()
        first.begins(in: one, after: 1)
        #expect(first.place?.chat == two)
        first.gotIt()
        first.begins(in: one, after: 1)
        #expect(first.isKnown && first.place == nil)
        var known = FirstAct(isKnown: true)
        known.begins(in: one, after: 1)
        #expect(known.place == nil)
    }

    @Test func `it is five short lines`() {
        #expect(FirstAct.lines.count == 5 && Set(FirstAct.lines.map(\.id)).count == 5)
        #expect(FirstAct.lines.allSatisfy { ($0.title + " " + $0.text).count <= 80 })
    }

    @Test func `a stopped task counts what was done, and not what failed or only moved the page`() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var chat = Chat(question: "q", at: start)
        #expect(chat.entries.stepsDone == 0)
        for event: AssistantEvent in [
            .step(.open, "Medewi", on: nil), .step(.scroll, "", on: nil), .step(.click, "Book", on: nil), .failedStep,
            .step(.read, "Kuta", on: nil), .finished,
        ] { chat.apply(event, at: start) }
        chat.stop(at: start)
        #expect(chat.entries.stepsDone == 2)
    }
}
