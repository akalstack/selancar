import AppKit
import SwiftUI

/// Whether links of other apps open here. macOS itself asks the person before it changes.
@Observable
final class DefaultBrowser {
    static let shared = DefaultBrowser()
    private(set) var isMine = false

    private init() { look() }

    func look() {
        guard !AppFolders.isApart, let link = URL(string: "https://example.com") else { return }
        isMine =
            NSWorkspace.shared.urlForApplication(toOpen: link)?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    func ask() async {
        // A script or a test changes nothing about this Mac.
        guard !AppFolders.isApart else { return }
        for kind in ["http", "https"] {
            look()
            if isMine { break }
            try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: kind)
        }
        look()
    }
}

/// Part of General.
struct DefaultBrowserSettings: View {
    let look: LookSettings
    @State private var browser = DefaultBrowser.shared

    var body: some View {
        Section {
            SettingRow(
                "Default browser",
                browser.isMine ? "Links from other apps open in Selancar" : "Links from other apps open in another browser"
            ) {
                if browser.isMine {
                    Text("Selancar").foregroundStyle(Theme.quiet)
                } else {
                    Button("Make Default…") { Task { await browser.ask() } }.accessibilityLabel(
                        "Make Selancar the default browser")
                }
            }
            SwitchRow(
                title: "Open links from other apps in a small window",
                detail: "To look at one page. Open as Tab moves it to your tabs", isOn: look.opensLinksSmall
            ) { look.setOpensLinksSmall($0) }
        }
        .settings(.defaultBrowser)
        // It can be changed in System Settings too.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in browser.look() }
        .onAppear { browser.look() }
    }
}
