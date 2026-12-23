import AppKit
import SwiftUI

/// What the person asked macOS for under Accessibility, Display. The app follows it at once, also while it runs.
///
/// Tests and `--display` can ask for the same without touching the settings of the Mac.
@Observable
final class DisplayNeeds {
    enum Need: String, CaseIterable { case motion, transparency, contrast, color }

    static let shared = DisplayNeeds()

    private var system = DisplayNeeds.read()
    private(set) var asked: Set<Need> = []

    var reducesMotion: Bool { has(.motion) }
    var reducesTransparency: Bool { has(.transparency) }
    var increasesContrast: Bool { has(.contrast) }
    /// Nothing may be told by its color alone.
    var differentiatesWithoutColor: Bool { has(.color) }

    /// Called after a change, for what is drawn outside SwiftUI.
    @ObservationIgnored var changed: () -> Void = {}

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.system = Self.read()
                self?.spread()
            }
        }
    }

    /// For one run. The settings of the Mac always count too.
    func ask(for needs: Set<Need>) {
        asked = needs
        spread()
    }

    private func has(_ need: Need) -> Bool { system.contains(need) || asked.contains(need) }

    private func spread() {
        changed()
        func redraw(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }
        for window in NSApplication.shared.windows { if let content = window.contentView { redraw(content) } }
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
