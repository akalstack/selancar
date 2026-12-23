import Foundation

/// One window as it was, for the next start.
public struct SavedWindow: Equatable, Sendable, Codable {
    public var profile: Profile.ID
    public var tabs: TabList
    /// What was typed in a new tab and not sent.
    public var drafts: [TabID: String]
    /// What else waits in the inputs. Nil in files of older versions.
    public var inputs: [TabID: SavedInput]?
    public var frame: CGRect?
    /// Profiles that share a window have the same number. Nil in files of older versions, where each had its own.
    public var place: Int?
    /// Another profile was in view in that window.
    public var isAway: Bool?

    public init(
        profile: Profile.ID, tabs: TabList, drafts: [TabID: String] = [:], inputs: [TabID: SavedInput] = [:],
        frame: CGRect? = nil,
        place: Int? = nil, isAway: Bool = false
    ) {
        self.place = place
        self.isAway = isAway ? true : nil
        self.profile = profile
        self.tabs = tabs
        self.drafts = drafts
        self.inputs = inputs
        self.frame = frame
    }
}

/// What goes with a message that was not sent. Its words are in `drafts`.
public struct SavedInput: Equatable, Sendable, Codable {
    /// A picture or a long text has a copy of its own. A file stays where the person has it.
    public struct File: Equatable, Sendable, Codable {
        public var id: UUID
        public var name: String
        public var mime: String
        public var size: Int
        public var path: String?

        public init(id: UUID, name: String, mime: String, size: Int, path: String?) {
            (self.id, self.name, self.mime, self.size, self.path) = (id, name, mime, size, path)
        }
    }

    public var tabs: [TabID]
    public var files: [File]
    /// The chat it was for.
    public var chat: String?

    public init(tabs: [TabID] = [], files: [File] = [], chat: String? = nil) {
        (self.tabs, self.files, self.chat) = (tabs, files, chat)
    }

    public var isEmpty: Bool { tabs.isEmpty && files.isEmpty && chat == nil }
}

/// What the person wants to see at the start.
public enum StartChoice: String, CaseIterable, Sendable, Identifiable {
    case lastTabs, newTab
    public var id: Self { self }
}

/// Every window that was open. Private ones are never in here.
public struct SavedSession: Equatable, Sendable, Codable {
    public var windows: [SavedWindow] = []
    /// False while Selancar runs. Still false at the next start, it crashed.
    public var endedWell = true
    /// Crashes in a row, soon after the start.
    public var crashes = 0
    /// It quit for an update, so the next start brings everything back. Nil in files of older versions.
    public var isRestarting: Bool?

    public init(windows: [SavedWindow] = []) { self.windows = windows }

    /// What to open now. A page that crashes Selancar every time must not come into view again, so after two crashes in a
    /// row it stays asleep behind a new tab.
    public func start(_ choice: StartChoice) -> (windows: [SavedWindow], crashes: Int, opensNewTab: Bool) {
        let crashes = endedWell ? 0 : crashes + 1
        let choice = isRestarting == true ? .lastTabs : choice
        let windows = windows.compactMap { window -> SavedWindow? in
            var window = window
            if choice == .newTab {
                window.tabs.keepOnlyPinned()
                window.drafts = [:]
                window.inputs = nil
            }
            return window.tabs.all.isEmpty ? nil : window
        }
        // After a crash everything comes back, whatever was chosen: it was not closed on purpose.
        let kept = endedWell ? windows : self.windows.filter { !$0.tabs.all.isEmpty }
        return (kept, crashes, crashes >= 2 || (endedWell && choice == .newTab))
    }
}

extension SavedSession {
    /// What shared a window, the profile in view first.
    public static func byWindow(_ windows: [SavedWindow]) -> [[SavedWindow]] {
        var found: [[SavedWindow]] = [], numbers: [Int: Int] = [:]
        for window in windows {
            if let place = window.place, let index = numbers[place] {
                if window.isAway == true { found[index].append(window) } else { found[index].insert(window, at: 0) }
            } else {
                if let place = window.place { numbers[place] = found.count }
                found.append([window])
            }
        }
        return found
    }
}

extension TabList {
    /// Tabs that hold nothing are not worth keeping: an empty new tab, unless something is typed in it.
    public func saved(drafts: [TabID: String], inputs: [TabID: SavedInput] = [:]) -> TabList {
        var next = self
        let empty = tabs.filter { $0.url == nil && drafts[$0.id]?.isEmpty ?? true && inputs[$0.id]?.files.isEmpty ?? true }
            .map(\.id)
        next.close(empty, remembers: false)
        return next
    }

    mutating func keepOnlyPinned() { close((regular + aside).map(\.id), remembers: false) }
}

extension TabID {
    /// For the names of files that belong to a tab.
    public var fileName: String { rawValue.uuidString }
}
