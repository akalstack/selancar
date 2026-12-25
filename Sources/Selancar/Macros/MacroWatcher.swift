import Foundation
import SelancarCore
import SelancarEngine
import SelancarAI

/// Starts macros on one page without a click: when it opens, and when something appears. A page without such a macro has
/// none of these, and nothing is added to it.
final class MacroWatcher {
    private let tab: TabID
    private unowned let page: PageModel
    private let place: MacroRun.Place
    private var macros: [Macro] = []
    private var pace = MacroPace()
    /// The page a macro for opening ran on last.
    private var began: URL?
    private var looksAt: URL?
    private var wasLoading = false
    /// Those that gave up here.
    private var dropped: Set<Macro.ID> = []
    private var loop: Task<Void, Never>?
    /// Says it once, when a macro gave up here.
    private let gaveUp: (Macro, MacroStop) -> Void
    /// For tests: how often a macro ran here.
    private(set) var runs = 0

    init(_ tab: TabID, _ page: PageModel, _ place: MacroRun.Place, gaveUp: @escaping (Macro, MacroStop) -> Void) {
        (self.tab, self.page, self.place, self.gaveUp) = (tab, page, place, gaveUp)
    }

    /// The page moved on, or the macros changed.
    func follow(_ macros: [Macro]) {
        let macros = macros.filter { !dropped.contains($0.id) }, isSame = macros == self.macros
        self.macros = macros
        if macros.isEmpty { return end() }
        // A page that is kept for going back never answers, so a new one begins anew.
        let isNew = wasLoading && !page.isLoading || page.url != looksAt
        wasLoading = page.isLoading
        looksAt = page.url
        if !isSame || isNew || loop == nil { start() }
    }

    func end() {
        loop?.cancel()
        loop = nil
        macros = []
        guard let actions = page.engine as? any PageActions else { return }
        Task { _ = try? await actions.run(PageScript.stopWaiting, [:]) }
    }

    private func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled, await self?.look() == true {}
            if !Task.isCancelled { self?.loop = nil }
        }
    }

    private struct There: Decodable {
        var state: String
        var index: Int?
        var id: UInt64?
    }

    /// Waits for the next thing to do and does it.
    /// - Returns: False when nothing is left to wait for.
    private func look() async -> Bool {
        guard let actions = page.engine as? any PageActions else { return false }
        guard !page.isLoading, let url = actions.documentURL else { return await pause(0.15) }
        if began != url {
            for macro in macros where macro.trigger == .opens && macro.fits(url) {
                guard !Task.isCancelled else { return false }
                await run(macro)
            }
            // It may have gone on to another page by that.
            began = actions.documentURL
        }
        let waiting = macros.filter { $0.trigger == .appears && $0.fits(actions.documentURL) }
        guard !waiting.isEmpty else { return false }
        let targets = String(
            decoding: (try? JSONEncoder().encode(waiting.compactMap(\.awaited))) ?? Data("[]".utf8), as: UTF8.self)
        // This stays in the page until something is there. When the page goes away, it ends with it.
        guard let said = PageReader.decode(There.self, try? await actions.run(PageScript.appears, ["targets": targets])) else {
            return await pause(0.3)
        }
        guard !Task.isCancelled, said.state == "there", let index = said.index, waiting.indices.contains(index), let id = said.id
        else { return !Task.isCancelled }
        let macro = waiting[index]
        // Neither twice for the same thing, nor again and again for one that comes back at once.
        _ = try? await actions.run(PageScript.handled, ["id": Int(id), "isDone": true])
        switch pace.mayRun(macro.id, now: .now) {
        case .never: return drop(macro)
        case .later(let time): return await pause(time)
        case .go: break
        }
        guard actions.guardian == nil, !page.engine.state.isDriven else { return await pause(2) }
        let went = await run(macro)
        if went, case .click(let target)? = macro.steps.first?.act, await isStillThere(id, target, actions) {
            // Once more, since a page that is still building itself does not listen yet.
            _ = try? await actions.run(PageScript.handled, ["id": Int(id), "isDone": false])
            return failed(macro, MacroStop(kind: .page, text: say("The site does not react when “\(target.title)” is pressed.")))
        }
        if went { _ = pace.ended(macro.id, well: true) }
        return true
    }

    @discardableResult private func run(_ macro: Macro) async -> Bool {
        let run = MacroRun(macro, in: tab, by: .itself, place)
        runs += 1
        do {
            try await run.go()
            return true
        } catch let stop as MacroStop {
            if stop.kind != .cancelled { _ = failed(macro, stop) }
        } catch {}
        return false
    }

    private func failed(_ macro: Macro, _ stop: MacroStop) -> Bool {
        guard pace.ended(macro.id, well: false) || stop.kind == .refused else { return true }
        gaveUp(macro, stop)
        return drop(macro)
    }

    /// Not on this page any more.
    private func drop(_ macro: Macro) -> Bool {
        dropped.insert(macro.id)
        macros.removeAll { $0.id == macro.id }
        return !macros.isEmpty
    }

    private func isStillThere(_ id: UInt64, _ target: MacroTarget, _ actions: any PageActions) async -> Bool {
        struct Found: Decodable { var id: UInt64? }
        guard await pause(1.2), let wanted = try? JSONEncoder().encode(target) else { return false }
        let said = try? await actions.run(PageScript.locate, ["target": String(decoding: wanted, as: UTF8.self)])
        return PageReader.decode(Found.self, said)?.id == id
    }

    private func pause(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }
}
