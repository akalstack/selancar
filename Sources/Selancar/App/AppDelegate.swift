import AppKit
import SelancarCore
import SelancarWebKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let motion = MotionSettings()
    private lazy var shell = ShellModel(
        store: BrowserStore(engine: WebKitEngine(), motion: motion), motion: motion,
        makeAssistant: { LaunchOptions.makeAssistant() })
    private lazy var menu = MainMenu(shell: shell)
    private lazy var window = BrowserWindow(shell: shell)
    private lazy var settingsWindow: NSWindow = {
        let window = NSWindow(
            contentViewController: NSHostingController(rootView: AnyView(SettingsView(shell: shell).stageEnvironment(motion))))
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        shell.look.appearance.apply()
        NSApp.mainMenu = menu.make()
        shell.didChangeAI = { [weak self] in NSApp.mainMenu = self?.menu.make() }
        shell.didChangeShortcuts = { [weak self] in NSApp.mainMenu = self?.menu.make() }
        shell.showSettings = { [weak self] in
            if self?.settingsWindow.isVisible != true { self?.settingsWindow.center() }
            self?.settingsWindow.makeKeyAndOrderFront(nil)
            // Tab begins at the top. Until then no row looks chosen.
            self?.settingsWindow.makeFirstResponder(nil)
        }
        shell.closeWindow = { [weak self] in self?.window.performClose(nil) }
        shell.openSetup = { [weak self] in self?.window.showSetup() }
        window.handleShortcut = { [weak self] in self?.menu.handleShortcut($0) ?? false }
        window.center()
        if !Preferences.hasSeenSetup, !LaunchOptions.skipsSetup { window.showSetup() }
        window.makeKeyAndOrderFront(nil)
        if !shell.isInSetup { shell.focusForView() }
        NSApp.activate(ignoringOtherApps: true)
        MotionBench.startIfRequested(shell: shell, window: window)
        Rehearsal.startIfRequested(shell: shell, window: window)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if LaunchOptions.usesScratch { Preferences.forgetScratch() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { shell.store.open(url, from: .pointer) }
    }
}
