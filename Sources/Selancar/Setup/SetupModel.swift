import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The five steps before the first new tab. Every choice takes effect at once, so skipping keeps what is there:
/// the defaults on the first start (all AI, vertical tabs, automatic light or dark, nothing imported), and the person's own
/// choices when setup is shown again.
@Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case welcome, bring, passwords, ai, apps, search, look, ready }
    /// Without the ones that this version, or a browser without AI, has nothing for.
    var steps: [Step] { possible.filter { $0 != .apps || aiChoice != .none && shell.center != nil } }
    private let possible: [Step]
    enum AIChoice: CaseIterable { case all, some, none }

    let shell: ShellModel
    private(set) var step = Step.welcome
    /// Where the next step comes from.
    private(set) var goesForward = true
    private(set) var aiChoice: AIChoice
    let browsers = InstalledBrowser.all()
    private(set) var browser: InstalledBrowser?
    /// The people who use that browser. Only shown when there are several.
    private(set) var profiles: [OtherBrowser.Profile] = []
    var profile: OtherBrowser.Profile?
    var brings = Set(ImportKind.allCases)
    let importer: Importer
    /// Opened from Settings or the menu, for this step alone.
    let isSingle: Bool
    @ObservationIgnored var finish: () -> Void = {}
    /// After another language was chosen.
    func startAgain() { shell.windows?.startAgain() }
    /// The window in front again, after a sign-in in the browser.
    @ObservationIgnored var comesBack: () -> Void = {}

    var hasImported: Bool { if case .done = importer.state { true } else { false } }

    init(shell: ShellModel, only step: Step? = nil) {
        self.shell = shell
        possible = Step.allCases.filter { $0 != .passwords || shell.space.passwords.isPossible }
        isSingle = step != nil
        importer = Importer(space: shell.space, store: shell.store)
        if let step { self.step = step }
        aiChoice = shell.ai.features == .all ? .all : shell.ai.features.isAllOff ? .none : .some
        choose(browsers.first)
        if steps.contains(.passwords) { Task { await passwords.apple.check() } }
    }

    func choose(_ next: InstalledBrowser?) {
        guard next != browser, importer.state != .working else { return }
        browser = next
        profiles = []
        profile = nil
        needsFile = false
        importer.reset()
        look()
    }

    /// Its data cannot be read, so the browser saves a file and the person chooses it.
    private(set) var needsFile = false

    /// Also when the person comes back from System Settings, where they may have opened Safari's files.
    func look() {
        guard let next = browser, importer.state != .working else { return }
        Task {
            let isLocked = await Importer.isLocked(next.source)
            let found = isLocked ? [] : await Importer.profiles(of: next.source)
            guard browser == next else { return }
            withAnimation(shell.motion.morph(.setupStep)) {
                profiles = found
                needsFile = found.isEmpty
            }
            if !found.contains(where: { $0 == profile }) { profile = found.first }
        }
    }

    /// Where the person can let Selancar read Safari's files.
    func openPrivacySettings() {
        let place = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        if let url = URL(string: place) { NSWorkspace.shared.open(url) }
    }

    private func move(to next: Step) {
        goesForward = next.rawValue > step.rawValue
        if next == .apps { apps = AIList.order(AICore.apps, known: shell.center?.sources ?? []) }
        withAnimation(shell.motion.morph(.setupStep)) { step = next }
    }

    // MARK: Going on

    /// The main button of a step, and Return.
    func next() {
        if step == .bring, !hasImported { return bring() }
        if step == .passwords, bringsPasswords { return bringPasswords() }
        skip()
    }

    func skip() {
        if !canGoOn { return NSSound.beep() }
        if isSingle || isLeaving { return leave() }
        guard let next = neighbor(1) else { return leave() }
        move(to: next)
    }

    func back() {
        if isSingle { return }
        isLeaving = false
        if let previous = neighbor(-1) { move(to: previous) }
    }

    private func neighbor(_ offset: Int) -> Step? {
        guard let place = steps.firstIndex(of: step), steps.indices.contains(place + offset) else { return nil }
        return steps[place + offset]
    }

    // MARK: Search

    /// The same order for as long as the person has Selancar.
    let engines = SearchSettings.order
    var engine: SearchEngine? { shell.space.search.choice.engine }
    /// The search engine is the one thing that needs an answer.
    var canGoOn: Bool { step != .search || engine != nil }
    /// The person wants to end setup, and only the search engine was missing.
    private var isLeaving = false

    func choose(_ engine: SearchEngine) { withAnimation(shell.motion.morph(.setupStep)) { shell.space.search.choose(engine) } }

    /// Ends setup from any step.
    func leave() {
        guard engine == nil, !(isSingle && step != .search) else { return finish() }
        guard step != .search else { return NSSound.beep() }
        isLeaving = true
        move(to: .search)
    }

    // MARK: Your AIs

    /// In the order of the moment this step came into view. Nothing moves after that.
    private(set) var apps = AICore.apps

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

    // MARK: Passwords

    var passwords: Passwords { shell.space.passwords }
    /// Off until the person chooses it. macOS then asks them once more.
    var bringsPasswords = false
    var canBringPasswords: Bool {
        browser?.source == .chrome && profile != nil && !needsFile && passwords.place == .selancar && !hasPasswords
    }
    var hasPasswords: Bool { if case .done = passwords.importing { true } else { false } }

    func choose(_ place: PasswordPlace) {
        guard passwords.canChoose(place) else { return }
        withAnimation(shell.motion.morph(.setupStep)) {
            passwords.choose(place)
            if place != .selancar { bringsPasswords = false }
        }
    }

    private func bringPasswords() {
        guard passwords.importing != .working, canBringPasswords, let profile else { return }
        Task {
            await passwords.importChrome(profile)
            withAnimation(shell.motion.morph(.setupStep)) { bringsPasswords = false }
        }
    }

    // MARK: Bringing things

    /// Reads them right here, or lets the person choose the file their browser saved.
    private func bring() {
        guard importer.state != .working else { return }
        if needsFile { return chooseFile() }
        guard let browser, let profile, !brings.isEmpty else { return skip() }
        Task {
            await importer.run(browser.source, profile, brings)
            celebrate()
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = say("Choose the file your other browser saved.")
        panel.prompt = say("Import")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        bring(file)
    }

    func bring(_ file: URL) {
        Task {
            await importer.run(file)
            celebrate()
        }
    }

    /// The names slide into the picture.
    private(set) var arrived: [String] = []
    private func celebrate() { withAnimation(shell.motion.morph(.setupStep)) { arrived = importer.names } }

    // MARK: Keyboard

    func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 36, 76: next()
        case 53: leave()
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
        case .bring: if let browser, !browsers.isEmpty { choose(neighbor(browsers, browser)) }
        case .ai: choose(neighbor(AIChoice.allCases, aiChoice))
        case .passwords: choose(neighbor(PasswordPlace.allCases.filter(passwords.canChoose), passwords.place))
        case .search:
            guard let engine else { return choose(offset > 0 ? engines[0] : engines[engines.count - 1]) }
            choose(neighbor(engines, engine))
        case .look: choose(neighbor(TabLayout.allCases, shell.look.tabs))
        case .welcome, .apps, .ready: break
        }
    }
}
