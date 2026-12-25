import Foundation

/// Macros that come with Selancar. They press what a person could press, and none of them blocks, hides or speeds up
/// anything. All are off until somebody turns one on.
public enum ReadyMacro: String, CaseIterable, Sendable, Identifiable {
    case skip, stillWatching, cookies, newsletter
    public var id: Self { self }

    public var title: String {
        switch self {
        case .skip: say("Press Skip on YouTube")
        case .stillWatching: say("Go on watching")
        case .cookies: say("Refuse optional cookies")
        case .newsletter: say("Close newsletter boxes")
        }
    }
    public var about: String {
        switch self {
        case .skip: say("Presses Skip as soon as YouTube shows the button. It does not block or shorten anything.")
        case .stillWatching: say("Presses Yes when a video asks whether you are still watching.")
        case .cookies: say("Presses the button that refuses, on the sites you choose. It never accepts for you.")
        case .newsletter: say("Presses the button that closes a box asking for your address, on the sites you choose.")
        }
    }
    /// Empty when the person says where it should work.
    public var sites: [String] {
        switch self {
        case .skip, .stillWatching: ["youtube.com"]
        case .cookies, .newsletter: []
        }
    }

    /// In the languages the sites are used in here. One name is enough to find it.
    private var names: [String] {
        switch self {
        case .skip: ["Skip", "Skip Ad", "Skip Ads", "Lewati", "Lewati Iklan", "Überspringen", "Werbung überspringen"]
        case .stillWatching: ["Yes", "Ya", "Ja", "Continue watching", "Lanjutkan menonton"]
        case .cookies:
            [
                "Reject all", "Reject all cookies", "Refuse all", "Decline all", "Only necessary", "Necessary only",
                "Only necessary cookies", "Tolak semua", "Hanya yang diperlukan",
            ]
        case .newsletter: ["No thanks", "No, thanks", "Not now", "Maybe later", "Tidak, terima kasih", "Nanti saja"]
        }
    }

    public func macro(on more: [String] = []) -> Macro {
        let target = MacroTarget(role: "button", names: names)
        return Macro(
            name: title, sites: sites + more, trigger: .appears, steps: [MacroStep(.click(target))], origin: .ready(rawValue))
    }
}
