import AppKit
import SelancarCore
import SelancarWebKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let motion = MotionSettings()
    private lazy var shell = ShellModel(store: BrowserStore(engine: WebKitEngine(), motion: motion), motion: motion)
    private lazy var menu = MainMenu(shell: shell)
    private lazy var window = BrowserWindow(shell: shell)
    private lazy var settingsWindow: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(motion: motion)))
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Appearance.saved.apply()
        NSApp.mainMenu = menu.make()
        shell.openSettings = { [weak self] in
            self?.settingsWindow.center()
            self?.settingsWindow.makeKeyAndOrderFront(nil)
        }
        window.handleShortcut = menu.handleShortcut
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        MotionBench.startIfRequested(shell: shell, window: window)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { shell.store.open(url, from: .pointer) }
    }
}
