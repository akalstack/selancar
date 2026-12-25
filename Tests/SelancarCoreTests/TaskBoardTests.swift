import Foundation
import Testing

@testable import SelancarCore

/// The order of the one list of tasks, and what the AI button says about it.
struct TaskBoardTests {
    private func item(_ name: String, _ state: TaskItem.State, _ age: Double = 0) -> TaskItem {
        TaskItem(id: ChatID(name), title: name, state: state, updatedAt: Date(timeIntervalSince1970: 1000 - age))
    }
    private func names(_ board: TaskBoard) -> [String] { board.items.map(\.title) }

    @Test func `what needs an answer comes first, then what works, then the newest`() {
        let board = TaskBoard([
            item("old", .past, 50), item("new", .news, 5), item("a", .working), item("ask", .needsAnswer), item("b", .paused),
            item("mid", .past, 20),
        ])
        #expect(names(board) == ["ask", "a", "b", "new", "mid", "old"])
        #expect(board.parts.map(\.section) == [.needsAnswer, .working, .past])
        #expect(TaskBoard([]).parts.isEmpty)
    }

    @Test func `a task keeps its place in the list by its own name, whatever part it is in`() {
        let before = TaskBoard([item("a", .working), item("b", .working)]).lines
        let after = TaskBoard([item("a", .past), item("b", .working)]).lines
        #expect(before.map(\.id) == [.heading(.working), .task(ChatID("a")), .task(ChatID("b"))])
        #expect(after.map(\.id) == [.heading(.working), .task(ChatID("b")), .heading(.past), .task(ChatID("a"))])
    }

    @Test func `running tasks keep the order they were dragged into`() throws {
        let items = ["a", "b", "c"].map { item($0, .working) }
        let order = try #require(TaskBoard(items).order(moving: ChatID("c"), to: 0))
        #expect(names(TaskBoard(items, order: order)) == ["c", "a", "b"])
        // One that began since comes after them, and time changes nothing.
        var later = items + [item("d", .working)]
        later[0].updatedAt = .now
        #expect(names(TaskBoard(later, order: order)) == ["c", "a", "b", "d"])
        let board = TaskBoard(items, order: order)
        #expect(board.order(moving: ChatID("a"), by: 1) == ["c", "b", "a"].map(ChatID.init(_:)))
        #expect(board.order(moving: ChatID("c"), by: -1) == nil)
        #expect(TaskBoard([item("x", .past)]).order(moving: ChatID("x"), by: 0) == nil, "history has its own order")
    }

    @Test func `search looks for every word`() {
        let items = [item("Flights to Bali", .working), item("Bali surf spots", .past), item("Taxes", .past)]
        #expect(names(TaskBoard(items, query: "bali")) == ["Flights to Bali", "Bali surf spots"])
        #expect(names(TaskBoard(items, query: "spots BALI ")) == ["Bali surf spots"])
        #expect(TaskBoard(items, query: "nothing").items.isEmpty)
    }

    @Test func `the button says the most important thing`() {
        #expect(AssistantSign([]) == .rest)
        #expect(AssistantSign([item("a", .past)]) == .rest)
        #expect(AssistantSign([item("a", .news), item("b", .past)]) == .news)
        #expect(AssistantSign((0..<10).map { item("\($0)", .working) } + [item("n", .news)]) == .working(10))
        #expect(AssistantSign([item("a", .working), item("b", .needsAnswer), item("c", .paused)]) == .needsAnswer(1))
    }
}
