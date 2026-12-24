import AppKit

/// Tests, engine checks and films run beside a person who uses the same Mac. Their windows must not be in the way: no
/// click and no pointer reaches them, they stay behind everything else, and they never come to the front or take the
/// keyboard. What a run sends to its own windows still arrives.
///
/// Everything is replaced at the one place that all windows go through, so it also holds for panels, menus and pop-ups,
/// and nobody has to think of it.
enum HandsOff {
    private(set) static var isOn = false
    private(set) static var staysBehind = false

    /// Before the first window.
    /// - Parameter staysBehind: Not while something is measured, because macOS spends less on a window nobody can see.
    static func begin(staysBehind: Bool = true) {
        guard !isOn else { return }
        isOn = true
        self.staysBehind = staysBehind
        ignorePointer()
        stayInactive()
        takeFirstClick()
    }

    /// Behind the windows of all other apps, and still above the desktop.
    static let level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)

    private static func ignorePointer() {
        let selector = #selector(NSWindow.init(contentRect:styleMask:backing:defer:))
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        // As pointers, because an initializer hands over its object and nothing may count it twice.
        typealias Make = @convention(c) (UnsafeMutableRawPointer, Selector, CGRect, UInt, UInt, Bool) -> UnsafeMutableRawPointer?
        let usual = unsafeBitCast(method_getImplementation(method), to: Make.self)
        let makes: @convention(block) (UnsafeMutableRawPointer, CGRect, UInt, UInt, Bool) -> UnsafeMutableRawPointer? = {
            let made = usual($0, selector, $1, $2, $3, $4)
            if let made { calm(made) }
            return made
        }
        method_setImplementation(method, imp_implementationWithBlock(makes))
    }

    private nonisolated static func calm(_ made: UnsafeMutableRawPointer) {
        let address = UInt(bitPattern: made)
        MainActor.assumeIsolated {
            guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
            let window = Unmanaged<NSWindow>.fromOpaque(pointer).takeUnretainedValue()
            window.ignoresMouseEvents = true
            if staysBehind { window.level = level }
        }
    }

    /// The first click on a window behind others only brings it to the front. These never come there, so what a run clicks
    /// on a page counts at once. `HostView` does the same for the parts of the window.
    private static func takeFirstClick() {
        let accepts: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
        // By their names, because only the layers of the engines know WebKit and Chromium.
        for view in ["WKWebView", "RenderWidgetHostViewCocoa"].compactMap({ NSClassFromString($0) }) {
            class_replaceMethod(view, #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(accepts), "B@:@")
        }
    }

    private static func stayInactive() {
        // The class of NSApp depends on the engine. Its answers are replaced instead of overridden.
        let app: AnyClass = type(of: NSApplication.shared)
        let nothing: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        class_replaceMethod(
            app, #selector(NSApplication.activate(ignoringOtherApps:)), imp_implementationWithBlock(nothing), "v@:B")
        let nothingAtAll: @convention(block) (AnyObject) -> Void = { _ in }
        class_replaceMethod(
            app, #selector(NSApplication.activate as (NSApplication) -> () -> Void), imp_implementationWithBlock(nothingAtAll),
            "v@:")

        // macOS gives keys to the key window, which only the app in front has. So a key goes to the window it is for, also
        // one that a page did not want and that WebKit sends through the app a second time.
        let selector = #selector(NSApplication.sendEvent(_:))
        guard let method = class_getInstanceMethod(app, selector) else { return }
        typealias Send = @convention(c) (NSApplication, Selector, NSEvent) -> Void
        let usual = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let sends: @convention(block) (NSApplication, NSEvent) -> Void = { app, event in
            if event.type == .keyDown || event.type == .keyUp, let window = event.window {
                // As macOS does it: a shortcut is offered to the window and the menus before anybody gets the key.
                if event.type == .keyDown, !event.modifierFlags.isDisjoint(with: [.command, .control]),
                    window.performKeyEquivalent(with: event) || app.mainMenu?.performKeyEquivalent(with: event) == true
                {
                    return
                }
                _ = window.perform(#selector(NSWindow.sendEvent(_:)), with: event)
            } else {
                usual(app, selector, event)
            }
        }
        class_replaceMethod(app, selector, imp_implementationWithBlock(sends), method_getTypeEncoding(method))
    }
}
