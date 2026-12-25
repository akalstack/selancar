import AppKit
import Darwin
import SelancarEngine
import WebKit

/// Zoom, find, print and sleeping.
extension WebKitPage {
    var zoom: Double {
        get { webView.pageZoom }
        set { if webView.pageZoom != newValue { webView.pageZoom = newValue } }
    }

    func find(_ text: String, forward: Bool) async -> FindResult {
        guard !text.isEmpty else { return FindResult(isFound: false) }
        let configuration = WKFindConfiguration()
        configuration.backwards = !forward
        configuration.wraps = true
        guard let result = try? await webView.find(text, configuration: configuration), result.matchFound else {
            return FindResult(isFound: false, count: 0)
        }
        // WebKit only says yes or no. Chromium counts by itself.
        let script = """
            const page = document.body.innerText.toLowerCase(), wanted = text.toLowerCase();
            let count = 0;
            for (let at = page.indexOf(wanted); at >= 0 && count < 1000; at = page.indexOf(wanted, at + wanted.length)) count++;
            return count;
            """
        let count =
            try? await webView.callAsyncJavaScript(script, arguments: ["text": text], contentWorld: .defaultClient) as? Int
        // Text in frames and fields is found, but not counted.
        return FindResult(isFound: true, count: count.map { max($0, 1) })
    }

    func endFind() { webView.evaluateJavaScript("getSelection()?.removeAllRanges()", completionHandler: nil) }

    func printPage() {
        guard let window = webView.window else { return }
        let operation = webView.printOperation(with: .shared)
        // Without a size of its own the first page stays empty.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    func savedState() -> Data? { webView.url == nil ? nil : webView.interactionState as? Data }

    func restore(_ state: Data, url: URL) {
        begin(url)
        webView.interactionState = state
        // A state of another version is ignored by WebKit, and then nothing would load.
        if webView.url == nil { load(url) }
    }

    var process: Int32? {
        // WebKit gives the number of its process only under this name. Chromium has a call for it.
        let name = "_webProcessIdentifier"
        guard webView.responds(to: Selector((name))), let process = webView.value(forKey: name) as? Int32, process > 0 else {
            return nil
        }
        return process
    }

    func wholePicture() async -> CGImage? {
        guard let data = try? await webView.pdf(), let document = CGPDFDocument(CGDataProvider(data: data as CFData)!),
            let page = document.page(at: 1)
        else { return nil }
        let size = page.getBoxRect(.mediaBox).size,
            scale = min(webView.window?.backingScaleFactor ?? 2, 16000 / max(1, size.height))
        guard
            let paper = CGContext(
                data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        paper.setFillColor(.white)
        paper.fill(CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
        paper.scaleBy(x: scale, y: scale)
        paper.drawPDFPage(page)
        return paper.makeImage()
    }

    func memoryUse() -> Int? {
        guard let process else { return nil }
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(process, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Int(usage.ri_phys_footprint) : nil
    }
}

final class WebKitDownload: NSObject, PageDownload, WKDownloadDelegate {
    private let download: WKDownload
    let source: URL?
    weak var delegate: (any PageDownloadDelegate)?
    private var clock: Task<Void, Never>?
    private var place: URL?
    /// Nobody else holds it while the file is on its way.
    private var me: WebKitDownload?

    init(_ download: WKDownload) {
        self.download = download
        source = download.originalRequest?.url
        super.init()
        me = self
        download.delegate = self
    }

    func cancel() {
        download.cancel { _ in }
        end(say("Stopped"))
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        place = await delegate?.download(self, placeFor: suggestedFilename)
        if place == nil { end(say("Stopped")) } else { watch() }
        return place
    }

    /// A few times a second is enough for a ring that fills up.
    private func watch() {
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.report()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func report() {
        let progress = download.progress
        let total = progress.totalUnitCount
        delegate?.download(self, didReceive: progress.completedUnitCount, of: total > 0 ? total : nil)
    }

    func downloadDidFinish(_ download: WKDownload) {
        report()
        // macOS checks files with this mark before it opens them for the first time.
        if var place {
            var values = URLResourceValues()
            values.quarantineProperties = [
                kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
                kLSQuarantineAgentNameKey as String: "Selancar",
            ]
            try? place.setResourceValues(values)
        }
        end(nil)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        end(error.localizedDescription)
    }

    private func end(_ problem: String?) {
        guard me != nil else { return }
        clock?.cancel()
        delegate?.downloadDidEnd(self, problem: problem)
        me = nil
    }
}

/// Name and password for a site that asks before it sends a page.
enum SignInSheet {
    static func ask(site: String, isRepeated: Bool, in window: NSWindow) async -> (name: String, password: String)? {
        let name = NSTextField(), password = NSSecureTextField()
        name.placeholderString = say("Name")
        password.placeholderString = say("Password")
        let fields = NSStackView(views: [name, password])
        fields.orientation = .vertical
        fields.frame = CGRect(x: 0, y: 0, width: 260, height: 56)
        for field in [name, password] { field.widthAnchor.constraint(equalToConstant: 260).isActive = true }
        let alert = NSAlert()
        alert.messageText = say("Sign in to \(site)")
        alert.informativeText =
            isRepeated ? say("That name or password was not right.") : say("The site asks for a name and a password.")
        alert.addButton(withTitle: say("Sign In"))
        alert.addButton(withTitle: say("Cancel"))
        alert.accessoryView = fields
        alert.window.initialFirstResponder = name
        name.nextKeyView = password
        guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return nil }
        return (name.stringValue, password.stringValue)
    }
}
