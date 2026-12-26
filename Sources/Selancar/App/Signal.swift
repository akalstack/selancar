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

    /// Who listens is held until it has heard it. Else it can go between the look whether it is there and the call.
    func callAsFunction() {
        for listener in listeners {
            guard let owner = listener.owner else { continue }
            withExtendedLifetime(owner) { listener.run() }
        }
    }
}
