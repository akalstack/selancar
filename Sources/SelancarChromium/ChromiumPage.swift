import AppKit
import CSelancarBridge
import SelancarEngine

/// A tab in Chromium. Before its first address, and after it closed, there is only an empty view.
final class ChromiumPage: PageEngine {
    let view: NSView
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    /// Not asked yet: Chromium keeps the drag of a link to itself.
    weak var linkCatcher: (any PageLinkCatcher)?

    private(set) var id: SelancarPageID = 0
    var isControlled = false { didSet { control() } }
    weak var guardian: (any PageGuardian)? { didSet { control() } }
    private(set) var documentURL: URL?
    private(set) var previousURL: URL?
    /// Somebody other than the person works in it, so it runs at full speed also when it is not in view.
    var isInUse: Bool { isControlled || guardian != nil }
    let engine: ChromiumEngine
    var bridge: SelancarEngine { engine.bridge }

    /// Until Chromium has made the page.
    var firstURL: String?

    init(engine: ChromiumEngine, size: CGSize) {
        self.engine = engine
        view = NSView(frame: CGRect(origin: .zero, size: size))
        view.clipsToBounds = true
    }

    /// The one its tab is in.
    var window: SelancarWindowID = 0

    func attach(_ id: SelancarPageID, in window: SelancarWindowID) {
        self.id = id
        self.window = window
        if isInUse { control() }
        guard let pointer = bridge.page_view(id) else { return }
        let page = Unmanaged<NSView>.fromOpaque(pointer).takeUnretainedValue()
        page.frame = view.bounds
        page.autoresizingMask = [.width, .height]
        view.addSubview(page)
    }

    func detach() {
        id = 0
        view.subviews.forEach { $0.removeFromSuperview() }
    }

    func couldNotOpen() {
        state.failure = .couldNotLoad(state.url, reason: "The data of this profile could not be opened.")
        delegate?.pageDidChange(self)
    }

    private func control() {
        bridge.page_control(id, isInUse)
        bridge.page_guard(id, guardian != nil)
    }

    // MARK: Changes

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
            case SELANCAR_FAILURE_CRASH: .crashed
            default: nil
            }
        state.isAsleep = new.is_asleep
        state.memorySaved = new.memory_saved
        delegate?.pageDidChange(self)
    }

    func iconChanged(_ image: CGImage?, url: String?) {
        state.faviconURL = url.flatMap { URL(string: $0) }
        state.favicon = image.map { NSImage(cgImage: $0, size: NSSize(width: 16, height: 16)) }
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

    func goBack() { bridge.page_back(id) }
    func goForward() { bridge.page_forward(id) }
    func reload() { bridge.page_reload(id) }
    func stopLoading() { bridge.page_stop(id) }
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

/// What the shell can ask of WebKit and the bridge cannot do yet.
extension ChromiumPage {
    var zoom: Double {
        get { 1 }
        set {}
    }
    /// Always heard, until the bridge can do it. See docs/DEFERRED.md.
    var isMuted: Bool {
        get { false }
        set {}
    }
    func find(_ text: String, forward: Bool) async -> FindResult { FindResult(isFound: false) }
    func endFind() {}
    func printPage() {}
    /// Without it a tab comes back at its address, with no history.
    func savedState() -> Data? { nil }
    func restore(_ state: Data, url: URL) { load(url) }
    func memoryUse() -> Int? { nil }
}

extension ChromiumPage: PageControl {
    func type(_ text: String) async throws { _ = try await answer { bridge.page_type(id, text, $0, $1) } }
    func read() async throws -> String { try await answer { bridge.page_read(id, $0, $1) } }
    func scroll(by offset: CGVector) async throws {
        _ = try await answer { bridge.page_scroll(id, offset.dx, offset.dy, $0, $1) }
    }
    func click(element: Int) async throws { _ = try await answer { bridge.page_click(id, Int32(element), $0, $1) } }
}
