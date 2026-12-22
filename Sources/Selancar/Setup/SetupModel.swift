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
    private(set) var browser: InstalledBrowser?
    /// The people who use that browser. Only shown when there are several.
    private(set) var profiles: [ChromiumBrowser.Profile] = []
    var profile: ChromiumBrowser.Profile?
    var brings = Set(ImportKind.allCases)
    let importer: Importer
    /// Opened from Settings or the menu, for this step alone.
    let isSingle: Bool
    @ObservationIgnored var finish: () -> Void = {}

    var hasImported: Bool { if case .done = importer.state { true } else { false } }

    init(shell: ShellModel, only step: Step? = nil) {
        self.shell = shell
        isSingle = step != nil
        importer = Importer(space: shell.space, store: shell.store)
        if let step { self.step = step }
        aiChoice = shell.ai.features == .all ? .all : shell.ai.features.isAllOff ? .none : .some
        choose(browsers.first)
    }

    func choose(_ next: InstalledBrowser?) {
        guard next != browser, importer.state != .working else { return }
        browser = next
        profiles = []
        profile = nil
        importer.reset()
        guard let chromium = next?.chromium else { return }
        Task {
            let found = await Importer.profiles(of: chromium)
            guard browser == next else { return }
            withAnimation(shell.motion.morph(.setupStep)) { profiles = found }
            profile = found.first
        }
    }

    private func move(to next: Step) {
        goesForward = next.rawValue > step.rawValue
        withAnimation(shell.motion.morph(.setupStep)) { step = next }
    }

    // MARK: Going on

    /// The main button of a step, and Return.
    func next() {
        if step == .bring, !hasImported { return bring() }
        skip()
    }

    func skip() {
        if isSingle { return finish() }
        guard let next = Step(rawValue: step.rawValue + 1) else { return finish() }
        move(to: next)
    }

    func back() {
        if isSingle { return }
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

    // MARK: Bringing things

    /// Reads them right here, or lets the person choose the file their browser saved.
    private func bring() {
        guard importer.state != .working else { return }
        guard let chromium = browser?.chromium else { return chooseFile() }
        guard let profile, !brings.isEmpty else { return skip() }
        Task {
            await importer.run(chromium, profile, brings)
            celebrate()
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = "Choose the file your other browser saved."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let file = panel.url else { return }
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
        case .bring: if let browser, !browsers.isEmpty { choose(neighbor(browsers, browser)) }
        case .ai: choose(neighbor(AIChoice.allCases, aiChoice))
        case .look: choose(neighbor(TabLayout.allCases, shell.look.tabs))
        case .welcome, .ready: break
        }
    }
}
