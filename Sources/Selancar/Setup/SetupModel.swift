import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The steps before the first new tab. Every choice takes effect at once, so skipping keeps what is there:
/// the defaults on the first start (all AI, vertical tabs, automatic light or dark, nothing imported), and the person's own
/// choices when setup is shown again.
@Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case welcome, bring, passwords, ai, apps, search, look, pins, ready }
    /// Without the ones that this version, or a browser without AI, has nothing for.
    var steps: [Step] {
        possible.filter {
            switch $0 {
            case .apps: aiChoice != .none && shell.center != nil
            // Whoever brought some has them already.
            case .pins: shell.store.tabs.pinned.isEmpty && !shell.space.isPrivate
            default: true
            }
        }
    }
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
        importer.didBring = { [weak self] in self?.celebrate() }
        choose(browsers.first)
        if steps.contains(.passwords) { Task { await passwords.apple.check() } }
    }

    func choose(_ next: InstalledBrowser?) {
        guard next != browser, importer.state != .working else { return }
        browser = next
        profiles = []
        profile = nil
        (needsFile, isRefused, refusal) = (false, false, nil)
        primary = ""
        importer.reset()
        look()
    }

    /// Its data cannot be read, so the browser saves a file and the person chooses it.
    private(set) var needsFile = false
    /// macOS keeps the folder of the browser closed. Whoever clicks Import is asked to open it.
    private(set) var isRefused = false
    /// The person did not open it, or chose another one.
    private(set) var refusal: String?

    func look() {
        guard let next = browser, importer.state != .working else { return }
        Task { await look(at: next) }
    }

    private func look(at next: InstalledBrowser) async {
        let access = await Importer.access(to: next.source)
        let found = access == .open ? await Importer.profiles(of: next.source) : []
        guard browser == next else { return }
        withAnimation(shell.motion.morph(.setupStep)) {
            profiles = found
            isRefused = access == .refused
            needsFile = found.isEmpty && !isRefused
        }
        if !found.contains(where: { $0 == profile }) { profile = found.first }
    }

    /// Shows the Mac's own window for files, right at the folder. macOS takes the person's choice there as a yes for this
    /// folder. Tests answer it themselves.
    @ObservationIgnored var askAccess: @MainActor (_ folder: URL, _ message: String) -> URL? = SetupModel.askForFolder

    static func askForFolder(_ folder: URL, _ message: String) -> URL? {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.allowsMultipleSelection) = (false, true, false)
        panel.directoryURL = folder
        panel.message = message
        panel.prompt = say("Allow Access")
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// - Returns: Whether the folder is open now.
    private func openDoor(_ browser: InstalledBrowser, for kind: ImportKind? = nil) async -> Bool {
        guard await Importer.access(to: browser.source, for: kind) == .refused else { return true }
        let door = browser.source.door(in: AppFolders.otherBrowsers, for: kind)
        refusal = nil
        guard
            let chosen = askAccess(
                door,
                say("macOS keeps this folder closed. Allow access, so Selancar can read what you chose from \(browser.name)."))
        else {
            refusal = say("Without access nothing was read. You can choose a file from \(browser.name) instead.")
            return false
        }
        guard OtherBrowser.isSame(chosen, door) else {
            refusal = say("That is another folder. Leave the one that is shown, and choose Allow Access.")
            return false
        }
        guard await Importer.access(to: browser.source, for: kind) != .refused else {
            refusal = say("macOS still keeps the folder closed. You can choose a file from \(browser.name) instead.")
            return false
        }
        return true
    }

    /// Only the kind that did not work.
    func tryAgain(_ kind: ImportKind) {
        guard importer.state != .working, let browser, let profile else { return }
        let typed = Secret(primary)
        primary = ""
        Task {
            guard await openDoor(browser, for: kind) else { return }
            await importer.run(browser.source, profile, [kind], primary: typed, again: true)
        }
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

    func choose(_ engine: SearchEngine) {
        withAnimation(shell.motion.morph(.setupStep)) { shell.space.search.chooseInSetup(engine) }
    }

    /// Ends setup from any step.
    func leave() {
        guard engine == nil, !(isSingle && step != .search) else { return end() }
        guard step != .search else { return NSSound.beep() }
        isLeaving = true
        move(to: .search)
    }

    private func end() {
        openPins()
        finish()
    }

    // MARK: Pins

    /// In the order they were chosen.
    private(set) var pins: [KnownSite] = []

    func toggle(_ site: KnownSite) {
        withAnimation(shell.motion.morph(.setupStep)) {
            if pins.contains(site) { pins.removeAll { $0 == site } } else { pins.append(site) }
        }
    }

    /// They sleep until somebody opens them.
    private func openPins() {
        guard !pins.isEmpty, shell.store.tabs.pinned.isEmpty else { return }
        var data = ImportedData()
        data.tabs = pins.map { ImportedData.Tab(url: $0.url, title: $0.name, isPinned: true, isApp: true) }
        _ = shell.store.add(data)
        pins = []
    }

    /// The tiles in the picture of the window.
    var tiles: [String] { step == .pins || !pins.isEmpty ? pins.map(\.name) : arrived }

    // MARK: The default browser

    enum DefaultChoice: CaseIterable { case make, week, notNow }
    /// None in advance.
    private(set) var defaultChoice: DefaultChoice?
    /// It is not asked when Selancar is the default already.
    @ObservationIgnored private(set) lazy var asksForDefault = shell.defaultBrowser.canAsk && !shell.defaultBrowser.isMine

    /// macOS asks right away. When the answer there is no, nothing is chosen.
    func choose(_ choice: DefaultChoice) {
        defaultChoice = choice
        guard choice != .notNow, !shell.defaultBrowser.isMine else { return }
        Task {
            if choice == .make { await shell.defaultBrowser.ask() } else { await shell.defaultBrowser.tryForAWeek() }
            if !shell.defaultBrowser.isMine, defaultChoice == choice { defaultChoice = nil }
        }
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
    func choose(_ place: PasswordPlace) {
        guard passwords.canChoose(place) else { return }
        withAnimation(shell.motion.morph(.setupStep)) {
            passwords.choose(place)
        }
    }

    // MARK: Bringing things

    /// What can be brought from the chosen browser.
    var kinds: [ImportKind] {
        let givesSecrets = passwords.isPossible && !shell.space.isPrivate && browser?.source.bringsSecrets == true
        return ImportKind.allCases.filter { !$0.isSecret || givesSecrets }
    }
    /// Another place keeps the passwords. Then only they are left out.
    func canBring(_ kind: ImportKind) -> Bool { kind != .passwords || passwords.place == .selancar }
    func isBringing(_ kind: ImportKind) -> Bool { kinds.contains(kind) && brings.contains(kind) && canBring(kind) }
    /// The primary password of Firefox or Zen, for as long as the person types it.
    var primary = ""

    /// Reads them right here, or lets the person choose the file their browser saved.
    private func bring() {
        guard importer.state != .working else { return }
        if needsFile { return chooseFile() }
        let wanted = Set(kinds.filter(isBringing))
        guard let browser, !wanted.isEmpty else { return skip() }
        Task {
            if isRefused {
                guard await openDoor(browser) else { return }
                await look(at: browser)
                // Several people use it, and only now their names can be read.
                guard !needsFile, profiles.count < 2 else { return }
            }
            guard let profile else { return }
            await importer.run(browser.source, profile, wanted)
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
            await importer.run(
                file, bringsPasswords: brings.contains(.passwords) && passwords.isPossible && passwords.place == .selancar)
        }
    }

    /// The names slide into the picture.
    private(set) var arrived: [String] = []
    private func celebrate() { withAnimation(shell.motion.morph(.setupStep)) { arrived = importer.names } }

    // MARK: Keyboard

    func handle(_ event: NSEvent) -> Bool {
        // The arrows move in the primary password while the person types it.
        if NSApp.keyWindow?.firstResponder is NSTextView, 123...126 ~= event.keyCode { return false }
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
        case .welcome, .apps, .pins, .ready: break
        }
    }
}
