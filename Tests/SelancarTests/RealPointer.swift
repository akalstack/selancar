import AppKit

@testable import Selancar

/// A pointer that takes the way of the real one: AppKit itself finds out what is below it, puts into the queue of the app who
/// it came to and who it left, and the app hands that out. What is covered hears that the pointer came, and nothing after
/// that until the pointer leaves it. Nothing of the real pointer moves, and nothing reaches the window from outside.
///
/// AppKit has no public way for it. A movement that is only sent to the window reaches nobody.
final class RealPointer {
    private let window: BrowserWindow
    private let manager: NSObject

    init(in window: BrowserWindow) {
        self.window = window
        manager = window.value(forKey: "_trackingAreaManager") as! NSObject
        Self.count += 1
        Self.begin()
    }

    /// While there is a pointer, events are handed out as in the app. AppKit also stops the run loop when it has one, for the
    /// app to look at it, and that would be the end of the tests. So from now on they run in a loop that goes on after it.
    private static func begin() {
        guard !hasBegun else { return }
        hasBegun = true
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent(), 0, 0, 0) { _ in
            MainActor.assumeIsolated {
                while true {
                    autoreleasepool {
                        guard count > 0 else { return _ = CFRunLoopRunInMode(.defaultMode, 1, true) }
                        let next = NSApp.nextEvent(
                            matching: .any, until: Date(timeIntervalSinceNow: 0.02), inMode: .default, dequeue: true)
                        if let next { NSApp.sendEvent(next) }
                    }
                }
            }
        }
        CFRunLoopAddTimer(CFRunLoopGetMain(), timer, .commonModes)
    }
    private static var count = 0
    private static var hasBegun = false

    /// It leaves everything it was on. The window goes with it, so that AppKit has nothing left to say about it.
    isolated deinit {
        if isReady { follow(nil) }
        window.orderOut(nil)
        Self.count -= 1
    }

    /// Before the first movement, and never again.
    private var isReady = false
    /// - Parameter point: Counted from the top left of the window, or nil to take it out.
    func move(to point: CGPoint?) async {
        if !isReady { try? await Task.sleep(for: .milliseconds(30)) }
        isReady = true
        follow(point)
    }

    /// A press, a movement with the button down, or letting go, through the queue of the app.
    ///
    /// macOS makes the window of a test the one that is used only while somebody is at the Mac. Behind a locked screen, and on
    /// the Macs of GitHub, the click would count as the one that only brings the window forward, and no view would get it. So
    /// the view below it says that it takes that one too.
    /// - Parameter point: Counted from the top left of the window.
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) {
        if type == .leftMouseDown, !window.isKeyWindow, let content = window.contentView {
            let place = CGPoint(x: point.x, y: content.bounds.height - point.y)
            if let view = content.hitTest(content.superview!.convert(place, from: nil)) {
                let takes: @convention(block) (NSView, NSEvent?) -> Bool = { _, _ in true }
                class_replaceMethod(
                    Swift.type(of: view), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(takes), "B@:@")
            }
        }
        MotionBench.mouse(type, point, in: window)
    }

    private func follow(_ point: CGPoint?) {
        let height = window.contentView!.bounds.height
        let place = point.map { CGPoint(x: $0.x, y: height - $0.y) } ?? CGPoint(x: -1000, y: -1000)
        window.pretendPointer = place
        window.contentView?.layoutSubtreeIfNeeded()
        let follow = NSSelectorFromString("_updateActiveTrackingAreasForWindowLocation:modifierFlags:")
        typealias Follow = @convention(c) (NSObject, Selector, CGPoint, UInt) -> Void
        let method = class_getInstanceMethod(type(of: manager), follow)!
        unsafeBitCast(method_getImplementation(method), to: Follow.self)(manager, follow, place, 0)
        let kinds: NSEvent.EventTypeMask = [.mouseEntered, .mouseExited, .cursorUpdate]
        while let event = NSApp.nextEvent(matching: kinds, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        let moved = NSEvent.mouseEvent(
            with: .mouseMoved, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        let content = window.contentView!
        var view = content.hitTest(content.superview!.convert(place, from: nil))
        while let next = view {
            for area in next.trackingAreas where area.options.contains(.mouseMoved) {
                if let owner = area.owner as? NSObject { tell(owner, #selector(NSResponder.mouseMoved(with:)), moved) }
            }
            view = next.superview
        }
    }

    private func tell(_ owner: NSObject, _ selector: Selector, _ event: NSEvent) {
        typealias Tell = @convention(c) (NSObject, Selector, NSEvent) -> Void
        guard let method = class_getInstanceMethod(type(of: owner), selector) else { return }
        unsafeBitCast(method_getImplementation(method), to: Tell.self)(owner, selector, event)
    }
}
