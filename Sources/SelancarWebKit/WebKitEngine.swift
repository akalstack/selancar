import AppKit
import SelancarEngine
import WebKit

/// The temporary engine for Stage 0A. Nothing is kept after the app quits.
public final class WebKitEngine: BrowserEngine {
    private let configuration: WKWebViewConfiguration

    public init() {
        configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.isElementFullscreenEnabled = true
        // Without a browser name some sites send a reduced page.
        configuration.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        IconWatch.install(in: configuration.userContentController)
    }

    public func makePage() -> any PageEngine { WebKitPage(configuration: configuration) }
}

final class WebKitPage: NSObject, PageEngine {
    fileprivate let webView: PageWebView
    private var observations: [NSKeyValueObservation] = []
    private var faviconTask: Task<Void, Never>?
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?
    weak var linkCatcher: (any PageLinkCatcher)?
    weak var guardian: (any PageGuardian)?
    private(set) var documentURL: URL?

    var view: NSView { webView }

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

    func load(_ url: URL) {
        change {
            $0.url = url; $0.failure = nil
        }
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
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

    func didRenderCurrentSize() async {
        // With afterScreenUpdates the snapshot arrives once the new layout is drawn.
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        _ = try? await webView.takeSnapshot(configuration: configuration)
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
            [...document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"]')].map(l => l.href)
            """
        let links = (try? await webView.evaluateJavaScript(script)) as? [String] ?? []
        for link in links.prefix(3) where link.hasPrefix("data:") {
            if let image = Self.inlineImage(link) { return (image, nil) }
        }
        var candidates = links.prefix(3).compactMap(URL.init(string:))
        if let page = webView.url, page.scheme?.hasPrefix("http") == true,
            let fallback = URL(string: "/favicon.ico", relativeTo: page)
        {
            candidates.append(fallback.absoluteURL)
        }
        for url in candidates where ["http", "https"].contains(url.scheme) {
            guard !Task.isCancelled else { return nil }
            guard let (data, response) = try? await URLSession.favicons.data(from: url),
                (response as? HTTPURLResponse)?.statusCode ?? 200 == 200,
                let image = NSImage(data: data), image.isValid, image.size.width > 0
            else { continue }
            return (image, url)
        }
        return nil
    }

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
private final class PageWebView: WKWebView {
    weak var page: WebKitPage?
    private var isCaught = false

    private func catches(_ sender: any NSDraggingInfo) -> Bool {
        guard let page, let catcher = page.linkCatcher,
            let url = NSURL(from: sender.draggingPasteboard) as URL?, ["http", "https"].contains(url.scheme)
        else { return false }
        return catcher.holdLink(url, over: page, at: sender.draggingLocation)
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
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

extension WKContentWorld {
    /// Apart from the page and from other parts of Selancar that look at pages.
    fileprivate static let selancar = WKContentWorld.world(name: "selancar")
}

extension URLSession {
    fileprivate static let favicons: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()
}

extension WebKitPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        change { $0.failure = nil }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        documentURL = webView.url
        change {
            $0.favicon = nil
            $0.faviconURL = nil
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadFavicon()
        IconWatch.start(on: webView)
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

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let opensTab =
            action.navigationType == .linkActivated
            && (!action.modifierFlags.isDisjoint(with: [.command, .option]) || action.buttonNumber == 4)
        guard opensTab, let url = action.request.url else { return await guarded(action) ? .allow : .cancel }
        let page = WebKitPage(configuration: webView.configuration)
        page.guardian = guardian
        let placement: LinkPlacement =
            if action.modifierFlags.contains(.command) || action.buttonNumber == 4 {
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

    func webView(_ webView: WKWebView, decidePolicyFor answer: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard let guardian, let url = answer.response.url else { return .allow }
        let header = (answer.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        guard !answer.canShowMIMEType || header.lowercased().hasPrefix("attachment") else { return .allow }
        let name = answer.response.suggestedFilename ?? url.lastPathComponent
        return await guardian.page(self, mayDownload: url, name: name) ? .allow : .cancel
    }
}

extension WebKitPage: WKUIDelegate {
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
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
        _ = await ask(message, frame: frame, buttons: ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo)
        async -> Bool
    {
        if let answer = await guardian?.page(self, asks: message) { return answer }
        return await ask(message, frame: frame, buttons: ["OK", "Cancel"]) == .alertFirstButtonReturn
    }

    private func ask(_ message: String, frame: WKFrameInfo, buttons: [String]) async -> NSApplication.ModalResponse {
        guard let window = webView.window else { return .cancel }
        let alert = NSAlert()
        alert.messageText = "\(frame.securityOrigin.host) says"
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        return await alert.beginSheetModal(for: window)
    }
}
