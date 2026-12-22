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
    }

    public func makePage() -> any PageEngine { WebKitPage(configuration: configuration) }
}

final class WebKitPage: NSObject, PageEngine {
    private let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []
    private var faviconTask: Task<Void, Never>?
    private(set) var state = PageState()
    weak var delegate: (any PageEngineDelegate)?

    var view: NSView { webView }

    init(configuration: WKWebViewConfiguration) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observe(\.url) { $0.url = $1.url ?? $0.url }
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
            webView.observe(keyPath) { [weak self] _, _ in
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

    private func loadFavicon() {
        faviconTask?.cancel()
        faviconTask = Task { [weak self] in
            guard let self, let icon = await self.findFavicon(), !Task.isCancelled else { return }
            self.change { $0.favicon = icon }
        }
    }

    private func findFavicon() async -> NSImage? {
        let script = """
            [...document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"]')].map(l => l.href)
            """
        let links = (try? await webView.evaluateJavaScript(script)) as? [String] ?? []
        for link in links.prefix(3) where link.hasPrefix("data:") {
            if let image = Self.inlineImage(link) { return image }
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
            return image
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

extension WebKitPage: PageActions {
    private static let find = """
        const wanted = text.toLowerCase();
        const found = [...document.querySelectorAll(isLink ? 'a[href]' : 'h1, h2, h3')].find(element =>
          element.textContent.trim().toLowerCase() === wanted && element.getClientRects().length > 0);
        """

    func reveal(_ text: String, isLink: Bool) async -> CGRect? {
        let script =
            Self.find + """
                if (!found) return null;
                const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
                found.scrollIntoView({ block: 'center', behavior: calm ? 'instant' : 'smooth' });
                let last = null;
                for (let i = 0; i < 40; i++) {
                  await new Promise(done => setTimeout(done, 50));
                  const top = found.getBoundingClientRect().top;
                  if (top === last) break;
                  last = top;
                }
                const box = found.getClientRects()[0];
                return [box.left, box.top, box.width, box.height];
                """
        let result = try? await webView.callAsyncJavaScript(
            script, arguments: ["text": text, "isLink": isLink], contentWorld: .defaultClient)
        guard let box = result as? [Double], box.count == 4 else { return nil }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    func clickLink(_ text: String) async -> Bool {
        let result = try? await webView.callAsyncJavaScript(
            Self.find + "if (!found) return false; found.click(); return true;", arguments: ["text": text, "isLink": true],
            contentWorld: .defaultClient)
        return result as? Bool ?? false
    }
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
        change { $0.favicon = nil }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loadFavicon() }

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
            && (action.modifierFlags.contains(.command) || action.buttonNumber == 4)
        guard opensTab, let url = action.request.url else { return .allow }
        let page = WebKitPage(configuration: webView.configuration)
        delegate?.page(self, didOpen: page, inBackground: !action.modifierFlags.contains(.shift))
        page.load(url)
        return .cancel
    }
}

extension WebKitPage: WKUIDelegate {
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // WebKit loads the address into the view returned here.
        let page = WebKitPage(configuration: configuration)
        page.change { $0.url = action.request.url }
        delegate?.page(self, didOpen: page, inBackground: false)
        return page.webView
    }

    func webViewDidClose(_ webView: WKWebView) { delegate?.pageDidClose(self) }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo)
        async
    {
        _ = await ask(message, frame: frame, buttons: ["OK"])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo)
        async -> Bool
    {
        await ask(message, frame: frame, buttons: ["OK", "Cancel"]) == .alertFirstButtonReturn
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
