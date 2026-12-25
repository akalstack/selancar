import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Every window, the profiles behind them, and what the next start brings back.
@Observable
final class WindowCenter {
    /// The tabs of one profile and the window they are in. A window can hold several and shows one of them. The others are
    /// just as they were left, and what works in them goes on.
    final class Open {
        let shell: ShellModel
        let stage: StageView
        fileprivate(set) var window: BrowserWindow
        init(shell: ShellModel, window: BrowserWindow, stage: StageView) {
            self.shell = shell
            self.window = window
            self.stage = stage
        }
        var isInView: Bool { window.shell === shell }
        fileprivate func isOf(_ id: Profile.ID) -> Bool {
            !shell.space.isPrivate && !shell.isLinkWindow && shell.space.profile.id == id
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
        let core = AICore(home: $0, ai: ai, first: profiles.first.id.value.uuidString)
        core.otherApps.windows = self
        return core
    }
    var otherApps: OtherApps? { aiCore?.otherApps }
    @ObservationIgnored let outsideWindow = OutsideWindow()
    /// The window used last. Menus, Settings and the library are about it.
    private(set) var front: ShellModel?
    /// The same among those with tabs, and never a private one.
    @ObservationIgnored private(set) weak var lastUsed: ShellModel?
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
    /// It quits to open again, with the same tabs.
    @ObservationIgnored var startsAgain = false
    func startAgain() {
        startsAgain = true
        quit()
    }
    @ObservationIgnored var lastClosed: () -> Void = {}

    /// The menu bar follows the window in front.
    @ObservationIgnored var frontChanged: (ShellModel) -> Void = { _ in }
    @ObservationIgnored var closing: (ShellModel) -> Void = { _ in }
    /// Gives a new window what only the app knows.
    @ObservationIgnored var prepare: (Open) -> Void = { _ in }

    // MARK: Start

    /// Chromium starts with a profile, before anything else is read. The first start makes the list.
    /// - Returns: The folder of the first profile in there.
    static func firstEngineFolder() -> String {
        let file = AppFolders.root.appending(path: "profiles.json")
        if let saved = try? JSONDecoder().decode(ProfileList.self, from: Data(contentsOf: file)) {
            return saved.engineFolder(of: saved.first.id)
        }
        let new = ProfileList()
        try? FileManager.default.createDirectory(at: AppFolders.root, withIntermediateDirectories: true)
        // A broken one is put aside later, by who reads all of it.
        if !FileManager.default.fileExists(atPath: file.path) { try? JSONEncoder().encode(new).write(to: file, options: .atomic) }
        return new.engineFolder(of: new.first.id)
    }

    /// Tabs, history and settings came along to our own engine. What sites keep did not, and nothing copies it.
    private func tellAboutSignIns(wasUsed: Bool) {
        guard engine != nil, !Preferences.store.bool(forKey: "toldAboutSignIns") else { return }
        Preferences.store.set(true, forKey: "toldAboutSignIns")
        guard wasUsed else { return }
        front?.notify(Notice(text: say("Selancar now runs on Chromium. You will need to sign in to sites again"), lasts: 20))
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
        if LaunchOptions.wasStartedByAScript {
            front?.notify(
                Notice(
                    text: say("Started by a script, so without your data. Open Selancar in the Finder to see yours"), lasts: 30))
        }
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
        for shared in SavedSession.byWindow(next.windows) { await openSession(shared, opensNewTab: next.opensNewTab) }
        if windows.isEmpty { open(profiles.first) }
        // What belongs to tabs that are gone.
        for (id, space) in spaces {
            let kept = Set(windows.filter { $0.shell.space.profile.id == id }.flatMap { $0.shell.store.tabs.all.map(\.id) })
            await space.archive.forgetAll(except: kept)
        }
        if saved.windows.isEmpty == false, !saved.endedWell {
            front?.notify(Notice(text: say("Selancar closed unexpectedly. Your tabs are back")))
        } else {
            tellAboutSignIns(wasUsed: !saved.windows.isEmpty)
        }
        saveSession()
        // It has been running for a while, so whatever comes next is another problem.
        Task {
            try? await Task.sleep(for: .seconds(60))
            session.crashes = 0
            saveSession()
        }
    }

    /// One window with every profile that was in it.
    private func openSession(_ shared: [SavedWindow], opensNewTab: Bool) async {
        var window: BrowserWindow?
        for saved in shared {
            guard let profile = profiles[saved.profile] else { continue }
            let states = await space(of: profile).archive.states(of: saved.tabs.all.map(\.id))
            // Read before anything is saved again, or their copies would look like nobody's.
            var files: [TabID: [Draft]] = [:]
            for (id, input) in saved.inputs ?? [:] { files[id] = await Unsent.drafts(of: input, in: profile.id) }
            let open = open(profile, saved, states: states, files: files, opensNewTab: opensNewTab, behindIn: window)
            window = window ?? open.window
        }
    }

    func space(of profile: Profile) -> Space {
        if let space = spaces[profile.id] { return space }
        // Who used Selancar before there was a choice keeps what was built in. Another profile begins like the first one.
        let beginning =
            profile.id == profiles.first.id
            ? SearchChoice(Preferences.hasSeenSetup ? .duckDuckGo : nil) : self.space(of: profiles.first).search.choice
        let space = Space.make(
            profile,
            engine: profile.id == engineProfile ? engine : engine?.sibling(folder: profiles.engineFolder(of: profile.id)),
            search: beginning)
        spaces[profile.id] = space
        return space
    }

    /// Without waking the engine of a profile nobody opened yet.
    func proxy(of profile: Profile) -> ProfileProxy {
        spaces[profile.id]?.proxy ?? .of(profile, folder: AppFolders.profile(profile.id))
    }

    /// What was loaded on the old way loads again, also in private windows.
    func proxyChanged(of id: Profile.ID) {
        for window in windows where window.shell.space.profile.id == id { window.shell.store.reloadAll() }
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

    /// Another AI app begins to work in this profile, and it may have no window.
    func wake(_ profile: String) {
        guard let profile = profiles.all.first(where: { $0.outsideID == profile }) else { return }
        let ai = aiOf(profile)
        Task { _ = try? await ai.center?.open() }
    }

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
        guard
            let ai = profileAIs.values.first(where: {
                $0.chats?.core?.app(chat) != nil || $0.routines?.macros.has(chat) == true
            })
        else { return }
        ai.window()?.openRun(chat)
    }

    // MARK: Windows

    /// - Parameter profile: Nil for the first one.
    @discardableResult
    func open(
        _ profile: Profile?, _ saved: SavedWindow? = nil, states: [TabID: Data] = [:], files: [TabID: [Draft]] = [:],
        opensNewTab: Bool = false, behindIn window: BrowserWindow? = nil
    ) -> Open {
        let store = BrowserStore(space: space(of: profile ?? profiles.first), motion: motion)
        if let saved {
            store.restore(saved, states: states)
            for (id, files) in files { store.models[id]?.input.drafts = files }
        }
        if opensNewTab || store.tabs.tabs.isEmpty { store.openNewTab(from: .keyboard) }
        return open(store, ai: ai, profile: aiOf(profile ?? profiles.first), frame: saved?.frame, behindIn: window)
    }

    /// Nothing of it is written anywhere, and it is gone with the window. AI is off until it is turned on there.
    @discardableResult
    func openPrivate(from space: Space) -> Open {
        let store = BrowserStore(space: .makePrivate(from: space), motion: motion)
        return open(
            store, ai: AISettings(forPrivateWindow: .none), aiHome: aiHome.map { .ofPrivateWindow(besides: $0) },
            frame: nil)
    }

    /// For one link. It has no AI, because there is no place for a chat in it.
    func openSmall(_ profile: Profile, frame: CGRect) -> Open {
        open(
            BrowserStore(space: space(of: profile), motion: motion), ai: AISettings(forPrivateWindow: .none), frame: frame,
            isLink: true)
    }

    /// Pages of a small window, when there is no other window.
    func openMain(_ moving: BrowserStore.Moving, of shell: ShellModel) {
        let store = BrowserStore(space: shell.space, motion: motion)
        store.take(moving)
        _ = open(store, ai: ai, profile: aiOf(shell.space.profile), frame: nil)
    }

    private func open(
        _ store: BrowserStore, ai: AISettings, aiHome: AICenter.Home? = nil, profile: ProfileAI? = nil, frame: CGRect?,
        behindIn known: BrowserWindow? = nil, isLink: Bool = false
    ) -> Open {
        let shell = ShellModel(
            store: store, motion: motion, ai: ai, look: look, aiHome: aiHome, profile: profile, isLinkWindow: isLink,
            makeAssistant: { LaunchOptions.makeAssistant() })
        shell.windows = self
        store.didChange = { [weak self] in self?.saveSession() }
        if let known {
            let open = Open(shell: shell, window: known, stage: StageView(shell: shell))
            windows.append(open)
            prepare(open)
            known.hold(open.stage)
            return open
        }
        let window = BrowserWindow(shell: shell)
        let open = Open(shell: shell, window: window, stage: window.stage)
        windows.append(open)
        connect(window)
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

    private func connect(_ window: BrowserWindow) {
        window.becameKey = { [weak self, weak window] in if let window { self?.setFront(window.shell) } }
        window.closed = { [weak self, weak window] in if let window { self?.closed(window) } }
        window.swipe.neighbor = { [weak self, weak window] step in
            guard let self, let window else { return nil }
            return neighbor(of: window, step)
        }
        window.swipe.switches = { [weak self, weak window] in if let window { self?.show($0, in: window, from: .keyboard) } }
    }

    /// Where it was, when that screen is still there. Another window steps aside a little.
    private func place(_ window: NSWindow, _ frame: CGRect?) {
        if let frame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame.insetBy(dx: 60, dy: 60)) }) {
            window.setFrame(frame, display: false)
        } else if let last = mainWindows.last(where: { $0.window !== window })?.window {
            window.setFrame(last.frame, display: false)
            window.cascadeTopLeft(from: window.cascadeTopLeft(from: .zero))
        } else {
            window.center()
        }
    }

    private func setFront(_ shell: ShellModel) {
        shell.profile.used(shell)
        if !shell.isLinkWindow, !shell.space.isPrivate { lastUsed = shell }
        guard front !== shell else { return }
        front = shell
        frontChanged(shell)
    }

    private func closed(_ window: BrowserWindow) {
        let mine = windows.filter { $0.window === window }, others = windows.filter { $0.window !== window }
        // The last window closes with the app, and its tabs come back at the next start.
        // Small windows are not kept, so the tabs of the last other one are what the next start brings back.
        let isSmall = mine.allSatisfy(\.shell.isLinkWindow)
        let isLast = isSmall ? others.isEmpty : others.allSatisfy(\.shell.isLinkWindow)
        if isLast, !isSmall {
            for open in mine { for id in open.shell.store.models.keys { open.shell.store.rememberState(of: id) } }
            keepSession()
        }
        for open in mine {
            // Who closes a window means what is in view there. The tabs of another profile go to another window.
            if !isLast, !open.isInView, let next = others.last(where: { !$0.shell.space.isPrivate && !$0.shell.isLinkWindow }) {
                if let same = others.last(where: { $0.shell.space === open.shell.space && !$0.shell.isLinkWindow }) {
                    moveAll(of: open, to: same)
                } else {
                    open.stage.removeFromSuperview()
                    open.window = next.window
                    next.window.hold(open.stage)
                    prepare(open)
                    open.shell.store.attach(to: next.window)
                    continue
                }
            }
            end(open, keepsUnsent: !isLast)
        }
        if let front, mine.contains(where: { $0.shell === front }),
            let next = (mainWindows.last(where: \.isInView) ?? windows.last)?.shell
        {
            setFront(next)
        }
        if windows.isEmpty { lastClosed() } else if !isLast { saveSession() }
    }

    private func moveAll(of open: Open, to target: Open) {
        let ids = open.shell.store.tabs.tabs.filter { $0.url != nil || open.shell.store.models[$0.id]?.place.view == .chat }.map(
            \.id)
        guard !ids.isEmpty else { return }
        open.shell.center?.hands.willMove(ids, from: open.shell)
        target.shell.store.take(open.shell.store.giveAway(ids))
        ids.forEach { open.shell.center?.hands.didMove($0) }
    }

    private func end(_ open: Open, keepsUnsent: Bool) {
        closing(open.shell)
        windows.removeAll { $0 === open }
        // What waits in its inputs is in the session, and comes back with it.
        open.shell.shutDown(keepsUnsent: keepsUnsent)
    }

    /// Its tabs are gone or somewhere else. A window with another profile stays and shows that one.
    private func close(_ open: Open) {
        guard let next = windows.last(where: { $0.window === open.window && $0 !== open }) else { return open.window.close() }
        if open.isInView { swap(to: next, from: .pointer) }
        open.stage.removeFromSuperview()
        end(open, keepsUnsent: true)
        saveSession()
    }

    // MARK: Switching profiles

    /// The profile comes into view as it was left: in this window, or where it is in view already.
    func show(_ id: Profile.ID, from origin: ActionOrigin = .keyboard) {
        let here = mainWindows.first { $0.shell === front } ?? mainWindows.last { $0.isInView && !$0.shell.space.isPrivate }
        if let here { show(id, in: here.window, from: origin) } else if let profile = profiles[id] { open(profile) }
    }

    func show(_ id: Profile.ID, in window: BrowserWindow, from origin: ActionOrigin) {
        guard let profile = profiles[id] else { return }
        // A private window stays what it is, and setup is about the profile it began with.
        let staysHere = window.shell.space.isPrivate || window.shell.isInSetup
        if !staysHere, let mine = windows.first(where: { $0.window === window && $0.isOf(id) }) {
            return swap(to: mine, from: origin)
        }
        if let seen = windows.last(where: { $0.isInView && $0.isOf(id) }) { return seen.window.makeKeyAndOrderFront(nil) }
        let away = windows.last { $0.isOf(id) }
        if staysHere {
            guard let away else { return _ = open(profile) }
            swap(to: away, from: origin)
            return away.window.makeKeyAndOrderFront(nil)
        }
        if let away {
            away.stage.removeFromSuperview()
            away.window = window
            window.hold(away.stage)
            prepare(away)
        }
        swap(to: away ?? open(profile, behindIn: window), from: origin)
    }

    private func swap(to open: Open, from origin: ActionOrigin) {
        guard !open.isInView else { return }
        open.window.show(open.stage, from: origin)
        open.shell.store.wakeActive()
        open.stage.arrange(nil)
        setFront(open.shell)
        saveSession()
    }

    /// Two profiles side by side. One that is in view somewhere already comes forward.
    func openApart(_ id: Profile.ID) {
        guard let profile = profiles[id] else { return }
        if let seen = windows.last(where: { $0.isInView && $0.isOf(id) }) { return seen.window.makeKeyAndOrderFront(nil) }
        guard let away = windows.last(where: { $0.isOf(id) }) else { return _ = open(profile) }
        let window = BrowserWindow(shell: away.shell, stage: away.stage)
        away.window = window
        connect(window)
        prepare(away)
        place(window, nil)
        window.makeKeyAndOrderFront(nil)
        away.shell.store.wakeActive()
        away.stage.arrange(nil)
        setFront(away.shell)
        saveSession()
    }

    /// The one before or after this profile, for a swipe.
    func neighbor(of window: BrowserWindow, _ step: Int) -> (profile: Profile, stage: StageView?)? {
        guard !window.shell.space.isPrivate, !window.shell.isInSetup,
            let index = profiles.all.firstIndex(where: { $0.id == window.shell.space.profile.id }),
            profiles.all.indices.contains(index + step)
        else { return nil }
        let next = profiles.all[index + step]
        return (next, windows.first { $0.window === window && $0.isOf(next.id) }?.stage)
    }

    /// A task there waits for an answer.
    func needsAnswer(_ id: Profile.ID) -> Bool {
        profileAIs[id]?.chats?.tasks.contains { $0.state == .needsAnswer } == true
    }

    /// The profile comes to the front, also out of the Dock, from behind another window or from another space.
    /// - Parameters:
    ///   - shell: Its window comes first, when it still has this profile.
    ///   - wanted: The one that has this comes before all others.
    func bringForward(_ id: Profile.ID, from shell: ShellModel, with wanted: (ShellModel) -> Bool = { _ in false }) -> ShellModel?
    {
        let all = windows.filter { $0.isOf(id) }.reversed().sorted { $0.shell === shell && $1.shell !== shell }
        guard !shell.space.isPrivate else { return nil }
        guard let open = all.first(where: { wanted($0.shell) }) ?? all.first else {
            return profiles[id].map { self.open($0).shell }
        }
        if !open.isInView { show(id, in: open.window, from: .keyboard) }
        let window = open.window
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        return open.shell
    }

    // MARK: Opening something in another profile

    /// Only for an address the person chose. The page they are on stays, and nothing of it goes along.
    func open(_ url: URL, in id: Profile.ID, from shell: ShellModel, opensHere: (() -> Void)? = nil) {
        guard let profile = profiles[id], let window = windows.first(where: { $0.shell === shell })?.window else { return }
        show(id, in: window, from: .pointer)
        guard let target = windows.last(where: { $0.isInView && $0.isOf(id) }) else { return }
        let tab = target.shell.store.open(url, from: .pointer)
        guard let opensHere else { return }
        target.shell.notify(
            Notice(
                text: say("Opened in \(profile.displayName)"), lasts: 8,
                action: (
                    say("Open Here"),
                    { [weak self, weak shell, weak target] in
                        guard let self, let shell, let target else { return }
                        // Back to where the person came from, as if it had never been there.
                        target.shell.store.close(tab, from: .pointer)
                        show(shell.space.profile.id, in: target.window, from: .pointer)
                        opensHere()
                    }
                )))
    }

    /// A site that always opens in one profile, when the person opens it in another one.
    /// - Returns: False when the address opens here.
    func takesHome(_ url: URL, from shell: ShellModel, page: URL? = nil, opensHere: @escaping () -> Void) -> Bool {
        guard hasSeveralProfiles, !shell.space.isPrivate, !shell.isBehind, !shell.isLinkWindow,
            let home = profiles.home(of: url, in: shell.space.profile.id, from: page)
        else { return false }
        open(url, in: home.id, from: shell, opensHere: opensHere)
        return true
    }

    func setHome(of site: String, _ id: Profile.ID?) {
        profiles.setHome(of: site, id)
        profileFile.save(profiles)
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
        mainWindows.filter { $0.isInView && $0.shell !== shell && $0.shell.space === shell.space }.reversed()
    }

    /// - Parameter target: Nil for a new window. All tabs of a window already have one.
    func canMove(_ ids: [TabID], from shell: ShellModel, to target: Open? = nil) -> Bool {
        guard !shell.space.isPrivate, !ids.isEmpty, !shell.isLinkWindow, target?.shell.isLinkWindow != true,
            ids.allSatisfy({ shell.store.tabs[$0]?.url != nil || shell.store.models[$0]?.place.view == .chat })
        else { return false }
        if let target { return target.shell !== shell && target.shell.space === shell.space }
        return shell.store.tabs.tabs.contains { !ids.contains($0.id) }
    }

    /// The window at a place on the screen, the one in front first.
    private func window(at point: CGPoint) -> Open? {
        for window in NSApp.orderedWindows where window.frame.contains(point) {
            if let open = windows.first(where: { $0.window === window && $0.isInView }) { return open }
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
        if isLast, let empty = windows.first(where: { $0.shell === shell }) { close(empty) }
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

    func moveProfile(_ id: Profile.ID, to other: Profile.ID) {
        profiles.move(id, to: other)
        profileFile.save(profiles)
    }

    func update(_ profile: Profile) {
        profiles.update(profile)
        profileFile.save(profiles)
        for open in windows where open.shell.space.profile.id == profile.id { open.shell.space.profile = profile }
        spaces[profile.id]?.profile = profile
    }

    /// Nil inside when they could not be read.
    @ObservationIgnored private var passkeyCounts: [Profile.ID: Int?] = [:]

    /// What to say before one is deleted.
    func whatGoes(with id: Profile.ID) -> String {
        let ai = profileAIs[id]?.center, routines = profileAIs[id]?.routines?.all ?? []
        let own = [
            ai.map { _ in say("chats") }, ai?.connectors.all.isEmpty == false ? say("connected apps") : nil,
            !routines.isEmpty ? say("routines") : nil,
        ].compactMap { $0 }
        let parts = say(all: [say("tabs"), say("history"), say("bookmarks"), say("sign-ins")] + own)
        let text =
            routines.contains { $0.isRunning }
            ? say("Its \(parts) are gone for good. A routine that works now stops. Downloaded files stay.")
            : say("Its \(parts) are gone for good. Downloaded files stay.")
        guard let passkeys = passkeyCounts[id, default: 0] else {
            return text + " "
                + say("Its passkeys go too, and they could not be read now. Make sure that you can sign in in another way.")
        }
        guard passkeys > 0 else { return text }
        return text + " "
            + say(
                passkeys, "Its passkey goes too. Make sure that you can sign in to that site in another way.",
                "Its \(passkeys) passkeys go too. Make sure that you can sign in to those sites in another way.")
    }

    /// Before the question, so it can name the passkeys.
    func readWhatGoes(with id: Profile.ID) async {
        guard let profile = profiles[id] else { return }
        let vault = spaces[id]?.passwords.passkeys ?? .of(profile, folder: AppFolders.profile(id))
        let isKnown = await vault.read()
        passkeyCounts.updateValue(isKnown || !vault.hasPlace ? vault.passkeys.count : nil, forKey: id)
    }

    /// With everything in it: history, bookmarks, data of sites, open tabs, chats, connectors and routines. Downloaded
    /// files stay.
    func remove(_ id: Profile.ID) async {
        guard let profile = profiles[id], profiles.all.count > 1 else { return }
        // First what works by itself. Should Selancar end in the middle, the profile is still there, only without its AI.
        let ai = aiOf(profile)
        profileAIs[id] = nil
        guard await ai.remove() else {
            front?.notify(Notice(text: say("The profile could not be deleted. Try again")))
            return
        }
        let space = space(of: profile)
        // While the profile is still there: nobody would find a key again that stays behind without it.
        guard await space.passwords.passkeys.deleteAll() else {
            front?.notify(Notice(text: say("The profile could not be deleted. Try again")))
            return
        }
        guard profiles.remove(id) else { return }
        profileFile.save(profiles)
        let mine = windows.filter { $0.shell.space.profile.id == id }
        // There has to be a window, or the app would quit.
        if mine.count == windows.count { open(profiles.first) }
        for open in mine { close(open) }
        await space.engine.deleteProfile()
        await space.flush()
        space.proxy.forget()
        spaces[id] = nil
        let folder = AppFolders.profile(id)
        await Task.detached { try? FileManager.default.removeItem(at: folder) }.value
        arrangeAll()
        saveSession()
    }

    /// The badge of the profile comes or goes.
    private func arrangeAll() { for open in windows { open.shell.stage?.arrange(motion.panelSpring()) } }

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

    /// For tests: what the next start would bring back.
    var savedNow: SavedSession {
        keepSession()
        return session
    }

    private func keepSession() {
        // Only small ones are left. What was saved before them stays.
        guard windows.isEmpty || !mainWindows.isEmpty else { return }
        var waiting: [Profile.ID: [Draft]] = [:]
        session.windows = mainWindows.filter { !$0.shell.space.isPrivate }.compactMap { open in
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
            return SavedWindow(
                profile: open.shell.space.profile.id, tabs: tabs, drafts: drafts, inputs: inputs, frame: frame,
                place: open.window.windowNumber, isAway: !open.isInView)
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
            session.isRestarting = updates.isRestarting || startsAgain ? true : nil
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
