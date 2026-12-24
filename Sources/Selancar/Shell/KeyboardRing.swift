import AppKit
import SwiftUI

/// The ring that shows where the keyboard is. It comes when Tab or an arrow key was used to move, and a click takes it away,
/// also for a window that comes back to the front later. This is the only place that decides it, for all buttons, rows and
/// lists. Text fields have the ring of macOS always.
@Observable final class KeyboardRing {
    static let shared = KeyboardRing()

    private(set) var isShown = false
    /// For the ring macOS and SwiftUI draw by themselves.
    fileprivate(set) var isForSystem = false
    @ObservationIgnored private var isInText = false { didSet { update() } }
    @ObservationIgnored private var views: [Weak] = []
    @ObservationIgnored private var watched: NSKeyValueObservation?
    @ObservationIgnored private weak var window: NSWindow?
    private struct Weak { weak var view: NSView? }

    private init() {
        // Also in sheets and popovers. Our own windows say it themselves.
        _ = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            MainActor.assumeIsolated { KeyboardRing.shared.note(event) }
            return event
        }
    }

    /// Before anything is done with the event.
    func note(_ event: NSEvent) {
        if let window = event.window, window !== self.window { watch(window) }
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: set(false)
        case .keyDown where Self.moves(event): set(true)
        default: break
        }
    }

    private static func moves(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        return [.tab, .backTab, .upArrow, .downArrow, .leftArrow, .rightArrow].contains(event.specialKey)
    }

    private func set(_ isShown: Bool) {
        if self.isShown != isShown { self.isShown = isShown }
        update()
    }

    private func watch(_ window: NSWindow) {
        self.window = window
        watched = window.observe(\.firstResponder, options: [.initial, .new]) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.isInText = window.firstResponder is NSText }
        }
    }

    private func update() {
        let isForSystem = isShown || isInText
        if self.isForSystem != isForSystem { self.isForSystem = isForSystem }
        views.removeAll { $0.view == nil }
        for case let view? in views.map(\.view) { apply(to: view) }
    }

    /// A view of AppKit that has the keyboard, and no text.
    func rule(_ view: NSView) {
        views.append(Weak(view: view))
        apply(to: view)
    }

    private func apply(to view: NSView) {
        let type: NSFocusRingType = isShown ? .default : .none
        guard view.focusRingType != type else { return }
        view.focusRingType = type
        view.noteFocusRingMaskChanged()
    }
}

/// Around everything of SwiftUI in a window.
private struct RingRule: ViewModifier {
    func body(content: Content) -> some View { content.focusEffectDisabled(!KeyboardRing.shared.isForSystem) }
}

extension View {
    func ruledRing() -> some View { modifier(RingRule()) }
}
