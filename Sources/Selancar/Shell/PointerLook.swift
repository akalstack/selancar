import AppKit

/// Lights up below the pointer, and goes dark again.
protocol FeelsPointer: AnyObject {
    /// Where it is.
    var pointerView: NSView? { get }
    /// It believes that the pointer is on it.
    var isLit: Bool { get }
    /// - Parameter point: Where the pointer is in the window, or nil when it is not on it.
    func pointerIs(at point: CGPoint?)
}

/// A view of ours where the pointer is something else than the arrow.
protocol ShapesPointer: NSView {
    /// Where, in the view, and what it is there.
    var pointerShape: (area: CGRect, cursor: NSCursor)? { get }
}

extension ShapesPointer {
    func addPointerShape() {
        if let shape = pointerShape, !shape.area.isEmpty { addCursorRect(shape.area, cursor: shape.cursor) }
    }
}

/// Knows what is on top below the pointer: that is lit, nothing else is, and it decides the shape of the pointer.
///
/// macOS says once that the pointer came, to everything below it, and says nothing when what covers a button goes away, when
/// something comes to a pointer that rests, or when something is hidden. So this looks for itself whenever the main thread
/// has done something. Nobody is woken for it, and with the pointer somewhere else there is nothing to do.
enum PointerLook {
    private static let all = NSHashTable<AnyObject>.weakObjects()
    private static var observer: CFRunLoopObserver?
    private static var last: (point: CGPoint, time: TimeInterval) = (.zero, 0)
    private static var waiting = false
    /// What was below the pointer the last time.
    private weak static var top: NSView?
    /// How often it looks while something moves and the pointer rests, in seconds.
    private static let pause = 0.05

    static func add(_ one: some FeelsPointer) {
        all.add(one)
        guard observer == nil else { return }
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max - 1) { _, _ in
            MainActor.assumeIsolated { lookIfNeeded() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func lookIfNeeded() {
        let point = NSEvent.mouseLocation, now = ProcessInfo.processInfo.systemUptime
        if point == last.point, now - last.time < pause {
            guard !waiting else { return }
            waiting = true
            // Once more when it is quiet again, for what changed in the meantime.
            DispatchQueue.main.asyncAfter(deadline: .now() + pause) { waiting = false }
            return
        }
        last = (point, now)
        look()
    }

    static func look() {
        let ones = all.allObjects.compactMap { $0 as? any FeelsPointer }
        var windows: [NSWindow] = []
        for one in ones {
            guard let window = one.pointerView?.window else {
                if one.isLit { one.pointerIs(at: nil) }
                continue
            }
            if !windows.contains(where: { $0 === window }) { windows.append(window) }
        }
        for window in windows { look(in: window, ones.filter { $0.pointerView?.window === window }) }
    }

    private static func look(in window: NSWindow, _ ones: [any FeelsPointer]) {
        let pretend = (window as? BrowserWindow)?.pretendPointer
        // Without a pointer of its own, a window nobody may touch hears only what a test tells it.
        guard window.isVisible, pretend != nil || !HandsOff.isOn else { return }
        // While a button is down, what was pressed keeps the pointer.
        guard pretend != nil || NSEvent.pressedMouseButtons == 0 else { return }
        let point = window.mouseLocationOutsideOfEventStream
        guard let content = window.contentView, content.convert(content.bounds, to: nil).contains(point),
            !isCovered(window, at: point)
        else {
            for one in ones where one.isLit { one.pointerIs(at: nil) }
            return
        }
        let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        // Another window may lie over this one. macOS is only asked when something would change.
        var asked: Bool?
        func isOurs() -> Bool {
            if let asked { return asked }
            let answer =
                pretend != nil
                || NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
            asked = answer
            return answer
        }
        for one in ones {
            guard let view = one.pointerView else { continue }
            let isOn =
                hit.map(view.isOnTop) == true
                && !view.isHiddenOrHasHiddenAncestor && view.bounds.contains(view.convert(point, from: nil))
            if !isOn, one.isLit { one.pointerIs(at: nil) }
            if isOn, !one.isLit, isOurs() { one.pointerIs(at: point) }
        }
        shape(on: hit, at: point, in: window, isOurs)
    }

    /// A sheet takes every click of the window below it, a popover those it lies on.
    private static func isCovered(_ window: NSWindow, at point: CGPoint) -> Bool {
        if window.attachedSheet != nil { return true }
        guard let children = window.childWindows, !children.isEmpty else { return false }
        let place = window.convertPoint(toScreen: point)
        return children.contains { $0.isVisible && !$0.ignoresMouseEvents && $0.frame.contains(place) }
    }

    // MARK: The shape

    /// Of what is on top. Nil for what sets the shape itself, such as a page or text that can be selected.
    static func shape(of hit: NSView?, at point: CGPoint) -> NSCursor? {
        guard let hit, !(hit is NSText), !(hit is NSControl) else { return nil }
        if let view = hit as? any ShapesPointer {
            guard let shape = view.pointerShape, shape.area.contains(hit.convert(point, from: nil)) else { return .arrow }
            return shape.cursor
        }
        return isOurs(hit) ? .arrow : nil
    }

    private static func shape(on hit: NSView?, at point: CGPoint, in window: NSWindow, _ isOurs: () -> Bool) {
        let isOther = hit !== top
        top = hit
        guard (window as? BrowserWindow)?.pretendPointer != nil || NSApp.isActive && window.isKeyWindow else { return }
        // At its edges the window can be made larger.
        guard
            window.styleMask.contains(.fullScreen)
                || CGRect(origin: .zero, size: window.frame.size).insetBy(dx: 6, dy: 6).contains(point)
        else { return }
        guard let shape = shape(of: hit, at: point) else {
            // Its own shape may have been set while something lay on it.
            if isOther, let hit { window.invalidateCursorRects(for: hit) }
            return
        }
        if NSCursor.current != shape, isOurs() { shape.set() }
    }

    /// Our own views, and what SwiftUI put into one of ours: a list that scrolls, for example. Only its texts have a shape
    /// of their own.
    private static func isOurs(_ view: NSView) -> Bool {
        let type = type(of: view)
        let kind = known[ObjectIdentifier(type)] ?? kind(of: String(reflecting: type))
        known[ObjectIdentifier(type)] = kind
        switch kind {
        case .ours: return true
        case .text: return false
        case .other:
            var above = view.superview
            while let next = above {
                if next is any FeelsPointer { return true }
                above = next.superview
            }
            return false
        }
    }

    private enum Kind { case ours, text, other }
    private static var known: [ObjectIdentifier: Kind] = [:]
    private static func kind(of name: String) -> Kind {
        name.hasPrefix("Selancar.") ? .ours : name.contains("Text") ? .text : .other
    }
}
