import CoreGraphics
import Foundation
import Testing

@testable import SelancarCore

/// The film of a Replay: what is seen at each moment of it, and the story beside it.
struct FilmTests {
    private let mark = CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.1)

    private func step(
        _ id: String, _ kind: FilmStep.Kind, _ picture: String? = nil, _ change: (inout FilmStep) -> Void = { _ in }
    )
        -> FilmStep
    {
        var step = FilmStep(id: id, kind: kind)
        (step.picture, step.site) = (picture, "a.example")
        change(&step)
        return step
    }

    private func moments(_ film: Film, isCalm: Bool = false) -> [Film.Moment] {
        stride(from: 0, to: film.length, by: 1.0 / 60).map { film.moment(at: $0, isCalm: isCalm) }
    }

    @Test func `a click glides there, stands still, presses, and only then the page changes`() throws {
        let film = Film([
            step("a", .clicked, "before") { ($0.mark, $0.after) = (mark, "after") }
        ])
        let all = moments(film), target = CGPoint(x: 0.5, y: 0.25)
        let press = try #require(all.firstIndex { $0.ring != nil })
        let change = try #require(all.firstIndex { $0.sheets.contains { $0.picture == "after" } })
        #expect(all[0].pointer != nil && all[0].pointer != target)
        // It stands still for a moment before it presses.
        #expect(all[(press - 5)..<press].allSatisfy { $0.pointer == target && $0.ring == nil })
        #expect(press < change && all[change].ring == nil && all.last?.sheets == [.init(picture: "after")])
    }

    @Test(arguments: [0.01, 0.5, 0.99])
    func `no way takes the pointer longer than half a second`(place: Double) throws {
        let film = Film([step("a", .clicked, "p") { $0.mark = CGRect(x: place, y: place, width: 0, height: 0) }])
        let all = moments(film), end = CGPoint(x: place, y: place)
        // The picture stands before it leaves, so only its way counts.
        let last = try #require(all.last { $0.pointer != nil }?.pointer)
        #expect(hypot(last.x - end.x, last.y - end.y) < 0.001)
        #expect(zip(all, all.dropFirst()).count { $0.pointer != $1.pointer } <= 31)
    }

    @Test func `a covered field shows the same at every moment, whatever was typed`() {
        func film(_ length: Double) -> Film {
            Film([
                step("a", .typed, "p") {
                    ($0.mark, $0.isCovered) = (mark, true)
                    // The core may need longer for more letters. That shows nowhere.
                    ($0.start, $0.end) = (.init(timeIntervalSince1970: 0), .init(timeIntervalSince1970: length))
                },
                step("b", .read, "p") { $0.start = .init(timeIntervalSince1970: length + 1) },
            ])
        }
        #expect(moments(film(0.1)) == moments(film(2)))
        #expect(moments(film(1)).map(\.dots).max() == Film.dots)
    }

    @Test func `typed words appear in the field from its start, and nothing else of the new page`() throws {
        let film = Film([
            step("a", .read, "empty"),
            step("b", .typed, "full") { ($0.mark, $0.moved) = (mark, 0) },
        ])
        let parts = moments(film).filter { $0.step == 1 }.flatMap(\.sheets).compactMap(\.part)
        #expect(parts.count > 5)
        #expect(parts.allSatisfy { $0.minX == mark.minX && mark.insetBy(dx: -1e-9, dy: -1e-9).contains($0) })
        #expect(parts.map(\.width) == parts.map(\.width).sorted())
        #expect(film.moment(at: film.length).sheets == [.init(picture: "full")])
    }

    @Test func `both pages move together when it scrolls`() {
        let film = Film([step("a", .read, "top"), step("b", .scrolled, "below") { $0.moved = 0.5 }])
        let moving = moments(film).filter { $0.sheets.count == 2 }
        #expect(!moving.isEmpty)
        for moment in moving { #expect(abs(moment.sheets[1].offset - moment.sheets[0].offset - 0.5) < 1e-9) }
        // Another page has nothing to do with the one before.
        let other = moments(Film([step("a", .read, "one"), step("b", .opened, "two")]))
        #expect(other.flatMap(\.sheets).allSatisfy { $0.offset == 0 })
    }

    @Test func `a step without a picture never shows the page of another one`() {
        let film = Film([step("a", .read, "one"), step("b", .clicked) { $0.mark = mark }, step("c", .read, "two")])
        for moment in moments(film) where moment.step == 1 {
            #expect(moment.sheets.isEmpty && moment.pointer == nil && moment.glow == 0)
        }
    }

    @Test func `a question stands there before the step it belongs to`() throws {
        let film = Film([
            step("a", .clicked, "p") { ($0.mark, $0.cards) = (mark, ["Send it? Allowed once", "Which one? The blue one"]) }
        ])
        let all = moments(film), last = try #require(all.lastIndex { $0.card != nil })
        #expect(all.compactMap(\.card) == all.compactMap(\.card).sorted() && all[0].card == 0 && all[last].card == 1)
        #expect(all[...last].allSatisfy { $0.ring == nil })
    }

    @Test func `waiting is left out, and the line says how long it was`() {
        let film = Film(
            (0..<20).map { index in
                step("\(index)", .read, "p\(index)") {
                    $0.start = .init(timeIntervalSince1970: Double(index) * 100)
                    $0.end = .init(timeIntervalSince1970: Double(index) * 100 + 2)
                }
            })
        #expect(film.length < 45 && film.gaps.count == 19 && film.gaps[0].seconds == 98)
    }

    @Test func `with Reduce Motion each step stands there finished`() {
        let film = Film([
            step("a", .read, "top"), step("b", .scrolled, "below") { $0.moved = 0.5 },
            step("c", .clicked, "below") { ($0.mark, $0.after) = (mark, "next") },
        ])
        for moment in moments(film, isCalm: true) {
            #expect(moment.sheets.count == 1 && moment.sheets[0].offset == 0 && moment.light == nil)
        }
        #expect(Set(moments(film, isCalm: true).filter { $0.step == 2 }.map { String(describing: $0.pointer) }).count == 1)
    }

    @Test func `also with Reduce Motion the page a press led to is seen`() throws {
        let film = Film([step("a", .clicked, "one") { ($0.mark, $0.after) = (mark, "next") }])
        #expect(film.moment(at: 0, isCalm: true).sheets == [.init(picture: "one")])
        #expect(film.moment(at: film.length - 0.01, isCalm: true).sheets == [.init(picture: "next")])
    }

    @Test func `going to a step shows its target and the page before it changes`() {
        let film = Film([step("a", .read, "one"), step("b", .clicked, "two") { ($0.mark, $0.after) = (mark, "three") }])
        let moment = film.moment(at: film.rest(of: 1))
        #expect(moment.step == 1 && moment.sheets == [.init(picture: "two")] && moment.glow == 1)
        #expect(moment.pointer == CGPoint(x: 0.5, y: 0.25))
    }

    @Test func `a film of nothing is empty`() {
        let film = Film([])
        #expect(film.length == 0 && film.moment(at: 3) == Film.Moment() && film.scene(at: 0) == nil && film.rest(of: 4) == 0)
    }

    // MARK: The story

    private func story(_ steps: [(kind: FilmStep.Kind, title: String, site: String)]) -> FilmStory {
        let all = steps.enumerated().map { index, one in
            step("s\(index)", one.kind, "p\(index)") { $0.site = one.site }
        }
        let middle = steps.enumerated().map { FilmStory.Event.step($0, title: $1.title) }
        return FilmStory([.question(id: "q", "Compare them")] + middle + [.answer(id: "a", "The first one")], all)
    }

    @Test func `what was asked comes first, then a part for each site, and the answer last`() {
        let story = story([
            (.read, "Read Terms", "a.example"), (.clicked, "Clicked Next", "a.example"), (.read, "Read Prices", "b.example"),
        ])
        #expect(story.parts.map(\.site) == [nil, "a.example", "b.example", nil])
        #expect(story.parts.first?.lines.first?.content == .question("Compare them"))
        #expect(story.parts.last?.lines.first?.content == .answer("The first one"))
        #expect(story.parts[1].lines.map(\.content) == [.step([0]), .step([1])])
    }

    @Test func `the same step several times is one line`() {
        let story = story([
            (.read, "Read Terms", "a.example"), (.read, "Read Terms", "a.example"), (.read, "Read Terms", "a.example"),
            (.read, "Read Prices", "a.example"),
        ])
        #expect(story.parts[1].lines.map(\.content) == [.step([0, 1, 2]), .step([3])])
        #expect(story.line(of: 1) == story.line(of: 0) && story.line(of: 3) != story.line(of: 0))
    }

    @Test func `a page that was only passed is no line, and its step still leads to one`() {
        let story = story([
            (.opened, "Opened a.example", "a.example"), (.opened, "Opened b.example", "b.example"),
            (.read, "Read Prices", "b.example"),
        ])
        #expect(story.parts.map(\.site) == [nil, "b.example", nil])
        #expect(story.line(of: 0) == story.line(of: 1) && story.line(of: 0) != nil)
    }
}
