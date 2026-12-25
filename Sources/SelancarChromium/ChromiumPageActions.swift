import AppKit
import CSelancarBridge
import SelancarEngine

extension ChromiumPage: PageActions {
    func run(_ script: String, _ values: [String: any Sendable]) async throws -> String? {
        try await run(script, values, in: 0)
    }

    func run(_ script: String, _ values: [String: any Sendable], in frame: Int) async throws -> String? {
        let names = values.keys.sorted().joined(separator: ", ")
        let given = String(decoding: try JSONSerialization.data(withJSONObject: values), as: UTF8.self)
        // What the script throws comes back as text too, so it can be told from a page that went away.
        let source = """
            (async () => { try {
              const text = await (async ({\(names)}) => {
            \(script)
              })(\(given));
              return JSON.stringify({text: typeof text === 'string' ? text : null});
            } catch (error) { return JSON.stringify({error: String(error)}); } })()
            """
        let said = try await answer {
            if frame == 0 { bridge.page_run(id, source, $0, $1) } else { bridge.page_run_in(id, Int32(frame), source, $0, $1) }
        }
        let result = try JSONDecoder().decode(ScriptResult.self, from: Data(said.utf8))
        if let error = result.error { throw PageScriptError(message: error) }
        return result.text
    }

    func cookies(for url: URL) async -> [PageCookie] {
        await engine.cookies(for: url)
    }

    /// Chromium holds the page until it has an answer.
    func asked(_ question: UInt64, _ kind: SelancarQuestion, url: URL?, text: String) {
        questions[question] = Task {
            defer { questions[question] = nil }
            var answer = SELANCAR_ANSWER_NONE
            if kind == SELANCAR_QUESTION_PERMISSION {
                let wanted = text.split(separator: ",").compactMap { PagePermission(rawValue: String($0)) }
                if let url, let mayUse = await delegate?.page(self, asksFor: wanted, site: url) {
                    answer = mayUse ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NO
                }
            } else if kind == SELANCAR_QUESTION_LINK {
                if let url, opensElsewhere(url) { answer = SELANCAR_ANSWER_NO }
            } else if kind == SELANCAR_QUESTION_ENGINE {
                if let url, await delegate?.page(self, changesEngineFor: url) == true { answer = SELANCAR_ANSWER_NO }
            } else if let guardian {
                switch (kind, url) {
                case (SELANCAR_QUESTION_ALERT, _): answer = guardian.page(self, says: text) ? SELANCAR_ANSWER_YES : answer
                case (SELANCAR_QUESTION_CONFIRM, _):
                    if let said = await guardian.page(self, asks: text) {
                        answer = said ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NO
                    }
                case (SELANCAR_QUESTION_DOWNLOAD, let url?):
                    answer = await guardian.page(self, mayDownload: url, name: text) ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NO
                case (_, let url?): answer = await guardian.page(self, mayOpen: url) ? SELANCAR_ANSWER_YES : SELANCAR_ANSWER_NO
                // An address that cannot be read cannot be judged.
                default: answer = SELANCAR_ANSWER_NO
                }
            }
            bridge.page_answer(question, answer)
        }
    }

    /// The page went on without the answer.
    func questionEnded(_ question: UInt64) { questions[question]?.cancel() }

    /// The person clicked an ordinary link. It leaves an App, or a site that is pinned.
    private func opensElsewhere(_ url: URL) -> Bool {
        guard let delegate else { return false }
        if delegate.page(self, takesElsewhere: url) { return true }
        guard delegate.page(self, opensApart: url) else { return false }
        let page = ChromiumPage(engine: engine, size: view.bounds.size)
        delegate.page(self, didOpen: page, placement: .peek)
        page.load(url)
        return true
    }

    func menuOpens(_ menu: NSMenu, link: URL?, after linkItem: NSMenuItem?, copy: NSMenuItem?) {
        func put(_ items: [NSMenuItem], after known: NSMenuItem) {
            for (index, item) in items.enumerated() {
                item.tag = Int(SELANCAR_MENU_TAG)
                menu.insertItem(item, at: menu.index(of: known) + 1 + index)
            }
        }
        if let link, let linkItem {
            let places = delegate?.placesForLink(in: self) ?? []
            put(places.map { place in MenuAction.item(place.title) { place.open(link) } }, after: linkItem)
        }
        if let copy, let items = delegate?.menuForSelection(in: self), !items.isEmpty { put([.separator()] + items, after: copy) }
        if link == nil, copy == nil, let last = menu.items.last(where: { !$0.isHidden }),
            let items = delegate?.menuForPage(self), !items.isEmpty
        {
            put([.separator()] + items, after: last)
        }
    }
}

extension ChromiumPage: @MainActor PageInput {
    func frames() async -> [PageFrame] {
        guard let list = try? await answer({ bridge.page_frames(id, $0, $1) }) else { return [] }
        return (try? JSONDecoder().decode([PageFrame].self, from: Data(list.utf8))) ?? []
    }

    /// In the page's own measure. Chromium adds the zoom.
    func press(at point: CGPoint) async throws {
        _ = try await answer { bridge.page_press(id, point.x, point.y, $0, $1) }
    }

    func press(key: PageKey) async throws { _ = try await answer { bridge.page_key(id, key.rawValue, $0, $1) } }
    func enter(_ text: String) async throws { _ = try await answer { bridge.page_type(id, text, $0, $1) } }

    func choose(_ words: String, number: Int, at point: CGPoint) async throws {
        _ = try await answer {
            bridge.page_choose(id, point.x, point.y, words, Int32(number), $0, $1)
        }
    }

    func turnWheel(by distance: Double) async throws {
        _ = try await answer { bridge.page_scroll(id, 0, distance * zoom, $0, $1) }
    }
}

extension ChromiumEngine {
    func cookies(for url: URL) async -> [PageCookie] {
        guard let host = url.host()?.lowercased(), let list = try? await answer({ bridge.cookies_list(id, host, $0, $1) }),
            let found = try? JSONDecoder().decode([Cookie].self, from: Data(list.utf8))
        else { return [] }
        return found.map { PageCookie(name: $0.name, isHTTPOnly: $0.httpOnly) }
    }

    public func hasCookies(for url: URL) async -> Bool {
        await ready()
        return await !cookies(for: url).isEmpty
    }
}

private struct ScriptResult: Decodable {
    var text: String?
    var error: String?
}

private struct Cookie: Decodable {
    var name: String
    var httpOnly: Bool
}
