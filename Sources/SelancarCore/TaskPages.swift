import Foundation

/// A page that AI works on in one task. A task can have several at once.
public struct TaskPage: Identifiable, Equatable, Sendable {
    public enum Doing: Int, Sendable {
        /// Nothing goes on there right now. AI may come back.
        case done
        /// The person has it.
        case paused
        case reading, acting, needsAnswer

        /// For VoiceOver, and below the pointer.
        public var words: String {
            switch self {
            case .done: "done"
            case .paused: say("paused, you’re in control")
            case .reading, .acting: "working"
            case .needsAnswer: say("needs an answer")
            }
        }
    }

    public let id: TabID
    public var doing: Doing
    /// Since when it does that.
    public var since: Date

    public init(id: TabID, doing: Doing, since: Date) {
        self.id = id
        self.doing = doing
        self.since = since
    }
}

/// The pages of one task, in the order AI came to them. This order never changes while they work.
public struct TaskPages: Equatable, Sendable {
    /// More would be too many small icons. The rest is a number.
    public static let shown = 6
    /// Pages that are shown together, which is also how many AI works on at once.
    public static let together = 4

    public private(set) var all: [TaskPage] = []
    /// Steps under way on each page.
    private var steps: [TabID: Int] = [:]

    public init(_ all: [TaskPage] = []) { self.all = all }

    /// A step begins on this page.
    public mutating func begin(_ tab: TabID, _ doing: TaskPage.Doing, at now: Date) {
        steps[tab, default: 0] += 1
        set(tab, doing, at: now)
    }

    public mutating func end(_ tab: TabID, at now: Date) {
        guard let count = steps[tab] else { return }
        steps[tab] = count > 1 ? count - 1 : nil
        if count == 1, page(tab)?.doing != .paused { set(tab, .done, at: now) }
    }

    public mutating func set(_ tab: TabID, _ doing: TaskPage.Doing, at now: Date) {
        guard let index = all.firstIndex(where: { $0.id == tab }) else {
            all.append(TaskPage(id: tab, doing: doing, since: now))
            return
        }
        guard all[index].doing != doing else { return }
        all[index].doing = doing
        all[index].since = now
    }

    public mutating func remove(_ tab: TabID) {
        steps[tab] = nil
        all.removeAll { $0.id == tab }
    }

    public func page(_ tab: TabID) -> TaskPage? { all.first { $0.id == tab } }

    /// AI works there, or did a moment ago, so a click of the person means this page.
    public func isInUse(_ tab: TabID, at now: Date) -> Bool {
        guard let page = page(tab) else { return false }
        return page.doing != .done || now.timeIntervalSince(page.since) < 10
    }
}

extension [TaskPage] {
    /// The four that are shown beside each other, in their usual order. What is shown already stays, and only a page that
    /// has rested for three seconds gives way to one where something goes on.
    /// - Returns: The pages, and how long until another one may come in, when nothing else happens.
    public func together(after shown: [TabID], at now: Date) -> (pages: [TaskPage], wait: TimeInterval?) {
        var chosen = filter { shown.contains($0.id) }
        var others = filter { page in !chosen.contains { $0.id == page.id } }
        func next() -> TaskPage? {
            guard let best = others.map(\.doing.rank).max(), let index = others.lastIndex(where: { $0.doing.rank == best })
            else { return nil }
            return others.remove(at: index)
        }
        while chosen.count < TaskPages.together, let page = next() { chosen.append(page) }
        chosen = Array(chosen.prefix(TaskPages.together))
        var wait: TimeInterval?
        while let page = next(), page.doing.rank > 0 {
            guard let resting = chosen.filter({ $0.doing.rank == 0 }).min(by: { $0.since < $1.since }) else {
                // Everything here works. Only a question may take a place.
                if page.doing == .needsAnswer, let last = chosen.lastIndex(where: { $0.doing != .needsAnswer }) {
                    chosen[last] = page
                }
                continue
            }
            let left = PageChoice.rest - now.timeIntervalSince(resting.since)
            if left > 0, page.doing != .needsAnswer {
                wait = Swift.min(wait ?? left, left)
                continue
            }
            chosen.removeAll { $0.id == resting.id }
            chosen.append(page)
        }
        return (filter { page in chosen.contains { $0.id == page.id } }, wait)
    }
}

/// Which page of a task the live picture shows. It rests at least three seconds on one, except when another needs an
/// answer. A page the person chose stays until AI is done with it.
public struct PageChoice: Equatable, Sendable {
    public static let rest: TimeInterval = 3

    public private(set) var shown: TabID?
    /// What the person chose.
    public private(set) var kept: TabID?
    private var shownAt = Date.distantPast

    public init() {}

    public mutating func keep(_ tab: TabID, at now: Date) {
        kept = tab
        show(tab, at: now)
    }

    /// - Returns: How long until it is worth looking again, when nothing else happens. Nil when there is no reason to.
    @discardableResult
    public mutating func update(_ pages: [TaskPage], at now: Date) -> TimeInterval? {
        if let chosen = kept {
            if let page = pages.first(where: { $0.id == chosen }) {
                let left = page.doing == .done ? Self.rest - now.timeIntervalSince(page.since) : Self.rest
                if left > 0 { return page.doing == .done ? left : nil }
            }
            kept = nil
        }
        let current = pages.first { $0.id == shown }
        guard let best = pages.max(by: { $0.doing.rank < $1.doing.rank })?.doing.rank, best > 0 else {
            // Nothing works. What was shown stays, and a page that was closed gives way.
            if current == nil { show(pages.last?.id, at: now) }
            return nil
        }
        if current?.doing.rank == best { return nil }
        guard let next = pages.first(where: { $0.doing.rank == best }) else { return nil }
        let left = Self.rest - now.timeIntervalSince(shownAt)
        if next.doing != .needsAnswer, current != nil, left > 0 { return left }
        show(next.id, at: now)
        return nil
    }

    private mutating func show(_ tab: TabID?, at now: Date) {
        guard shown != tab else { return }
        shown = tab
        shownAt = now
    }
}

extension TaskPage.Doing {
    /// A page the person has says no more than one that is done.
    fileprivate var rank: Int { self == .paused ? 0 : rawValue }
}
