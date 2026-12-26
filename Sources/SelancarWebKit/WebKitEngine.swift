import AppKit
import Network
import SelancarEngine
import WebKit

/// The temporary engine, until Chromium is ready.
public final class WebKitEngine: BrowserEngine {
    public enum Storage {
        /// Only in memory, and gone with the last page.
        case memory
        /// Kept by macOS under this number, apart from every other.
        case profile(UUID)
    }

    private let configuration: WKWebViewConfiguration
    private var data: WKWebsiteDataStore { configuration.websiteDataStore }

    /// What the private windows of a profile share, for as long as one of them is open.
    private final class PrivateData {
        let store = WKWebsiteDataStore.nonPersistent()
        var windows: Set<ObjectIdentifier> = []
        var isGone = false
    }
    /// Of the private windows that belong to this engine.
    private var privateData: PrivateData?
    /// Of the private window this engine is for.
    private var shared: PrivateData?

    public convenience init(_ storage: Storage = .memory) {
        switch storage {
        case .memory: self.init(keepingIn: .nonPersistent())
        case .profile(let id): self.init(keepingIn: WKWebsiteDataStore(forIdentifier: id))
        }
    }

    /// Video calls have no way through a proxy here, and would show the address of the Mac looking for one. So they are off.
    private func setCalls(_ isOn: Bool) {
        let preferences = configuration.preferences
        if preferences.responds(to: NSSelectorFromString("_setPeerConnectionEnabled:")) {
            preferences.setValue(isOn, forKey: "peerConnectionEnabled")
        }
    }

    public func text(of url: URL, limit: Int) async -> Data? {
        let session = URLSession.favicons(through: data.proxyConfigurations)
        defer { session.finishTasksAndInvalidate() }
        guard let (bytes, response) = try? await session.bytes(from: url, delegate: NoOtherAddress()),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        var text = Data()
        do {
            for try await byte in bytes {
                guard text.count < limit else { return nil }
                text.append(byte)
            }
        } catch { return nil }
        return text
    }

    public func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void) {
        data.proxyConfigurations = proxy.map { [$0.configuration] } ?? []
        setCalls(proxy == nil)
        done()
    }

    public func privateSibling() -> (any BrowserEngine)? {
        let shared = privateData.flatMap { $0.isGone ? nil : $0 } ?? PrivateData()
        privateData = shared
        let engine = WebKitEngine(keepingIn: shared.store)
        engine.shared = shared
        return engine
    }

    public func attach(to window: NSWindow) { shared?.windows.insert(ObjectIdentifier(window)) }

    /// Gone with the last window, also when something still holds on to it.
    public func detach(from window: NSWindow) {
        guard let shared, shared.windows.remove(ObjectIdentifier(window)) != nil, shared.windows.isEmpty else { return }
        shared.isGone = true
        Task { await shared.store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) }
    }

    private init(keepingIn data: WKWebsiteDataStore) {
        configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = data
        configuration.preferences.isElementFullscreenEnabled = true
        // The encrypted way first, and the other one only when there is none.
        if #available(macOS 15.2, *) {
            configuration.defaultWebpagePreferences.preferredHTTPSNavigationPolicy = .automaticFallbackToHTTP
        }
        // Without a browser name some sites send a reduced page.
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        TroubleWatch.install(in: configuration.userContentController)
        IconWatch.install(in: configuration.userContentController)
        if !Self.mayUsePasskeys { configuration.userContentController.addUserScript(Self.noPasskeys) }
    }

    /// Apple gives this permission to browsers, and it is part of the app's signature.
    private static let mayUsePasskeys: Bool = {
        guard let me = SecTaskCreateFromSelf(nil) else { return false }
        let name = "com.apple.developer.web-browser.public-key-credential" as CFString
        return SecTaskCopyValueForEntitlement(me, name, nil) as? Bool == true
    }()

    /// Without Apple's permission for browsers a passkey never works here. A site that finds none offers the password
    /// instead of a question that fails. WebKit has nothing else behind `navigator.credentials`.
    private static let noPasskeys = WKUserScript(
        source: """
            for (const name of ['PublicKeyCredential', 'AuthenticatorResponse', 'AuthenticatorAssertionResponse',
              'AuthenticatorAttestationResponse', 'CredentialsContainer']) delete globalThis[name];
            delete Navigator.prototype.credentials;
            """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

    public var abilities: Set<EngineAbility> { Self.mayUsePasskeys ? [.askAI, .passkeys] : [.askAI] }

    public func makePage() -> any PageEngine { WebKitPage(configuration: configuration) }

    public func clearData(since time: Date?) async {
        await data.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: time ?? .distantPast)
    }

    public func clearData(ofSite site: String) async {
        await data.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records(ofSite: site))
    }

    public func reach(ofSite site: String) async -> String? {
        await records(ofSite: site).map(\.displayName).min { $0.count < $1.count }
    }

    /// WebKit names a record after the main part of a site: "example.com" for "mail.example.com".
    private func records(ofSite site: String) async -> [WKWebsiteDataRecord] {
        await data.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()).filter {
            site == $0.displayName || site.hasSuffix("." + $0.displayName)
        }
    }

    /// For a profile that was removed. Its pages have to be closed.
    public static func removeProfile(_ id: UUID) async { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
}

final class WebKitPage: NSObject, @MainActor ReaderPage {
    let webView: PageWebView
    /// What this page asked. They end when another one comes.
    private var questions: [Task<Bool?, Never>] = []
    private var observations: [NSKeyValueObservation] = []
    private var faviconTask: Task<Void, Never>?
    private var hasThemedIcons = false
    private(set) var state = PageState()
    /// Something of a site was shown. A page that never was is closed when it turns out to be a download.
    private var hasContent = false
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?
    weak var guardian: (any PageGuardian)?
    private(set) var documentURL: URL?
    /// What the site answered. WebKit does not tell the page.
    private var status = 200

    var view: NSView { webView }
    var playsProtected: Bool { true }
    /// The person chose another place for a link in its menu.
    fileprivate var nextLinkOpens: ((URL) -> Void)?

    init(configuration: WKWebViewConfiguration) {
        webView = PageWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.page = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observe(\.url) { [weak self] state, view in
            state.url = view.url ?? state.url
            // A page that changes its own address stays the same document.
            if !view.isLoading { self?.documentURL = view.url }
        }
        observe(\.title) { $0.title = $1.title ?? "" }
        observe(\.isLoading) { $0.isLoading = $1.isLoading }
        observe(\.estimatedProgress) { $0.progress = $1.estimatedProgress }
        observe(\.canGoBack) { $0.canGoBack = $1.canGoBack }
        observe(\.canGoForward) { $0.canGoForward = $1.canGoForward }
    }

    private func observe<Value>(
        _ keyPath: KeyPath<WKWebView, Value>,
        apply: @escaping @MainActor (inout PageState, WKWebView) -> Void
    ) {
        // WebKit changes these on the main thread.
        observations.append(
            (webView as WKWebView).observe(keyPath) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.change { apply(&$0, self.webView) }
                }
            })
    }

    private func change(_ body: (inout PageState) -> Void) {
        body(&state)
        delegate?.pageDidChange(self)
    }

    /// Shown until the site answers.
    func begin(_ url: URL) {
        change {
            $0.url = url; $0.failure = nil
        }
    }

    func load(_ url: URL) {
        begin(url)
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    func show(html: String, as url: URL) {
        begin(url)
        webView.loadHTMLString(html, baseURL: url)
    }

    /// WebKit has no public way that also holds for sounds a script makes. This is the one Safari uses. Without it the page is
    /// heard, and says so.
    var isMuted = false {
        didSet {
            guard isMuted != oldValue else { return }
            let selector = NSSelectorFromString("_setPageMuted:")
            guard webView.responds(to: selector), let method = webView.method(for: selector) else { return isMuted = false }
            typealias Mute = @convention(c) (NSObject, Selector, UInt) -> Void
            unsafeBitCast(method, to: Mute.self)(webView, selector, isMuted ? 1 : 0)
        }
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func stopLoading() { webView.stopLoading() }

    func reload() {
        // After a failed first load WebKit has nothing to reload.
        if state.failure != nil, let url = state.url { load(url) } else { webView.reload() }
    }

    func snapshot() async -> CGImage? {
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        let image = try? await webView.takeSnapshot(configuration: configuration)
        return image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    func topEdge() async -> CGImage? {
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        configuration.rect = CGRect(x: 0, y: 0, width: webView.bounds.width, height: min(16, webView.bounds.height))
        guard !configuration.rect.isEmpty else { return nil }
        let image = try? await webView.takeSnapshot(configuration: configuration)
        return image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    var ground: NSColor? { webView.underPageBackgroundColor }

    func didRenderCurrentSize() async {
        // With afterScreenUpdates the snapshot arrives once the new layout is drawn.
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        _ = try? await webView.takeSnapshot(configuration: configuration)
        // What is drawn is on the screen a little later. Until then it still shows the page as it was.
        let shown = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        guard webView.responds(to: shown) else { return }
        await withCheckedContinuation { (waiting: CheckedContinuation<Void, Never>) in
            let end: @convention(block) () -> Void = { waiting.resume() }
            webView.perform(shown, with: end)
        }
    }

    func close() {
        faviconTask?.cancel()
        observations = []
        webView.stopLoading()
        webView.removeFromSuperview()
    }

    func activity() async -> PageActivity {
        var activity = PageActivity()
        activity.isPlayingMedia = await webView.requestMediaPlaybackState() == .playing
        activity.isCapturing = webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none
        // Text that was changed since the page loaded, and an editor that is in use.
        let script = """
            const kinds = ['text', 'search', 'email', 'url', 'tel', 'number', 'textarea'];
            const typed = [...document.querySelectorAll('input, textarea')]
              .some(e => kinds.includes(e.type) && e.value.trim() !== '' && e.value !== e.defaultValue);
            const editor = document.activeElement;
            return typed || !!(editor && editor.isContentEditable && editor.innerText.trim() !== '');
            """
        let hasText = try? await webView.callAsyncJavaScript(script, contentWorld: .defaultClient)
        activity.hasUnsentText = hasText as? Bool ?? false
        return activity
    }

    /// - Parameter delay: A site that changes its icon often is asked only once in a while.
    fileprivate func loadFavicon(after delay: Duration = .zero) {
        faviconTask?.cancel()
        faviconTask = Task { [weak self] in
            if delay != .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self, let (icon, url) = await self.findFavicon(), !Task.isCancelled else { return }
            self.change {
                $0.favicon = icon
                $0.faviconURL = url
            }
        }
    }

    private func findFavicon() async -> (NSImage, URL?)? {
        let script = """
            [...document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"]')].slice(0, 40).map(l => [
              l.href, l.getAttribute('sizes') || '', l.type || '', l.media ? (matchMedia(l.media).matches ? 'yes' : 'no') : '',
              l.rel.includes('apple') ? 'phone' : ''])
            """
        let found = (try? await webView.evaluateJavaScript(script)) as? [[String]] ?? []
        hasThemedIcons = found.contains { $0.count > 3 && !$0[3].isEmpty }
        let links = IconLink.best(
            found.filter { $0.count == 5 }.map {
                IconLink(
                    address: $0[0], sizes: $0[1], type: $0[2], fits: $0[3].isEmpty ? nil : $0[3] == "yes",
                    isForPhone: !$0[4].isEmpty)
            }
        ).prefix(3).map(\.address)
        var candidates = Array(links)
        if let page = webView.url, page.scheme?.hasPrefix("http") == true,
            let fallback = URL(string: "/favicon.ico", relativeTo: page)
        {
            candidates.append(fallback.absoluteString)
        }
        let icons = URLSession.favicons(through: webView.configuration.websiteDataStore.proxyConfigurations)
        defer { icons.finishTasksAndInvalidate() }
        for link in candidates {
            if link.hasPrefix("data:") {
                if let image = Self.inlineImage(link) { return (image, nil) }
                continue
            }
            guard !Task.isCancelled else { return nil }
            guard let url = URL(string: link), ["http", "https"].contains(url.scheme),
                let (data, response) = try? await icons.data(from: url),
                (response as? HTTPURLResponse)?.statusCode ?? 200 == 200,
                let image = NSImage(data: data), image.isValid, image.size.width > 0
            else { continue }
            return (image, url)
        }
        return nil
    }

    /// The page looks light or dark now, and some sites have an icon for each.
    fileprivate func looksDifferent() { if hasThemedIcons { loadFavicon(after: .milliseconds(200)) } }

    /// Icons written into the page. `URL` changes their text, so they are read directly.
    private static func inlineImage(_ link: String) -> NSImage? {
        guard let comma = link.firstIndex(of: ",") else { return nil }
        let content = String(link[link.index(after: comma)...])
        let data =
            link[..<comma].hasSuffix(";base64")
            ? Data(base64Encoded: content.removingPercentEncoding ?? content)
            : content.removingPercentEncoding.map { Data($0.utf8) }
        return data.flatMap(NSImage.init(data:))
    }
}

/// Offers dragged links to the shell before the page gets them. Everything else goes to the page as usual.
final class PageWebView: WKWebView {
    weak var page: WebKitPage?
    private var isCaught = false

    private func catches(_ sender: any NSDraggingInfo) -> Bool {
        guard let page, let catcher = page.linkCatcher,
            let url = NSURL(from: sender.draggingPasteboard) as URL?, ["http", "https"].contains(url.scheme)
        else { return false }
        return catcher.holdLink(url, over: page, at: sender.draggingLocation)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        page?.looksDifferent()
    }

    /// When the person last pressed something in the page.
    private(set) var lastPress: TimeInterval = 0
    override func mouseDown(with event: NSEvent) {
        lastPress = ProcessInfo.processInfo.systemUptime
        super.mouseDown(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        lastPress = ProcessInfo.processInfo.systemUptime
        super.mouseUp(with: event)
    }
    override func otherMouseUp(with event: NSEvent) {
        lastPress = ProcessInfo.processInfo.systemUptime
        super.otherMouseUp(with: event)
    }
    override func keyDown(with event: NSEvent) {
        lastPress = ProcessInfo.processInfo.systemUptime
        super.keyDown(with: event)
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        if let page,
            let known = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow" })
        {
            // Only WebKit knows the address. It is asked for a new window, and the link goes elsewhere on the way there.
            let original = menu.items[known]
            for place in (page.delegate?.placesForLink(in: page) ?? []).reversed() {
                let item = MenuAction.item(place.title) { [weak page] in
                    page?.nextLinkOpens = place.open
                    if let action = original.action { NSApp.sendAction(action, to: original.target, from: original) }
                }
                menu.insertItem(item, at: known + 1)
            }
        }
        // WebKit offers Copy only when text is selected.
        guard let page, let copy = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" }),
            let items = page.delegate?.menuForSelection(in: page), !items.isEmpty
        else { return }
        for (index, item) in ([NSMenuItem.separator()] + items).enumerated() { menu.insertItem(item, at: copy + 1 + index) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        isCaught = catches(sender)
        return isCaught ? .link : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let wasCaught = isCaught
        isCaught = catches(sender)
        if isCaught {
            if !wasCaught { super.draggingExited(sender) }
            // Whatever the source allows: a link can be copied, a bookmark may only be linked.
            return sender.draggingSourceOperationMask.contains(.copy) ? .copy : .link
        }
        return wasCaught ? super.draggingEntered(sender) : super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isCaught = false
        page?.linkCatcher?.releaseLink()
        super.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isCaught || super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard isCaught else { return super.performDragOperation(sender) }
        isCaught = false
        return page?.linkCatcher?.dropLink() ?? false
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        page?.linkCatcher?.releaseLink()
        super.concludeDragOperation(sender)
    }
}

/// Keeps what goes wrong in a page from its first moment, for whoever asks later what is wrong with it. Nothing of it
/// leaves the page before that.
private enum TroubleWatch {
    static func install(in controller: WKUserContentController) {
        let script = """
            if (!globalThis.selancarTrouble) {
              const kept = globalThis.selancarTrouble = [];
              const add = (kind, what, detail) => { if (kept.length < 30) kept.push({ kind, what: String(what || ''), detail: String(detail || '') }); };
              addEventListener('error', e => {
                if (e.target && e.target !== window) add('file', e.target.src || e.target.href, e.target.tagName.toLowerCase());
                else add('error', e.message, [e.filename, e.lineno].filter(Boolean).join(':'));
              }, true);
              addEventListener('unhandledrejection', e => add('error', e.reason?.message || e.reason, ''));
              addEventListener('securitypolicyviolation', e => add('blocked', e.blockedURI, e.effectiveDirective));
            }
            """
        controller.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .selancar))
    }

    static func note(_ status: Int, on webView: WKWebView) {
        let script = "globalThis.selancarTrouble?.unshift({ kind: 'page', what: location.href, detail: '\(status)' })"
        webView.evaluateJavaScript(script, in: nil, in: .selancar)
    }
}

/// Tells a page when the site changed its icon. Some show unread messages that way.
private final class IconWatch: NSObject, WKScriptMessageHandler {
    private static let name = "selancarIcon"

    static func install(in controller: WKUserContentController) {
        controller.add(IconWatch(), contentWorld: .defaultClient, name: name)
    }

    static func start(on webView: WKWebView) {
        let script = """
            if (window.selancarWatches) return;
            window.selancarWatches = true;
            const icons = () => [...document.querySelectorAll('link[rel~="icon"]')].map(l => l.href).join(' ');
            let last = icons();
            new MutationObserver(() => {
              const now = icons();
              if (now !== last) { last = now; webkit.messageHandlers.\(name).postMessage(''); }
            }).observe(document.head, { childList: true, subtree: true, attributes: true, attributeFilter: ['href'] });
            """
        webView.callAsyncJavaScript(script, in: nil, in: .defaultClient)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        (message.webView as? PageWebView)?.page?.loadFavicon(after: .milliseconds(500))
    }
}

extension WebKitPage: PageActions {
    func run(_ script: String, _ values: [String: any Sendable]) async throws -> String? {
        do {
            return try await webView.callAsyncJavaScript(script, arguments: values, contentWorld: .selancar) as? String
        } catch let error as WKError where error.code == .javaScriptExceptionOccurred {
            throw PageScriptError(message: error.userInfo["WKJavaScriptExceptionMessage"] as? String ?? "")
        }
    }

    var previousURL: URL? { webView.backForwardList.backItem?.url }

    func cookies(for url: URL) async -> [PageCookie] {
        guard let host = url.host()?.lowercased() else { return [] }
        let all = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        return all.filter { cookie in
            let domain = cookie.domain.lowercased().drop { $0 == "." }
            return host == domain || host.hasSuffix("." + domain)
        }
        .map { PageCookie(name: $0.name, isHTTPOnly: $0.isHTTPOnly) }
    }
}

private final class NoOtherAddress: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

extension WKContentWorld {
    /// Apart from the page and from other parts of Selancar that look at pages.
    fileprivate static let selancar = WKContentWorld.world(name: "selancar")
}

extension URLSession {
    /// - Parameter proxies: Of the profile, so its icons take the same way as its pages.
    fileprivate static func favicons(through proxies: [ProxyConfiguration] = []) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.proxyConfigurations = proxies
        // Pages of all sites share this, so nothing may stay in it.
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }
}

extension WebKitPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        change { $0.failure = nil }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        documentURL = webView.url
        hasContent = true
        questions.forEach { $0.cancel() }
        questions = []
        change {
            $0.favicon = nil
            $0.faviconURL = nil
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadFavicon()
        IconWatch.start(on: webView)
        if status >= 400 { TroubleWatch.note(status, on: webView) }
        // A page that comes back without asking the site has no new answer.
        status = 200
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let error = error as NSError
        // Stopping a load, or a new one replacing it, is not a failure. Neither is a download.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", error.code == 102 { return }
        let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        change {
            $0.url = url ?? $0.url
            $0.failure = .couldNotLoad($0.url, reason: error.localizedDescription)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        change { $0.failure = .crashed }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let isFile =
            (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?
            .trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") ?? false
        guard isFile || !response.canShowMIMEType else {
            if response.isForMainFrame {
                let answer = response.response as? HTTPURLResponse
                status = answer?.statusCode ?? 200
                state.answer = SiteAnswer(
                    status: answer?.statusCode ?? 0,
                    retryAfter: answer?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
            }
            return .allow
        }
        // Where AI works, a download is asked for like anything else that leaves the page.
        if let guardian, let url = response.response.url {
            let name = response.response.suggestedFilename ?? url.lastPathComponent
            guard await guardian.page(self, mayDownload: url, name: name) else { return .cancel }
        }
        return .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { start(download) }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        start(download)
    }

    private func start(_ download: WKDownload) {
        delegate?.page(self, didStart: WebKitDownload(download))
        if !hasContent { delegate?.pageDidClose(self) }
    }

    /// Sites that ask for a name and a password before they send anything.
    func webView(_ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (
        URLSession.AuthChallengeDisposition, URLCredential?
    ) {
        let space = challenge.protectionSpace
        let methods = [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest]
        guard methods.contains(space.authenticationMethod), let window = webView.window else {
            return (.performDefaultHandling, nil)
        }
        guard let answer = await SignInSheet.ask(site: space.host, isRepeated: challenge.previousFailureCount > 0, in: window)
        else {
            return (.cancelAuthenticationChallenge, nil)
        }
        return (.useCredential, URLCredential(user: answer.name, password: answer.password, persistence: .forSession))
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return await guarded(action) ? .download : .cancel }
        guard action.navigationType == .linkActivated, let url = action.request.url else {
            return await guarded(action) ? .allow : .cancel
        }
        // A script can click a link too. Then nobody pressed anything just now.
        let isByHand = ProcessInfo.processInfo.systemUptime - self.webView.lastPress < 1.5
        if isByHand, guardian == nil, action.targetFrame?.isMainFrame != false, delegate?.page(self, takesElsewhere: url) == true
        {
            return .cancel
        }
        let hasKey = !action.modifierFlags.isDisjoint(with: [.command, .option]) || action.buttonNumber == 4
        let isApart = !hasKey && action.targetFrame?.isMainFrame == true && delegate?.page(self, opensApart: url) == true
        guard hasKey || isApart else { return await guarded(action) ? .allow : .cancel }
        let page = WebKitPage(configuration: webView.configuration)
        page.guardian = guardian
        let placement: LinkPlacement =
            if isApart {
                .foreground
            } else if action.modifierFlags.contains(.command) || action.buttonNumber == 4 {
                action.modifierFlags.contains(.shift) ? .foreground : .background
            } else {
                .beside
            }
        delegate?.page(self, didOpen: page, placement: placement)
        page.load(url)
        return .cancel
    }

    private func guarded(_ action: WKNavigationAction) async -> Bool {
        guard let guardian, let url = action.request.url else { return true }
        if action.shouldPerformDownload { return await guardian.page(self, mayDownload: url, name: url.lastPathComponent) }
        // A frame inside the page may change by itself. It sees nothing of what AI knows.
        guard action.targetFrame?.isMainFrame != false else { return true }
        return await guardian.page(self, mayOpen: url)
    }
}

extension WebKitPage: WKUIDelegate {
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let open = nextLinkOpens {
            nextLinkOpens = nil
            if let url = action.request.url { open(url) }
            return nil
        }
        // WebKit loads the address into the view returned here.
        let page = WebKitPage(configuration: configuration)
        page.guardian = guardian
        page.change { $0.url = action.request.url }
        delegate?.page(self, didOpen: page, placement: .foreground)
        return page.webView
    }

    func webViewDidClose(_ webView: WKWebView) { delegate?.pageDidClose(self) }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo)
        async
    {
        if guardian?.page(self, says: message) == true { return }
        _ = await ask(message, frame: frame, buttons: [say("OK")])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo)
        async -> Bool
    {
        if let answer = await guardian?.page(self, asks: message) { return answer }
        return await ask(message, frame: frame, buttons: [say("OK"), say("Cancel")]) == .alertFirstButtonReturn
    }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        let field = NSTextField(string: defaultText ?? "")
        field.frame = CGRect(x: 0, y: 0, width: 260, height: 24)
        let answer = await ask(prompt, frame: frame, buttons: [say("OK"), say("Cancel")], field: field)
        return answer == .alertFirstButtonReturn ? field.stringValue : nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo)
        async -> [URL]?
    {
        guard let window = webView.window else { return nil }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }

    // MARK: Permissions

    func webView(
        _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
        type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        let kinds: [PagePermission] =
            switch type {
            case .camera: [.camera]
            case .microphone: [.microphone]
            default: [.camera, .microphone]
            }
        return await decide(kinds, origin)
    }

    // Older versions of Xcode do not know this question.
    #if compiler(>=6.4)
        @available(macOS 27.0, *)
        func webView(
            _ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo
        ) async -> WKPermissionDecision {
            await decide([.location], origin)
        }
    #endif

    private func decide(_ kinds: [PagePermission], _ origin: WKSecurityOrigin) async -> WKPermissionDecision {
        var site = URLComponents()
        site.scheme = origin.protocol
        site.host = origin.host
        site.port = origin.port == 0 ? nil : origin.port
        guard let url = site.url, let delegate else { return .deny }
        let question = Task { await delegate.page(self, asksFor: kinds, site: url) }
        questions.append(question)
        return await question.value == true ? .grant : .deny
    }

    private func ask(_ message: String, frame: WKFrameInfo, buttons: [String], field: NSTextField? = nil) async
        -> NSApplication.ModalResponse
    {
        guard let window = webView.window else { return .cancel }
        let alert = NSAlert()
        alert.messageText = say("\(frame.securityOrigin.host) says")
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.accessoryView = field
        if let field { alert.window.initialFirstResponder = field }
        return await alert.beginSheetModal(for: window)
    }
}
