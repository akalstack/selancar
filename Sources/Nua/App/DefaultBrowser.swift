import AppKit
import NuaCore
import SwiftUI

/// Whether links of other apps open here. macOS itself asks the person before it changes.
@Observable
final class DefaultBrowser {
    /// What macOS says and does. A test puts its own in the place, and so never changes anything about this Mac.
    struct System {
        /// Nil when nobody may ask, as for a script or a test.
        var current: () -> DefaultBrowserOffer.Earlier?
        var isThere: (_ id: String) -> Bool
        /// Shows the question of macOS once. False when the answer was no.
        var makeDefault: @MainActor (_ id: String) async -> Bool
        var ownID: String

        private static func ofThisMac() -> DefaultBrowserOffer.Earlier? {
            guard !AppFolders.isApart, let link = URL(string: "https://example.com"),
                let app = NSWorkspace.shared.urlForApplication(toOpen: link), let id = Bundle(url: app)?.bundleIdentifier
            else { return nil }
            return .init(name: FileManager.default.displayName(atPath: app.path).replacing(/\.app$/, with: ""), id: id)
        }

        static let mac = System(
            current: { ofThisMac() },
            isThere: { id in
                guard !AppFolders.isApart else { return false }
                return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
            },
            makeDefault: { id in
                // A script or a test changes nothing about this Mac.
                guard !AppFolders.isApart else { return false }
                let own = Bundle.main.bundleIdentifier == id ? Bundle.main.bundleURL : nil
                guard let app = own ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
                // The answer to this counts for https as well. Asking for that too shows the same question a second time.
                do { try await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") } catch {
                    return false
                }
                return true
            },
            ownID: Bundle.main.bundleIdentifier ?? OldName.appID)
    }

    static let shared = DefaultBrowser(.mac)
    private let system: System
    private let now: () -> Date
    private(set) var isMine = false
    /// False for a script or a test, which must not ask macOS.
    var canAsk: Bool { system.current() != nil }
    private(set) var offer = Preferences.load("defaultBrowserOffer", DefaultBrowserOffer()) {
        didSet { if offer != oldValue { Preferences.save(offer, "defaultBrowserOffer") } }
    }
    /// At the bottom of a new tab.
    private(set) var line: DefaultBrowserOffer.Line?

    init(_ system: System, now: @escaping () -> Date = Date.init) {
        (self.system, self.now) = (system, now)
        look()
    }

    func look() {
        guard let current = system.current() else { return set(isMine: false, line: nil) }
        let isMine = current.id == system.ownID
        offer.notice(isMine: isMine)
        set(
            isMine: isMine,
            line: offer.line(isMine: isMine, isThere: offer.earlier.map { system.isThere($0.id) } ?? false, at: now()))
    }

    private func set(isMine: Bool, line: DefaultBrowserOffer.Line?) {
        if self.isMine != isMine { self.isMine = isMine }
        if self.line != line { self.line = line }
    }

    func ask() async {
        await makeDefault(system.ownID)
        look()
    }

    /// The question of macOS does not cover the window, so the button can be pressed again below it.
    @ObservationIgnored private var isAsking = false
    private func makeDefault(_ id: String) async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        guard await system.makeDefault(id) else { return }
        // macOS takes a moment to say what it has just been told.
        for _ in 0..<30 where system.current()?.id != id { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Remembers what was the default, and asks once after seven days.
    func tryForAWeek() async {
        guard !isAsking else { return }
        let earlier = system.current()
        await ask()
        if isMine, let earlier, earlier.id != system.ownID { offer.begin(after: earlier, at: now()) }
        look()
    }

    func close() {
        offer.close()
        look()
    }

    /// macOS asks before that too. Whatever is answered there, Nua does not ask again.
    func goBack() async {
        guard let earlier = offer.earlier, !isAsking else { return }
        await makeDefault(earlier.id)
        close()
    }
}

/// Part of General.
struct DefaultBrowserSettings: View {
    let look: LookSettings
    @State private var browser = DefaultBrowser.shared

    var body: some View {
        Section {
            SettingRow(say("Default browser"), detail) {
                if let earlier = browser.offer.earlier, browser.isMine {
                    Button(say("Back to \(earlier.name)")) { Task { await browser.goBack() } }.fixedSize()
                    Button(say("Keep", meaning: "stay with it")) { browser.close() }.fixedSize()
                } else if browser.isMine {
                    Text("Nua").foregroundStyle(Theme.quiet)
                } else {
                    Button(say("Try It for a Week")) { Task { await browser.tryForAWeek() } }.fixedSize()
                    Button(say("Make Default…")) { Task { await browser.ask() } }.fixedSize().accessibilityLabel(
                        say("Make Nua the default browser"))
                }
            }
            SwitchRow(
                title: say("Open links from other apps in a small window"),
                detail: say("To look at one page. Open as Tab moves it to your tabs"), isOn: look.opensLinksSmall
            ) { look.setOpensLinksSmall($0) }
        }
        .settings(.defaultBrowser)
        // It can be changed in System Settings too.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in browser.look() }
        .onAppear { browser.look() }
    }

    private var detail: String {
        guard browser.isMine else { return say("Links from other apps open in another browser") }
        if browser.offer.isTrying, let ends = browser.offer.ends, ends > .now {
            return say("For a week, until \(ends.formatted(.dateTime.day().month(.wide).locale(Language.current.locale)))")
        }
        return say("Links from other apps open in Nua")
    }
}

/// One line at the very bottom of a new tab. It is a part of the page and covers nothing.
struct DefaultBrowserLine: View {
    let browser: DefaultBrowser
    let isOnPicture: Bool

    var body: some View {
        let _ = WorkCount.built("DefaultBrowserLine")
        if let line = browser.line {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    words(line).lineLimit(1).fixedSize()
                    buttons(line)
                }
                VStack(spacing: 6) {
                    words(line).lineLimit(2).multilineTextAlignment(.center)
                    buttons(line)
                }
            }
            .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
            .background { if isOnPicture { Rounded(Theme.cardRadius).fill(Theme.surface.opacity(0.75)) } }
            .accessibilityElement(children: .contain)
        }
    }

    private func words(_ line: DefaultBrowserOffer.Line) -> some View {
        Text(line == .offer ? say("Nua works best as your default browser") : say("Keep Nua as your default browser?"))
            .words(12.5).foregroundStyle(Theme.quiet)
    }

    private func buttons(_ line: DefaultBrowserOffer.Line) -> some View {
        HStack(spacing: 6) {
            switch line {
            case .offer:
                Button(say("Try It for a Week")) { Task { await browser.tryForAWeek() } }.buttonStyle(.quiet)
                Button(say("Make Default")) { Task { await browser.ask() } }.buttonStyle(.quiet)
            case .keep(let earlier):
                Button(say("Keep", meaning: "stay with it")) { browser.close() }.buttonStyle(.quiet)
                Button(say("Back to \(earlier.name)")) { Task { await browser.goBack() } }.buttonStyle(.quiet)
            }
            RowButton(
                symbol: "xmark", label: line == .offer ? say("Don’t show this again") : say("Keep", meaning: "stay with it")
            ) { browser.close() }
        }
        .fixedSize()
    }
}
