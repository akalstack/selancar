import AppKit
import SwiftUI
import os

/// What the person asked macOS for under Accessibility, Display. The app follows it at once, also while it runs.
///
/// Tests and `--display` can ask for the same without touching the settings of the Mac.
@Observable
final class DisplayNeeds {
    enum Need: String, CaseIterable { case motion, transparency, contrast, color }

    /// Whether contrast is increased, for colors: they are worked out on any thread.
    nonisolated struct Contrast: Sendable {
        private let value = OSAllocatedUnfairLock(initialState: false)
        var isIncreased: Bool { value.withLock { $0 } }
        fileprivate func set(_ isIncreased: Bool) { value.withLock { $0 = isIncreased } }
    }
    nonisolated static let contrast = Contrast()

    static let shared = DisplayNeeds()

    private var system = DisplayNeeds.read() { didSet { tellColors() } }
    @ObservationIgnored private var followsTheMac = true
    private(set) var asked: Set<Need> = [] { didSet { tellColors() } }

    var reducesMotion: Bool { has(.motion) }
    var reducesTransparency: Bool { has(.transparency) }
    var increasesContrast: Bool { has(.contrast) }
    /// Nothing may be told by its color alone.
    var differentiatesWithoutColor: Bool { has(.color) }

    /// Called after a change, for what is drawn outside SwiftUI.
    @ObservationIgnored var changed: () -> Void = {}

    private func tellColors() { Self.contrast.set(increasesContrast) }

    private init() {
        tellColors()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.followsTheMac else { return }
                self.change { $0.system = Self.read() }
            }
        }
    }

    /// For one run. The settings of the Mac always count too, except in a test.
    func ask(for needs: Set<Need>) {
        change { $0.asked = needs }
    }

    /// A test finds the same on every Mac, also on one that asks for less motion.
    func forgetTheMac() {
        guard followsTheMac else { return }
        followsTheMac = false
        change { $0.system = [] }
    }

    private func has(_ need: Need) -> Bool { system.contains(need) || asked.contains(need) }

    private func change(_ body: (DisplayNeeds) -> Void) {
        let before = increasesContrast
        body(self)
        changed()
        let hasOtherColors = increasesContrast != before
        func redraw(_ view: NSView) {
            if hasOtherColors, let view = view as? any KeepsColors { view.forgetColors() }
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for window in NSApplication.shared.windows { if let content = window.contentView { redraw(content) } }
        CATransaction.commit()
    }

    private static func read() -> Set<Need> {
        let mac = NSWorkspace.shared
        var needs: Set<Need> = []
        if mac.accessibilityDisplayShouldReduceMotion { needs.insert(.motion) }
        if mac.accessibilityDisplayShouldReduceTransparency { needs.insert(.transparency) }
        if mac.accessibilityDisplayShouldIncreaseContrast { needs.insert(.contrast) }
        if mac.accessibilityDisplayShouldDifferentiateWithoutColor { needs.insert(.color) }
        return needs
    }
}

/// SwiftUI works out a color once for each appearance and keeps it.
private protocol KeepsColors: NSView {}
extension NSHostingView: KeepsColors {}

extension KeepsColors {
    /// The other appearance for a moment. Nothing of it reaches the screen, because both happen in one turn.
    fileprivate func forgetColors() {
        let own = appearance
        appearance = NSAppearance(named: effectiveAppearance.isDark ? .aqua : .darkAqua)
        layoutSubtreeIfNeeded()
        appearance = own
    }
}
