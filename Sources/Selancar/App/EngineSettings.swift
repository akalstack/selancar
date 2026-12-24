import SelancarCore
import SwiftUI

/// What only Chromium's own settings page has. Nobody needs it often, so our Settings only finds it by its name.
enum EngineSetting: String, CaseIterable, Identifiable {
    case languages, fonts, zoom, certificates, connections, siteRules, cookies, system, accessibility
    var id: Self { self }

    var title: String {
        switch self {
        case .languages: "Languages of sites"
        case .fonts: "Fonts"
        case .zoom: "Page zoom and text size"
        case .certificates: "Certificates"
        case .connections: "Secure DNS and security keys"
        case .siteRules: "What sites may do"
        case .cookies: "Cookies of other sites"
        case .system: "Graphics and proxy"
        case .accessibility: "Accessibility of pages"
        }
    }

    var detail: String {
        switch self {
        case .languages: "Which languages sites are asked for, and which ones are checked for spelling"
        case .fonts: "The fonts of pages that do not choose their own, and their size"
        case .zoom: "For all pages that have no zoom of their own"
        case .certificates: "Which ones this browser trusts, and your own"
        case .connections: "Who looks up addresses, and USB keys for signing in"
        case .siteRules: "JavaScript, images, pop-ups, sound, sensors and more"
        case .cookies: "Which sites may recognize you on other ones"
        case .system: "Hardware acceleration, and the proxy of the Mac"
        case .accessibility: "Captions, focus and moving with the keyboard"
        }
    }

    /// Other words people use for it.
    var words: String {
        switch self {
        case .languages: "language spell check dictionary translate"
        case .fonts: "font typeface serif text size minimum"
        case .zoom: "larger smaller magnify font size"
        case .certificates: "certificate ssl tls https authority trust"
        case .connections: "dns doh resolver fido yubikey hardware key security"
        case .siteRules: "permissions popups images javascript v8 midi clipboard pdf site settings"
        case .cookies: "third-party tracking cookie"
        case .system: "gpu acceleration performance network"
        case .accessibility: "caret browsing live caption highlight"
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

/// They only show in a search. Without one there is a single row that leads to all of them.
struct EngineSettingRows: View {
    let shell: ShellModel

    var body: some View {
        Section {
            ForEach(EngineSetting.allCases) { setting in
                LabeledContent {
                    Button("Open") { shell.openEngineSettings(setting) }.accessibilityLabel("Open \(setting.title)")
                } label: {
                    Text(setting.title)
                    Text(setting.detail)
                }
                .setting("\(setting.title) \(setting.detail) \(setting.words) engine")
            }
        }
    }
}
