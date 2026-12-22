import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Every window, the profiles behind them, and what the next start brings back.
@Observable
final class WindowCenter {
    /// One window with what is in it.
    final class Open {
        let shell: ShellModel
        let window: BrowserWindow
        init(shell: ShellModel, window: BrowserWindow) {
            self.shell = shell
            self.window = window
        }
    }

    let motion = MotionSettings()
    let ai = AISettings()
    let look = LookSettings()
    let updates = UpdateCenter()
    private(set) var profiles = ProfileList()
    @ObservationIgnored private(set) var windows: [Open] = []
    @ObservationIgnored private var spaces: [Profile.ID: Space] = [:]
    /// The window used last. Menus, Settings and the library are about it.
    private(set) var front: ShellModel?
    @ObservationIgnored private let profileFile = SavedFile<ProfileList>(AppFolders.root.appending(path: "profiles.json"))
    @ObservationIgnored private let sessionFile = SavedFile<SavedSession>(AppFolders.root.appending(path: "session.json"))
    @ObservationIgnored private var session = SavedSession()
    @ObservationIgnored private var isSaving = false
    @ObservationIgnored private var isQuitting = false
    /// Chrome's new bookmarks and history, when the person wants them.
    @ObservationIgnored private(set) lazy var follower = ChromeFollower(center: self)

    /// Shows the first profile, when there is one. It knows only one profile so far. The others and private windows get
    /// an engine of their own, so nothing of them mixes.
    @ObservationIgnored var engine: (any BrowserEngine)?
    /// Not the first one any more when that is removed: the next profile must not move while the app runs.
    @ObservationIgnored private lazy var engineProfile = profiles.first.id
    /// Asks, saves everything and ends the app.
    @ObservationIgnored var quit: () -> Void = { NSApp.terminate(nil) }
    @ObservationIgnored var lastClosed: () -> Void = {}

    /// The menu bar follows the window in front.
    @ObservationIgnored var frontChanged: (ShellModel) -> Void = { _ in }
    @ObservationIgnored var closing: (ShellModel) -> Void = { _ in }
    /// Gives a new window what only the app knows.
    @ObservationIgnored var prepare: (Open) -> Void = { _ in }

    // MARK: Start

    /// Reads everything first, then opens what was open.
    func start() async {
        AICenter.Home.removeLeftovers()
        if let saved = await profileFile.load() { profiles = saved } else { profileFile.save(profiles) }
        let saved = await sessionFile.load() ?? SavedSession()
        let choice = Preferences.startChoice
        let next = saved.start(choice)
        session.crashes = next.crashes
        session.endedWell = false
        for window in next.windows {
            guard let profile = profiles[window.profile] else { continue }
            let space = space(of: profile)
            let states = await space.archive.states(of: window.tabs.tabs.map(\.id))
            // Read before anything is saved again, or their copies would look like nobody's.
            var files: [TabID: [Draft]] = [:]
            for (id, input) in window.inputs ?? [:] { files[id] = await Unsent.drafts(of: input) }
            open(profile, window, states: states, files: files, opensNewTab: next.opensNewTab)
        }
        if windows.isEmpty { open(profiles.first) }
        InputModel.anyChanged = { [weak self] in self?.saveSession() }
        // What belongs to tabs that are gone.
        for (id, space) in spaces {
            let kept = Set(windows.filter { $0.shell.space.profile.id == id }.flatMap { $0.shell.store.tabs.tabs.map(\.id) })
            await space.archive.forgetAll(except: kept)
        }
        if saved.windows.isEmpty == false, !saved.endedWell {
            front?.notify(Notice(text: "Selancar closed unexpectedly. Your tabs are back"))
        }
        saveSession()
        follower.start()
        updates.start()
        // It has been running for a while, so whatever comes next is another problem.
        Task {
            try? await Task.sleep(for: .seconds(60))
            session.crashes = 0
            saveSession()
        }
    }

    func space(of profile: Profile) -> Space {
        if let space = spaces[profile.id] { return space }
        let space = Space.make(profile, engine: profile.id == engineProfile ? engine : nil)
        spaces[profile.id] = space
        return space
    }

    // MARK: Windows

    /// - Parameter profile: Nil for the first one.
    @discardableResult
    func open(
        _ profile: Profile?, _ saved: SavedWindow? = nil, states: [TabID: Data] = [:], files: [TabID: [Draft]] = [:],
        opensNewTab: Bool = false
    ) -> Open {
        let store = BrowserStore(space: space(of: profile ?? profiles.first), motion: motion)
        if let saved {
            store.restore(saved, states: states)
            for (id, files) in files { store.models[id]?.input.drafts = files }
        }
        if opensNewTab || store.tabs.tabs.isEmpty { store.openNewTab(from: .keyboard) }
        return open(store, ai: AISettings(following: ai, isHere: !hasAI), aiHome: LaunchOptions.aiHome, frame: saved?.frame)
    }

    /// Nothing of it is written anywhere, and it is gone with the window. AI is off until it is turned on there.
    @discardableResult
    func openPrivate(from space: Space) -> Open {
        let store = BrowserStore(space: .makePrivate(from: space), motion: motion)
        return open(
            store, ai: AISettings(forPrivateWindow: .none), aiHome: LaunchOptions.aiHome.map { _ in .ofPrivateWindow() },
            frame: nil)
    }

    private func open(_ store: BrowserStore, ai: AISettings, aiHome: AICenter.Home?, frame: CGRect?) -> Open {
        let shell = ShellModel(
            store: store, motion: motion, ai: ai, look: look, aiHome: aiHome, makeAssistant: { LaunchOptions.makeAssistant() })
        shell.windows = self
        let window = BrowserWindow(shell: shell)
        let open = Open(shell: shell, window: window)
        windows.append(open)
        store.didChange = { [weak self] in self?.saveSession() }
        window.becameKey = { [weak self, weak shell] in if let shell { self?.setFront(shell) } }
        window.closed = { [weak self, weak open] in if let open { self?.closed(open) } }
        prepare(open)
        place(window, frame)
        window.makeKeyAndOrderFront(nil)
        setFront(shell)
        store.wakeActive()
        // The page that woke up gets its place.
        shell.stage?.arrange(nil)
        if !shell.isInSetup { shell.focusForView() }
        return open
    }

    /// Where it was, when that screen is still there. Another window steps aside a little.
    private func place(_ window: NSWindow, _ frame: CGRect?) {
        if let frame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame.insetBy(dx: 60, dy: 60)) }) {
            window.setFrame(frame, display: false)
        } else if let last = windows.dropLast().last?.window {
            window.setFrame(last.frame, display: false)
            window.cascadeTopLeft(from: window.cascadeTopLeft(from: .zero))
        } else {
            window.center()
        }
    }

    private func setFront(_ shell: ShellModel) {
        guard front !== shell else { return }
        front = shell
        frontChanged(shell)
    }

    private func closed(_ open: Open) {
        // The last window closes with the app, and its tabs come back at the next start.
        let isLast = windows.count == 1
        if isLast { keepSession() }
        closing(open.shell)
        windows.removeAll { $0 === open }
        open.shell.shutDown()
        if !open.shell.space.isPrivate, open.shell.ai.isHere, let next = windows.last(where: { !$0.shell.space.isPrivate })?.shell
        {
            next.waitForAI(of: open.shell)
            next.ai.move(here: true)
        }
        if front === open.shell, let next = windows.last?.shell { setFront(next) }
        if isLast { lastClosed() } else { saveSession() }
    }

    /// Comes to the front, or opens one when that profile has none.
    func show(_ id: Profile.ID) {
        guard let profile = profiles[id] else { return }
        if let known = windows.last(where: { !$0.shell.space.isPrivate && $0.shell.space.profile.id == id }) {
            known.window.makeKeyAndOrderFront(nil)
        } else {
            open(profile)
        }
    }

    // MARK: Moving tabs

    /// Other windows with the same logins, the newest first.
    func windows(beside shell: ShellModel) -> [Open] {
        windows.filter { $0.shell !== shell && $0.shell.space === shell.space }.reversed()
    }

    /// - Parameter target: Nil for a new window. All tabs of a window already have one.
    func canMove(_ ids: [TabID], from shell: ShellModel, to target: Open? = nil) -> Bool {
        guard !shell.space.isPrivate, !ids.isEmpty, ids.allSatisfy({ shell.store.tabs[$0]?.url != nil }) else { return false }
        if let target { return target.shell !== shell && target.shell.space === shell.space }
        return ids.count < shell.store.tabs.tabs.count
    }

    /// The window at a place on the screen, the one in front first.
    private func window(at point: CGPoint) -> Open? {
        for window in NSApp.orderedWindows where window.frame.contains(point) {
            if let open = windows.first(where: { $0.window === window }) { return open }
        }
        return nil
    }

    /// Over a window of another profile there is nothing to drop on: the logins are different.
    func canDrop(_ ids: [TabID], from shell: ShellModel, at point: CGPoint) -> Bool {
        guard let under = window(at: point), under.shell !== shell else { return canMove(ids, from: shell) }
        return canMove(ids, from: shell, to: under)
    }

    func drop(_ ids: [TabID], from shell: ShellModel, at point: CGPoint) {
        guard canDrop(ids, from: shell, at: point) else { return }
        move(ids, from: shell, to: window(at: point).flatMap { $0.shell === shell ? nil : $0 }, at: point)
    }

    /// - Parameter point: Where on the screen the tabs were let go.
    func move(_ ids: [TabID], from shell: ShellModel, to target: Open? = nil, at point: CGPoint? = nil) {
        guard canMove(ids, from: shell, to: target) else { return }
        guard !ids.contains(where: shell.store.needsPage) else {
            return shell.notify(Notice(text: "AI is still working in this tab"))
        }
        let isLast = ids.count == shell.store.tabs.tabs.count
        let moving = shell.store.giveAway(ids)
        if let target {
            target.shell.store.take(moving)
            target.window.makeKeyAndOrderFront(nil)
        } else {
            let store = BrowserStore(space: shell.space, motion: motion)
            store.take(moving)
            var frame = windows.first { $0.shell === shell }?.window.frame
            // The pointer ends up over the new window's tabs.
            if let point, let size = frame?.size {
                frame = CGRect(x: point.x - 120, y: point.y - size.height + 60, width: size.width, height: size.height)
            }
            _ = open(
                store, ai: AISettings(following: ai, isHere: !hasAI), aiHome: LaunchOptions.aiHome,
                frame: point == nil ? nil : frame)
        }
        if isLast { windows.first { $0.shell === shell }?.window.close() }
    }

    // MARK: AI

    /// Two cores would write over each other's chats and settings, so AI is in one window at a time. A private window
    /// has one of its own, that keeps nothing.
    private var hasAI: Bool { windows.contains { !$0.shell.space.isPrivate && $0.shell.ai.isHere } }

    func canMoveAI(to shell: ShellModel) -> Bool {
        ai.isOn(.chat) && (shell.space.isPrivate ? !shell.ai.isOn(.chat) : !shell.ai.isHere)
    }

    func moveAI(to shell: ShellModel) {
        guard canMoveAI(to: shell) else { return }
        if shell.space.isPrivate { return shell.ai.set(ai.features) }
        guard let old = windows.first(where: { !$0.shell.space.isPrivate && $0.shell.ai.isHere })?.shell else {
            return shell.ai.move(here: true)
        }
        // Never stops an answer without a word.
        if old.chats?.models.values.contains(where: \.isRunning) == true {
            return shell.notify(Notice(text: "AI is still answering in the other window"))
        }
        old.ai.move(here: false)
        shell.waitForAI(of: old)
        shell.ai.move(here: true)
    }

    // MARK: Profiles

    func otherProfiles(than space: Space) -> [Profile] {
        profiles.all.filter { space.isPrivate || $0.id != space.profile.id }
    }

    /// With one profile there is nothing to tell apart.
    var hasSeveralProfiles: Bool { profiles.all.count > 1 }

    @discardableResult
    func addProfile(_ name: String) -> Profile {
        let profile = profiles.add(name: name)
        profileFile.save(profiles)
        arrangeAll()
        return profile
    }

    func update(_ profile: Profile) {
        profiles.update(profile)
        profileFile.save(profiles)
        for open in windows where open.shell.space.profile.id == profile.id { open.shell.space.profile = profile }
        spaces[profile.id]?.profile = profile
    }

    /// With everything in it: history, bookmarks, data of sites and open tabs. Downloaded files stay.
    func remove(_ id: Profile.ID) async {
        guard let profile = profiles[id], profiles.remove(id) else { return }
        profileFile.save(profiles)
        let space = space(of: profile)
        let mine = windows.filter { $0.shell.space.profile.id == id }
        // There has to be a window, or the app would quit.
        if mine.count == windows.count { open(profiles.first) }
        for open in mine { open.window.close() }
        await space.engine.clearData(since: nil)
        await space.flush()
        spaces[id] = nil
        let folder = AppFolders.profile(id)
        await Task.detached { try? FileManager.default.removeItem(at: folder) }.value
        arrangeAll()
        saveSession()
    }

    /// The badge of the profile comes or goes.
    private func arrangeAll() { for open in windows { open.shell.stage?.arrange(motion.layerSpring(.slide)) } }

    // MARK: Session

    /// Many changes follow each other, so they are gathered for a moment.
    func saveSession() {
        guard !isSaving, !isQuitting else { return }
        isSaving = true
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            isSaving = false
            if !isQuitting, !windows.isEmpty { keepSession() }
        }
    }

    private func keepSession() {
        var waiting: [Draft] = []
        session.windows = windows.filter { !$0.shell.space.isPrivate }.compactMap { open in
            let store = open.shell.store
            let drafts = store.models.mapValues(\.input.text).filter { !$0.value.isEmpty }
            let chats = open.shell.chats
            var inputs: [TabID: SavedInput] = [:]
            for (id, model) in store.models {
                inputs[id] = Unsent.saved(model, chat: chats?.owners[id].flatMap { chats?.core?.core($0) })
                waiting += model.input.drafts
            }
            let tabs = store.tabs.saved(drafts: drafts, inputs: inputs)
            guard !tabs.tabs.isEmpty else { return nil }
            let frame = open.window.styleMask.contains(.fullScreen) ? nil : open.window.frame
            return SavedWindow(profile: open.shell.space.profile.id, tabs: tabs, drafts: drafts, inputs: inputs, frame: frame)
        }
        Unsent.keep(waiting)
        sessionFile.save(session)
    }

    /// AI programs end before the app does, but quitting never hangs on one of them.
    private func endAI() async {
        let shells = windows.map(\.shell)
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        Task {
            for shell in shells { await shell.endAI() }
            end.finish()
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            end.finish()
        }
        for await _ in ended {}
    }

    /// Everything is on the disk when this returns.
    func prepareToQuit() async {
        if !windows.isEmpty { keepSession() }
        isQuitting = true
        for open in windows { await open.shell.store.rememberAllStates() }
        await endAI()
        session.endedWell = true
        session.isRestarting = updates.isRestarting ? true : nil
        session.crashes = 0
        sessionFile.save(session)
        await sessionFile.flush()
        await Unsent.flush()
        await profileFile.flush()
        await follower.flush()
        for space in spaces.values { await space.flush() }
    }
}
