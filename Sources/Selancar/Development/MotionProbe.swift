import QuartzCore
import os

/// Writes down animated values as they are drawn, to prove that an interrupted animation does not jump.
/// Off unless the bench asks for it.
nonisolated enum MotionProbe {
    struct Sample: Sendable {
        var time: Double
        var value: Double
    }

    private static let storage = OSAllocatedUnfairLock<[String: [Sample]]?>(initialState: nil)
    nonisolated(unsafe) private(set) static var isOn = false

    /// Call once at launch, before anything is drawn.
    static func start() {
        isOn = true
        storage.withLock { $0 = [:] }
    }

    static func record(_ name: @autoclosure () -> String, _ value: Double) {
        guard isOn else { return }
        let sample = Sample(time: CACurrentMediaTime(), value: value)
        let name = name()
        storage.withLock { $0?[name, default: []].append(sample) }
    }

    static func samples() -> [String: [Sample]] { storage.withLock { $0 ?? [:] } }
}
