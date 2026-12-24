import Foundation
import SelancarCore
import SelancarEngine

/// The reader view: the article of a page, in the same tab. The page itself waits behind it and is not loaded again.
extension BrowserStore {
    /// Looks whether a page that is there now is an article. The tabs nobody looks at wait until somebody does.
    func lookForArticle(_ id: TabID, _ page: PageModel) {
        if page.isLoading || page.url != page.lookedAt {
            if page.isArticle == true { page.isArticle = nil }
        }
        guard isInView(id), !page.isLoading, page.failure == nil, let url = page.url, url != page.lookedAt,
            ["https", "http", "file"].contains(url.scheme), page.engine is any PageActions
        else { return }
        page.lookedAt = url
        page.isArticle = nil
        Task {
            // Pages go on building themselves for a moment.
            try? await Task.sleep(for: .milliseconds(500))
            var article = await article(of: page, at: url)
            if article == nil {
                try? await Task.sleep(for: .seconds(2))
                article = await self.article(of: page, at: url)
            }
            guard page.url == url else { return }
            page.isArticle = article != nil
            if article != nil, page.closedReaderOn != url, space.sites.rules.alwaysReads(url), isInView(id),
                models[id]?.page === page, !needsPage(id)
            {
                await openReader(id)
            }
        }
    }

    private func article(of page: PageModel, at url: URL) async -> String? {
        guard page.url == url, page.origin == nil, let actions = page.engine as? any PageActions,
            await (page.engine as? any PaperPage)?.paper(withText: false) == nil,
            (try? await actions.run(ReaderScript.glance, [:])) == "yes",
            let found = try? await actions.run(ReaderScript.take, [:]), !found.isEmpty
        else { return nil }
        return found
    }

    /// Takes the article anew, because the page may have grown since somebody looked.
    /// - Returns: False when there is none.
    @discardableResult
    func openReader(_ id: TabID) async -> Bool {
        guard let model = models[id], let page = model.page, page.origin == nil, !page.isOpeningReader, let url = page.url else {
            return false
        }
        page.isOpeningReader = true
        defer { page.isOpeningReader = false }
        guard let article = await article(of: page, at: url),
            let reader = space.engine.engine(of: page.engine).makePage() as? any ReaderPage & PageActions
        else { return false }
        reader.show(html: ReaderScript.page, as: url)
        let isFilled = await fill(reader, article)
        guard isFilled, models[id] === model, model.page === page, page.url == url else {
            reader.close()
            return false
        }
        reader.guardian = (page.engine as? any PageActions)?.guardian
        change(model, to: PageModel(engine: reader, origin: page))
        return true
    }

    /// The empty page arrives a moment later.
    private func fill(_ reader: any PageActions, _ article: String) async -> Bool {
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(5) {
            if (try? await reader.run(ReaderScript.fill, ["article": article, "look": readerValues])) == "yes" { return true }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return false
    }

    /// - Parameter byHand: The person closed it, so it stays closed on this address.
    func closeReader(_ id: TabID, byHand: Bool = false) {
        guard let model = models[id], let reader = model.page, let origin = reader.origin else { return }
        if byHand { origin.closedReaderOn = origin.url }
        change(model, to: origin, ends: reader.engine)
    }

    /// The reader shows one article and nothing else.
    func readerChanged(_ id: TabID, _ reader: PageModel) {
        guard let origin = reader.origin else { return }
        let state = reader.engine.state
        if state.failure != nil { return closeReader(id, byHand: true) }
        guard let url = state.url, let here = origin.url, url.scheme != "about", url.scheme != "data",
            url.absoluteString.prefix(while: { $0 != "#" }) != here.absoluteString.prefix(while: { $0 != "#" })
        else { return }
        closeReader(id)
        origin.engine.load(url)
    }

    // MARK: How it looks

    private var readerValues: String {
        let values = Preferences.reader.values(space.look.palette)
        return (try? JSONEncoder().encode(values)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// The choice or the theme changed.
    func restyleReaders() {
        let look = readerValues
        for model in models.values where model.page?.origin != nil {
            guard let reader = model.page?.engine as? any PageActions else { continue }
            Task { _ = try? await reader.run(ReaderScript.restyle, ["look": look]) }
        }
    }
}
