import AppKit
import SelancarCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let center = WindowCenter()
    /// There is always a window before anything asks for it.
    private lazy var menu = MainMenu(center: center)
    private lazy var settings = PanelWindow(title: "Settings")
    private lazy var library = PanelWindow(title: "Library", isResizable: true)
    /// Links other apps gave us before there was a window.
    private var waiting: [URL] = []
    private var isReady = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        center.look.appearance.apply()
        center.look.didChangeShortcuts.listen(self) { [unowned self] in menu.show() }
        center.frontChanged = { [unowned self] _ in menu.show() }
        center.closing = { [unowned self] shell in [settings, library].forEach { $0.close(about: shell) } }
        center.prepare = { [unowned self] in prepare($0) }
        NSApp.activate(ignoringOtherApps: true)
        Task {
            await center.start()
            guard let first = center.windows.first else { return }
            if !Preferences.hasSeenSetup, !LaunchOptions.skipsSetup { first.window.showSetup() }
            isReady = true
            open(waiting)
            waiting = []
            MotionBench.startIfRequested(shell: first.shell, window: first.window)
            Rehearsal.startIfRequested(center: center, shell: first.shell, window: first.window)
        }
    }

    private func prepare(_ open: WindowCenter.Open) {
        let shell = open.shell, window = open.window
        shell.didChangeAI = { [unowned self, weak shell] in if center.front === shell { menu.show() } }
        shell.showSettings = { [unowned self, unowned shell] in
            settings.show(SettingsView(shell: shell, center: center).environment(shell.motion), about: shell)
        }
        shell.showSettingsQuietly = { [unowned self, unowned shell] in
            settings.show(SettingsView(shell: shell, center: center).environment(shell.motion), about: shell, quietly: true)
        }
        shell.showLibrary = { [unowned self, unowned shell] page in
            library.show(LibraryView(shell: shell, start: page).environment(shell.motion), about: shell)
        }
        shell.closeWindow = { [weak window] in window?.performClose(nil) }
        shell.toggleFullScreen = { [weak window] in window?.toggleFullScreen(nil) }
        shell.openSetup = { [weak window] in window?.showSetup() }
        shell.openImport = { [weak window] in
            window?.makeKeyAndOrderFront(nil)
            window?.showSetup(only: .bring)
        }
        window.handleShortcut = { [unowned self] in menu.handleShortcut($0) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if DownloadCenter.isBusy {
            let alert = NSAlert()
            alert.messageText = "Stop downloads and quit?"
            alert.informativeText = "Files that are still on their way will not be complete."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else {
                center.updates.stayed()
                return .terminateCancel
            }
        }
        Task {
            await center.prepareToQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        if LaunchOptions.usesScratch { Preferences.forgetScratch() }
        AppFolders.removeScratch()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        if isReady { open(urls) } else { waiting += urls }
    }

    /// Never in a private window: another app should not leave something there, or see that there is one.
    private func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let shell =
            center.front.flatMap { $0.space.isPrivate ? nil : $0 } ?? center.windows.last { !$0.shell.space.isPrivate }?.shell
        let store = (shell ?? center.open(nil).shell).store
        for url in urls { store.open(url, from: .pointer) }
    }
}

/// Settings and the library: one window each, about the browser window that was in front.
final class PanelWindow {
    private let title: String
    private let isResizable: Bool
    private lazy var window: NSWindow = {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        if isResizable { window.styleMask.formUnion([.resizable, .miniaturizable]) }
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(Theme.surface)
        window.title = title
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = .fullScreenAuxiliary
        return window
    }()

    init(title: String, isResizable: Bool = false) {
        self.title = title
        self.isResizable = isResizable
    }

    /// The browser window it is about.
    private weak var shell: ShellModel?

    /// It has nothing to be about any more.
    func close(about shell: ShellModel) { if self.shell === shell { window.close() } }

    func show(_ view: some View, about shell: ShellModel, quietly: Bool = false) {
        self.shell = shell
        let isNew = !window.isVisible, frame = window.frame
        window.contentViewController = NSHostingController(rootView: view)
        if isNew, isResizable { window.setContentSize(CGSize(width: 720, height: 560)) }
        if isNew { window.center() } else if isResizable { window.setFrame(frame, display: true) }
        // The keyboard stays where it is.
        if quietly { return window.orderFront(nil) }
        window.makeKeyAndOrderFront(nil)
        // Tab begins at the top. Until then no row looks chosen.
        window.makeFirstResponder(nil)
    }
}
