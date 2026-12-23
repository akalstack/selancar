import Foundation

/// Lets the lines of an answer appear at an even pace, also when they arrive in bursts, and never far behind what has
/// arrived. A line shows when it is full. One that takes longer shows as far as it is.
public struct LinePace: Equatable, Sendable {
    /// Nothing that arrived waits longer than this, in seconds. The plan allows 0.3.
    public static let longestWait = 0.26
    /// From one line of a burst to the next.
    public static let calmStep = 0.06

    /// The line that is not full yet, by where it begins, and when it shows.
    private var open: (line: Int, due: Double)?
    private var lastDue = -Double.infinity

    public init() {}

    public static func == (a: LinePace, b: LinePace) -> Bool {
        a.open?.line == b.open?.line && a.open?.due == b.open?.due && a.lastDue == b.lastDue
    }

    /// Something arrived. Returns when each line shows. A line that was given a later time before shows at the earlier one.
    /// - Parameter lines: Where the lines begin that have something new, or that came after one of those.
    /// - Parameter isLastFull: The last of them ends with a line break.
    public mutating func arrive(_ lines: [Int], isLastFull: Bool, at now: Double) -> [Int: Double] {
        guard let last = lines.last else { return [:] }
        var due: [Int: Double] = [:]
        var full = isLastFull ? lines : Array(lines.dropLast())
        // More came below it, so nothing can be added to it any more.
        if let open, open.line != last, !full.contains(open.line) { full.insert(open.line, at: 0) }
        let step = min(Self.calmStep, Self.longestWait / Double(max(full.count, 1)))
        for line in full {
            var time = min(max(now, lastDue + step), now + Self.longestWait)
            if let open, open.line == line { time = min(time, max(open.due, now)) }
            due[line] = time
            lastDue = max(lastDue, time)
        }
        if isLastFull {
            open = nil
        } else {
            // What is on its way to this line shows together with it.
            let time = open.flatMap { $0.line == last && $0.due > now ? $0.due : nil } ?? now + Self.longestWait
            open = (last, time)
            due[last] = time
        }
        return due
    }
}

extension StringProtocol {
    /// Without a word that is still arriving: it could get longer and go to the next line, after it was seen on this one.
    /// Languages without spaces may break after any character.
    public var wholeWords: SubSequence {
        var end = endIndex
        while end > startIndex {
            let before = index(before: end)
            if self[before].isWhitespace || self[before].breaksAnywhere { break }
            end = before
        }
        return self[..<end]
    }
}

extension Character {
    /// Chinese, Japanese and Korean, and what they put between sentences.
    fileprivate var breaksAnywhere: Bool {
        guard let value = unicodeScalars.first?.value else { return false }
        return (0x2E80...0x9FFF).contains(value) || (0xAC00...0xD7AF).contains(value) || (0xF900...0xFAFF).contains(value)
            || (0xFF00...0xFFEF).contains(value) || (0x20000...0x3FFFF).contains(value)
    }
}
