import SelancarCore
import SwiftUI

/// What only Chromium's own settings page has. Nobody needs it often, so our Settings only finds it by its name.
enum EngineSetting: String, CaseIterable, Identifiable {
    case languages, fonts, zoom, certificates, connections, siteRules, cookies, system, accessibility
    var id: Self { self }

    var title: String {
        switch self {
        case .languages: say("Languages of sites")
        case .fonts: say("Fonts")
        case .zoom: say("Page zoom and text size")
        case .certificates: say("Certificates")
        case .connections: say("Secure DNS and security keys")
        case .siteRules: say("What sites may do")
        case .cookies: say("Cookies of other sites")
        case .system: say("Graphics and proxy")
        case .accessibility: say("Accessibility of pages")
        }
    }

    var detail: String {
        switch self {
        case .languages: say("Which languages sites are asked for, and which ones are checked for spelling")
        case .fonts: say("The fonts of pages that do not choose their own, and their size")
        case .zoom: say("For all pages that have no zoom of their own")
        case .certificates: say("Which ones this browser trusts, and your own")
        case .connections: say("Who looks up addresses, and USB keys for signing in")
        case .siteRules: say("JavaScript, images, pop-ups, sound, sensors and more")
        case .cookies: say("Which sites may recognize you on other ones")
        case .system: say("Hardware acceleration, and the proxy of the Mac")
        case .accessibility: say("Captions, focus and moving with the keyboard")
        }
    }

    /// Other words people use for it.
    var words: String {
        switch self {
        case .languages: say(search: "language spell check dictionary translate")
        case .fonts: say(search: "font typeface serif text size minimum")
        case .zoom: say(search: "larger smaller magnify font size")
        case .certificates: say(search: "certificate ssl tls https authority trust")
        case .connections: say(search: "dns doh resolver fido yubikey hardware key security")
        case .siteRules: say(search: "permissions popups images javascript v8 midi clipboard pdf site settings")
        case .cookies: say(search: "third-party tracking cookie")
        case .system: say(search: "gpu acceleration performance network")
        case .accessibility: say(search: "caret browsing live caption highlight")
        }
    }

    var address: URL {
        let path =
            switch self {
            case .languages: "settings/languages"
            case .fonts: "settings/fonts"
            case .zoom: "settings/appearance"
            case .certificates: "certificate-manager"
            case .connections: "settings/security"
            case .siteRules: "settings/content"
            case .cookies: "settings/cookies"
            case .system: "settings/system"
            case .accessibility: "settings/accessibility"
            }
        return URL(string: "chrome://\(path)")!
    }

    /// Where the page opens when no one of them was looked for. The first one of Chromium is about Google's account.
    static let start = URL(string: "chrome://settings/privacy")!
}

/// The arrow says that it opens a tab of its own.
struct EngineSettingButton: View {
    let label: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 5) {
                Text(say("Open"))
                Sign("arrow.up.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.symbol)
            }
        }
        .accessibilityLabel(label).accessibilityHint(say("Opens in a new tab")).help(say("Opens in a new tab"))
    }
}

/// They only show in a search. Without one there is a single row that leads to all of them.
struct EngineSettingRows: View {
    let shell: ShellModel

    var body: some View {
        Section {
            ForEach(EngineSetting.allCases) { setting in
                LabeledContent {
                    EngineSettingButton(label: say("Open \(setting.title)")) { shell.openEngineSettings(setting) }
                } label: {
                    Text(setting.title)
                    Text(setting.detail)
                }
                .setting("\(setting.title) \(setting.detail) \(setting.words) engine")
            }
        }
    }
}
