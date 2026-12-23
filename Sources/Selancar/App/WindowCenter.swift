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
    /// AI of each profile, also of one without a window.
    @ObservationIgnored private(set) var profileAIs: [Profile.ID: ProfileAI] = [:]
    /// What the AI of all of them shares: the core, the AI apps and the keys.
    @ObservationIgnored var aiHome = LaunchOptions.aiHome
    @ObservationIgnored private lazy var aiCore = aiHome.map {
        AICore(home: $0, ai: ai, first: profiles.first.id.value.uuidString)
    }
    /// The window used last. Menus, Settings and the library are about it.
    private(set) var front: ShellModel?
    @ObservationIgnored private let profileFile = SavedFile<ProfileList>(AppFolders.root.appending(path: "profiles.json"))
    @ObservationIgnored private let sessionFile = SavedFile<SavedSession>(AppFolders.root.appending(path: "session.json"))
    @ObservationIgnored private var session = SavedSession()
    @ObservationIgnored private var isSaving = false
    @ObservationIgnored private var isQuitting = false
    /// Chrome's new bookmarks and history, when the person wants them.
    @ObservationIgnored private(set) lazy var follower = ChromeFollower(center: self)
    /// What goes on without a window.
    @ObservationIgnored private(set) lazy var background = Background(center: self)
    /// The profiles and what was open are still being read.
    private(set) var isLoading = true

    /// Shows the profile that was the first one at the start. The others get an engine of their own, so nothing mixes.
    @ObservationIgnored var engine: (any BrowserEngine)?
    /// Not the first one any more when that is removed: the next profile must not move while the app runs.
    @ObservationIgnored private lazy var engineProfile = profiles.first.id
    /// Asks, saves everything and ends the app.
    @ObservationIgnored var quit: () -> Void = {
        // Never inside a task: macOS waits there until everything is saved, and saving needs the main thread's tasks.
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { NSApp.terminate(nil) } }
    }
    @ObservationIgnored var lastClosed: () -> Void = {}

    /// The menu bar follows the window in front.
    @ObservationIgnored var frontChanged: (ShellModel) -> Void = { _ in }
    @ObservationIgnored var closing: (ShellModel) -> Void = { _ in }
    /// Gives a new window what only the app knows.
    @ObservationIgnored var prepare: (Open) -> Void = { _ in }

    // MARK: Start

    /// Chromium starts with a profile, before anything else is read. The first start makes the list.
    static func firstProfile() -> Profile {
        let file = AppFolders.root.appending(path: "profiles.json")
        if let saved = try? JSONDecoder().decode(ProfileList.self, from: Data(contentsOf: file)) { return saved.first }
        let new = ProfileList()
        try? FileManager.default.createDirectory(at: AppFolders.root, withIntermediateDirectories: true)
        // A broken one is put aside later, by who reads all of it.
        if !FileManager.default.fileExists(atPath: file.path) { try? JSONEncoder().encode(new).write(to: file, options: .atomic) }
        return new.first
    }

    /// Reads everything first, then opens what was open.
    /// - Parameter behind: Opens nothing. What was open stays saved until somebody wants it.
    func start(behind: Bool = false) async {
        AICenter.Home.removeLeftovers()
        if let saved = await profileFile.load() { profiles = saved } else { profileFile.save(profiles) }
        session = await sessionFile.load() ?? SavedSession()
        if !behind { await openSession() }
        // The others have routines too.
        for profile in profiles.all { _ = aiOf(profile) }
        InputModel.anyChanged = { [weak self] in self?.saveSession() }
        isLoading = false
        follower.start()
        updates.start()
    }

    private func openSession() async {
        let saved = session
        session = SavedSession()
        let choice = Preferences.startChoice
        let next = saved.start(choice)
        session.crashes = next.crashes
        session.endedWell = false
        for window in next.windows {
            guard let profile = profiles[window.profile] else { continue }
            let space = space(of: profile)
            let states = await space.archive.states(of: window.tabs.all.map(\.id))
            // Read before anything is saved again, or their copies would look like nobody's.
            var files: [TabID: [Draft]] = [:]
            for (id, input) in window.inputs ?? [:] { files[id] = await Unsent.drafts(of: input, in: profile.id) }
            open(profile, window, states: states, files: files, opensNewTab: next.opensNewTab)
        }
        if windows.isEmpty { open(profiles.first) }
        // What belongs to tabs that are gone.
        for (id, space) in spaces {
            let kept = Set(windows.filter { $0.shell.space.profile.id == id }.flatMap { $0.shell.store.tabs.all.map(\.id) })
            await space.archive.forgetAll(except: kept)
        }
        if saved.windows.isEmpty == false, !saved.endedWell {
            front?.notify(Notice(text: "Selancar closed unexpectedly. Your tabs are back"))
        }
        saveSession()
        // It has been running for a while, so whatever comes next is another problem.
        Task {
            try? await Task.sleep(for: .seconds(60))
            session.crashes = 0
            saveSession()
        }
    }

    func space(of profile: Profile) -> Space {
        if let space = spaces[profile.id] { return space }
        let space = Space.make(
            profile, engine: profile.id == engineProfile ? engine : engine?.sibling(folder: Space.engineFolder(of: profile.id)))
        spaces[profile.id] = space
        return space
    }

    private func aiOf(_ profile: Profile) -> ProfileAI {
        if let known = profileAIs[profile.id] { return known }
        let new = ProfileAI(
            id: profile.id.value.uuidString, shared: aiCore, ai: ai, motion: motion,
            makeAssistant: { LaunchOptions.makeAssistant() })
        new.windows = self
        new.look = look
        new.space = { [unowned self] in space(of: profiles[profile.id] ?? profile) }
        profileAIs[profile.id] = new
        return new
    }

    private func profile(of ai: ProfileAI) -> Profile? { profileAIs.first { $0.value === ai }.flatMap { profiles[$0.key] } }
    func profileName(of ai: ProfileAI) -> String? { profile(of: ai)?.name }

    /// AI of every profile, in their order.
    var allAIs: [ProfileAI] { profiles.all.compactMap { profileAIs[$0.id] } }
    /// Only a click starts a routine while they are paused, in every profile.
    var routinesArePaused: Bool { aiCore?.settings?.routinesPaused ?? false }
    func pauseRoutines(_ isPaused: Bool) { aiCore?.changeSettings { $0.routinesPaused = isPaused } }

    /// Opens one for a profile that has none.
    func window(for ai: ProfileAI) -> ShellModel? { profile(of: ai).map { open($0).shell } }

    /// Someone clicked on news about a run.
    func openRun(_ chat: String) {
        if background.isActive { return background.open(chat) }
        guard let ai = profileAIs.values.first(where: { $0.chats?.core?.app(chat) != nil }) else { return }
        ai.window()?.openRun(chat)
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
        return open(store, ai: ai, profile: aiOf(profile ?? profiles.first), frame: saved?.frame)
    }

    /// Nothing of it is written anywhere, and it is gone with the window. AI is off until it is turned on there.
    @discardableResult
    func openPrivate(from space: Space) -> Open {
        let store = BrowserStore(space: .makePrivate(from: space), motion: motion)
        return open(
            store, ai: AISettings(forPrivateWindow: .none), aiHome: aiHome.map { .ofPrivateWindow(besides: $0) },
            frame: nil)
    }

    private func open(
        _ store: BrowserStore, ai: AISettings, aiHome: AICenter.Home? = nil, profile: ProfileAI? = nil, frame: CGRect?
    ) -> Open {
        let shell = ShellModel(
            store: store, motion: motion, ai: ai, look: look, aiHome: aiHome, profile: profile,
            makeAssistant: { LaunchOptions.makeAssistant() })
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
        shell.profile.used(shell)
        guard front !== shell else { return }
        front = shell
        frontChanged(shell)
    }

    private func closed(_ open: Open) {
        // The last window closes with the app, and its tabs come back at the next start.
        let isLast = windows.count == 1
        if isLast {
            for id in open.shell.store.models.keys { open.shell.store.rememberState(of: id) }
            keepSession()
        }
        closing(open.shell)
        windows.removeAll { $0 === open }
        // What waits in its inputs is in the session, and comes back with it.
        open.shell.shutDown(keepsUnsent: !isLast)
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

    // MARK: Without a window

    /// As when Selancar quits, except that AI goes on.
    func closeForBackground() async {
        if !windows.isEmpty { keepSession() }
        let all = windows
        for open in all { await open.shell.store.rememberAllStates() }
        windows = []
        front = nil
        for open in all {
            closing(open.shell)
            open.window.closed = {}
            open.window.close()
            open.shell.shutDown(keepsUnsent: false)
        }
        session.endedWell = true
        session.crashes = 0
        sessionFile.save(session)
        await flush()
    }

    func openFromBackground() async { await openSession() }

    // MARK: Moving tabs

    /// Other windows with the same logins, the newest first.
    func windows(beside shell: ShellModel) -> [Open] {
        windows.filter { $0.shell !== shell && $0.shell.space === shell.space }.reversed()
    }

    /// - Parameter target: Nil for a new window. All tabs of a window already have one.
    func canMove(_ ids: [TabID], from shell: ShellModel, to target: Open? = nil) -> Bool {
        guard !shell.space.isPrivate, !ids.isEmpty,
            ids.allSatisfy({ shell.store.tabs[$0]?.url != nil || shell.store.models[$0]?.place.view == .chat })
        else { return false }
        if let target { return target.shell !== shell && target.shell.space === shell.space }
        return shell.store.tabs.tabs.contains { !ids.contains($0.id) }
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
        let isLast = shell.store.tabs.tabs.allSatisfy { ids.contains($0.id) }
        shell.center?.hands.willMove(ids, from: shell)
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
            _ = open(store, ai: ai, profile: shell.profile, frame: point == nil ? nil : frame)
        }
        ids.forEach { shell.center?.hands.didMove($0) }
        if isLast { windows.first { $0.shell === shell }?.window.close() }
    }

    // MARK: Profiles

    func otherProfiles(than space: Space) -> [Profile] {
        profiles.all.filter { space.isPrivate || $0.id != space.profile.id }
    }

    /// Each can have skills of its own choice.
    var skillProfiles: [(id: String, name: String)] { profiles.all.map { ($0.id.value.uuidString, $0.displayName) } }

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

    /// What to say before one is deleted.
    func whatGoes(with id: Profile.ID) -> String {
        let ai = profileAIs[id]?.center
        let own = [
            ai.map { _ in "chats" }, ai?.connectors.all.isEmpty == false ? "connectors" : nil,
            ai?.routines.all.isEmpty == false ? "routines" : nil,
        ].compactMap { $0 }
        let parts = ["tabs", "history", "bookmarks", "sign-ins"] + own
        return "Its \(parts.dropLast().joined(separator: ", ")) and \(parts.last!) are gone for good."
            + (ai?.routines.all.contains { $0.isRunning } == true ? " A routine that works now stops." : "")
            + " Downloaded files stay."
    }

    /// With everything in it: history, bookmarks, data of sites, open tabs, chats, connectors and routines. Downloaded
    /// files stay.
    func remove(_ id: Profile.ID) async {
        guard let profile = profiles[id], profiles.all.count > 1 else { return }
        // First what works by itself. Should Selancar end in the middle, the profile is still there, only without its AI.
        let ai = aiOf(profile)
        profileAIs[id] = nil
        guard await ai.remove() else {
            front?.notify(Notice(text: "The profile could not be deleted. Try again"))
            return
        }
        guard profiles.remove(id) else { return }
        profileFile.save(profiles)
        let space = space(of: profile)
        let mine = windows.filter { $0.shell.space.profile.id == id }
        // There has to be a window, or the app would quit.
        if mine.count == windows.count { open(profiles.first) }
        for open in mine { open.window.close() }
        await space.engine.deleteProfile()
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
        var waiting: [Profile.ID: [Draft]] = [:]
        session.windows = windows.filter { !$0.shell.space.isPrivate }.compactMap { open in
            let store = open.shell.store
            let drafts = store.models.mapValues(\.input.text).filter { !$0.value.isEmpty }
            let chats = open.shell.chats
            var inputs: [TabID: SavedInput] = [:]
            for (id, model) in store.models {
                inputs[id] = Unsent.saved(model, chat: chats?.owners[id].flatMap { chats?.core?.core($0) })
                waiting[open.shell.space.profile.id, default: []] += model.input.drafts
            }
            let tabs = store.tabs.saved(drafts: drafts, inputs: inputs)
            guard !tabs.all.isEmpty else { return nil }
            let frame = open.window.styleMask.contains(.fullScreen) ? nil : open.window.frame
            return SavedWindow(profile: open.shell.space.profile.id, tabs: tabs, drafts: drafts, inputs: inputs, frame: frame)
        }
        for profile in profiles.all { Unsent.keep(waiting[profile.id] ?? [], of: profile.id) }
        Unsent.leaveOldFolder(waiting)
        sessionFile.save(session)
    }

    /// AI programs end before the app does, but quitting never hangs on one of them.
    private func endAI() async {
        let all =
            Array(profileAIs.values) + windows.map(\.shell.profile).filter { ai in !profileAIs.values.contains { $0 === ai } }
        let (ended, end) = AsyncStream.makeStream(of: Void.self)
        Task {
            await withTaskGroup { group in for ai in all { group.addTask { await ai.end() } } }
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
        // Without a window, what was open is saved already.
        if !background.isActive {
            session.endedWell = true
            session.isRestarting = updates.isRestarting ? true : nil
            session.crashes = 0
            sessionFile.save(session)
        }
        await flush()
    }

    private func flush() async {
        await sessionFile.flush()
        await Unsent.flush()
        await profileFile.flush()
        await follower.flush()
        for space in spaces.values { await space.flush() }
    }
}
