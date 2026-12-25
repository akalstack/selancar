import AppKit
import SelancarCore
import SelancarEngine

/// A look at a link: its page lies over the one it is on, until the person closes it or keeps it as a tab.
extension ShellModel {
    /// The one in this window now. It belongs to the page below it, so it waits while another tab is in view.
    var peek: BrowserStore.Peek? {
        guard view == .page, let peek = store.peek, store.isInView(peek.id) else { return nil }
        return peek
    }
    var peekPage: PageModel? { peek.flatMap { store.models[$0.id]?.page } }

    func followPeek() {
        store.mayPeek = { [weak self] in
            guard let self else { return false }
            return view == .page && stage != nil && !isInSetup && allPages == nil
        }
        store.peekChanged = { [weak self] origin in
            guard let self else { return }
            peekAsks = false
            if find.isOpen { closeFind(returnsKeyboard: false) }
            stage?.showPeek(from: origin)
            if let page = peekPage { announce(say("\(page.url?.siteName ?? say("A page")) over this page")) }
        }
        store.peekEnded = { [weak self] origin, end in
            guard let stage = self?.stage else { return end() }
            stage.endPeek(from: origin, then: end)
        }
    }

    /// - Parameter always: The person was asked already.
    func closePeek(from origin: ActionOrigin, always: Bool = false) {
        guard let peek, let page = peekPage else { return }
        guard !always else {
            peekAsks = false
            return store.endPeek(from: origin)
        }
        Task {
            let isTyped = await page.engine.activity().hasUnsentText
            guard self.peek?.id == peek.id else { return }
            guard isTyped else { return store.endPeek(from: origin) }
            peekAsks = true
            announce(Self.peekQuestion)
        }
    }

    static let peekQuestion = say("What you typed here was not sent.")

    func stayInPeek() {
        peekAsks = false
        stage?.focusPage()
    }

    func openPeekAsTab(from origin: ActionOrigin) {
        guard peek != nil else { return }
        // The window looks at the new tab at once, and its page grows into the place.
        arrival = motion.layerSpring(.page, from: origin)
        stage?.growPeek { store.keepPeek(from: origin) }
        arrival = nil
    }

    /// Keys for the page in front. The others keep their meaning.
    /// - Returns: False when it is for somebody else.
    func pressInPeek(_ event: NSEvent) -> Bool {
        guard peek != nil || isLinkWindow, !bar.isOpen, event.type == .keyDown else { return false }
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if isLinkWindow {
            guard event.keyCode == 36 || event.keyCode == 76, keys == .command else { return false }
            openLinkAsTab(from: .keyboard)
            return true
        }
        if event.keyCode == 53, keys.isEmpty {
            // Somebody who types a question to AI, or searches, means that.
            if (stage as? NSView)?.window?.firstResponder is NSTextView { return false }
            peekAsks ? stayInPeek() : closePeek(from: .keyboard)
            return true
        }
        guard event.keyCode == 36 || event.keyCode == 76, keys == .command else { return false }
        openPeekAsTab(from: .keyboard)
        return true
    }

    func isAvailableInPeek(_ command: BrowserCommand) -> Bool? {
        guard let page = peekPage else { return nil }
        return switch command {
        case .closeTab: true
        case .reload, .copyAddress: page.url != nil
        case .back: page.canGoBack
        case .forward: page.canGoForward
        // These are about a tab, and it is none yet.
        case .toggleApp, .makeQuickLink, .showMacros, .recordMacro, .readerView, .translatePage, .togglePin,
            .developerTools, .openConsole, .chooseElement, .toolsRight, .toolsBottom, .toolsLeft, .toolsWindow:
            false
        default: nil
        }
    }

    /// - Returns: False when the command is not about the page in front.
    func performInPeek(_ command: BrowserCommand, from origin: ActionOrigin) -> Bool {
        guard let page = peekPage else { return false }
        switch command {
        case .closeTab: closePeek(from: origin)
        case .reload: page.engine.reload()
        case .back: store.goBack(page)
        case .forward: store.goForward(page)
        case .copyAddress: if let peek { copyAddress(of: peek.id) }
        default: return false
        }
        return true
    }
}

/// Where the person pressed last, so that a page they look at can come from there, and a firm press on a link.
final class PressWatch {
    private unowned let shell: ShellModel
    /// In the window. Nil after a key.
    private(set) var place: CGPoint?
    private enum Firm { case no, asked, took }
    private var firm = Firm.no
    /// Held until it is known whether the press was on a link. Otherwise macOS looks up the word there.
    private var waiting: NSEvent?

    init(shell: ShellModel) { self.shell = shell }

    /// - Returns: What the window goes on with. Nil: nothing of it.
    func note(_ event: NSEvent, in window: NSWindow, send: @escaping (NSEvent) -> Void) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            place = event.locationInWindow
            firm = .no
        case .keyDown: place = nil
        case .pressure where event.stage >= 2 && firm == .no: press(at: event.locationInWindow, in: window, send: send)
        case .quickLook where firm != .no:
            if firm == .asked { waiting = event }
            return nil
        case .leftMouseUp:
            defer { firm = .no }
            guard firm == .took else { break }
            // The page has seen the button go down. Let go outside of it, that is no click on the link.
            return NSEvent.mouseEvent(
                with: .leftMouseUp, location: CGPoint(x: -100, y: -100), modifierFlags: event.modifierFlags,
                timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil, eventNumber: event.eventNumber,
                clickCount: event.clickCount, pressure: 0)
        default: break
        }
        return event
    }

    private func press(at point: CGPoint, in window: NSWindow, send: @escaping (NSEvent) -> Void) {
        guard let content = window.contentView,
            let view = content.superview.flatMap({ content.hitTest($0.convert(point, from: nil)) }),
            let id = shell.pageTab(under: view), id != shell.peek?.id, let page = shell.store.models[id]?.page
        else { return }
        firm = .asked
        Task {
            let url = await Self.link(at: point, on: page.engine)
            let event = waiting
            waiting = nil
            // Let go already: then it was a click like any other.
            guard firm == .asked, NSEvent.pressedMouseButtons & 1 == 1 else { return }
            guard let url, shell.store.peekAt(url, from: page.engine) else {
                firm = .no
                return event.map(send) ?? ()
            }
            firm = .took
        }
    }

    /// The link the person sees at this point of the window.
    static func link(at point: CGPoint, on page: any PageEngine) async -> URL? {
        guard let actions = page as? any PageActions else { return nil }
        guard let place = page.onPage(point) else { return nil }
        let found = try? await actions.run(script, ["x": place.x / page.zoom, "y": place.y / page.zoom])
        return found.flatMap { URL(string: $0) }.flatMap { ["https", "http"].contains($0.scheme) ? $0 : nil }
    }

    private static let script = """
        let hit = document.elementFromPoint(x, y);
        while (hit?.shadowRoot) {
          const inner = hit.shadowRoot.elementFromPoint(x, y);
          if (!inner || inner === hit) break;
          hit = inner;
        }
        for (let at = hit; at; at = at.parentElement ?? at.getRootNode().host) {
          if (at.localName === 'a' && at.href) return String(at.href);
        }
        return '';
        """
}
