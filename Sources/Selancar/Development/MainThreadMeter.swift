import CoreFoundation
import QuartzCore

/// Writes down how long the main thread is busy without a chance to draw. Whoever causes it, a SwiftUI
/// animation stands still that long. Off unless the bench asks for it.
final class MainThreadMeter {
    struct Block: Codable {
        var start: Double
        var seconds: Double
    }

    /// Shorter ones cannot hold up a frame.
    private static let shortest = 0.0005

    private(set) var blocks: [Block] = []
    private var busySince: Double?
    private var observers: [CFRunLoopObserver] = []

    /// A block goes from waking up, or from the start of a turn, to the next turn or to falling asleep.
    /// Leaving the run loop does not end it: AppKit handles clicks and keys between two runs.
    func start() {
        busySince = CACurrentMediaTime()
        // First of all observers when work begins, last of all when it ends, so drawing is counted too.
        observe([.afterWaiting], order: .min) { $0.busySince = CACurrentMediaTime() }
        observe([.beforeTimers], order: .min) {
            $0.finish()
            $0.busySince = CACurrentMediaTime()
        }
        observe([.beforeWaiting], order: .max) {
            $0.finish()
            $0.busySince = nil
        }
    }

    func stop() {
        observers.forEach { CFRunLoopRemoveObserver(CFRunLoopGetMain(), $0, .commonModes) }
        observers = []
    }

    private func observe(
        _ activity: CFRunLoopActivity, order: CFIndex, _ body: @escaping @MainActor (MainThreadMeter) -> Void
    ) {
        let observer = CFRunLoopObserverCreateWithHandler(nil, activity.rawValue, true, order) { [weak self] _, _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
        guard let observer else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        observers.append(observer)
    }

    private func finish() {
        guard let start = busySince else { return }
        let seconds = CACurrentMediaTime() - start
        if seconds >= Self.shortest { blocks.append(Block(start: start, seconds: seconds)) }
    }
}
