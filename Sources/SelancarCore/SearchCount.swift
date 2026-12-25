import Foundation
import os

/// Counts the searches that run on the main thread, where they would hold up the next letter. Off unless a test or the
/// bench asks for it.
public enum SearchCount {
    private static let onMain = OSAllocatedUnfairLock<[String: Int]?>(initialState: nil)

    public static func start() { onMain.withLock { $0 = [:] } }

    /// By the name of the search, since `start`.
    public static func stop() -> [String: Int] {
        onMain.withLock { counts in
            defer { counts = nil }
            return counts ?? [:]
        }
    }

    /// At the start of everything that compares what is typed with many names.
    public static func began(_ search: StaticString) {
        guard Thread.isMainThread else { return }
        onMain.withLock { if $0 != nil { $0!["\(search)", default: 0] += 1 } }
    }
}
