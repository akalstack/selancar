import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// Selancar without a window: only a small icon in the menu bar, and routines that go on. There while a routine needs it,
/// and never otherwise.
@Observable
final class Background {
    /// Command-Q leaves the icon.
    private(set) var keepsRunning = Preferences.store.bool(forKey: "keepsRunning")
    /// What macOS says about opening at login.
    private(set) var login = LoginItem.State.off
    /// Why macOS did not take the choice.
    private(set) var loginProblem: String?
    /// No window is open, and the icon is there.
    private(set) var isActive = false

    @ObservationIgnored var loginItem: LoginItem
    @ObservationIgnored private unowned let center: WindowCenter
    @ObservationIgnored private var icon: StatusIcon?
    /// Ends the app for good.
    @ObservationIgnored var end: () -> Void = {}
    /// The menus of a window that is gone go too, and come back.
    @ObservationIgnored var didChange: () -> Void = {}
    /// Tests have no Dock and no menu bar to change.
    @ObservationIgnored var showsOnScreen = true
    /// Asks before the first time. Tests answer by themselves.
    @ObservationIgnored var tell: @MainActor () -> Bool? = Background.tellInWords

    init(center: WindowCenter) {
        self.center = center
        let isReal = !LaunchOptions.usesScratch && LaunchOptions.dataFolder == nil && !AppFolders.usesScratch
        loginItem = isReal ? .ofTheMac : .pretended()
        readLogin()
    }

    // MARK: The two switches

    func setKeepsRunning(_ isOn: Bool) {
        keepsRunning = isOn
        Preferences.store.set(isOn, forKey: "keepsRunning")
    }

    func setOpensAtLogin(_ isOn: Bool) {
        loginProblem = nil
        do { try loginItem.set(isOn) } catch {
            loginProblem = say("macOS did not allow it. Move Selancar to the Applications folder and try again.")
        }
        readLogin()
        if login != .off || !isOn { loginProblem = nil }
    }

    /// It may have been changed in System Settings.
    func readLogin() {
        let now = loginItem.state()
        if now != login { login = now }
    }

    /// The first routine that runs by itself asks once, in its editor.
    var asksInEditor: Bool { !Preferences.store.bool(forKey: "askedBackground") && !keepsRunning && login == .off }
    func asked(_ wantsBoth: Bool) {
        Preferences.store.set(true, forKey: "askedBackground")
        guard wantsBoth else { return }
        setKeepsRunning(true)
        setOpensAtLogin(true)
    }

    // MARK: What there is to do

    private var routines: [(ai: ProfileAI, info: RoutineInfo)] {
        center.allAIs.flatMap { ai in (ai.routines?.all ?? []).map { (ai, $0) } }
    }
    private var isReading: Bool {
        center.allAIs.contains { ai in
            guard ai.hasRoutines, let center = ai.center ?? ai.resting else { return false }
            return !center.routines.hasRead && center.failure == nil
        }
    }

    /// A routine that runs by itself is on, in any profile.
    var hasWork: Bool { routines.contains { $0.info.runsByItself && $0.ai.routines?.restsBecause($0.info.routine.plan) == nil } }
    /// Command-Q would leave the icon.
    var staysAfterQuit: Bool { keepsRunning && !isActive && !isTelling && hasWork }

    /// Everything the icon and its menu show.
    struct Now: Equatable {
        struct Answer: Equatable {
            var chat: String
            var title: String
        }
        var answers: [Answer] = []
        var working: [String] = []
        var next: (title: String, date: Date)?
        var isPaused = false

        static func == (a: Now, b: Now) -> Bool {
            a.answers == b.answers && a.working == b.working && a.isPaused == b.isPaused && a.next?.title == b.next?.title
                && a.next?.date == b.next?.date
        }

        var sign: StatusIcon.Sign { answers.isEmpty ? (working.isEmpty ? .none : .works) : .needsAnswer }

        /// In words, for VoiceOver and the line in the menu.
        func words(now: Date = .now) -> String {
            if let first = working.first {
                return say(working.count, "\(first) is running", "\(working.count) routines are running")
            }
            if isPaused { return say("Routines are paused") }
            guard let next else { return say("No run is planned") }
            return say("Next: \(next.title), \(RoutineInfo.words(max(next.date, now), now: now))")
        }
    }

    var now: Now {
        var now = Now()
        now.isPaused = center.routinesArePaused
        for (ai, info) in routines {
            let title = info.routine.plan.title.count > 40 ? info.routine.plan.title.prefix(39) + "…" : info.routine.plan.title
            for run in info.runs where run.state == .running {
                if info.asks != nil {
                    now.answers.append(.init(chat: RoutineMacros.name(of: run.id), title: title))
                    continue
                }
                let chat = run.chat.flatMap { chat in ai.chats?.core?.app(chat).map { (chat, $0) } }
                if let (name, id) = chat, ai.chats?.models[id]?.needsAnswer == true {
                    now.answers.append(.init(chat: name, title: title))
                } else {
                    now.working.append(title)
                }
            }
            if info.routine.on, ai.routines?.restsBecause(info.routine.plan) == nil, let at = info.nextAt {
                let date = Date(timeIntervalSince1970: TimeInterval(at))
                if now.next.map({ date < $0.date }) ?? true { now.next = (title, date) }
            }
        }
        return now
    }

    private var isBusy: Bool { routines.contains { $0.info.isRunning || $0.info.isWaiting } }

    func setPaused(_ isPaused: Bool) { center.pauseRoutines(isPaused) }

    // MARK: Without a window

    /// Says once what is about to happen.
    /// - Returns: False when Selancar has to end after all. Nil when nobody answered.
    func agrees() -> Bool? {
        if Preferences.store.bool(forKey: "toldBackground") { return true }
        Preferences.store.set(true, forKey: "toldBackground")
        isTelling = true
        defer { isTelling = false }
        return tell()
    }

    /// The person quits, and the routines go on.
    func enter() async {
        guard !isActive, !isEntering else { return }
        isEntering = true
        await center.closeForBackground()
        isEntering = false
        begin()
    }
    @ObservationIgnored private var isEntering = false
    /// Whoever quits again while the note is open means it.
    @ObservationIgnored private var isTelling = false

    /// At login there was no window to close.
    func begin() {
        isActive = true
        didChange()
        if showsOnScreen {
            icon = StatusIcon(background: self)
            NSApp.setActivationPolicy(.accessory)
        }
        follow()
    }

    /// Everything that was open comes back.
    func leave() async {
        guard isActive else { return }
        isActive = false
        icon?.remove()
        icon = nil
        if showsOnScreen { NSApp.setActivationPolicy(.regular) }
        await center.openFromBackground()
        if showsOnScreen { NSApp.activate(ignoringOtherApps: true) }
        didChange()
    }

    /// Someone clicked on what waits for an answer.
    func open(_ chat: String?) {
        Task {
            await leave()
            if let chat { center.openRun(chat) }
        }
    }

    /// Looks again whenever something it depends on changes. Between that, nothing here takes any time.
    private func follow() {
        guard isActive else { return }
        withObservationTracking {
            icon?.show(now)
            decide()
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    @ObservationIgnored private var ending: Task<Void, Never>?

    private func decide() {
        let isDone = !isReading && !hasWork && !isBusy && !center.isLoading
        let updates = center.updates.readyVersion != nil && !isBusy
        guard isDone || updates else { return }
        guard ending == nil else { return }
        // What just changed may be told to the person first, and may change back.
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            // A download that began in a window comes to its end first.
            while self?.isActive == true, DownloadCenter.isBusy {
                try? await Task.sleep(for: .seconds(15), tolerance: .seconds(5))
            }
            self?.endNow()
        }
    }

    private func endNow() {
        ending = nil
        guard isActive, !isBusy else { return }
        if !hasWork, !isReading, !center.isLoading {
            end()
        } else if center.updates.readyVersion != nil {
            Self.returnsSoon()
            center.updates.restart()
        }
    }

    /// A picture of the open menu, in development.
    func shoot(_ path: String) { icon?.shoot(path) }

    // MARK: After an update

    private static let returnKey = "returnsToBackground"
    /// The next start stays without a window, when it comes at once.
    static func returnsSoon(_ now: Date = .now) { Preferences.store.set(now.timeIntervalSinceReferenceDate, forKey: returnKey) }
    static func returns(_ now: Date = .now) -> Bool {
        let at = Preferences.store.double(forKey: returnKey)
        Preferences.store.removeObject(forKey: returnKey)
        return at > 0 && abs(now.timeIntervalSinceReferenceDate - at) < 120
    }

    // MARK: Being honest

    private static func tellInWords() -> Bool? {
        let alert = NSAlert()
        alert.messageText = say("Your routines keep running")
        alert.informativeText =
            say(
                "Selancar stays as a small icon in the menu bar. To end it, choose Quit Completely there. You can change this in Settings, under AI."
            )
        alert.addButton(withTitle: say("Keep Running"))
        alert.addButton(withTitle: say("Quit Completely"))
        // Logging out does not wait for this.
        alert.window.preventsApplicationTerminationWhenModal = false
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return false
        default: return nil
        }
    }
}

extension RoutineInfo {
    /// At times, or when a page changes.
    var runsByItself: Bool { routine.on && routine.plan.when.isByItself }
}

extension When {
    var isByItself: Bool { self != .click }
}
