import AppKit
import SelancarAssistant
import SelancarCore
import SwiftUI

/// AI in one profile, for all windows of it: the chats, what works in them, and where in the browser it does. It knows no
/// other profile, so nothing of one can reach another. A private window has one of its own.
///
/// A window only shows it. When one closes, its runs go on in another, or behind all of them.
@Observable
final class ProfileAI {
    /// The name of the profile, for the core.
    let id: String
    let ai: AISettings
    let motion: MotionSettings
    @ObservationIgnored let shared: AICore?
    /// Nil while AI chat is off: then nothing of it exists.
    private(set) var chats: ChatController?
    /// The real AI. Nil when the demo answers, in development and tests.
    private(set) var center: AICenter?

    /// While AI is off: what keeps the time of routines that only run a macro. It knows no AI, and is there only when the
    /// person has such a routine.
    private(set) var resting: AICenter?
    var routines: Routines? { (center ?? resting)?.routines }

    @ObservationIgnored weak var windows: WindowCenter?
    /// The profile's own data. Only asked for when something has to happen without a window.
    @ObservationIgnored var space: (() -> Space)?
    /// What other windows look like, for one that nobody sees.
    @ObservationIgnored var look: LookSettings?
    @ObservationIgnored let isPrivate: Bool
    /// Chats outlive the switch in the demo, as plain values. The real ones are on the disk.
    @ObservationIgnored private var keptChats = ChatBook()
    @ObservationIgnored private let makeAssistant: () -> any Assistant
    /// The core of an AI that was turned off comes to its end.
    @ObservationIgnored private(set) var closing: Task<Void, Never>?
    @ObservationIgnored private var hasEnded = false

    private struct Member { weak var shell: ShellModel? }
    /// The one used last is the last.
    @ObservationIgnored private var members: [Member] = []

    init(
        id: String = "only", shared: AICore?, ai: AISettings, motion: MotionSettings, isPrivate: Bool = false,
        makeAssistant: @escaping () -> any Assistant
    ) {
        self.id = id
        self.shared = shared
        self.ai = ai
        self.motion = motion
        self.isPrivate = isPrivate
        self.makeAssistant = makeAssistant
        ai.didChange.listen(self) { [weak self] in self?.apply() }
        apply()
    }

    /// A private window forgets everything, so there is nothing to do again.
    var canHaveRoutines: Bool { !isPrivate && shared != nil }
    /// With AI off only for those that just run a macro.
    var hasRoutines: Bool { canHaveRoutines && routines != nil && (ai.isOn(.routines) || hasMacroRoutines) }
    private var hasMacroRoutines: Bool { shared?.macroProfiles.contains(id) == true }

    /// The person begins one with a macro, or their last one is gone.
    func keepMacroRoutines(_ isOn: Bool) {
        guard let shared, hasMacroRoutines != isOn else { return }
        shared.keepMacroRoutines(isOn, of: id)
        followRest()
        for shell in visible { shell.aiChanged() }
    }
    func routinesForMacros() -> Routines? {
        guard canHaveRoutines, !hasEnded else { return nil }
        keepMacroRoutines(true)
        return routines
    }

    private func followRest() {
        let isNeeded = !hasEnded && !ai.isOn(.chat) && canHaveRoutines && hasMacroRoutines
        if isNeeded, resting == nil, let shared {
            let resting = AICenter(shared: shared, host: self)
            self.resting = resting
            Task { _ = try? await resting.open() }
        } else if !isNeeded, let resting {
            self.resting = nil
            let before = closing
            closing = Task {
                defer { keep(self) }
                await before?.value
                await resting.close(turnsOff: false)
            }
        }
    }

    // MARK: Windows

    /// Every window of the profile, the one used last at the end. Then the place behind them, while there is one.
    var shells: [ShellModel] { members.compactMap(\.shell) + [behind].compactMap { $0 } }
    var visible: [ShellModel] { members.compactMap(\.shell) }
    var front: ShellModel? { members.last { $0.shell != nil }?.shell }

    /// A window opened. Runs that had none come to it.
    func join(_ shell: ShellModel) {
        members.removeAll { $0.shell == nil || $0.shell === shell }
        members.append(Member(shell: shell))
        Routines.closeLeftovers(in: shell)
        if let hidden = behind {
            behind = nil
            center?.hands.move(from: hidden, to: shell)
            routines?.macros.move(from: hidden, to: shell)
            hidden.shutDown()
        }
        chats?.takeTabs(in: shell)
        chats?.tabsChanged()
        chats?.core?.returnUnsent(in: shell)
    }

    func used(_ shell: ShellModel) {
        guard front !== shell, let index = members.firstIndex(where: { $0.shell === shell }) else { return }
        members.append(members.remove(at: index))
    }

    /// A window closes. Runs of routines go on in another one, or behind. What the person asked there stops, as when its
    /// tab closes, and stays in the history.
    func leave(_ shell: ShellModel, keepsUnsent: Bool = true) {
        members.removeAll { $0.shell == nil || $0.shell === shell }
        routines?.macros.move(from: shell, to: nil)
        guard let chats else { return }
        center?.hands.move(from: shell, to: nil)
        for chat in center?.hands.tasks(only: shell) ?? [] { if let id = chats.core?.app(chat) { chats.stop(id) } }
        if keepsUnsent { for (id, input) in shell.taskInputs { chats.keepUnsent(input, of: id) } }
        for (id, model) in shell.store.models {
            if keepsUnsent { chats.keepUnsent(model) }
            chats.core?.didClose(id)
            chats.detach(id)
        }
        chats.tabsChanged()
    }

    func shell(of tab: TabID?) -> ShellModel? {
        guard let tab else { return nil }
        return shells.first { $0.store.models[tab] != nil }
    }
    func model(_ tab: TabID) -> TabModel? { shell(of: tab)?.store.models[tab] }
    func tab(_ tab: TabID) -> BrowserTab? { shell(of: tab)?.store.tabs[tab] }
    /// Also the ones AI opened for its tasks.
    var allTabs: [BrowserTab] { shells.flatMap { $0.store.tabs.all } }
    /// In view in its window.
    func isActive(_ tab: TabID) -> Bool { shells.contains { $0.store.tabs.activeID == tab } }

    // MARK: Behind the windows

    /// Tabs of runs while the profile has no window. It is never drawn, and is there only while it is needed.
    @ObservationIgnored private var behind: ShellModel?

    /// Where a run works that has no window of its own.
    func place() -> ShellModel? {
        if let place = front ?? behind { return place }
        guard !hasEnded, let space = space?() else { return nil }
        // The windows that are there keep the engine's ear.
        let delegate = space.engine.delegate
        let shell = ShellModel(
            store: BrowserStore(space: space, motion: motion), motion: motion, ai: ai, look: look ?? LookSettings(),
            profile: self, isBehind: true)
        if let delegate { space.engine.delegate = delegate }
        behind = shell
        return shell
    }

    /// Nothing works there any more.
    func tidyBehind() {
        guard let hidden = behind, hidden.store.tabs.all.allSatisfy({ $0.url == nil }) else { return }
        behind = nil
        hidden.shutDown()
    }

    // MARK: Telling the person

    /// In the window in front. When that belongs to another profile, the line says which one it is about.
    func notify(_ notice: Notice) {
        guard !isPrivate, let windows, let front = windows.front, front.profile !== self else {
            return front?.notify(notice) ?? ()
        }
        var notice = notice
        if windows.hasSeveralProfiles, let name = windows.profileName(of: self) { notice.text = "\(name): \(notice.text)" }
        front.notify(notice)
    }

    /// Brings a window of this profile to the front, and opens one when there is none.
    func window() -> ShellModel? {
        if let front {
            (front.stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
            return front
        }
        return windows?.window(for: self)
    }

    // MARK: On and off

    /// Follows the switches at once. Running tasks stop first, then everything of AI leaves the windows.
    private func apply() {
        guard !hasEnded else { return }
        // First, so that one lets go of the routines before the other takes them.
        if ai.isOn(.chat) { followRest() }
        if ai.isOn(.chat), chats == nil {
            let center = shared.map { AICenter(shared: $0, host: self) }
            self.center = center
            let chats = ChatController(
                book: center == nil ? keptChats : ChatBook(), host: self, center: center, makeAssistant: makeAssistant)
            withAnimation(motion.morph(.slide)) { self.chats = chats }
            // The window may close meanwhile, so whoever waits for the core keeps it.
            if let core = chats.core {
                Task {
                    defer { keep(self, chats) }
                    await core.load()
                }
            }
        } else if !ai.isOn(.chat), let chats {
            for shell in visible { shell.picker.close() }
            chats.stopAll()
            for shell in shells { chats.leaveTabs(in: shell) }
            for tab in allTabs { chats.detach(tab.id) }
            keptChats = chats.core == nil ? chats.book : ChatBook()
            if let center {
                self.center = nil
                let before = closing
                closing = Task {
                    defer { keep(self, chats) }
                    await before?.value
                    await center.close(turnsOff: true)
                }
            }
            withAnimation(motion.morph(.slide)) {
                for shell in shells { shell.removeChats() }
                self.chats = nil
            }
            if let hidden = behind {
                behind = nil
                hidden.shutDown()
            }
        }
        if !ai.isOn(.chat) { followRest() }
        shared?.featuresChanged()
        for shell in visible { shell.aiChanged() }
    }

    /// The profile goes, and with it everything AI knows of it. Its work stops first.
    /// - Returns: False when something of it is still there.
    func remove() async -> Bool {
        await end()
        guard let shared else { return true }
        do {
            try await shared.removeProfile(id)
            return true
        } catch { return false }
    }

    /// For good: Selancar quits, the private window closes, or the profile is removed. Chats are saved and AI programs end.
    func end() async {
        hasEnded = true
        await closing?.value
        let center = center
        chats?.stopAll()
        await center?.close(turnsOff: false)
        await resting?.close(turnsOff: false)
        (self.center, resting) = (nil, nil)
        chats = nil
        if let hidden = behind {
            behind = nil
            hidden.shutDown()
        }
        if let home = shared?.home, home.isTemporary { try? FileManager.default.removeItem(at: home.folder) }
    }
}
