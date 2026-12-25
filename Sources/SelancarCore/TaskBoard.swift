import Foundation

/// One task or past chat, as the list of tasks sees it.
public struct TaskItem: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable {
        case needsAnswer, working
        /// The person took over.
        case paused
        /// Over, and nobody has looked yet.
        case news
        case past

        public var isRunning: Bool { self != .news && self != .past }
    }

    public let id: ChatID
    public var title: String
    public var state: State
    public var updatedAt: Date

    public init(id: ChatID, title: String, state: State, updatedAt: Date) {
        (self.id, self.title, self.state, self.updatedAt) = (id, title, state, updatedAt)
    }
}

/// The one list of all tasks, which is the chat history too.
public struct TaskBoard: Equatable, Sendable {
    public enum Section: Hashable, Sendable, CaseIterable { case needsAnswer, working, past }

    public struct Part: Equatable, Sendable, Identifiable {
        public var section: Section
        public var items: [TaskItem]
        public var id: Section { section }
    }

    /// Only the ones with something in them.
    public private(set) var parts: [Part]
    public var items: [TaskItem] { parts.flatMap(\.items) }

    /// The list from top to bottom. A task has one place in it whatever part it is in, so its row is the same one when it
    /// goes from one part to another.
    public enum Line: Equatable, Sendable, Identifiable {
        case heading(Section)
        case task(TaskItem)

        public enum ID: Hashable, Sendable { case heading(Section), task(ChatID) }
        public var id: ID {
            switch self {
            case .heading(let section): .heading(section)
            case .task(let item): .task(item.id)
            }
        }
    }

    public var lines: [Line] { parts.flatMap { [.heading($0.section)] + $0.items.map(Line.task) } }

    /// What needs an answer, what works, then everything else with the newest first.
    /// - Parameters:
    ///   - order: How the person dragged the running ones. Those that are not in it come after them, as they began.
    ///   - query: Every word has to be somewhere in the name.
    public init(_ all: [TaskItem], order: [ChatID] = [], query: String = "") {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        let all = all.filter { item in
            let title = item.title.lowercased()
            return words.allSatisfy { title.contains($0) }
        }
        let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        func arranged(_ items: [TaskItem]) -> [TaskItem] {
            items.enumerated().sorted { a, b in
                (places[a.element.id] ?? .max, a.offset) < (places[b.element.id] ?? .max, b.offset)
            }.map(\.element)
        }
        let asking = arranged(all.filter { $0.state == .needsAnswer })
        let working = arranged(all.filter { $0.state == .working || $0.state == .paused })
        let past = all.filter { !$0.state.isRunning }.enumerated().sorted { a, b in
            // Sorting must not turn around two of the same moment.
            a.element.updatedAt == b.element.updatedAt
                ? a.offset < b.offset : a.element.updatedAt > b.element.updatedAt
        }.map(\.element)
        parts = [
            Part(section: .needsAnswer, items: asking), Part(section: .working, items: working),
            Part(section: .past, items: past),
        ]
        .filter { !$0.items.isEmpty }
    }

    /// Running tasks in a new order: one of them goes a step up or down among its own kind.
    /// - Returns: Nil when it is at the end already, or does not run.
    public func order(moving id: ChatID, by offset: Int) -> [ChatID]? {
        guard let part = parts.first(where: { $0.items.contains { $0.id == id } }), part.section != .past,
            let index = part.items.firstIndex(where: { $0.id == id }), part.items.indices.contains(index + offset)
        else { return nil }
        return order(moving: id, to: index + offset)
    }

    /// - Parameter place: Counted without the one that moves.
    public func order(moving id: ChatID, to place: Int) -> [ChatID]? {
        var parts = parts.filter { $0.section != .past }
        guard let index = parts.firstIndex(where: { $0.items.contains { $0.id == id } }),
            let from = parts[index].items.firstIndex(where: { $0.id == id })
        else { return nil }
        let item = parts[index].items.remove(at: from)
        parts[index].items.insert(item, at: min(max(place, 0), parts[index].items.count))
        return parts.flatMap(\.items).map(\.id)
    }
}

/// What the AI button says. The most important thing wins.
public enum AssistantSign: Equatable, Sendable {
    case rest
    /// Something ended and nobody has looked yet.
    case news
    case working(Int)
    case needsAnswer(Int)

    public init(_ items: some Sequence<TaskItem>) {
        var asking = 0, running = 0, hasNews = false
        for item in items {
            switch item.state {
            case .needsAnswer: asking += 1
            case .working, .paused: running += 1
            case .news: hasNews = true
            case .past: break
            }
        }
        self = asking > 0 ? .needsAnswer(asking) : running > 0 ? .working(running) : hasNews ? .news : .rest
    }

    /// How wide the button is for it, so the address bar can make room.
    public var width: CGFloat {
        switch self {
        case .rest, .news: ShellLayout.button
        case .working(let count): count < 10 ? 50 : 58
        case .needsAnswer: 92
        }
    }
}
