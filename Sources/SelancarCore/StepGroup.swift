import Foundation

/// One thing AI did for an answer. What a step is called is decided here and nowhere else.
public struct WorkStep: Equatable, Sendable, Identifiable {
    public enum Action: Equatable, Sendable, CaseIterable {
        case search, read, open, click, fill
        case find, scroll, wait
        /// Showed something of the browser, or looked through tabs and history.
        case look

        /// Small actions get no line of their own. They count under the step before them.
        public var isMinor: Bool { self == .find || self == .scroll || self == .wait }
    }

    public enum State: Equatable, Sendable { case running, done, failed }

    public let id: Int
    /// Its name in the core, for Replay.
    public var core: String?
    public var action: Action
    /// The page, the link or the words it was about.
    public var subject: String
    public var page: URL?
    public var state = State.running
    public var startedAt: Date
    public var endedAt: Date?
    /// What it is called when that is known already: "Clicked Add to cart on tokopedia.com".
    public var names: Names?
    /// The same without the site, when `names` say it.
    public var here: Names?
    /// It only showed or looked through something, and changed nothing in the browser.
    public var isLook: Bool
    /// The id of the connector it used.
    public var connector: String?

    /// Whole sentences, because a language may say each in its own way.
    public struct Names: Equatable, Sendable {
        public var doing: String
        public var done: String
        public var couldNot: String

        public init(doing: String, done: String, couldNot: String) {
            (self.doing, self.done, self.couldNot) = (doing, done, couldNot)
        }

        /// For a chat from before there were three. Nothing that failed is said as done.
        public init(only title: String) { self.init(doing: title, done: title, couldNot: say("This did not work: \(title)")) }

        func words(_ state: State) -> String {
            switch state {
            case .running: doing
            case .done: done
            case .failed: couldNot
            }
        }
    }

    public init(
        id: Int, action: Action, subject: String, page: URL? = nil, startedAt: Date, names: Names? = nil, here: Names? = nil,
        isLook: Bool = false
    ) {
        (self.names, self.here, self.isLook) = (names, here, isLook)
        self.id = id
        self.action = action
        self.subject = subject
        self.page = page
        self.startedAt = startedAt
    }

    public var site: String? { page?.siteName }

    /// Plain words for one step. No tool names, code or raw data.
    public var words: String { words(namesSite: true) }

    /// - Parameter namesSite: False below a line that already names it.
    public func words(namesSite: Bool) -> String {
        if let names { return (namesSite ? names : here ?? names).words(state) }
        if namesSite, let site, let words = words(on: site) { return words }
        return switch (action, state) {
        case (.search, .running): say("Searching for “\(subject)”")
        case (.search, .done): say("Searched for “\(subject)”")
        case (.search, .failed): say("Could not search for “\(subject)”")
        case (.read, .running): say("Reading \(subject)")
        case (.read, .done): say("Read \(subject)")
        case (.read, .failed): say("Could not read \(subject)")
        case (.open, .running): say("Opening \(subject)")
        case (.open, .done): say("Opened \(subject)")
        case (.open, .failed): say("Could not open \(subject)")
        case (.click, .running): say("Clicking \(subject)")
        case (.click, .done): say("Clicked \(subject)")
        case (.click, .failed): say("Could not click \(subject)")
        case (.fill, .running): say("Filling in \(subject)")
        case (.fill, .done): say("Filled in \(subject)")
        case (.fill, .failed): say("Could not fill in \(subject)")
        case (.find, .running): say("Looking for “\(subject)”")
        case (.find, .done): say("Found “\(subject)”")
        case (.find, .failed): say("Could not find “\(subject)”")
        case (.scroll, _): say("Scrolled")
        case (.wait, _): say("Waited for the page")
        case (.look, _): subject
        }
    }

    /// What happens to one thing on a page, with the site.
    private func words(on site: String) -> String? {
        switch (action, state) {
        case (.click, .running): say("Clicking \(subject) on \(site)")
        case (.click, .done): say("Clicked \(subject) on \(site)")
        case (.click, .failed): say("Could not click \(subject) on \(site)")
        case (.fill, .running): say("Filling in \(subject) on \(site)")
        case (.fill, .done): say("Filled in \(subject) on \(site)")
        case (.fill, .failed): say("Could not fill in \(subject) on \(site)")
        default: nil
        }
    }

    /// The same action several times: "Read 12 pages".
    static func words(for action: Action, times count: Int) -> String {
        switch action {
        case .search: say(count, "Searched once", "Searched \(count) times")
        case .read: say(count, "Read 1 page", "Read \(count) pages")
        case .open: say(count, "Opened 1 page", "Opened \(count) pages")
        case .click: say(count, "Clicked once", "Clicked \(count) times")
        case .fill: say(count, "Filled in 1 field", "Filled in \(count) fields")
        case .find: say(count, "Looked for something once", "Looked for something \(count) times")
        case .scroll: say(count, "Scrolled once", "Scrolled \(count) times")
        case .wait: say(count, "Waited once", "Waited \(count) times")
        case .look: say(count, "Looked through the browser once", "Looked through the browser \(count) times")
        }
    }
}

/// Steps that follow each other, as few lines as possible.
public struct StepGroup: Equatable, Sendable {
    /// Steps shown before "Show earlier".
    public static let shownLines = 8
    /// Site icons shown before "+7".
    public static let shownSites = 5

    public private(set) var steps: [WorkStep] = []
    /// Nothing is added any more.
    public private(set) var isSettled = false

    public init() {}

    /// Steps that are kept elsewhere.
    public init(_ steps: [WorkStep], isSettled: Bool) {
        self.steps = steps
        self.isSettled = isSettled
    }

    mutating func begin(_ step: WorkStep) {
        end(.done, at: step.startedAt)
        steps.append(step)
        isSettled = false
    }

    mutating func end(_ state: WorkStep.State, at date: Date) {
        guard let last = steps.indices.last, steps[last].state == .running else { return }
        steps[last].state = state
        steps[last].endedAt = date
    }

    mutating func settle(at date: Date) {
        end(.done, at: date)
        isSettled = true
    }

    /// Each site once, in the order AI came to it.
    public var sites: [String] {
        var seen: Set<String> = []
        return steps.compactMap(\.site).filter { seen.insert($0).inserted }
    }

    public var seconds: Int {
        guard let first = steps.first, let end = steps.last?.endedAt else { return 0 }
        return Int(end.timeIntervalSince(first.startedAt).rounded())
    }

    /// "Read 12 pages, opened 2 pages, 40 s"
    public var summary: String {
        var parts = Self.counts(of: steps.filter { !$0.action.isMinor }, limit: 3)
        if parts.count == 1, let only = steps.first(where: { !$0.action.isMinor && $0.state != .failed }),
            steps.count(where: { !$0.action.isMinor && $0.state != .failed }) == 1
        {
            parts = [only.words]
        }
        if parts.isEmpty { parts = [steps.last { !$0.action.isMinor }?.words ?? say("Looked at the page")] }
        if seconds > 0 { parts.append(Self.duration(seconds)) }
        return parts.joined(separator: ", ")
    }

    public static func duration(_ seconds: Int) -> String {
        guard seconds >= 60 else { return say("\(seconds) s") }
        return seconds % 60 == 0 ? say("\(seconds / 60) min") : say("\(seconds / 60) min \(seconds % 60) s")
    }

    private static func counts(of steps: [WorkStep], limit: Int) -> [String] {
        var counts: [(WorkStep.Action, Int)] = []
        for step in steps where step.state != .failed {
            if let index = counts.firstIndex(where: { $0.0 == step.action }) {
                counts[index].1 += 1
            } else {
                counts.append((step.action, 1))
            }
        }
        return counts.prefix(limit).enumerated().map { index, part in
            let words = Self.words(for: part.0, times: part.1, steps)
            return index == 0 ? words : words.prefix(1).lowercased() + words.dropFirst()
        }
    }

    /// What AI does with Selancar itself is of many kinds, so one is named and several are only looks when all of them are.
    private static func words(for action: WorkStep.Action, times count: Int, _ steps: [WorkStep]) -> String {
        guard action == .look else { return WorkStep.words(for: action, times: count) }
        let own = steps.filter { $0.action == .look && $0.state != .failed }
        if count == 1, let only = own.first { return only.words }
        return own.allSatisfy(\.isLook) ? WorkStep.words(for: action, times: count) : say("Did \(count) things in Selancar")
    }

    /// One line of an opened group. It stands for one step or for several that belong together.
    public struct Line: Equatable, Sendable, Identifiable {
        /// That of its first step, so an open line stays open while more steps join it.
        public let id: Int
        public var title: String
        /// What happened along the way: "scrolled twice".
        public var detail: String
        public var state: WorkStep.State
        public var page: URL?
        /// More than one: the line opens into a list.
        public var steps: [WorkStep]
        public var isSite = false
        /// The one all of its steps used.
        public var connector: String? {
            guard let first = steps.first?.connector, steps.allSatisfy({ $0.connector == first }) else { return nil }
            return first
        }
    }

    /// The lines of the opened group, oldest first.
    public var lines: [Line] {
        let inOrder = linesInOrder(steps)
        guard isSettled, inOrder.count > Self.shownLines, sites.count > 1 else { return inOrder }
        return linesBySite
    }

    private func linesInOrder(_ steps: [WorkStep]) -> [Line] {
        var runs: [(main: [WorkStep], minor: [WorkStep])] = []
        for step in steps {
            if step.action.isMinor {
                if runs.isEmpty { runs.append(([], [])) }
                runs[runs.count - 1].minor.append(step)
            } else if let last = runs.last, let first = last.main.first,
                first.action == step.action, first.state != .failed, step.state != .failed
            {
                runs[runs.count - 1].main.append(step)
            } else if let last = runs.last, last.main.isEmpty {
                runs[runs.count - 1].main.append(step)
            } else {
                runs.append(([step], []))
            }
        }
        return runs.map { main, minor in
            guard let first = main.first else {
                return Line(
                    id: minor[0].id, title: minor.last!.words, detail: "", state: minor.last!.state, page: minor[0].page,
                    steps: minor)
            }
            let small = Self.counts(of: minor, limit: 2).joined(separator: ", ")
            return Line(
                id: first.id,
                title: main.count == 1 ? first.words : Self.words(for: first.action, times: main.count, main),
                detail: small.prefix(1).lowercased() + small.dropFirst(),
                state: main.last!.state, page: main.count == 1 ? first.page : nil, steps: main)
        }
    }

    private var linesBySite: [Line] {
        var groups: [(site: String?, steps: [WorkStep])] = []
        for step in steps {
            let site = step.site ?? groups.last?.site
            if let index = groups.firstIndex(where: { $0.site == site }) {
                groups[index].steps.append(step)
            } else {
                groups.append((site, [step]))
            }
        }
        return groups.map { site, steps in
            let main = steps.filter { !$0.action.isMinor }
            let words = Self.counts(of: main, limit: 3).joined(separator: ", ")
            return Line(
                id: steps[0].id, title: site ?? say("Other steps"), detail: words.prefix(1).lowercased() + words.dropFirst(),
                state: .done, page: steps[0].page, steps: main, isSite: true)
        }
    }
}
