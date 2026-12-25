import Foundation

/// How soon a tab that is not used gives its memory back.
public enum MemorySaving: String, CaseIterable, Sendable, Identifiable {
    case off, light, balanced, maximum
    public var id: Self { self }

    public var title: String {
        switch self {
        case .off: say("Off", meaning: "a choice")
        case .light: say("Light", meaning: "a little")
        case .balanced: say("Balanced")
        case .maximum: say("Maximum")
        }
    }

    /// Unused for this long, a tab sleeps. Nil is never.
    public var idle: TimeInterval? {
        switch self {
        case .off: nil
        case .light: 4 * 3_600
        case .balanced: 3_600
        case .maximum: 10 * 60
        }
    }

    /// Chromium's Memory Saver has a clock of its own, which cannot be set.
    public var chromiumIdle: TimeInterval? {
        switch self {
        case .off: nil
        case .light: 6 * 3_600
        case .balanced: 4 * 3_600
        case .maximum: 2 * 3_600
        }
    }

    public func summary(byChromium: Bool) -> String {
        guard let time = byChromium ? chromiumIdle : idle else { return say("Tabs never sleep") }
        return say("Tabs sleep after \(Duration.seconds(time).formatted(.units(allowed: [.hours, .minutes], width: .wide)))")
    }
}

/// What macOS says about the memory that is left.
public enum MemoryPressure: Sendable { case normal, short, critical }

/// Which tabs may sleep now.
///
/// Only the choice is made here. With Chromium, its own Memory Saver unloads the page.
public enum SleepPlan {
    /// - Parameters:
    ///   - loaded: Tabs that have a page in memory.
    ///   - rules: Sites that stay awake.
    ///   - byChromium: These tabs lie beside tabs of Chromium, so they get the same time.
    /// - Returns: Unused for longest first. A split view sleeps as a whole. Whether a page is busy has to be asked before.
    public static func tabs(
        in list: TabList, loaded: Set<TabID>, saving: MemorySaving, rules: SiteRules = SiteRules(),
        pressure: MemoryPressure = .normal, now: Date = .now, byChromium: Bool = false
    ) -> [[TabID]] {
        guard var idle = byChromium ? saving.chromiumIdle : saving.idle else { return [] }
        if pressure == .short { idle = min(idle, 5 * 60) }
        if pressure == .critical { idle = min(idle, 30) }
        let units = list.unitsForSleep.filter { unit in
            !unit.contains { tab in
                tab.isPinned || tab.id == list.activeID || rules.staysAwake(tab.url) || now.timeIntervalSince(tab.lastUsed) < idle
            } && unit.contains { loaded.contains($0.id) }
        }
        let order = units.sorted { a, b in
            (a.map(\.lastUsed).max() ?? .distantPast) < (b.map(\.lastUsed).max() ?? .distantPast)
        }
        // A few at a time: often that is enough, and macOS asks again.
        return (pressure == .short ? Array(order.prefix(4)) : order).map { $0.map(\.id).filter(loaded.contains) }
    }

    /// "Sleep other tabs": everything that is not in view and not pinned, however recently it was used.
    public static func others(in list: TabList, loaded: Set<TabID>, rules: SiteRules = SiteRules()) -> [TabID] {
        list.unitsForSleep.filter { unit in
            !unit.contains { $0.isPinned || $0.id == list.activeID || rules.staysAwake($0.url) }
        }.flatMap { $0.map(\.id).filter(loaded.contains) }
    }
}

extension TabList {
    /// A folded page is out of sight, so it sleeps alone, also while the others are in view.
    fileprivate var unitsForSleep: [[BrowserTab]] {
        units.flatMap { unit in
            let folded = Set(split(of: unit.first?.id)?.folded ?? [])
            guard !folded.isEmpty else { return [unit] }
            return [unit.filter { !folded.contains($0.id) }] + unit.filter { folded.contains($0.id) }.map { [$0] }
        }
    }

    /// Every item of the list with its tabs: one, or the pages of a split view. The tabs of tasks come last.
    public var units: [[BrowserTab]] {
        var units: [[BrowserTab]] = []
        var seen: Set<TabID> = []
        let all = all, splits = splitPanes
        for tab in all where !seen.contains(tab.id) {
            guard let ids = splits[tab.id] else {
                units.append([tab])
                continue
            }
            seen.formUnion(ids)
            units.append(all.filter { ids.contains($0.id) })
        }
        return units
    }
}

extension Int {
    /// "142 MB"
    public var bytes: String { Int64(self).formatted(.byteCount(style: .memory)) }
}
