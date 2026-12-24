import Foundation
import Testing

@testable import SelancarCore

@Suite struct TaskPagesTests {
    private let start = Date(timeIntervalSince1970: 1_000)
    private let a = TabID(), b = TabID(), c = TabID()

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
    private func page(_ id: TabID, _ doing: TaskPage.Doing, _ since: TimeInterval = 0) -> TaskPage {
        TaskPage(id: id, doing: doing, since: at(since))
    }

    @Test func `the picture goes to a page that needs an answer, then to a click, then to reading`() {
        var choice = PageChoice()
        choice.update([page(a, .reading), page(b, .acting), page(c, .needsAnswer)], at: at(0))
        #expect(choice.shown == c)
        choice = PageChoice()
        choice.update([page(a, .reading), page(b, .acting)], at: at(0))
        #expect(choice.shown == b)
    }

    @Test func `it rests three seconds on a page, and says when to look again`() {
        var choice = PageChoice()
        choice.update([page(a, .reading)], at: at(0))
        let wait = choice.update([page(a, .reading), page(b, .acting)], at: at(1))
        #expect(choice.shown == a && wait == 2)
        choice.update([page(a, .reading), page(b, .acting)], at: at(3))
        #expect(choice.shown == b)
    }

    @Test func `a page that needs an answer does not wait`() {
        var choice = PageChoice()
        choice.update([page(a, .acting)], at: at(0))
        choice.update([page(a, .acting), page(b, .needsAnswer)], at: at(0.1))
        #expect(choice.shown == b)
        // Another question does not pull it away.
        choice.update([page(a, .needsAnswer), page(b, .needsAnswer)], at: at(9))
        #expect(choice.shown == b)
    }

    @Test func `it never changes more often than every three seconds, whatever the pages do`() {
        var choice = PageChoice(), changes: [TimeInterval] = [], last: TabID?
        for tick in 0..<600 {
            let time = Double(tick) / 10, turn = tick % 3
            choice.update(
                [
                    page(a, turn == 0 ? .acting : .done, time), page(b, turn == 1 ? .acting : .reading, time),
                    page(c, turn == 2 ? .acting : .done, time),
                ], at: at(time))
            if choice.shown != last {
                changes.append(time)
                last = choice.shown
            }
        }
        #expect(zip(changes, changes.dropFirst()).allSatisfy { $1 - $0 >= PageChoice.rest - 0.001 })
    }

    @Test func `what the person chose stays until AI is done with it`() {
        var choice = PageChoice()
        choice.update([page(a, .acting), page(b, .reading)], at: at(0))
        choice.keep(b, at: at(1))
        choice.update([page(a, .needsAnswer), page(b, .reading)], at: at(20))
        #expect(choice.shown == b)
        // A short thought between two steps is not the end.
        let wait = choice.update([page(a, .acting), page(b, .done, 20)], at: at(21))
        #expect(choice.shown == b && wait == 2)
        choice.update([page(a, .acting), page(b, .done, 20)], at: at(23))
        #expect(choice.shown == a && choice.kept == nil)
    }

    @Test func `a closed page gives way, and a rest keeps the picture where it was`() {
        var choice = PageChoice()
        choice.update([page(a, .reading), page(b, .done)], at: at(0))
        choice.update([page(a, .done), page(b, .done)], at: at(9))
        #expect(choice.shown == a)
        choice.update([page(b, .done)], at: at(10))
        #expect(choice.shown == b)
        choice.update([], at: at(11))
        #expect(choice.shown == nil)
    }

    @Test func `the order of the pages stays, and two steps on one page are one page`() {
        var pages = TaskPages()
        pages.begin(a, .reading, at: at(0))
        pages.begin(b, .reading, at: at(0))
        pages.begin(a, .acting, at: at(1))
        pages.end(a, at: at(2))
        #expect(pages.all.map(\.id) == [a, b] && pages.page(a)?.doing == .acting)
        pages.end(a, at: at(3))
        #expect(pages.page(a)?.doing == .done && pages.isInUse(a, at: at(12)) && !pages.isInUse(a, at: at(14)))
    }

    @Test func `four are shown together, and the ones that work are among them`() {
        let more = (0..<4).map { _ in TabID() }
        let pages = [page(a, .needsAnswer), page(b, .done), page(c, .reading)] + more.map { page($0, .done) }
        #expect(pages.together(after: [], at: at(0)).pages.map(\.id) == [a, c, more[2], more[3]])
    }

    @Test func `a page beside the others gives way only after a rest`() {
        let d = TabID(), e = TabID()
        let shown = [a, b, c, d]
        var pages = [page(a, .reading), page(b, .done, 10), page(c, .acting), page(d, .reading), page(e, .reading, 10)]
        let early = pages.together(after: shown, at: at(11))
        #expect(early.pages.map(\.id) == shown && early.wait == 2)
        #expect(pages.together(after: shown, at: at(13)).pages.map(\.id) == [a, c, d, e])
        // A question does not wait, also when all others work.
        pages[1] = page(b, .reading)
        pages[4] = page(e, .needsAnswer, 10)
        #expect(pages.together(after: shown, at: at(10)).pages.map(\.id) == [a, b, c, e])
        // One that was closed leaves its place.
        #expect(pages.dropFirst().map { $0 }.together(after: shown, at: at(10)).pages.count == 4)
    }
}
