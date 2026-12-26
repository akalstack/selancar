import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine

extension BrowserHands {
    /// Loads a page that nobody sees, takes its text and throws it away. No AI is asked, and nothing is pressed.
    func look(at address: String) async throws -> PageLook {
        guard host.hasRoutines, let url = URL(string: address), ["https", "http"].contains(url.scheme) else {
            throw BrowserError.NotPossible(reason: say("This page cannot be looked at."))
        }
        let front = host.front
        guard let engine = front?.space.engine ?? host.space?().engine else {
            throw BrowserError.NotPossible(reason: say("This page cannot be looked at."))
        }
        try await keepPace(.page, on: url) { try Task.checkCancellation() }
        let page = HiddenPage(engine.makePage(), in: front?.stage?.backstage)
        defer { page.close() }
        return try await page.text(of: url)
    }
}

/// A page without a tab. It may not open windows, ask, load files or go to another site by itself.
private final class HiddenPage: PageEngineDelegate, PageGuardian {
    private let engine: any PageEngine
    private var hasArrived = false

    init(_ engine: any PageEngine, in place: NSView?) {
        self.engine = engine
        engine.delegate = self
        (engine as? any PageActions)?.guardian = self
        // A page needs a size to work normally. It lies behind a window, when there is one.
        engine.view.autoresizingMask = []
        engine.view.isHidden = false
        place?.addSubview(engine.view)
        engine.view.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
    }

    func close() {
        engine.delegate = nil
        engine.view.removeFromSuperview()
        engine.close()
    }

    func text(of url: URL) async throws -> PageLook {
        guard let page = engine as? any PageActions else {
            throw BrowserError.NotPossible(reason: say("Pages cannot be read yet."))
        }
        engine.load(url)
        // The engine says that it is loading a moment later, and on a busy Mac much later. Until then the empty page it began
        // with is there, which must not be taken for this one.
        func isThere() -> Bool { page.documentURL.map { $0.scheme != "about" } ?? false }
        try await Task.sleep(for: .milliseconds(80))
        let start = ContinuousClock.now
        while engine.state.isLoading || !isThere() {
            try check()
            let time = ContinuousClock.now - start
            if isThere(), time > .seconds(10) { break }
            if time > .seconds(25) { throw BrowserError.CouldNotLoad(reason: say("It took too long.")) }
            try await Task.sleep(for: .milliseconds(100))
        }
        try check()
        hasArrived = true
        _ = try? await page.run(PageScript.settle, ["quiet": 400, "limit": 4000])
        guard let json = try? await page.run(PageScript.read, [:]) else {
            throw BrowserError.CouldNotLoad(reason: say("It could not be read."))
        }
        let said = try await PageReader.page(json)
        if let paper = try await PaperReader.read(engine) {
            return PageLook(url: said.url, text: await Self.lines(of: await PaperReader.parts(paper)))
        }
        return PageLook(url: said.url, text: await Self.lines(of: said.parts))
    }

    private func check() throws {
        try Task.checkCancellation()
        switch engine.state.failure {
        case .couldNotLoad(_, let reason): throw BrowserError.CouldNotLoad(reason: reason)
        case .stopped: throw BrowserError.CouldNotLoad(reason: PageWarning.forAI)
        case .crashed: throw BrowserError.CouldNotLoad(reason: say("The page stopped working."))
        case nil: break
        }
    }

    @concurrent nonisolated private static func lines(of parts: [PagePart]) async -> String {
        parts.compactMap { part in
            switch part {
            case .heading(_, let text), .text(let text): text
            // What a link says is often the news. What stands in a field is the person's.
            case .element(let facts, _): facts.role == .link ? facts.label : nil
            }
        }
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: What the page wants

    func page(_ page: any PageEngine, mayOpen url: URL) async -> Bool {
        guard hasArrived, let now = (page as? any PageActions)?.documentURL else { return true }
        return url.scheme == "about" || now.isSameSite(as: url)
    }
    func page(_ page: any PageEngine, mayDownload url: URL, name: String) async -> Bool { false }
    func page(_ page: any PageEngine, asks question: String) async -> Bool? { false }
    func page(_ page: any PageEngine, says message: String) -> Bool { true }

    func pageDidChange(_ page: any PageEngine) {}
    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement) { newPage.close() }
    func page(_ page: any PageEngine, opensApart url: URL) -> Bool { false }
    func pageDidClose(_ page: any PageEngine) {}
    func menuForSelection(in page: any PageEngine) -> [NSMenuItem] { [] }
    func page(_ page: any PageEngine, asksFor permissions: [PagePermission], site: URL) async -> Bool? { nil }
    func page(_ page: any PageEngine, didStart download: any PageDownload) { download.cancel() }
    func pageDidActivate(_ page: any PageEngine) {}
    func page(_ page: any PageEngine, didMoveTo index: Int, isPinned: Bool) {}
}
