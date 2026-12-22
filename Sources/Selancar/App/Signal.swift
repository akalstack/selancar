import Foundation

/// Tells every window about a change in something they share. A window that is gone is not told any more.
final class Signal {
    private struct Listener {
        weak var owner: AnyObject?
        let run: () -> Void
    }
    private var listeners: [Listener] = []

    func listen(_ owner: AnyObject, _ run: @escaping () -> Void) {
        listeners.removeAll { $0.owner == nil }
        listeners.append(Listener(owner: owner, run: run))
    }

    func callAsFunction() { for listener in listeners where listener.owner != nil { listener.run() } }
}
