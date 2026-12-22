import AppKit
import SelancarCore
import SwiftUI

/// The five steps before the first new tab. Every choice takes effect at once, so skipping keeps what is there:
/// the defaults on the first start (all AI, vertical tabs, automatic light or dark, nothing imported), and the person's own
/// choices when setup is shown again.
@Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case welcome, bring, ai, look, ready }
    enum AIChoice: CaseIterable { case all, some, none }

    let shell: ShellModel
    private(set) var step = Step.welcome
    /// Where the next step comes from.
    private(set) var goesForward = true
    private(set) var aiChoice: AIChoice
    let browsers = InstalledBrowser.all()
    var browser: InstalledBrowser?
    var brings: Set<Bring> = [.bookmarks, .history, .tabs]
    private(set) var hasImported = false
    @ObservationIgnored var finish: () -> Void = {}

    enum Bring: String, CaseIterable, Identifiable {
        case bookmarks = "Bookmarks", history = "History", tabs = "Open tabs", passwords = "Passwords"
        var id: Self { self }
    }

    init(shell: ShellModel) {
        self.shell = shell
        aiChoice = shell.ai.features == .all ? .all : shell.ai.features.isAllOff ? .none : .some
        browser = browsers.first
    }

    private func move(to next: Step) {
        goesForward = next.rawValue > step.rawValue
        withAnimation(shell.motion.morph(.setupStep)) { step = next }
    }

    // MARK: Going on

    /// The main button of a step, and Return.
    func next() {
        if step == .bring, !hasImported { return importSample() }
        skip()
    }

    func skip() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return finish() }
        move(to: next)
    }

    func back() {
        if let previous = Step(rawValue: step.rawValue - 1) { move(to: previous) }
    }

    // MARK: Choices

    func choose(_ choice: AIChoice) {
        withAnimation(shell.motion.morph(.setupStep)) {
            aiChoice = choice
            switch choice {
            case .all: shell.ai.set(.all)
            // Begins with everything on, so there is something to turn off.
            case .some: if shell.ai.features.isAllOff { shell.ai.set(.all) }
            case .none: shell.ai.set(AIFeatures.none)
            }
        }
    }

    func choose(_ tabs: TabLayout) { withAnimation(shell.motion.morph(.tabLayout)) { shell.look.set(tabs) } }

    /// Reads nothing from other browsers. It adds four well-known sites, to show how an import will feel.
    static let samples: [(title: String, url: URL)] = [
        ("Wikipedia", URL(string: "https://www.wikipedia.org")!), ("GitHub", URL(string: "https://github.com")!),
        ("OpenStreetMap", URL(string: "https://www.openstreetmap.org")!), ("MDN", URL(string: "https://developer.mozilla.org")!),
    ]

    private func importSample() {
        withAnimation(shell.motion.morph(.setupStep)) { hasImported = true }
        for sample in Self.samples { shell.store.addSleeping(sample.url, title: sample.title) }
    }

    // MARK: Keyboard

    func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 36, 76: next()
        case 53: finish()
        case 123: back()
        case 124: skip()
        case 125: change(by: 1)
        case 126: change(by: -1)
        default: return false
        }
        return true
    }

    private func change(by offset: Int) {
        func neighbor<Value: Equatable>(_ values: [Value], _ current: Value) -> Value {
            values[min(max((values.firstIndex(of: current) ?? 0) + offset, 0), values.count - 1)]
        }
        switch step {
        case .bring: if let browser, !browsers.isEmpty { self.browser = neighbor(browsers, browser) }
        case .ai: choose(neighbor(AIChoice.allCases, aiChoice))
        case .look: choose(neighbor(TabLayout.allCases, shell.look.tabs))
        case .welcome, .ready: break
        }
    }
}

/// A browser on this Mac. Only macOS is asked whether it is installed, its data is not touched.
struct InstalledBrowser: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: NSImage

    private static let known = [
        "com.google.Chrome", "company.thebrowser.Browser", "company.thebrowser.dia", "com.apple.Safari",
        "com.microsoft.edgemac", "com.brave.Browser", "org.mozilla.firefox", "app.zen-browser.zen", "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
    ]

    /// The default browser comes first.
    static func all() -> [InstalledBrowser] {
        let workspace = NSWorkspace.shared
        let usual = workspace.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let found = known.compactMap { id in workspace.urlForApplication(withBundleIdentifier: id).map { (id, $0) } }
        return (found.filter { $0.1 == usual } + found.filter { $0.1 != usual }).map { id, url in
            let name = FileManager.default.displayName(atPath: url.path)
            return InstalledBrowser(
                id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, icon: workspace.icon(forFile: url.path))
        }
    }
}
