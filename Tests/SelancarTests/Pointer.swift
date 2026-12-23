import AppKit

@testable import Selancar

/// A pointer for tests. It does what macOS does: every tracking area it is over hears of it, also one that something else
/// covers, and SwiftUI finds it in the same place when it asks the window. What is hidden hears nothing, not even that the
/// pointer left.
final class Pointer {
    private let window: BrowserWindow
    private var over: [(area: NSTrackingArea, view: NSView)] = []

    init(in window: BrowserWindow) { self.window = window }

    /// - Parameter point: Counted from the top left of the window, or nil to take it out.
    func move(to point: CGPoint?) {
        let height = window.contentView!.bounds.height
        let place = point.map { CGPoint(x: $0.x, y: height - $0.y) } ?? CGPoint(x: -1000, y: -1000)
        window.pretendPointer = place
        func areas(_ view: NSView) -> [(NSTrackingArea, NSView)] {
            guard !view.isHidden else { return [] }
            let here = view.convert(place, from: nil)
            let own = view.trackingAreas.filter {
                ($0.options.contains(.inVisibleRect) ? view.visibleRect.intersection(view.bounds) : $0.rect).contains(here)
            }
            return own.map { ($0, view) } + view.subviews.flatMap(areas)
        }
        let now = areas(window.contentView!)
        for old in over where !now.contains(where: { $0.0 === old.area }) && !old.view.isHiddenOrHasHiddenAncestor {
            (old.area.owner as? NSResponder)?.mouseExited(with: event(.mouseExited, place, old.area))
        }
        for (area, _) in now where !over.contains(where: { $0.area === area }) {
            (area.owner as? NSResponder)?.mouseEntered(with: event(.mouseEntered, place, area))
        }
        for (area, _) in now where area.owner is NSResponder {
            (area.owner as? NSResponder)?.mouseMoved(with: event(.mouseMoved, place))
        }
        over = now.map { ($0.0, $0.1) }
    }

    private func event(_ type: NSEvent.EventType, _ place: CGPoint, _ area: NSTrackingArea? = nil) -> NSEvent {
        type == .mouseMoved
            ? NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            : NSEvent.enterExitEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                trackingNumber: area.map { unsafeBitCast($0, to: Int.self) } ?? 0, userData: nil)!
    }
}
