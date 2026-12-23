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
    public var action: Action
    /// The page, the link or the words it was about.
    public var subject: String
    public var page: URL?
    public var state = State.running
    public var startedAt: Date
    public var endedAt: Date?
    /// What it is called when that is known already: "Clicked Add to cart on tokopedia.com".
    public var title: String?

    public init(id: Int, action: Action, subject: String, page: URL? = nil, startedAt: Date, title: String? = nil) {
        self.title = title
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
        let place = namesSite ? site.map { " on \($0)" } ?? "" : ""
        if let title {
            let end = site.map { " on \($0)" } ?? ""
            let short = !namesSite && title.hasSuffix(end) ? String(title.dropLast(end.count)) : title
            return Self.words(short, state)
        }
        return switch (action, state) {
        case (.search, .running): "Searching for “\(subject)”"
        case (.search, .done): "Searched for “\(subject)”"
        case (.search, .failed): "Could not search for “\(subject)”"
        case (.read, .running): "Reading \(subject)"
        case (.read, .done): "Read \(subject)"
        case (.read, .failed): "Could not read \(subject)"
        case (.open, .running): "Opening \(subject)"
        case (.open, .done): "Opened \(subject)"
        case (.open, .failed): "Could not open \(subject)"
        case (.click, .running): "Clicking \(subject)\(place)"
        case (.click, .done): "Clicked \(subject)\(place)"
        case (.click, .failed): "Could not click \(subject)\(place)"
        case (.fill, .running): "Filling in \(subject)\(place)"
        case (.fill, .done): "Filled in \(subject)\(place)"
        case (.fill, .failed): "Could not fill in \(subject)\(place)"
        case (.find, .running): "Looking for “\(subject)”"
        case (.find, .done): "Found “\(subject)”"
        case (.find, .failed): "Could not find “\(subject)”"
        case (.scroll, _): "Scrolled"
        case (.wait, _): "Waited for the page"
        case (.look, _): subject
        }
    }

    /// Every title begins with what was done: now, done, and how it reads after "Could not".
    private static let verbs: [(done: String, now: String, base: String)] = [
        ("Read", "Reading", "read"), ("Looked", "Looking", "look"), ("Scrolled", "Scrolling", "scroll"),
        ("Opened", "Opening", "open"), ("Searched", "Searching", "search"), ("Went", "Going", "go"),
        ("Clicked", "Clicking", "click"), ("Typed", "Typing", "type"), ("Filled", "Filling", "fill"),
        ("Chose", "Choosing", "choose"), ("Uploaded", "Uploading", "upload"), ("Showed", "Showing", "show"),
        ("Closed", "Closing", "close"), ("Grouped", "Grouping", "group"), ("Pinned", "Pinning", "pin"),
        ("Unpinned", "Unpinning", "unpin"), ("Moved", "Moving", "move"), ("Bookmarked", "Bookmarking", "bookmark"),
        ("Changed", "Changing", "change"), ("Saved", "Saving", "save"), ("Removed", "Removing", "remove"),
        ("Installed", "Installing", "install"), ("Set", "Setting", "set"), ("Made", "Making", "make"),
        ("Remembered", "Remembering", "remember"), ("Checked", "Checking", "check"), ("Used", "Using", "use"),
    ]

    public static func words(_ title: String, _ state: State) -> String {
        // What the person does. Until they did, it only says who is waited for.
        if state != .done, title.hasPrefix("You ") { return state == .running ? "Waiting for you" : "Waited for you" }
        guard state != .done,
            let verb = verbs.first(where: { verb in
                title.hasPrefix(verb.done) && !(title.dropFirst(verb.done.count).first?.isLetter ?? false)
            })
        else {
            return title
        }
        return (state == .running ? verb.now : "Could not " + verb.base) + title.dropFirst(verb.done.count)
    }

    /// The same action several times: "Read 12 pages".
    static func words(for action: Action, times count: Int) -> String {
        let times = count == 1 ? "once" : count == 2 ? "twice" : "\(count) times"
        return switch action {
        case .search: "Searched \(times)"
        case .read: count == 1 ? "Read 1 page" : "Read \(count) pages"
        case .open: count == 1 ? "Opened 1 page" : "Opened \(count) pages"
        case .click: "Clicked \(times)"
        case .fill: count == 1 ? "Filled in 1 field" : "Filled in \(count) fields"
        case .find: "Looked for something \(times)"
        case .scroll: "Scrolled \(times)"
        case .wait: "Waited \(times)"
        case .look: "Looked through the browser \(times)"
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
        if parts.isEmpty { parts = [steps.last { !$0.action.isMinor }?.words ?? "Looked at the page"] }
        if seconds > 0 { parts.append(Self.duration(seconds)) }
        return parts.joined(separator: ", ")
    }

    public static func duration(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "\(seconds) s" }
        return seconds % 60 == 0 ? "\(seconds / 60) min" : "\(seconds / 60) min \(seconds % 60) s"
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
        let areLooks = own.allSatisfy { step in
            ["Looked", "Searched", "Showed"].contains { (step.title ?? step.subject).hasPrefix($0) }
        }
        return areLooks ? WorkStep.words(for: action, times: count) : "Did \(count) things in Selancar"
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
                id: steps[0].id, title: site ?? "Other steps", detail: words.prefix(1).lowercased() + words.dropFirst(),
                state: .done, page: steps[0].page, steps: main, isSite: true)
        }
    }
}
