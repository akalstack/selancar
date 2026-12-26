import SwiftUI

/// Every spring in Selancar. Change a number here to change how the app feels.
///
/// `response` is how quickly a value reaches its target, in seconds. Lower is snappier.
/// `damping` is how it arrives: 1 stops without overshoot, lower values bounce more.
struct MotionToken {
    var response: Double
    var damping: Double

    // Press
    static let pressDown = MotionToken(response: 0.14, damping: 1)
    static let pressUp = MotionToken(response: 0.34, damping: 0.55)

    /// The list beside the input.
    static let picker = MotionToken(response: 0.24, damping: 0.92)
    static let toggle = MotionToken(response: 0.24, damping: 0.86)

    // Tabs. Going to another one moves nothing: its background is there with the page.
    /// They make room for a new one and close up again, in under 0.2 seconds as it is seen.
    static let neighbors = MotionToken(response: 0.18, damping: 1)
    static let drop = MotionToken(response: 0.36, damping: 0.74)

    // Surfaces
    /// Pages show where another one would be that is held over them, and buttons make room for one more.
    static let makeRoom = MotionToken(response: 0.34, damping: 0.94)
    /// The sidebar from the left and the AI panel from the right, always alike. About 0.2 seconds as it is seen.
    static let slide = MotionToken(response: 0.20, damping: 1)
    /// The input from the center of a new tab to the bottom of its chat, and back.
    static let send = MotionToken(response: 0.38, damping: 0.88)
    /// The live picture of a page becomes the page, and back.
    static let page = MotionToken(response: 0.42, damping: 0.94)
    /// Between a page and the full chat one edge moves and all else stands still. A quarter of a second until it is over.
    static let edge = MotionToken(response: 0.18, damping: 1)
    /// The sidebar leaves when the tabs move to the top, and comes back with them.
    static let tabLayout = MotionToken(response: 0.40, damping: 0.92)
    /// Setup opens into the window, and its steps follow each other.
    static let opening = MotionToken(response: 0.62, damping: 0.95)
    static let setupStep = MotionToken(response: 0.40, damping: 0.92)
    /// The pretend pointer glides to its next target.
    static let agentPointer = MotionToken(response: 0.55, damping: 0.86)
    /// A message on its way into the chat, and the question that glides near the top. About a third of a second.
    static let message = MotionToken(response: 0.30, damping: 1)
    static let messageFromKeyboard = MotionToken(response: 0.22, damping: 1)
    /// New lines of a chat.
    static let entry = MotionToken(response: 0.30, damping: 0.95)
    static let commandBar = MotionToken(response: 0.36, damping: 0.84)
    static let commandBarResults = MotionToken(response: 0.14, damping: 1)

    // Loading
    static let loading = MotionToken(response: 0.45, damping: 0.9)

    /// From the keyboard, switching tabs and the command bar are instant: people use them hundreds of
    /// times a day. Everything else uses this quick spring, just enough to see what went where.
    static let keyboard = MotionToken(response: 0.17, damping: 1)

    static let slowMotionFactor = 6.0
    /// Reduce Motion fades instead of moving.
    static let fade = 0.16
    /// Which of several pages is active changes only the ink of two bars.
    static let ink = 0.12
    /// Buttons and names that change while a large surface moves.
    static let dissolve = 0.18
    /// The picture of a tab that slept gives way to its page.
    static let pageCrossfade = 0.2
    /// Softens the one moment where a transcript wraps its lines for a new width.
    static let rewrap = 0.18
}

enum ActionOrigin { case pointer, keyboard }

enum Effects { case full, lighter, reduced }

@Observable
final class MotionSettings {
    enum Choice: String, CaseIterable, Identifiable {
        case automatic, full, lighter, reduced
        var id: Self { self }
        var title: String {
            switch self {
            case .automatic: say("Automatic")
            case .full: say("Full", meaning: "all movement")
            case .lighter: say("Lighter")
            case .reduced: say("Reduced")
            }
        }
    }

    var choice: Choice {
        didSet { Preferences.store.set(choice.rawValue, forKey: "motion") }
    }
    /// Plays everything slowly. Only for tests and rehearsals: people had it in Settings and in the menu until 2026-12-26.
    var isSlow: Bool {
        get { slowness > 1 }
        set { slowness = newValue ? MotionToken.slowMotionFactor : 1 }
    }
    /// How many times longer everything takes.
    var slowness = 1.0

    init() {
        choice = Preferences.store.string(forKey: "motion").flatMap(Choice.init) ?? .automatic
    }

    /// For one run, without changing the saved choice.
    func override(_ choice: Choice) { overriding = choice }
    private var overriding: Choice?

    /// The Mac's Reduce Motion setting always wins.
    var effects: Effects {
        if DisplayNeeds.shared.reducesMotion { return .reduced }
        switch overriding ?? choice {
        case .automatic: return Self.isIntel ? .lighter : .full
        case .full: return .full
        case .lighter: return .lighter
        case .reduced: return .reduced
        }
    }

    var surfaceMaterial: SurfaceMaterial { effects == .lighter ? .solid : .blurred }

    static var isIntel: Bool {
        #if arch(x86_64)
            true
        #else
            false
        #endif
    }

    private func spring(_ token: MotionToken) -> Animation {
        .spring(response: token.response * slowness, dampingFraction: token.damping)
    }

    /// For anything that changes place or size. Nil with Reduce Motion, so it is simply there.
    func move(_ token: MotionToken, from origin: ActionOrigin = .pointer) -> Animation? {
        guard effects != .reduced else { return nil }
        return spring(origin == .keyboard ? .keyboard : token)
    }

    /// For surfaces that come and go. With Reduce Motion they fade in place.
    func morph(_ token: MotionToken, from origin: ActionOrigin = .pointer) -> Animation {
        move(token, from: origin) ?? fade
    }

    /// The same springs for layers, which keep moving while the main thread is busy.
    func layerSpring(_ token: MotionToken, from origin: ActionOrigin = .pointer) -> LayerSpring? {
        guard effects != .reduced else { return nil }
        let token = origin == .keyboard ? .keyboard : token
        return LayerSpring(response: token.response * slowness, damping: token.damping)
    }

    /// The sidebar, the AI panel and what is in it. By keyboard they are there at once.
    func panelSpring(from origin: ActionOrigin = .pointer) -> LayerSpring? { origin == .keyboard ? nil : layerSpring(.slide) }

    /// Between a page and the full chat. By keyboard it is there at once.
    func edgeSpring(from origin: ActionOrigin) -> LayerSpring? { origin == .keyboard ? nil : layerSpring(.edge) }

    var fade: Animation { .easeOut(duration: MotionToken.fade * slowness) }
}
