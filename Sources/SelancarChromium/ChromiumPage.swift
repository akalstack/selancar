import AppKit
import CSelancarBridge
import SelancarEngine

/// A tab in Chromium. Before its first address, and after it closed, there is only an empty view.
final class ChromiumPage: @MainActor ReaderPage {
    let view: NSView
    /// Chromium's view of the page. The developer tools can stand beside it, see DockedTools.
    private(set) weak var page: NSView?
    weak var tools: NSView?
    var toolsPlace = CGRect.zero
    var hidesPage = false
    var room = ToolsRoom()
    var toolsMoved = Date.distantPast
    var edge: ToolsEdge?
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?

    private(set) var id: SelancarPageID = 0
    var isControlled = false { didSet { control() } }
    /// What it asked and still waits for.
    var questions: [UInt64: Task<Void, Never>] = [:]
    weak var guardian: (any PageGuardian)? { didSet { control() } }
    private(set) var documentURL: URL?
    private(set) var previousURL: URL?
    /// Somebody other than the person works in it, so it runs at full speed also when it is not in view.
    var isInUse: Bool { isControlled || guardian != nil }
    let engine: ChromiumEngine
    var bridge: SelancarEngine { engine.bridge }

    /// Until Chromium has made the page.
    var firstURL: String?
    /// What it shows instead of an address, see `show`.
    private var waiting: (html: String, url: URL)?
    /// The history it begins with, from an earlier run.
    var firstState: Data?
    private var shownZoom = 1.0
    private(set) var ground: NSColor?
    weak var gate: LinkGate?
    // What plays, see ChromiumMedia.
    var media: PageMedia?
    var mediaCover: CGImage?
    var watching: ((CGImage) -> Void)?

    var isMuted = false { didSet { if isMuted != oldValue { bridge.page_mute(id, isMuted) } } }

    init(engine: ChromiumEngine, size: CGSize) {
        self.engine = engine
        let ground = PageGround(frame: CGRect(origin: .zero, size: size))
        view = ground
        view.clipsToBounds = true
        let gate = LinkGate(frame: view.bounds)
        gate.autoresizingMask = [.width, .height]
        gate.page = self
        view.addSubview(gate)
        self.gate = gate
        ground.resized = { [weak self] in self?.fitTools() }
    }

    /// The one its tab is in.
    var window: SelancarWindowID = 0

    func attach(_ id: SelancarPageID, in window: SelancarWindowID) {
        self.id = id
        self.window = window
        if isInUse { control() }
        if isMuted { bridge.page_mute(id, true) }
        if let waiting { bridge.page_show(id, waiting.html, waiting.url.absoluteString) }
        waiting = nil
        guard let pointer = bridge.page_view(id) else { return }
        let page = Unmanaged<NSView>.fromOpaque(pointer).takeUnretainedValue()
        page.frame = view.bounds
        page.autoresizingMask = [.width, .height]
        view.addSubview(page, positioned: .below, relativeTo: gate)
        gate?.target = page
        self.page = page
    }

    func detach() {
        id = 0
        view.subviews.forEach { if $0 !== gate { $0.removeFromSuperview() } }
        gate?.target = nil
        (page, tools, edge) = (nil, nil, nil)
        state.driver = nil
        room.close()
    }

    func couldNotOpen() {
        state.failure = .couldNotLoad(state.url, reason: say("The data of this profile could not be opened."))
        delegate?.pageDidChange(self)
    }

    private func control() {
        bridge.page_control(id, isInUse)
        bridge.page_guard(id, guardian != nil)
    }

    // MARK: An extension controls it

    /// The person closed the line of this one, so it does not ask again until they use it.
    var refusedDriver: String?

    /// - Parameter driver: Nil when the one with this id ended.
    func driven(by driver: PageDriver?, extension id: String) {
        if let driver {
            // One that only wants to does not hide the one that does.
            if driver.state == .wanted, state.isDriven || refusedDriver == id { return }
        } else if state.driver?.id != id {
            return
        }
        guard state.driver != driver else { return }
        state.driver = driver
        delegate?.pageDidChange(self)
    }

    // MARK: Changes

    /// A page that opens windows all the time must not fill the memory.
    private static let mostHeld = 50

    func held(_ page: StoppedPage) {
        state.held = (state.held.filter { $0 != page } + [page]).suffix(Self.mostHeld)
        delegate?.pageDidHold(self)
        delegate?.pageDidChange(self)
    }

    func changed(_ new: SelancarPageState) {
        state.url = new.url.flatMap { URL(string: String(cString: $0)) } ?? state.url
        documentURL = new.document_url.flatMap { URL(string: String(cString: $0)) }
        previousURL = new.previous_url.flatMap { URL(string: String(cString: $0)) }
        state.title = new.title.map { String(cString: $0) } ?? ""
        state.isLoading = new.is_loading
        state.progress = new.progress
        state.canGoBack = new.can_go_back
        state.canGoForward = new.can_go_forward
        state.failure =
            switch new.failure {
            case SELANCAR_FAILURE_LOAD:
                .couldNotLoad(state.url, reason: new.failure_reason.map { String(cString: $0) } ?? "")
            case SELANCAR_FAILURE_WARNING:
                .stopped(state.url, PageWarning(Self.kind(new.warning), canOpen: new.can_open_anyway))
            case SELANCAR_FAILURE_CRASH: .crashed
            default: nil
            }
        state.isAsleep = new.is_asleep
        state.memorySaved = new.memory_saved
        state.isPlaying = new.is_playing
        state.usesCamera = new.uses_camera
        state.usesMicrophone = new.uses_microphone
        state.sharesScreen = new.shares_screen
        state.isHanging = new.is_hanging
        state.answer = SiteAnswer(
            status: Int(new.http_status), retryAfter: new.retry_after > 0 ? Double(new.retry_after) : nil,
            refusedParts: Int(new.refused))
        state.wantsProtection = new.wants_protection
        state.needsProtection = new.needs_protection
        // Another page is there now.
        if new.held == 0 { state.held = [] }
        shownZoom = new.zoom
        ground = new.has_ground ? NSColor(argb: new.ground) : nil
        delegate?.pageDidChange(self)
    }

    private static func kind(_ warning: SelancarWarning) -> PageWarning.Kind {
        switch warning {
        case SELANCAR_WARNING_PHISHING: .phishing
        case SELANCAR_WARNING_HARMFUL: .harmful
        case SELANCAR_WARNING_BILLING: .billing
        case SELANCAR_WARNING_LOOKALIKE: .lookalike
        case SELANCAR_WARNING_NOT_ENCRYPTED: .notEncrypted
        case SELANCAR_WARNING_CLOCK: .clock
        case SELANCAR_WARNING_SIGN_IN_TO_NETWORK: .networkSignIn
        default: .notPrivate
        }
    }

    func iconChanged(_ image: CGImage?, url: String?) {
        state.faviconURL = url.flatMap { URL(string: $0) }
        state.favicon = image.map {
            // As the site made it, also a wide one.
            let scale = 16 / CGFloat(max($0.width, $0.height, 1))
            return NSImage(cgImage: $0, size: NSSize(width: CGFloat($0.width) * scale, height: CGFloat($0.height) * scale))
        }
        delegate?.pageDidChange(self)
    }

    // MARK: Actions

    func load(_ url: URL) {
        state.url = url
        state.failure = nil
        delegate?.pageDidChange(self)
        if id == 0 {
            firstURL = url.absoluteString
            engine.open(self)
        } else {
            bridge.page_load(id, url.absoluteString)
        }
    }

    func show(html: String, as url: URL) {
        state.url = url
        state.failure = nil
        if id == 0 {
            firstURL = "about:blank"
            waiting = (html, url)
            engine.open(self)
        } else {
            bridge.page_show(id, html, url.absoluteString)
        }
    }

    func goBack() { bridge.page_back(id) }
    func goForward() { bridge.page_forward(id) }
    func reload() { bridge.page_reload(id) }
    func openAnyway() { bridge.page_open_anyway(id) }
    func stopLoading() { bridge.page_stop(id) }
    func waitLonger() { bridge.page_wait(id) }
    func end() { bridge.page_end(id) }
    func showSource() { bridge.page_source(id) }
    func focus() { bridge.page_focus(id) }
    func close() { engine.close(self) }

    func sleep() async -> String? {
        do {
            _ = try await answer { bridge.page_sleep(id, $0, $1) }
            // The page says so itself in the next frame. Who asked should not have to wait for that.
            state.isAsleep = true
            return nil
        } catch {
            return error.reason
        }
    }

    func activity() async -> PageActivity {
        var activity = PageActivity()
        bridge.page_activity(id, &activity.isPlayingMedia, &activity.isCapturing, &activity.hasUnsentText)
        return activity
    }

    func snapshot() async -> CGImage? {
        guard id != 0 else { return nil }
        return await withCheckedContinuation { (waiting: CheckedContinuation<CGImage?, Never>) in
            bridge.page_snapshot(
                id, { Box<CheckedContinuation<CGImage?, Never>>.take($0).resume(returning: $1?.pointee.image) },
                Box.hand(over: waiting))
        }
    }

    func didRenderCurrentSize() async {
        guard id != 0 else { return }
        await withCheckedContinuation { (waiting: CheckedContinuation<Void, Never>) in
            bridge.page_did_render(
                id, { Box<CheckedContinuation<Void, Never>>.take($0).resume() }, Box.hand(over: waiting))
        }
    }
}

/// Find, zoom, print, and coming back to the same place.
extension ChromiumPage {
    var zoom: Double {
        get { shownZoom }
        set {
            guard shownZoom != newValue else { return }
            shownZoom = newValue
            bridge.page_zoom(id, newValue)
        }
    }

    func find(_ text: String, forward: Bool) async -> FindResult {
        guard id != 0, !text.isEmpty else { return FindResult(isFound: false) }
        typealias Waiting = CheckedContinuation<FindResult, Never>
        return await withCheckedContinuation { (waiting: Waiting) in
            bridge.page_find(
                id, text, forward,
                { context, current, count in
                    Box<Waiting>.take(context).resume(
                        returning: FindResult(
                            isFound: count > 0, count: Int(count), current: current > 0 ? Int(current) : nil))
                }, Box.hand(over: waiting))
        }
    }

    func endFind() { bridge.page_find_stop(id) }
    func printPage() { bridge.page_print(id) }

    /// Before what Chromium gives, so that nobody mistakes it for the state of another engine.
    private static let mark = Data("Selancar Chromium 1\n".utf8)

    func savedState() -> Data? {
        let state = Box<Data?>(nil)
        withExtendedLifetime(state) {
            bridge.page_state(
                id,
                { context, bytes, count in
                    guard let bytes else { return }
                    Box<Data?>.from(context).value = Data(bytes: bytes, count: count)
                }, Unmanaged.passUnretained(state).toOpaque())
        }
        return state.value.map { Self.mark + $0 }
    }

    func restore(_ state: Data, url: URL) {
        if id == 0, state.starts(with: Self.mark) { firstState = Data(state.dropFirst(Self.mark.count)) }
        load(url)
    }

    var process: Int32? {
        guard id != 0, !state.isAsleep else { return nil }
        let process = bridge.page_process(id)
        return process > 0 ? process : nil
    }

    func wholePicture() async -> CGImage? {
        guard id != 0, let text = try? await answer({ bridge.page_whole_picture(id, $0, $1) }),
            let data = Data(base64Encoded: text), let file = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(file, 0, nil)
    }

    func blockedCount() -> Int? { Int(bridge.page_blocked(id)) }

    func memoryUse() -> Int? {
        let bytes = bridge.page_memory(id)
        return bytes > 0 ? Int(bytes) : nil
    }
}

extension ChromiumPage: @MainActor PageControl {
    func type(_ text: String) async throws { _ = try await answer { bridge.page_type(id, text, $0, $1) } }
    func read() async throws -> String { try await answer { bridge.page_read(id, $0, $1) } }
    func scroll(by offset: CGVector) async throws {
        _ = try await answer { bridge.page_scroll(id, offset.dx, offset.dy, $0, $1) }
    }
    func click(element: Int) async throws { _ = try await answer { bridge.page_click(id, Int32(element), $0, $1) } }
}

extension NSColor {
    fileprivate convenience init(argb: UInt32) {
        func part(_ shift: UInt32) -> CGFloat { CGFloat(argb >> shift & 0xFF) / 255 }
        self.init(srgbRed: part(16), green: part(8), blue: part(0), alpha: part(24))
    }
}
