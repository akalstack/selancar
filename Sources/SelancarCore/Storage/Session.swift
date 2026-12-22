import Foundation

/// One window as it was, for the next start.
public struct SavedWindow: Equatable, Sendable, Codable {
    public var profile: Profile.ID
    public var tabs: TabList
    /// What was typed in a new tab and not sent.
    public var drafts: [TabID: String]
    public var frame: CGRect?

    public init(profile: Profile.ID, tabs: TabList, drafts: [TabID: String] = [:], frame: CGRect? = nil) {
        self.profile = profile
        self.tabs = tabs
        self.drafts = drafts
        self.frame = frame
    }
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
            }
            return window.tabs.tabs.isEmpty ? nil : window
        }
        // After a crash everything comes back, whatever was chosen: it was not closed on purpose.
        let kept = endedWell ? windows : self.windows.filter { !$0.tabs.tabs.isEmpty }
        return (kept, crashes, crashes >= 2 || (endedWell && choice == .newTab))
    }
}

extension TabList {
    /// Tabs that hold nothing are not worth keeping: an empty new tab, unless something is typed in it.
    public func saved(drafts: [TabID: String]) -> TabList {
        var next = self
        let empty = tabs.filter { $0.url == nil && drafts[$0.id]?.isEmpty ?? true }.map(\.id)
        next.close(empty, remembers: false)
        return next
    }

    mutating func keepOnlyPinned() { close(regular.map(\.id), remembers: false) }
}

extension TabID {
    /// For the names of files that belong to a tab.
    public var fileName: String { rawValue.uuidString }
}
