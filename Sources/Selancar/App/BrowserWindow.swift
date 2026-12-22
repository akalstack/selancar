import AppKit
import SelancarCore
import SwiftUI

/// The main window. AppKit, so the shell controls the title bar and the order of keyboard shortcuts.
final class BrowserWindow: NSWindow, NSWindowDelegate {
    private let shell: ShellModel
    private var clickMonitor: Any?
    var handleShortcut: (NSEvent) -> Bool = { _ in false }

    init(shell: ShellModel) {
        self.shell = shell
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        title = "Selancar"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        contentMinSize = CGSize(width: 760, height: 480)
        delegate = self
        showTitleBarSpace()

        let content = ShellHostingView(rootView: ShellView(shell: shell).environment(shell.motion))
        content.sizingOptions = []
        contentView = content

        shell.focusPage = { [weak self] in
            _ = self?.makeFirstResponder(shell.store.activePage?.engine.view)
        }
        shell.releaseFocus = { [weak self] in _ = self?.makeFirstResponder(nil) }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .otherMouseDown]) { [weak self] event in
            self?.handleClick(event) ?? event
        }
    }

    /// An empty toolbar gives the title bar the height that centers the window buttons.
    private func showTitleBarSpace() {
        let toolbar = NSToolbar()
        toolbar.showsBaselineSeparator = false
        self.toolbar = toolbar
        toolbarStyle = .unified
    }

    func windowWillEnterFullScreen(_ notification: Notification) { toolbar = nil }
    func windowDidExitFullScreen(_ notification: Notification) { showTitleBarSpace() }

    private func handleClick(_ event: NSEvent) -> NSEvent? {
        guard event.window === self else { return event }
        if event.type == .otherMouseDown {
            guard event.buttonNumber == 2, let id = shell.store.hoveredID else { return event }
            shell.store.close(id, from: .pointer)
            return nil
        }
        closeBarIfOutside(event)
        return event
    }

    /// The click still reaches what is under it.
    private func closeBarIfOutside(_ event: NSEvent) {
        guard shell.bar.isOpen, let content = contentView else { return }
        let size = content.bounds.size
        let point = CGPoint(x: event.locationInWindow.x, y: size.height - event.locationInWindow.y)
        let layout = ShellLayout(
            window: size, isSidebarOpen: shell.isSidebarOpen, isAssistantOpen: shell.isAssistantOpen)
        let bar = layout.commandBar(height: CommandBarView.height(rows: shell.barItems.count))
        if !bar.contains(point) { shell.closeBar(from: .pointer) }
    }

    // MARK: Typing right after a shortcut

    private var earlyKeys: [NSEvent] = []

    /// SwiftUI moves the keyboard to the command bar a moment after it opens. Letters typed before that
    /// wait here, so "Cmd+T, type, Return" works at any speed.
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { return super.sendEvent(event) }
        let isWaiting = shell.bar.isOpen && !(firstResponder is NSTextView)
        let isLate = earlyKeys.first.map { event.timestamp - $0.timestamp > 0.5 } ?? false
        if isWaiting, !isLate, !event.modifierFlags.contains(.command) {
            earlyKeys.append(event)
        } else {
            sendEarlyKeys()
            super.sendEvent(event)
        }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        if !earlyKeys.isEmpty { Task { sendEarlyKeys() } }
        return result
    }

    private func sendEarlyKeys() {
        guard !earlyKeys.isEmpty, firstResponder is NSTextView || !shell.bar.isOpen else { return }
        let keys = earlyKeys
        earlyKeys = []
        keys.forEach { super.sendEvent($0) }
    }

    // MARK: Double click on the title bar

    /// When the pointer last pressed empty toolbar space.
    var lastEmptyClick: TimeInterval = 0
    private var lastTitleBarAction: TimeInterval = 0

    /// macOS treats two quick clicks anywhere in the title bar as a double click, also on our buttons.
    /// Clicking the AI button quickly must not zoom the window.
    private func allowsTitleBarAction(_ sender: Any?) -> Bool {
        // The menu and the window buttons always work.
        if sender is NSMenuItem || sender is NSButton { return true }
        let now = ProcessInfo.processInfo.systemUptime
        // Some macOS versions report the double click themselves, others leave it to our view.
        guard now - lastEmptyClick < 0.6, now - lastTitleBarAction > 0.3 else { return false }
        lastTitleBarAction = now
        return true
    }

    override func performZoom(_ sender: Any?) {
        if allowsTitleBarAction(sender) { super.performZoom(sender) }
    }

    override func performMiniaturize(_ sender: Any?) {
        if allowsTitleBarAction(sender) { super.performMiniaturize(sender) }
    }

    /// The bench also runs while another app is in front or the screen is locked.
    var pretendsToBeActive = false
    override var isKeyWindow: Bool { pretendsToBeActive || super.isKeyWindow }
    override var isMainWindow: Bool { pretendsToBeActive || super.isMainWindow }

    /// Browser shortcuts come before the page, so a site cannot take them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleShortcut(event) { return true }
        if NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// SwiftUI ignores gestures while the app is not active, and a locked Mac never activates an app.
/// Only the bench changes the answer.
final class BrowserApplication: NSApplication {
    var pretendsToBeActive = false
    override var isActive: Bool { pretendsToBeActive || super.isActive }
}

private final class ShellHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        (window as? BrowserWindow)?.pretendsToBeActive ?? false || super.acceptsFirstMouse(for: event)
    }
}
