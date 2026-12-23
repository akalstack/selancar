import AppKit
import CSelancarBridge
import SelancarEngine

/// Our Chromium build. Chromium owns the app's main loop, its tabs, profiles and extensions.
/// The shell keeps the order of the tabs and Chromium follows it.
public final class ChromiumEngine: BrowserEngine {
    public weak var delegate: (any BrowserEngineDelegate)?
    public weak var extensionDelegate: (any ExtensionEngineDelegate)?
    public var extensions: (any ExtensionEngine)? { self }

    let bridge: SelancarEngine
    private var pages: [SelancarPageID: ChromiumPage] = [:]
    private var order: [ChromiumPage] = []
    private var pinnedCount = 0
    private weak var active: ChromiumPage?
    /// The Dock, macOS or the menu ends the app. Save, then call `quit`.
    public var quitAsked: () -> Void = {}
    /// Chromium does not allow a change to its tabs while it makes or reports one. A change can bring the window
    /// forward, and the shell answers to that at once.
    private var isListening = false
    private var isButtonUpdatePlanned = false

    fileprivate init(bridge: SelancarEngine) { self.bridge = bridge }

    public func makePage() -> any PageEngine { ChromiumPage(engine: self, size: pageSize) }

    public func quit() { bridge.quit() }

    /// A page that opens in the background is laid out as it will be shown.
    private var pageSize: CGSize {
        guard let size = active?.view.frame.size, size != .zero else { return CGSize(width: 1000, height: 700) }
        return size
    }

    /// A controlled page keeps the size of the page that is shown, so it can come into view at any
    /// moment without a new layout.
    @objc private func viewResized(_ notification: Notification) {
        guard let view = notification.object as? NSView, view === active?.view else { return }
        for page in pages.values where page.isInUse && page !== active { page.view.setFrameSize(pageSize) }
    }

    public var hasMemorySaver: Bool { true }

    public func clearData(since time: Date?) async {
        _ = try? await answer { bridge.data_clear(time?.timeIntervalSince1970 ?? 0, nil, $0, $1) }
    }

    public func clearData(ofSite site: String) async {
        _ = try? await answer { bridge.data_clear(0, site, $0, $1) }
    }

    public func setMemorySaver(_ level: MemorySaver) {
        bridge.set_memory_saver(SelancarMemorySaver(UInt32(level.rawValue)))
    }

    public func recordWork(_ isOn: Bool) { bridge.tasks_record(isOn) }

    public func recordedWork() -> [EngineWork] {
        let list = Box<[EngineWork]>([])
        withExtendedLifetime(list) {
            bridge.tasks_visit(
                { context, task in
                    guard let task = task?.pointee else { return }
                    let work = EngineWork(
                        start: task.start, seconds: task.seconds, origin: String(cString: task.origin))
                    Box<[EngineWork]>.from(context).value.append(work)
                }, Unmanaged.passUnretained(list).toOpaque())
        }
        return list.value
    }

    // MARK: Window

    /// The bridge only borrows it, so it has to stay until there is another one.
    private var window: NSWindow?

    /// Chromium knows one window. With several, it is the one used last.
    public func attach(to window: NSWindow) {
        guard window !== self.window else { return }
        let center = NotificationCenter.default
        center.removeObserver(self)
        bridge.set_window(Unmanaged.passUnretained(window).toOpaque())
        self.window = window
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(keyWindowChanged), name: name, object: window)
        }
        center.addObserver(self, selector: #selector(viewResized), name: NSView.frameDidChangeNotification, object: nil)
        bridge.set_window_active(window.isKeyWindow)
    }

    @objc private func keyWindowChanged(_ notification: Notification) {
        bridge.set_window_active(notification.name == NSWindow.didBecomeKeyNotification)
    }

    // MARK: Pages

    /// A page exists in Chromium from its first address on.
    func open(_ page: ChromiumPage) {
        afterListening { [weak self, weak page] in
            guard let self, let page, page.id == 0, let url = page.firstURL else { return }
            page.firstURL = nil
            var id: SelancarPageID = 0
            listen { id = self.bridge.page_open(url, page === self.active) }
            guard id != 0 else { return }
            pages[id] = page
            page.attach(id)
            applyOrder()
        }
    }

    func close(_ page: ChromiumPage) {
        page.firstURL = nil
        guard pages.removeValue(forKey: page.id) != nil else { return }
        let id = page.id
        page.detach()
        afterListening { [self] in listen { bridge.page_close(id) } }
    }

    public func arrange(_ pages: [any PageEngine], pinnedCount: Int, active: (any PageEngine)?) {
        order = pages.compactMap { $0 as? ChromiumPage }
        self.pinnedCount = pinnedCount
        self.active = active as? ChromiumPage
        afterListening { [weak self] in self?.applyOrder() }
    }

    /// Cheap when nothing changed: Chromium ignores a move to the same place.
    private func applyOrder() {
        listen {
            for (index, page) in order.filter({ $0.id != 0 }).enumerated() {
                let isPinned = order.prefix(pinnedCount).contains { $0 === page }
                bridge.page_move(page.id, Int32(index), isPinned)
            }
            if let active, active.id != 0 { bridge.page_activate(active.id) }
        }
    }

    private func afterListening(_ body: @escaping @MainActor @Sendable () -> Void) {
        if isListening { DispatchQueue.main.async(execute: body) } else { body() }
    }

    private func listen(_ body: () -> Void) {
        let wasListening = isListening
        isListening = true
        body()
        isListening = wasListening
    }

    // MARK: What Chromium reports

    fileprivate func opened(_ id: SelancarPageID, opener: SelancarPageID, isActive: Bool) {
        let page = ChromiumPage(engine: self, size: pageSize)
        pages[id] = page
        page.attach(id)
        listen {
            page.guardian = pages[opener]?.guardian
            if let opener = pages[opener], let delegate = opener.delegate {
                delegate.page(opener, didOpen: page, placement: isActive ? .foreground : .background)
            } else {
                delegate?.engineDidOpen(page, inBackground: !isActive)
            }
        }
    }

    fileprivate func closed(_ id: SelancarPageID) {
        guard let page = pages.removeValue(forKey: id) else { return }
        page.detach()
        listen { page.delegate?.pageDidClose(page) }
    }

    /// The tab stays the same for the shell. Only its view is another one.
    fileprivate func replaced(_ old: SelancarPageID, by new: SelancarPageID) {
        guard let page = pages.removeValue(forKey: old) else { return }
        page.detach()
        page.attach(new)
        pages[new] = page
    }

    fileprivate func page(_ id: SelancarPageID) -> ChromiumPage? { pages[id] }

    fileprivate func with(_ id: SelancarPageID, _ body: (ChromiumPage) -> Void) {
        guard let page = pages[id] else { return }
        listen { body(page) }
    }

    fileprivate func buttonsChanged() {
        // Several changes arrive together, for example on every tab switch.
        guard !isButtonUpdatePlanned else { return }
        isButtonUpdatePlanned = true
        DispatchQueue.main.async { [self] in
            isButtonUpdatePlanned = false
            extensionDelegate?.extensionButtonsDidChange()
        }
    }
}

extension ChromiumEngine: ExtensionEngine {
    public var extensionButtons: [ExtensionButton] {
        let list = Box<[ExtensionButton]>([])
        withExtendedLifetime(list) {
            bridge.extensions_visit(
                { context, found in
                    guard let found = found?.pointee else { return }
                    let button = ExtensionButton(
                        id: String(cString: found.id), name: String(cString: found.name),
                        tooltip: String(cString: found.tooltip), isEnabled: found.enabled,
                        icon: found.icon.image.map { NSImage(cgImage: $0, size: NSSize(width: 28, height: 28)) })
                    Box<[ExtensionButton]>.from(context).value.append(button)
                }, Unmanaged.passUnretained(list).toOpaque())
        }
        return list.value
    }

    public func pressExtension(_ id: String) { bridge.extension_press(id) }
    public func closeExtensionPopup() { bridge.popup_close() }

    public func loadExtension(at folder: URL) async -> String? {
        do {
            _ = try await answer { bridge.extension_load(folder.path, $0, $1) }
            return nil
        } catch {
            return error.reason
        }
    }
}

// MARK: Starting

extension ChromiumEngine {
    private static let framework = "Chromium Framework.framework"

    private static var library: String? {
        guard let folder = Bundle.main.privateFrameworksPath else { return nil }
        let path = "\(folder)/\(framework)/Chromium Framework"
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    public static var isBundled: Bool { library != nil }

    /// Runs the whole app on Chromium's main loop and returns its exit code. `ready` comes once, when
    /// pages can be opened. Nothing may touch `NSApplication.shared` before: Chromium needs its own.
    /// - Parameters:
    ///   - folder: For the profile, unless the app was started with --user-data-dir.
    ///   - isTest: Its data is made up or thrown away, so it never touches the Keychain.
    public static func run(folder: URL, isTest: Bool, ready: @escaping (ChromiumEngine) -> Void) -> Int32 {
        guard let library, let handle = dlopen(library, RTLD_NOW | RTLD_LOCAL | RTLD_FIRST),
            let main = dlsym(handle, "SelancarMain"), let table = dlsym(handle, "SelancarGetEngine")
        else {
            NSLog("Could not load Chromium: \(dlerror().map { String(cString: $0) } ?? "not found")")
            return 1
        }
        let start = unsafeBitCast(
            main,
            to: (@convention(c) (Int32, UnsafePointer<UnsafePointer<CChar>?>?, UnsafePointer<SelancarClient>?) -> Int32).self)
        let session = Session(
            table: unsafeBitCast(table, to: (@convention(c) () -> UnsafePointer<SelancarEngine>?).self), ready: ready)
        var client = session.client()
        // Cookies and passwords are locked with a key in the Keychain. macOS gives it only to an app with our signature,
        // so it asks in one that is signed for this Mac only.
        var added = isTest ? ["--use-mock-keychain"] : []
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--user-data-dir") }) {
            added.append("--user-data-dir=\(folder.path(percentEncoded: false))")
        }
        let arguments: [UnsafePointer<CChar>?] =
            (CommandLine.arguments + added).map { UnsafePointer(strdup($0)) } + [nil]
        return withExtendedLifetime(session) { start(Int32(arguments.count - 1), arguments, &client) }
    }
}

/// Receives Chromium's calls. C functions cannot capture, so each finds this through its context.
private final class Session {
    private let table: @convention(c) () -> UnsafePointer<SelancarEngine>?
    private let ready: (ChromiumEngine) -> Void
    var engine: ChromiumEngine?

    init(table: @escaping @convention(c) () -> UnsafePointer<SelancarEngine>?, ready: @escaping (ChromiumEngine) -> Void) {
        self.table = table
        self.ready = ready
    }

    private func start() {
        guard let bridge = table()?.pointee, bridge.version == SELANCAR_BRIDGE_VERSION else {
            fatalError("The Chromium in this app does not match it. Build both from the same commit.")
        }
        let engine = ChromiumEngine(bridge: bridge)
        self.engine = engine
        ready(engine)
    }

    private static func engine(_ context: UnsafeMutableRawPointer?) -> ChromiumEngine? {
        context.flatMap { Unmanaged<Session>.fromOpaque($0).takeUnretainedValue().engine }
    }

    func client() -> SelancarClient {
        var client = SelancarClient()
        client.version = SELANCAR_BRIDGE_VERSION
        client.context = Unmanaged.passUnretained(self).toOpaque()
        client.ready = { Unmanaged<Session>.fromOpaque($0!).takeUnretainedValue().start() }
        client.quit_asked = { Session.engine($0)?.quitAsked() }
        client.will_quit = { Unmanaged<Session>.fromOpaque($0!).takeUnretainedValue().engine = nil }
        client.page_opened = { Session.engine($0)?.opened($1, opener: $2, isActive: $4) }
        client.page_closed = { Session.engine($0)?.closed($1) }
        client.page_activated = { Session.engine($0)?.with($1) { $0.delegate?.pageDidActivate($0) } }
        client.page_moved = { context, id, index, isPinned in
            Session.engine(context)?.with(id) { $0.delegate?.page($0, didMoveTo: Int(index), isPinned: isPinned) }
        }
        client.page_replaced = { Session.engine($0)?.replaced($1, by: $2) }
        client.page_changed = { context, id, state in
            guard let state = state?.pointee else { return }
            Session.engine(context)?.with(id) { $0.changed(state) }
        }
        client.page_asks = { context, id, question, kind, url, text in
            guard let engine = Session.engine(context) else { return }
            guard let page = engine.page(id) else { return engine.bridge.page_answer(question, SELANCAR_ANSWER_NONE) }
            page.asked(
                question, kind, url: url.flatMap { URL(string: String(cString: $0)) },
                text: text.map { String(cString: $0) } ?? "")
        }
        client.page_icon_changed = { context, id, url, icon in
            Session.engine(context)?.with(id) { $0.iconChanged(icon?.pointee.image, url: url.map { String(cString: $0) }) }
        }
        client.extensions_changed = { Session.engine($0)?.buttonsChanged() }
        client.popup_opened = { context, id, view, width, height in
            guard let id, let view else { return }
            Session.engine(context)?.extensionDelegate?.extensionDidOpenPopup(
                String(cString: id), view: Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue(),
                size: CGSize(width: Int(width), height: Int(height)))
        }
        client.popup_resized = {
            Session.engine($0)?.extensionDelegate?.extensionPopupDidResize(to: CGSize(width: Int($1), height: Int($2)))
        }
        client.popup_closed = { Session.engine($0)?.extensionDelegate?.extensionPopupDidClose() }
        return client
    }
}
