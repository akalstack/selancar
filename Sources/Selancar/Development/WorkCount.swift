import AppKit

/// Counts what a movement costs: views that were built again, surfaces that were laid out, and turns of the main
/// thread that sent layers to the screen. The time these take depends on how busy the Mac is, the numbers do not.
/// Off unless the bench or a test asks for it.
enum WorkCount {
    struct Sum: Codable, Equatable {
        /// By the name of the view.
        var views: [String: Int] = [:]
        /// By the name of the surface.
        var layouts: [String: Int] = [:]
        var commits = 0
        /// How much of the text of an input was drawn, in points from top to bottom.
        var drawnText = 0.0

        var allViews: Int { views.values.reduce(0, +) }
        var allLayouts: Int { layouts.values.reduce(0, +) }
    }

    private(set) static var isOn = false
    private(set) static var sum = Sum()
    private static var didDraw = false
    private static var observer: CFRunLoopObserver?

    static func start() {
        guard !isOn else { return }
        isOn = true
        // After Core Animation's own observer, so a turn that drew something is over.
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { _, _ in
            MainActor.assumeIsolated {
                if didDraw { sum.commits += 1 }
                didDraw = false
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    static func stop() {
        isOn = false
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
    }

    /// What was counted since the last time.
    static func take() -> Sum {
        defer { sum = Sum() }
        return sum
    }

    /// In the body of a view: `let _ = WorkCount.built("TabCell")`
    static func built(_ view: StaticString) {
        guard isOn else { return }
        sum.views["\(view)", default: 0] += 1
    }

    static func drewText(_ height: Double) { if isOn { sum.drawnText += height } }

    static func laidOut(_ surface: String) {
        guard isOn else { return }
        sum.layouts[surface, default: 0] += 1
        didDraw = true
    }
}
