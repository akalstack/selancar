import Foundation

/// Which tabs stand in the player, and in which order. It knows what is in view, and when something was last heard.
public struct MediaList: Equatable, Sendable {
    /// What is known about one tab at one moment.
    public struct Sound: Equatable, Sendable {
        public var isPlaying: Bool
        public var isCall: Bool
        public var isVideo: Bool
        public var isFloating: Bool
        public var canFloat: Bool

        public init(
            isPlaying: Bool, isCall: Bool = false, isVideo: Bool = false, isFloating: Bool = false, canFloat: Bool = false
        ) {
            (self.isPlaying, self.isCall, self.isVideo) = (isPlaying, isCall, isVideo)
            (self.isFloating, self.canFloat) = (isFloating, canFloat)
        }
    }

    private struct Entry: Equatable, Sendable {
        var sound: Sound
        /// The newest have the highest.
        var order: Int
        /// Since when it stands still. Nil while it plays.
        var quietSince: Date?
        /// It was heard since the tab went out of view, or right before. What only waits in a page has no place in the player.
        var wasHeard: Bool
        var isClosed = false
        /// The person closed its floating window.
        var refusesFloating = false
    }

    /// How long something paused can go on from the player.
    public static let patience: TimeInterval = 10 * 60
    /// More scroll.
    public static let mostRows = 3

    private var entries: [TabID: Entry] = [:]
    private var visible: Set<TabID> = []
    private var count = 0

    public init() {}

    /// From the top to the bottom, the newest last.
    public func rows(at now: Date) -> [TabID] {
        entries.filter { id, entry in
            !visible.contains(id) && entry.wasHeard && !entry.isClosed
                && entry.quietSince.map { now.timeIntervalSince($0) < Self.patience } ?? true
        }
        .sorted { $0.value.order < $1.value.order }.map(\.key)
    }

    /// When the next row leaves by itself.
    public func nextLeave(at now: Date) -> Date? {
        rows(at: now).compactMap { entries[$0]?.quietSince?.addingTimeInterval(Self.patience) }.min()
    }

    /// - Parameter sound: Nil when there is nothing any more.
    public mutating func update(_ id: TabID, _ sound: Sound?, at now: Date) {
        guard let sound else { return entries[id] = nil }
        // A call has no end that could be paused.
        let isHeard = sound.isPlaying || sound.isCall
        guard var entry = entries[id] else {
            entries[id] = Entry(sound: sound, order: next(), quietSince: isHeard ? nil : now, wasHeard: isHeard)
            return
        }
        let wasHeard = entry.quietSince == nil
        entry.sound = sound
        entry.quietSince = isHeard ? nil : entry.quietSince ?? now
        if isHeard {
            entry.wasHeard = true
            // It plays again, so it is wanted again. A row that only paused keeps its place.
            if !wasHeard, entry.isClosed {
                entry.isClosed = false
                entry.order = next()
            }
        }
        entries[id] = entry
    }

    public mutating func forget(_ id: TabID) { entries[id] = nil }

    /// Until it plays again.
    public mutating func close(_ id: TabID) { entries[id]?.isClosed = true }

    public enum Move: Equatable, Sendable {
        case float(TabID), land(TabID)
    }

    /// Other pages are in view now.
    /// - Returns: The videos that go into a floating window, and those that go back to their page.
    public mutating func show(_ ids: Set<TabID>, floats: Bool) -> [Move] {
        let before = visible
        visible = ids
        var moves: [Move] = []
        for id in ids.subtracting(before) {
            guard let entry = entries[id] else { continue }
            entries[id]?.isClosed = false
            if entry.sound.isFloating { moves.append(.land(id)) }
        }
        let gone = before.subtracting(ids).compactMap { id in entries[id].map { (id, $0) } }.sorted { $0.1.order < $1.1.order }
        for (id, entry) in gone {
            let order = next()
            entries[id]?.order = order
            entries[id]?.wasHeard = entry.quietSince == nil
            let sound = entry.sound
            if floats, sound.isPlaying, sound.isVideo, !sound.isCall, sound.canFloat, !sound.isFloating, !entry.refusesFloating {
                moves.append(.float(id))
            }
        }
        // There is one floating window. The page left last has it.
        let last = moves.last { if case .float = $0 { true } else { false } }
        return moves.filter { if case .float = $0 { $0 == last } else { true } }
    }

    public func isInView(_ id: TabID) -> Bool { visible.contains(id) }

    /// Its floating window went away without this app asking for it. It stays closed for this tab.
    public mutating func refuseFloating(_ id: TabID) { entries[id]?.refusesFloating = true }
    /// The button asks for it, and that says more.
    public mutating func allowFloating(_ id: TabID) { entries[id]?.refusesFloating = false }

    private mutating func next() -> Int {
        count += 1
        return count
    }
}
