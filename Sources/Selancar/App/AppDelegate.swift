import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let center = WindowCenter()
    /// There is always a window before anything asks for it.
    /// Nil without a window.
    private var menu: MainMenu?
    private func showMenu() {
        guard center.front != nil else { return }
        if menu == nil { menu = MainMenu(center: center) }
        menu?.show()
    }
    private lazy var library = PanelWindow(title: say("Library"))
    private lazy var routines = PanelWindow(title: say("Routines"))
    private lazy var replay = PanelWindow.ofReplay()
    /// Links other apps gave us before there was a window.
    private var waiting: [URL] = []
    private var isReady = false

    /// - Parameter engine: For the first profile, when it owns the app's main loop. WebKit shows everything without one.
    init(engine: (any BrowserEngine)? = nil) {
        super.init()
        center.engine = engine
        guard let engine else { return }
        self.engine = engine
        center.quit = { [unowned self] in quit() }
    }

    /// For an engine that ends the app itself: everything is saved first.
    func quit() {
        let reason = QuitReason(NSAppleEventManager.shared().currentAppleEvent)
        guard !isQuitting, !staysBehind(reason), mayQuit(reason) else { return }
        isQuitting = true
        Task {
            await center.prepareToQuit()
            engine?.quit()
        }
    }
    private var isQuitting = false
    private var engine: (any BrowserEngine)?

    func applicationDidFinishLaunching(_ notification: Notification) { start() }

    /// Called by hand when the engine brings its own app delegate.
    func start() {
        if LaunchOptions.isMeasured { HandsOff.begin(staysBehind: LaunchOptions.staysBehind) }
        Usage.launching()
        // What an end in the middle of moving passwords left.
        let files = PasswordMoving.files
        Task.detached(priority: .utility) { files.cleanUp() }
        EdgeHandles.make = { ResizeHandle() }
        center.look.appearance.apply()
        AppIcon.shared.start()
        center.look.didChangeShortcuts.listen(self) { [unowned self] in showMenu() }
        center.frontChanged = { [unowned self] shell in
            showMenu()
            AppIcon.shared.follow(shell.space.look)
            if let window = center.windows.last(where: { $0.shell === shell })?.window {
                shell.store.attach(to: window)
                shell.extensions.attach(to: window)
            }
        }
        // Not from inside the main queue: a question may open, and what is saved on the way out needs that queue.
        center.lastClosed = { [center] in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { center.quit() } }
        }
        center.background.end = { [unowned self] in quitCompletely() }
        center.background.didChange = { [unowned self] in
            // The menus know the window they are about, and nothing of it may stay.
            if center.background.isActive {
                menu = nil
                NSApp.mainMenu = nil
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) {
            [weak self] _ in MainActor.assumeIsolated { self?.letGo() }
        }
        center.closing = { [unowned self] shell in
            [library, routines, replay].forEach { $0.close(about: shell) }
        }
        center.prepare = { [unowned self] in prepare($0) }
        News.listen(center)
        PlaybackLists.shared.keepUpToDate()
        let behind =
            Background.returns() || LaunchOptions.has("--background")
            || LoginItem.isLogin(NSAppleEventManager.shared().currentAppleEvent)
        NSApp.setActivationPolicy(behind || HandsOff.isOn ? .accessory : .regular)
        if !behind { NSApp.activate(ignoringOtherApps: true) }
        Task {
            await center.start(behind: behind)
            if behind {
                center.background.begin()
                isReady = true
                open(waiting)
                waiting = []
                return
            }
            guard let first = center.windows.first else { return }
            if !LaunchOptions.skipsSetup {
                if !Preferences.hasSeenSetup {
                    first.window.showSetup()
                } else if !first.shell.space.search.isChosen {
                    first.window.showSetup(only: .search)
                }
            }
            Usage.timeStart(first.window)
            isReady = true
            open(waiting)
            waiting = []
            MotionBench.startIfRequested(shell: first.shell, window: first.window)
            TypingBench.startIfRequested(center: center, shell: first.shell, window: first.window)
            Rehearsal.startIfRequested(center: center, shell: first.shell, window: first.window)
        }
    }

    private func prepare(_ open: WindowCenter.Open) {
        let shell = open.shell, window = open.window
        shell.didChangeAI = { [unowned self, weak shell] in if center.front === shell { showMenu() } }
        shell.showLibrary = { [unowned self, unowned shell] page in
            library.show(LibraryView(shell: shell, start: page).environment(shell.motion), about: shell)
        }
        shell.showRoutines = { [unowned self, unowned shell] in
            routines.show(RoutinesView(shell: shell).environment(shell.motion), about: shell)
        }
        replay.takeReplay(of: shell)
        shell.closeWindow = { [weak window] in window?.performClose(nil) }
        shell.toggleFullScreen = { [weak window] in window?.toggleFullScreen(nil) }
        shell.openSetup = { [weak window] in window?.showSetup() }
        shell.openImport = { [weak window] in
            window?.makeKeyAndOrderFront(nil)
            window?.showSetup(only: .bring)
        }
        window.handleShortcut = { [unowned self] in menu?.handleShortcut($0) ?? false }
        // Somebody closed the window of setup and opens another one.
        if isReady, !LaunchOptions.skipsSetup, !shell.isLinkWindow, !shell.space.search.isChosen {
            Task { [weak window] in window?.showSetup(only: .search) }
        }
    }

    /// The person quits, but routines are to go on.
    private func staysBehind(_ reason: QuitReason) -> Bool {
        guard reason == .person, !endsCompletely, !center.updates.isRestarting, !center.startsAgain,
            center.background.staysAfterQuit
        else {
            return false
        }
        later { [unowned self] in
            switch center.background.agrees() {
            case true?: Task { await center.background.enter() }
            case false?: quitCompletely()
            // macOS closed the note to log out.
            case nil: break
            }
        }
        return true
    }

    /// Outside of the answer to macOS and of the main queue. A question that opened in there would hold up a logout.
    private func later(_ body: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { body() } }
    }

    private func quitCompletely() {
        endsCompletely = true
        center.quit()
    }
    private var endsCompletely = false

    /// macOS is about to log out or shut down. An open sheet or question would hold that up.
    private func letGo() { for window in NSApp.windows { window.preventsApplicationTerminationWhenModal = false } }

    /// Asks first when something would be lost, and quits again after a yes.
    private func mayQuit(_ reason: QuitReason) -> Bool {
        if reason == .system {
            // Whatever question is open, nobody is there to answer it.
            if NSApp.modalWindow != nil { NSApp.abortModal() }
            return true
        }
        guard DownloadCenter.isBusy, !losesDownloads else { return true }
        guard !isAsking else { return false }
        isAsking = true
        later { [unowned self] in
            let alert = NSAlert()
            alert.messageText = say("Stop downloads and quit?")
            alert.informativeText = say("Files that are still on their way will not be complete.")
            alert.addButton(withTitle: say("Quit"))
            alert.addButton(withTitle: say("Cancel"))
            alert.window.preventsApplicationTerminationWhenModal = false
            let answer = alert.runModal()
            isAsking = false
            switch answer {
            case .alertFirstButtonReturn:
                losesDownloads = true
                // It was meant for good already, or nothing would have been asked.
                quitCompletely()
            case .abort: break
            default:
                center.updates.stayed()
                center.startsAgain = false
                endsCompletely = false
            }
        }
        return false
    }
    private var isAsking = false
    private var losesDownloads = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reason = QuitReason(NSAppleEventManager.shared().currentAppleEvent)
        guard !staysBehind(reason), mayQuit(reason) else { return .terminateCancel }
        Task {
            await center.prepareToQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { cleanUp() }

    /// The last thing before the app is gone.
    func cleanUp() {
        AppFolders.removeScratch()
        if center.startsAgain { AppLanguage.openAgain() }
    }

    /// Selancar decides itself, because it may go on without one.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Selancar was opened again, from the Dock, Finder or Spotlight.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard center.background.isActive else { return true }
        center.background.open(nil)
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if isReady { open(urls) } else { waiting += urls }
    }

    /// Never in a private window: another app should not leave something there, or see that there is one.
    private func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if center.background.isActive {
            Task {
                await center.background.leave()
                open(urls)
            }
            return
        }
        // Several at once, or a file, are something to work with. One link is something to look at.
        if urls.count == 1, let url = urls.first, ["http", "https"].contains(url.scheme?.lowercased()),
            center.look.opensLinksSmall
        {
            return _ = center.openLink(url)
        }
        // Setup covers its window, so a sign-in that was started there needs another one.
        let takes = { (shell: ShellModel) in !shell.space.isPrivate && !shell.isInSetup && !shell.isLinkWindow }
        let shell = center.front.flatMap { takes($0) ? $0 : nil } ?? center.windows.last { takes($0.shell) }?.shell
        let store = (shell ?? center.open(nil).shell).store
        for url in urls {
            if url.isFileURL, url.pathExtension.lowercased() == SavedPrompt.fileType {
                (shell ?? center.front)?.read(action: url)
            } else {
                let from = shell ?? center.front
                let opensHere = { [weak store] in _ = store?.open(url, from: .pointer) }
                if from.map({ center.takesHome(url, from: $0, opensHere: opensHere) }) != true { opensHere() }
            }
        }
    }
}

/// In the colors of the profile it is about.
private final class ThemedWindow: QuietWindow, HasLiveColors {
    var liveColors = LiveColors.standard
    var closed: () -> Void = {}

    override func close() {
        super.close()
        closed()
    }
}

/// The library, routines and others: one window each, about the browser window that was in front.
final class PanelWindow {
    private let title: String
    private lazy var window: ThemedWindow = {
        let window = ThemedWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        // Its name stands on the sheet. The Window menu and Mission Control still show it.
        window.titleVisibility = .hidden
        window.title = title
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = .fullScreenAuxiliary
        window.closed = { [weak self] in self?.wasClosed() }
        return window
    }()
    /// What it showed is over: it was closed, or shows something of another window now.
    private let left: ((ShellModel) -> Void)?

    init(title: String, left: ((ShellModel) -> Void)? = nil) {
        self.title = title
        self.left = left
    }

    /// The browser window it is about.
    private weak var shell: ShellModel?

    /// It has nothing to be about any more.
    func close(about shell: ShellModel) {
        guard self.shell === shell else { return }
        window.close()
        if left == nil { window.contentViewController = nil }
    }

    var isOpen: Bool { window.isVisible }

    private func wasClosed() {
        guard let left else { return }
        if let shell { left(shell) }
        // Not now: the click that closed it may still be on its way through what is in there.
        Task { if !window.isVisible, !window.isMiniaturized { window.contentViewController = nil } }
    }

    func show(_ view: some View, about shell: ShellModel) {
        if let old = self.shell, old !== shell { left?(old) }
        self.shell = shell
        let isNew = !window.isVisible, frame = window.frame
        window.contentViewController = NSHostingController(rootView: view.ruledRing().themed(shell.space.look))
        window.liveColors = shell.space.look.live
        window.backgroundColor = Theme.surface.ns(window.liveColors)
        window.appearance = shell.space.isPrivate ? NSAppearance(named: .darkAqua) : nil
        if isNew { window.setContentSize(CGSize(width: 800, height: 580)) }
        if isNew { window.center() } else { window.setFrame(frame, display: true) }
        window.makeKeyAndOrderFront(nil)
        // Tab begins at the top. Until then no row looks chosen.
        window.makeFirstResponder(nil)
    }
}
