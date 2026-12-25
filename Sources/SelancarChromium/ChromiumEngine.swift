import AppKit
import CSelancarBridge
import SelancarEngine

/// Our Chromium build. Chromium owns the app's main loop, its tabs, profiles and extensions.
/// The shell keeps the order of the tabs and Chromium follows it.
///
/// There is one for each profile, and one for its private windows.
public final class ChromiumEngine: BrowserEngine {
    /// The tabs of one window. Chromium only borrows the window, so it stays here until it has let go.
    final class Row {
        let id: SelancarWindowID
        let window: NSWindow?
        weak var delegate: (any BrowserEngineDelegate)?
        weak var extensionDelegate: (any ExtensionEngineDelegate)?
        var order: [ChromiumPage] = []
        var pinnedCount = 0
        var groups: [EngineTabGroup] = []
        /// The engine had some the last time, so it must hear when there are none any more.
        var hadGroups = false
        weak var active: ChromiumPage?
        var isButtonUpdatePlanned = false
        /// What its page shows over the whole screen.
        var fullScreen: ChromiumFullScreen?

        init(id: SelancarWindowID, window: NSWindow?) {
            self.id = id
            self.window = window
        }
    }

    public weak var delegate: (any BrowserEngineDelegate)?
    public var extensions: (any ExtensionEngine)? { self }
    public var passwords: (any PasswordEngine)? { self }
    public var forms: (any FormEngine)? { self }
    public var blocking: (any BlockingEngine)? { self }
    public var passwordsChanged: () -> Void = {}
    public var extensionEvent: (ExtensionEvent) -> Void = { _ in }

    let bridge: SelancarEngine
    let id: SelancarProfileID
    fileprivate let app: Session
    private let isPrivate: Bool
    private var pages: [SelancarPageID: ChromiumPage] = [:]
    /// The one used last is the last.
    private var rows: [Row] = []
    /// For pages without a window, when AI looks something up while none is open.
    private lazy var backstage = makeRow(nil)
    /// Chromium does not allow a change to its tabs while it makes or reports one. A change can bring the window
    /// forward, and the shell answers to that at once.
    private var isListening = false

    fileprivate init(app: Session, bridge: SelancarEngine, id: SelancarProfileID, isPrivate: Bool = false) {
        (self.app, self.bridge, self.id, self.isPrivate) = (app, bridge, id, isPrivate)
    }

    public func makePage() -> any PageEngine { ChromiumPage(engine: self, size: pageSize) }

    /// The Dock, macOS or the menu ends the app. Save, then call `quit`.
    public var quitAsked: () -> Void {
        get { app.quitAsked }
        set { app.quitAsked = newValue }
    }
    public func quit() {
        app.isQuitting = true
        bridge.quit()
    }

    /// A page that opens in the background is laid out as it will be shown.
    private var pageSize: CGSize { pageSize(in: rows.last) }
    private func pageSize(in row: Row?) -> CGSize {
        guard let size = row?.active?.view.frame.size, size != .zero else { return CGSize(width: 1000, height: 700) }
        return size
    }

    /// A controlled page keeps the size of the page that is shown, so it can come into view at any
    /// moment without a new layout.
    @objc private func viewResized(_ notification: Notification) {
        guard let view = notification.object as? NSView, let row = rows.first(where: { $0.active?.view === view }) else {
            return
        }
        for page in row.order where page.isInUse && page !== row.active { page.view.setFrameSize(pageSize(in: row)) }
    }

    public var hasMemorySaver: Bool { true }
    public var keepsZoom: Bool { true }
    public var choices: (any EngineChoices)? { self }

    public func devices() async -> PageDevices? {
        await ready()
        guard let list = try? await answer({ bridge.devices_list(id, $0, $1) }) else { return nil }
        return try? JSONDecoder().decode(PageDevices.self, from: Data(list.utf8))
    }

    public func chooseDevice(_ device: String) { whenReady { [bridge, id] in bridge.device_choose(id, device) } }

    public func chooseDevice(_ device: String, _ kind: PageDeviceKind, for site: String) {
        whenReady { [bridge, id] in bridge.site_device_choose(id, site, kind.known, device) }
    }

    public var keepsPermissions: Bool { true }
    public var permissionsChanged: () -> Void = {}

    public func permissions() async -> [String: [PagePermission: Bool]] {
        await ready()
        guard let list = try? await answer({ bridge.permissions_list(id, $0, $1) }),
            let found = try? JSONDecoder().decode([String: [String: Bool]].self, from: Data(list.utf8))
        else { return [:] }
        return found.mapValues { answers in
            Dictionary(
                answers.compactMap { name, isAllowed in PagePermission(rawValue: name).map { ($0, isAllowed) } },
                uniquingKeysWith: { first, _ in first })
        }
    }

    public func setPermission(_ isAllowed: Bool?, _ permission: PagePermission, for site: String) {
        let answer =
            isAllowed.map { $0 ? SELANCAR_PERMISSION_ALLOW : SELANCAR_PERMISSION_BLOCK } ?? SELANCAR_PERMISSION_ASK
        whenReady { [bridge, id] in bridge.permission_set(id, site, permission.rawValue, answer) }
    }

    public func setZoom(_ zoom: Double, ofHost host: String) {
        whenReady { [bridge, id] in bridge.site_zoom(id, host, zoom) }
    }

    public func setAwakeSites(_ sites: [String]) {
        whenReady { [bridge, id] in bridge.set_awake_sites(id, sites.joined(separator: ",")) }
    }

    public func deleteVisits(_ visits: DeletedVisits) {
        whenReady { [bridge, id] in
            switch visits {
            case .pages(let urls): bridge.history_delete(id, urls.map(\.absoluteString).joined(separator: "\n"))
            case .since(let time): bridge.history_delete_since(id, time?.timeIntervalSince1970 ?? 0)
            }
        }
    }

    public func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void) {
        whenReady { [bridge, id] in
            bridge.profile_set_proxy(
                id, proxy?.server ?? "", proxy?.name ?? "", proxy?.password.value ?? "",
                { Box<() -> Void>.take($0)() }, Box.hand(over: done))
        }
    }

    public func text(of url: URL, limit: Int) async -> Data? {
        await ready()
        return try? await Data(answer { bridge.text_of(id, url.absoluteString, limit, $0, $1) }.utf8)
    }

    public func setDownloads(folder: URL, asksWhere: Bool) {
        bridge.downloads_set_place(folder.path(percentEncoded: false), asksWhere)
    }

    public func forgetDownloads(_ downloads: DeletedVisits) {
        whenReady { [bridge, id] in
            switch downloads {
            case .pages(let urls):
                bridge.downloads_forget(id, urls.map(\.absoluteString).joined(separator: "\n"), 0)
            case .since(let time): bridge.downloads_forget(id, nil, time?.timeIntervalSince1970 ?? 0)
            }
        }
    }

    public func clearData(since time: Date?) async {
        await ready()
        _ = try? await answer { bridge.data_clear(id, time?.timeIntervalSince1970 ?? 0, nil, $0, $1) }
    }

    public func clearData(ofSite site: String) async {
        await ready()
        _ = try? await answer { bridge.data_clear(id, 0, site, $0, $1) }
    }

    public func reach(ofSite site: String) async -> String? {
        try? await answer { bridge.data_reach(site, $0, $1) }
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

    // MARK: Profile

    /// Nil until Chromium has loaded the profile.
    private var hasLoaded: Bool?
    private var waiting: [() -> Void] = []

    fileprivate func loaded(_ isFine: Bool) {
        guard hasLoaded == nil else { return }
        hasLoaded = isFine
        let all = waiting
        waiting = []
        all.forEach { $0() }
    }

    func whenReady(_ body: @escaping () -> Void) { if hasLoaded == nil { waiting.append(body) } else { body() } }
    func ready() async { await withCheckedContinuation { waiting in whenReady { waiting.resume() } } }

    public func sibling(folder: String) -> (any BrowserEngine)? { app.engine(folder: folder) }

    public func privateSibling() -> (any BrowserEngine)? {
        let engine = app.engine(id: bridge.profile_open_private(id), isPrivate: true)
        whenReady { [hasLoaded] in engine.loaded(hasLoaded ?? true) }
        return engine
    }

    public func deleteProfile() async {
        await ready()
        app.forget(self)
        bridge.profile_delete(id)
    }

    // MARK: Windows

    private func makeRow(_ window: NSWindow?) -> Row {
        Row(id: bridge.window_open(id, window.map { Unmanaged.passUnretained($0).toOpaque() }), window: window)
    }

    func row(_ window: NSWindow) -> Row? { rows.first { $0.window === window } }
    func row(_ id: SelancarWindowID) -> Row? { rows.first { $0.id == id } }

    public func attach(to window: NSWindow) {
        if let index = rows.firstIndex(where: { $0.window === window }) {
            rows.append(rows.remove(at: index))
        } else {
            rows.append(makeRow(window))
            let center = NotificationCenter.default
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                center.addObserver(self, selector: #selector(keyWindowChanged), name: name, object: window)
            }
            if rows.count == 1 {
                center.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
                center.addObserver(
                    self, selector: #selector(viewResized), name: NSView.frameDidChangeNotification, object: nil)
            }
        }
        rows.last?.delegate = delegate
        bridge.window_set_active(rows.last!.id, window.isKeyWindow)
    }

    public func detach(from window: NSWindow) {
        guard let index = rows.firstIndex(where: { $0.window === window }) else { return }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: window)
        }
        let row = rows.remove(at: index)
        row.fullScreen?.end()
        row.fullScreen = nil
        // Pages without a tab, which AI looks something up in, go with the window they are in.
        for page in pages.values where page.window == row.id {
            pages[page.id] = nil
            page.detach()
        }
        let isLast = isPrivate && rows.isEmpty
        if isLast { app.forget(self) }
        // A script may be in the middle of closing the last page. The row holds the window until Chromium has let go.
        afterListening { [bridge, id] in
            bridge.window_close(row.id)
            if isLast { bridge.profile_close(id) }
        }
    }

    @objc private func keyWindowChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let row = row(window) else { return }
        // A video over the whole screen is in a window of its own, and still the page of this one.
        bridge.window_set_active(row.id, notification.name == NSWindow.didBecomeKeyNotification || row.fullScreen != nil)
    }

    // MARK: Pages

    /// A page exists in Chromium from its first address on.
    func open(_ page: ChromiumPage) {
        guard hasLoaded != nil else { return whenReady { [weak self, weak page] in page.map { self?.open($0) } } }
        afterListening { [weak self, weak page] in
            // The next tab comes forward while Chromium closes the one before it. It ends the app when asked for a page then.
            guard let self, !app.isQuitting, let page, page.id == 0, let url = page.firstURL else { return }
            let state = page.firstState
            (page.firstURL, page.firstState) = (nil, nil)
            let row = rows.first { row in row.order.contains { $0 === page } } ?? rows.last ?? backstage
            var id: SelancarPageID = 0
            listen {
                let isActive = page === row.active
                if let state {
                    id = state.withUnsafeBytes {
                        self.bridge.page_restore(
                            row.id, $0.baseAddress?.assumingMemoryBound(to: UInt8.self), state.count, isActive)
                    }
                }
                if id == 0 { id = self.bridge.page_open(row.id, url, isActive) }
            }
            guard id != 0 else { return page.couldNotOpen() }
            pages[id] = page
            page.attach(id, in: row.id)
            apply(row)
        }
    }

    func close(_ page: ChromiumPage) {
        page.firstURL = nil
        guard pages.removeValue(forKey: page.id) != nil else { return }
        let id = page.id
        page.detach()
        afterListening { [self] in listen { bridge.page_close(id) } }
    }

    public func arrange(_ pages: [any PageEngine], pinnedCount: Int, active: (any PageEngine)?, in window: NSWindow) {
        guard let row = row(window) else { return }
        row.order = pages.compactMap { $0 as? ChromiumPage }
        row.pinnedCount = pinnedCount
        row.active = active as? ChromiumPage
        afterListening { [weak self, weak row] in if let row { self?.apply(row) } }
    }

    public func setGroups(_ groups: [EngineTabGroup], in window: NSWindow) { row(window)?.groups = groups }

    /// Cheap when nothing changed: Chromium ignores a move to the same place.
    private func apply(_ row: Row) {
        listen {
            for (index, page) in row.order.filter({ $0.id != 0 }).enumerated() {
                let isPinned = row.order.prefix(row.pinnedCount).contains { $0 === page }
                bridge.page_move(page.id, row.id, Int32(index), isPinned)
                page.window = row.id
            }
            group(row)
            if let active = row.active, active.id != 0 { bridge.page_activate(active.id) }
        }
    }

    private func group(_ row: Row) {
        let groups = row.groups.compactMap { group -> GroupMessage? in
            let pages = group.pages.compactMap { ($0 as? ChromiumPage)?.id }.filter { $0 != 0 }
            return pages.isEmpty
                ? nil
                : GroupMessage(
                    id: group.id.engineText, name: group.name, color: group.color, folded: group.isFolded, pages: pages)
        }
        guard !groups.isEmpty || row.hadGroups else { return }
        row.hadGroups = !groups.isEmpty
        let message = RowMessage(order: row.order.map(\.id).filter { $0 != 0 }, groups: groups)
        if let json = try? JSONEncoder().encode(message) { bridge.window_group(row.id, String(decoding: json, as: UTF8.self)) }
    }

    private struct RowMessage: Encodable {
        let order: [SelancarPageID]
        let groups: [GroupMessage]
    }

    fileprivate struct GroupMessage: Codable {
        let id: String
        let name: String
        let color: Int
        let folded: Bool
        let pages: [SelancarPageID]
    }

    /// An extension made something else of them.
    fileprivate func grouped(_ groups: [GroupMessage], in row: Row) {
        row.hadGroups = !groups.isEmpty
        row.delegate?.engineDidGroup(
            groups.compactMap { group in
                UUID(engineText: group.id).map {
                    EngineTabGroup(
                        id: $0, name: group.name, color: group.color, isFolded: group.folded, pages: group.pages.compactMap(page))
                }
            })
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

    fileprivate func opened(
        _ id: SelancarPageID, in window: SelancarWindowID, opener: SelancarPageID, isActive: Bool, isPeek: Bool
    ) {
        let row = row(window)
        let page = ChromiumPage(engine: self, size: pageSize(in: row))
        pages[id] = page
        page.attach(id, in: window)
        listen {
            page.guardian = pages[opener]?.guardian
            if let opener = pages[opener], let delegate = opener.delegate {
                delegate.page(opener, didOpen: page, placement: isPeek ? .peek : isActive ? .foreground : .background)
            } else {
                (row?.delegate ?? delegate)?.engineDidOpen(page, inBackground: !isActive)
            }
        }
    }

    fileprivate func closed(_ id: SelancarPageID) {
        guard let page = pages.removeValue(forKey: id) else { return }
        page.detach()
        // The tabs stay as they were saved.
        guard !app.isQuitting else { return }
        listen { page.delegate?.pageDidClose(page) }
    }

    /// The tab stays the same for the shell. Only its view is another one.
    fileprivate func replaced(_ old: SelancarPageID, by new: SelancarPageID) {
        guard let page = pages.removeValue(forKey: old) else { return }
        page.detach()
        page.attach(new, in: page.window)
        pages[new] = page
    }

    fileprivate func page(_ id: SelancarPageID) -> ChromiumPage? { pages[id] }

    fileprivate func with(_ id: SelancarPageID, _ body: (ChromiumPage) -> Void) {
        guard let page = pages[id] else { return }
        listen { body(page) }
    }

    fileprivate func started(_ download: ChromiumDownload, from id: SelancarPageID) {
        listen {
            if let page = pages[id], let delegate = page.delegate {
                delegate.page(page, didStart: download)
            } else {
                (rows.last?.delegate ?? delegate)?.engineDidStart(download)
            }
        }
    }

    fileprivate func fullScreenChanged(_ isOn: Bool, in row: Row) {
        // Chromium is in the middle of it, and moving its view would call back.
        DispatchQueue.main.async { [self] in
            row.fullScreen?.end()
            row.fullScreen = nil
            guard isOn, let page = row.active else { return }
            row.fullScreen = ChromiumFullScreen(page, over: row.window) { [weak row, bridge] in
                guard let row else { return }
                row.fullScreen = nil
                bridge.fullscreen_end(row.id)
            }
            if row.fullScreen == nil { bridge.fullscreen_end(row.id) }
        }
    }

    fileprivate func tellAll(_ event: PasswordEvent) {
        listen { for page in pages.values { page.delegate?.page(page, event) } }
    }

    fileprivate func buttonsChanged(in window: SelancarWindowID) {
        // Several changes arrive together, for example on every tab switch.
        guard let row = row(window), !row.isButtonUpdatePlanned else { return }
        row.isButtonUpdatePlanned = true
        DispatchQueue.main.async {
            row.isButtonUpdatePlanned = false
            row.extensionDelegate?.extensionButtonsDidChange()
        }
    }
}

extension ChromiumEngine: EngineChoices {
    public func setSpelling(_ isOn: Bool) { choose(SELANCAR_CHOICE_SPELLING, isOn ? 1 : 0) }
    public func setSmallestText(_ size: Int) { choose(SELANCAR_CHOICE_SMALLEST_TEXT, size) }

    public func setSecureNames(_ names: SecureNames) -> Bool {
        switch names {
        case .off: bridge.set_secure_names("off", "")
        case .automatic: bridge.set_secure_names("automatic", "")
        case .server(let address): bridge.set_secure_names("secure", address)
        }
    }

    public func setSecureFirst(_ first: SecureFirst) { choose(SELANCAR_CHOICE_SECURE_FIRST, first.rawValue) }

    private func choose(_ choice: SelancarChoice, _ value: Int) {
        whenReady { [bridge, id] in bridge.profile_choose(id, choice, Int32(value)) }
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
    ///   - folder: For all profiles, unless the app was started with --user-data-dir.
    ///   - profile: The folder in there of the profile to begin with. The others follow with `sibling`.
    ///   - arguments: For Chromium, beginning with the program. An app that people use gives none of those it was started with.
    ///   - isWhole: Whether nothing of the app was changed since it was signed. Asked before a passkey of this Mac is used.
    ///   - isTest: Its data is made up or thrown away, so it never touches the Keychain.
    public static func run(
        folder: URL, profile: String, isTest: Bool, arguments: [String],
        isWhole: @escaping @Sendable () -> Bool, ready: @escaping (ChromiumEngine) -> Void
    ) -> Int32 {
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
            table: unsafeBitCast(table, to: (@convention(c) () -> UnsafePointer<SelancarEngine>?).self), first: profile,
            isWhole: isWhole, ready: ready)
        var client = session.client()
        // It stays for as long as the app runs.
        client.safe_browsing_key = UnsafePointer(strdup(SafeBrowsing.key))
        // Cookies and passwords are locked with a key in the Keychain. macOS gives it only to an app with our signature,
        // so it asks in one that is signed for this Mac only.
        var added = isTest ? ["--use-mock-keychain"] : []
        // Without it Chromium would load a profile that nobody uses.
        added.append("--profile-directory=\(profile)")
        if !arguments.contains(where: { $0.hasPrefix("--user-data-dir") }) {
            added.append("--user-data-dir=\(folder.path(percentEncoded: false))")
        }
        let all: [UnsafePointer<CChar>?] = (arguments + added).map { UnsafePointer(strdup($0)) } + [nil]
        return withExtendedLifetime(session) { start(Int32(all.count - 1), all, &client) }
    }
}

/// Receives Chromium's calls and hands them to the engine of the profile they are about. C functions cannot capture, so
/// each finds this through its context.
private final class Session {
    private let table: @convention(c) () -> UnsafePointer<SelancarEngine>?
    private let first: String
    private let ready: (ChromiumEngine) -> Void
    private var bridge: SelancarEngine?
    private var engines: [SelancarProfileID: ChromiumEngine] = [:]
    /// Not with their engines: the one of a private window is gone before its last file ends.
    private var downloads: [UInt64: ChromiumDownload] = [:]
    var quitAsked: () -> Void = {}
    /// From now on Chromium closes everything itself.
    var isQuitting = false
    private let isWhole: @Sendable () -> Bool

    init(
        table: @escaping @convention(c) () -> UnsafePointer<SelancarEngine>?, first: String,
        isWhole: @escaping @Sendable () -> Bool,
        ready: @escaping (ChromiumEngine) -> Void
    ) {
        self.table = table
        self.first = first
        self.ready = ready
        self.isWhole = isWhole
    }

    private func start() {
        guard let bridge = table()?.pointee, bridge.version == SELANCAR_BRIDGE_VERSION else {
            fatalError("The Chromium in this app does not match it. Build both from the same commit.")
        }
        self.bridge = bridge
        ready(engine(folder: first))
    }

    func engine(folder: String) -> ChromiumEngine { engine(id: bridge!.profile_open(folder), isPrivate: false) }

    func engine(id: SelancarProfileID, isPrivate: Bool) -> ChromiumEngine {
        if let known = engines[id] { return known }
        let engine = ChromiumEngine(app: self, bridge: bridge!, id: id, isPrivate: isPrivate)
        engines[id] = engine
        return engine
    }

    func forget(_ engine: ChromiumEngine) { engines[engine.id] = nil }

    private func end() {
        isQuitting = true
        (engines, downloads) = ([:], [:])
        bridge = nil
    }

    private static func from(_ context: UnsafeMutableRawPointer?) -> Session {
        Unmanaged<Session>.fromOpaque(context!).takeUnretainedValue()
    }

    private func changed(_ news: SelancarDownload, in profile: SelancarProfileID) {
        if downloads[news.id] == nil, !news.isOver, let bridge, let engine = engines[profile] {
            let download = ChromiumDownload(news, bridge: bridge)
            downloads[news.id] = download
            engine.started(download, from: news.page)
        }
        guard let download = downloads[news.id] else { return }
        if news.isOver { downloads[news.id] = nil }
        download.delegate?.download(download, didChange: news.news)
    }

    private let sharing = ChromiumSharing()
    private func page(_ id: SelancarPageID) -> ChromiumPage? { engines.values.lazy.compactMap { $0.page(id) }.first }

    private static func page(_ context: UnsafeMutableRawPointer?, _ id: SelancarPageID, _ body: (ChromiumPage) -> Void) {
        for engine in from(context).engines.values where engine.page(id) != nil { return engine.with(id, body) }
    }

    private static func tell(_ context: UnsafeMutableRawPointer?, _ id: SelancarPageID, _ event: PasswordEvent) {
        page(context, id) { $0.delegate?.page($0, event) }
    }

    private static func window(
        _ context: UnsafeMutableRawPointer?, _ id: SelancarWindowID, _ body: (ChromiumEngine, ChromiumEngine.Row) -> Void
    ) {
        for engine in from(context).engines.values { if let row = engine.row(id) { return body(engine, row) } }
    }

    func client() -> SelancarClient {
        var client = SelancarClient()
        client.version = SELANCAR_BRIDGE_VERSION
        client.context = Unmanaged.passUnretained(self).toOpaque()
        client.app_is_whole = { Session.from($0).isWhole() }
        client.ready = { Session.from($0).start() }
        client.quit_asked = { Session.from($0).quitAsked() }
        client.will_quit = { Session.from($0).end() }
        client.profile_ready = { Session.from($0).engines[$1]?.loaded($2) }
        client.page_opened = { context, window, page, opener, _, isActive, isPeek in
            // The backstage has a row that is not in the list, so the page that opened it says where it belongs.
            let engines = Session.from(context).engines.values
            let engine = engines.first { $0.row(window) != nil } ?? engines.first { $0.page(opener) != nil }
            engine?.opened(page, in: window, opener: opener, isActive: isActive, isPeek: isPeek)
        }
        client.page_beside = { context, id, opener in
            Session.page(context, opener) { page in
                guard let new = page.engine.page(id) else { return }
                page.delegate?.page(page, goesBeside: new)
            }
        }
        client.menu_opens = { context, id, menu, link, linkItem, copyItem in
            guard let menu else { return }
            let item = { (pointer: UnsafeMutableRawPointer) in Unmanaged<NSMenuItem>.fromOpaque(pointer).takeUnretainedValue() }
            let url = link.flatMap { URL(string: String(cString: $0)) }
            Session.page(context, id) {
                $0.menuOpens(
                    Unmanaged<NSMenu>.fromOpaque(menu).takeUnretainedValue(), link: url, after: linkItem.map(item),
                    copy: copyItem.map(item))
            }
        }
        client.page_tools_changed = { context, id, tools, place, hides, side in
            let view = tools.map { Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue() }
            let side = side.flatMap { ToolsPlace(rawValue: String(cString: $0)) }
            Session.page(context, id) { $0.toolsChanged(view, page: place.rect, hides: hides, at: side) }
        }
        client.page_closed = { context, id in Session.from(context).engines.values.forEach { $0.closed(id) } }
        client.page_activated = { Session.page($0, $1) { $0.delegate?.pageDidActivate($0) } }
        client.page_moved = { context, id, index, isPinned in
            Session.page(context, id) { $0.delegate?.page($0, didMoveTo: Int(index), isPinned: isPinned) }
        }
        client.page_replaced = { context, old, new in
            Session.from(context).engines.values.forEach { $0.replaced(old, by: new) }
        }
        client.groups_changed = { context, window, json in
            guard let json,
                let groups = try? JSONDecoder().decode([ChromiumEngine.GroupMessage].self, from: Data(String(cString: json).utf8))
            else { return }
            Session.window(context, window) { $0.grouped(groups, in: $1) }
        }
        client.page_driven = { context, id, extensionID, name, state in
            guard let extensionID else { return }
            let driving: ExtensionDriving? =
                switch state {
                case SELANCAR_DRIVING_BEGAN: .began
                case SELANCAR_DRIVING_WANTED: .wanted
                default: nil
                }
            let driver = PageDriver(
                id: String(cString: extensionID), name: name.map { String(cString: $0) } ?? "", state: driving ?? .began)
            Session.page(context, id) { $0.driven(by: driving == nil ? nil : driver, extension: driver.id) }
        }
        client.page_held = { context, id, url, isWindow in
            let url = url.map { String(cString: $0) }.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            Session.page(context, id) { $0.held(StoppedPage(url: url, isWindow: isWindow)) }
        }
        client.page_changed = { context, id, state in
            guard let state = state?.pointee else { return }
            Session.page(context, id) { $0.changed(state) }
        }
        client.fullscreen_changed = { context, window, isOn in
            Session.window(context, window) { $0.fullScreenChanged(isOn, in: $1) }
        }
        client.permissions_changed = { Session.from($0).engines[$1]?.permissionsChanged() }
        client.download_changed = { context, profile, download in
            if let download = download?.pointee { Session.from(context).changed(download, in: profile) }
        }
        client.page_asks = { context, id, question, kind, url, text in
            let session = Session.from(context)
            guard let page = session.engines.values.lazy.compactMap({ $0.page(id) }).first else {
                session.bridge?.page_answer(question, SELANCAR_ANSWER_NONE)
                return
            }
            page.asked(
                question, kind, url: url.flatMap { URL(string: String(cString: $0)) },
                text: text.map { String(cString: $0) } ?? "")
        }
        client.page_question_ended = { context, id, question in
            Session.page(context, id) { $0.questionEnded(question) }
        }
        client.page_icon_changed = { context, id, url, icon in
            Session.page(context, id) { $0.iconChanged(icon?.pointee.image, url: url.map { String(cString: $0) }) }
        }
        client.page_media_changed = { context, id, state in
            guard let state = state?.pointee else { return }
            Session.page(context, id) { $0.mediaChanged(state) }
        }
        client.page_device_replaced = { context, id, gone, now in
            let (gone, now) = (String(cString: gone!), String(cString: now!))
            Session.page(context, id) { $0.delegate?.page($0, lostDevice: gone, usesNow: now) }
        }
        client.share_asks = { context, page, id, about in
            let session = Session.from(context)
            guard let bridge = session.bridge else { return }
            session.sharing.asks(session.page(page), id, String(cString: about!), bridge)
        }
        client.share_sources = { Session.from($0).sharing.found($1, $2, String(cString: $3!)) }
        client.share_picture = { Session.from($0).sharing.picture($1, String(cString: $2!), $3?.pointee.image) }
        client.share_question_ended = { Session.from($0).sharing.ended(question: $1) }
        client.share_began = { context, id, page, kind, tab in
            let session = Session.from(context)
            guard let bridge = session.bridge else { return }
            session.sharing.began(id, kind, page: session.page(page), tab: session.page(tab), bridge)
        }
        client.share_ended = { Session.from($0).sharing.ended($1) }
        client.page_media_picture = { context, id, isVideo, picture in
            Session.page(context, id) { $0.mediaPicture(picture?.pointee.image, isVideo: isVideo) }
        }
        client.suggestions_shown = { context, id, field, items, count in
            let rows = (0..<Int(count)).compactMap { items?[$0] }.map {
                let kind: PasswordSuggestions.Row.Kind =
                    switch $0.kind {
                    case SELANCAR_SUGGESTION_PASSKEY: .passkey
                    case SELANCAR_SUGGESTION_ADDRESS: .address
                    case SELANCAR_SUGGESTION_CARD: .card
                    case SELANCAR_SUGGESTION_CHOICE: .choice
                    default: .password
                    }
                return PasswordSuggestions.Row(name: String(cString: $0.name), kind: kind, detail: String(cString: $0.detail))
            }
            Session.page(context, id) {
                $0.delegate?.page($0, .suggestions(PasswordSuggestions(rows: rows, field: $0.inView(field.rect))))
            }
        }
        client.suggestion_selected = { Session.tell($0, $1, .selected($2 < 0 ? nil : Int($2))) }
        client.suggestions_closed = { Session.tell($0, $1, .suggestions(nil)) }
        client.password_asks = { context, page, id, isUpdate, site, username in
            let question = PasswordQuestion(
                id: id, isUpdate: isUpdate, site: String(cString: site!), username: String(cString: username!))
            Session.tell(context, page, .asks(question))
        }
        client.password_question_ended = { context, id in
            for engine in Session.from(context).engines.values { engine.tellAll(.questionEnded(id)) }
        }
        client.form_asks = { context, page, id, kind, isUpdate, text in
            let question = FormQuestion(
                id: id, kind: kind == SELANCAR_FORM_CARD ? .card : .address, isUpdate: isUpdate,
                lines: String(cString: text!).split(separator: "\n").map(String.init))
            Session.tell(context, page, .asksForm(question))
        }
        client.form_question_ended = { context, id in
            for engine in Session.from(context).engines.values { engine.tellAll(.formQuestionEnded(id)) }
        }
        client.sheet_shown = { context, page, id, json in
            guard let sheet = try? JSONDecoder().decode(PageSheet.self, from: Data(String(cString: json!).utf8)) else { return }
            Session.tell(context, page, .sheet(id, sheet))
        }
        client.sheet_closed = { context, id in
            for engine in Session.from(context).engines.values { engine.tellAll(.sheetClosed(id)) }
        }
        client.passwords_changed = { Session.from($0).engines[$1]?.passwordsChanged() }
        client.password_field_focused = { context, page, request, site, field, isCode in
            Session.page(context, page) {
                let place = $0.inView(field.rect)
                let field = PasswordField(request: request, site: String(cString: site!), place: place, isCode: isCode)
                $0.delegate?.page($0, .field(field))
            }
        }
        client.password_field_left = { Session.tell($0, $1, .fieldLeft) }
        client.password_sent = { context, page, site, username, password in
            let sent = SentPassword(
                site: String(cString: site!), username: String(cString: username!), password: Secret(String(cString: password!)))
            Session.tell(context, page, .sent(sent))
        }
        client.extensions_changed = { Session.window($0, $1) { $0.buttonsChanged(in: $1.id) } }
        client.popup_opened = { context, window, id, view, width, height in
            guard let id, let view else { return }
            Session.window(context, window) {
                $1.extensionDelegate?.extensionDidOpenPopup(
                    String(cString: id), view: Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue(),
                    size: CGSize(width: Int(width), height: Int(height)))
            }
        }
        client.popup_resized = { context, window, width, height in
            Session.window(context, window) {
                $1.extensionDelegate?.extensionPopupDidResize(to: CGSize(width: Int(width), height: Int(height)))
            }
        }
        client.popup_closed = { Session.window($0, $1) { $1.extensionDelegate?.extensionPopupDidClose() } }
        client.side_panel_opened = { context, window, id, name, view, isByTab in
            guard let id, let name, let view else { return }
            Session.window(context, window) {
                $1.extensionDelegate?.extensionDidOpenSidePanel(
                    String(cString: id), name: String(cString: name),
                    view: Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue(), isByTab: isByTab)
            }
        }
        client.side_panel_closed = { Session.window($0, $1) { $1.extensionDelegate?.extensionSidePanelDidClose() } }
        client.extension_asks = { context, profile, page, id, kind, about, icon in
            let session = Session.from(context)
            guard let engine = session.engines[profile],
                let question = ExtensionQuestion(
                    id: id, kind, about: about.map { String(cString: $0) } ?? "", icon: icon?.pointee.image,
                    page: session.engines.values.lazy.compactMap { $0.page(page) }.first)
            else {
                session.bridge?.extension_answer(id, false)
                return
            }
            engine.extensionEvent(.asks(question))
        }
        client.extension_question_ended = { context, id in
            for engine in Session.from(context).engines.values { engine.extensionEvent(.questionEnded(id)) }
        }
        client.extension_installed = { context, profile, id, name in
            guard let id, let name else { return }
            Session.from(context).engines[profile]?.extensionEvent(
                .installed(id: String(cString: id), name: String(cString: name)))
        }
        client.extension_failed = { context, profile, message in
            Session.from(context).engines[profile]?.extensionEvent(.failed(message.map { String(cString: $0) } ?? ""))
        }
        client.extensions_list_changed = { Session.from($0).engines[$1]?.extensionEvent(.listChanged) }
        return client
    }
}

/// 32 hexadecimal digits, as Chromium writes the number of a group.
extension UUID {
    fileprivate var engineText: String { uuidString.replacingOccurrences(of: "-", with: "") }

    fileprivate init?(engineText text: String) {
        guard text.count == 32, text.allSatisfy(\.isHexDigit) else { return nil }
        var dashed = Array(text)
        for place in [20, 16, 12, 8] { dashed.insert("-", at: place) }
        self.init(uuidString: String(dashed))
    }
}
