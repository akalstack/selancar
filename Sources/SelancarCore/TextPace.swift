import Foundation

/// Lets words appear at an even pace, even when they arrive in bursts, and never far behind what has arrived.
public struct TextPace: Equatable, Sendable {
    /// Nothing that arrived is held back longer than this, in seconds. The plan allows 0.3.
    public static let longestWait = 0.26

    /// Bytes on screen. Always the end of a character.
    public private(set) var shown: Int
    private var text: String
    private var arrivals: [Arrival] = []
    private var lastTick: Double?

    private struct Arrival: Equatable, Sendable {
        var end: Int
        var due: Double
    }

    /// What is there already shows at once.
    public init(text: String = "") {
        self.text = text
        shown = text.utf8.count
    }

    private var count: Int { text.utf8.count }
    public var isBehind: Bool { shown < count }
    public var shownText: String { String(text[..<text.utf8.index(text.startIndex, offsetBy: shown)]) }

    public mutating func arrive(_ more: String, at time: Double) {
        guard !more.isEmpty else { return }
        text += more
        arrivals.append(Arrival(end: count, due: time + Self.longestWait))
    }

    /// Shows what is due by now, in whole words. Returns whether that is anything new.
    public mutating func tick(at time: Double) -> Bool {
        guard isBehind else { lastTick = nil; return false }
        // The first words do not wait for a second tick.
        let step = min(time - (lastTick ?? time - 0.033), 0.1)
        lastTick = time
        var next = shown
        for arrival in arrivals where arrival.end > shown {
            // As fast as needed for every arrival to be on time, and no faster.
            let left = arrival.due - time
            let share = left <= step ? 1 : step / left
            next = max(next, shown + Int((Double(arrival.end - shown) * share).rounded(.up)))
        }
        next = wordEnd(from: next)
        // A word that is still arriving could wrap to the next line later. It waits for its end, but not for long.
        if next == count, let arrival = arrivals.last, time < arrival.due {
            next = max(shown, count - text.utf8.reversed().prefix { !Self.isSpace($0) }.count)
        }
        arrivals.removeAll { $0.end <= next }
        guard next > shown else { return false }
        shown = next
        return true
    }

    /// The answer is complete, or nobody is looking.
    public mutating func showAll() {
        shown = count
        arrivals = []
        lastTick = nil
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x0A }

    /// The end of the word at `index`. Languages without spaces go on after a few characters.
    private func wordEnd(from index: Int) -> Int {
        guard index < count, index > 0 else { return min(index, count) }
        let bytes = text.utf8
        var end = bytes.index(bytes.startIndex, offsetBy: index)
        var isLong = 0
        while end < bytes.endIndex, !Self.isSpace(bytes[bytes.index(before: end)]) {
            if isLong > 24, end.samePosition(in: text) != nil { break }
            end = bytes.index(after: end)
            isLong += 1
        }
        return bytes.distance(from: bytes.startIndex, to: end)
    }
}
