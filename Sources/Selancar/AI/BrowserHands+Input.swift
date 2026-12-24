import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Real presses and keys in a page, and what lies in frames of other sites. Only Chromium can do it. With macOS's own
/// engine, a script does the step, and such frames stay closed.
extension BrowserHands {
    /// Where the element with a number is: in the page itself, or in one of its frames.
    struct FramePlace: Equatable {
        var frame: PageFrame
        var frames: [PageFrame]
    }

    /// The page, or one frame of it, as something that runs scripts.
    final class Spot: PageActions {
        let page: any PageActions & PageEngine
        let place: FramePlace?

        init(_ page: any PageActions & PageEngine, _ place: FramePlace?) {
            self.page = page
            self.place = place
        }

        func run(_ script: String, _ values: [String: any Sendable]) async throws -> String? {
            guard let place, let input = page as? any PageInput else { return try await page.run(script, values) }
            return try await input.run(script, values, in: place.frame.id)
        }

        var documentURL: URL? { page.documentURL }
        var previousURL: URL? { page.previousURL }
        func cookies(for url: URL) async -> [PageCookie] { await page.cookies(for: url) }
        var guardian: (any PageGuardian)? {
            get { page.guardian }
            set { page.guardian = newValue }
        }
    }

    /// The most frames that are read. Pages with more of them are full of advertisements.
    private static let mostFrames = 12

    // MARK: Frames

    /// Frames that AI may look into. After the person's turn there are none, because nobody knows what they typed there.
    private func frames(of tab: TabID, _ page: any PageActions) async -> [PageFrame] {
        guard let input = page as? any PageInput, turns[tab] == nil else { return [] }
        return await input.frames().filter { frame in
            guard let url = URL(string: frame.url), url.scheme == "https" || url.scheme == "http" else { return false }
            return !PersonCheck.isPart(url)
        }
    }

    /// Reads the frames of other sites that the page shows, each in its place.
    func readFrames(of said: PageReader.Page, in tab: TabID, _ page: any PageActions) async -> PageReader.Page {
        places[tab] = [:]
        guard !said.gaps.isEmpty, let input = page as? any PageInput else { return said }
        let frames = await frames(of: tab, page)
        guard !frames.isEmpty else { return said }
        var paths: [String: PageFrame] = [:]
        for frame in frames.prefix(60) {
            guard let path = try? await input.run(PageScript.path, [:], in: frame.id) else { continue }
            paths[path] = frame
        }
        var left = Self.mostFrames
        return await fill(said, from: paths, frames, in: tab, input, &left)
    }

    private func fill(
        _ said: PageReader.Page, from paths: [String: PageFrame], _ frames: [PageFrame], in tab: TabID, _ page: any PageInput,
        _ left: inout Int
    ) async -> PageReader.Page {
        var result = said
        // From the end, so the numbers of the others stay right.
        for gap in said.gaps.reversed() where left > 0 {
            guard let frame = paths[gap.path] else { continue }
            left -= 1
            guard let json = try? await page.run(PageScript.read, [:], in: frame.id),
                var inner = try? await PageReader.page(json)
            else { continue }
            inner = await fill(inner, from: paths, frames, in: tab, page, &left)
            for case .element(let facts, _) in inner.parts { places[tab]?[facts.id] = FramePlace(frame: frame, frames: frames) }
            let host = URL(string: frame.url)?.host() ?? ""
            result.parts.replaceSubrange(
                gap.index...gap.index,
                with: [.text(text: "(This part is from \(host):)")] + inner.parts + [
                    .text(text: "(End of the part from \(host).)")
                ])
            result.otherSites.insert(frame.url)
            result.otherSites.formUnion(inner.otherSites)
        }
        result.gaps = []
        return result
    }

    /// Where these elements are. All of one step are in the same document.
    func spot(of elements: [UInt64], in tab: TabID, _ page: any PageActions & PageEngine) throws -> Spot {
        let found = elements.map { places[tab]?[$0] }
        guard let first = found.first, let place = first else {
            guard found.allSatisfy({ $0 == nil }) else { throw BrowserError.PageChanged }
            return Spot(page, nil)
        }
        guard found.allSatisfy({ $0?.frame == place.frame }), turns[tab] == nil else { throw BrowserError.PageChanged }
        return Spot(page, place)
    }

    /// A point in a frame, as a point of the page. Nil when something lies over it.
    /// - Parameter isFree: Whether that matters.
    func point(_ x: Double, _ y: Double, of spot: Spot, isFree: Bool = true) async -> CGPoint? {
        guard let place = spot.place, let page = spot.page as? any PageInput else { return CGPoint(x: x, y: y) }
        var (x, y, frame) = (x, y, place.frame)
        while true {
            guard let path = try? await page.run(PageScript.path, [:], in: frame.id),
                let index = path.split(separator: "/").last.flatMap({ Int($0) }),
                let said = try? await page.run(
                    PageScript.around, ["index": index, "x": x, "y": y, "isFree": isFree], in: frame.parent),
                let at = PageReader.decode([Double]?.self, said).flatMap({ $0 }), at.count == 2
            else { return nil }
            (x, y) = (at[0], at[1])
            guard frame.parent != 0 else { return CGPoint(x: x, y: y) }
            guard let next = place.frames.first(where: { $0.id == frame.parent }) else { return nil }
            frame = next
        }
    }

    // MARK: Steps

    enum Step {
        case press
        /// One text for each element.
        case type([String], submits: Bool)
        case choose(String)
    }

    private struct Aim: Decodable {
        var state: String
        var x: Double?
        var y: Double?
        var by: String?
        var words: String?
        var number: Int?
    }

    /// Does a step like a hand would.
    /// - Returns: What the script of the same step says: "done", "changed", "disabled", "no option", or "asks" when the
    ///   page waits for the person.
    func doByHand(
        _ step: Step, _ elements: [UInt64], _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput,
        _ watch: PageWatch, check: () throws -> Void
    ) async throws -> String? {
        let ready = try await run(PageScript.ready, values, on: spot, watch)
        guard ready == "ready" else { return ready }
        switch step {
        case .press:
            return try await press(elements[0], values, on: spot, input, watch, check: check) { try await input.press(at: $0) }
        case .choose(let option): return try await choose(option, elements[0], values, on: spot, input, watch, check: check)
        case .type(let texts, let submits):
            for (element, text) in zip(elements, texts) {
                try check()
                let answer = try await type(text, element, on: spot, input, watch)
                guard answer == "done" else { return answer }
            }
            guard submits else { return "done" }
            try check()
            return try await pressReturn(elements[0], values, on: spot, input, watch)
        }
    }

    private func press(
        _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput, _ watch: PageWatch,
        check: () throws -> Void, how: @escaping (CGPoint) async throws -> Void
    ) async throws -> String? {
        guard let aim = PageReader.decode(Aim.self, try await run(PageScript.aim, ["id": Int(element)], on: spot, watch)) else {
            return "changed"
        }
        switch aim.state {
        case "ready": break
        // It has no place on the page, such as a box for a file or one that only a keyboard reaches.
        case "nowhere": return try await run(PageScript.press, values, on: spot, watch)
        case "covered":
            let by = aim.by.flatMap { $0.isEmpty ? nil : " “\($0)”" } ?? ""
            throw BrowserError.NotPossible(reason: "Something else on the page lies over it:\(by). Close that first.")
        default: return "changed"
        }
        guard let x = aim.x, let y = aim.y, let place = await point(x, y, of: spot) else {
            _ = try? await spot.run(PageScript.pressed, ["id": Int(element)])
            throw BrowserError.NotPossible(reason: "Something else on the page lies over it.")
        }
        // A frame that slips under the press at the last moment gets nothing.
        let others = await input.frames().filter { $0.id != spot.place?.frame.id }
        let mine = Set(spot.place.map { ancestors(of: $0) } ?? [])
        let holding = others.filter { !mine.contains($0.id) }.map { frame in
            Task { _ = try? await input.run(PageScript.hold, [:], in: frame.id) }
        }
        for hold in holding { await hold.value }
        defer {
            Task {
                for frame in others where !mine.contains(frame.id) {
                    _ = try? await input.run(PageScript.release, [:], in: frame.id)
                }
            }
        }
        do { try check() } catch {
            _ = try? await spot.run(PageScript.pressed, ["id": Int(element)])
            throw error
        }
        if let ended = try await waiting(for: { try await how(place) }, on: spot, watch) { return ended }
        // Nothing arrived: something else took it, or the page moved on in that moment.
        do {
            let state = try await run(PageScript.pressed, ["id": Int(element)], on: spot, watch)
            return state == "nothing" ? "changed" : state
        } catch BrowserError.PageChanged where spot.place != nil {
            // The press worked so well that its frame is gone.
            return "done"
        }
    }

    private func ancestors(of place: FramePlace) -> [Int] {
        var all: [Int] = [], id = place.frame.parent
        while id != 0, !all.contains(id), let next = place.frames.first(where: { $0.id == id }) {
            all.append(id)
            id = next.parent
        }
        return all
    }

    private func type(_ text: String, _ element: UInt64, on spot: Spot, _ input: any PageInput, _ watch: PageWatch) async throws
        -> String?
    {
        let id = Int(element)
        switch try await run(PageScript.begin, ["id": id], on: spot, watch) {
        case "ready":
            if text.isEmpty {
                if let ended = try await waiting(for: { try await input.press(key: .delete) }, on: spot, watch) { return ended }
            } else if let ended = try await waiting(for: { try await input.enter(text) }, on: spot, watch) {
                return ended
            }
        case "empty":
            if !text.isEmpty, let ended = try await waiting(for: { try await input.enter(text) }, on: spot, watch) {
                return ended
            }
        case "other": break
        case let other: return other
        }
        // The field takes no letters from a keyboard, or they did not arrive. Then the script puts them there.
        return try await run(PageScript.typed, ["id": id, "text": text], on: spot, watch)
    }

    private func pressReturn(
        _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput, _ watch: PageWatch
    ) async throws -> String? {
        switch try await run(PageScript.beforeReturn, ["id": Int(element)], on: spot, watch) {
        case "ready":
            if let ended = try await waiting(for: { try await input.press(key: .enter) }, on: spot, watch) { return ended }
            return try await run(PageScript.pressed, ["id": Int(element)], on: spot, watch)
        case "other": return try await run(PageScript.returnByScript, ["id": Int(element)], on: spot, watch)
        case let other: return other
        }
    }

    private func choose(
        _ option: String, _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput,
        _ watch: PageWatch, check: () throws -> Void
    ) async throws -> String? {
        let id: [String: any Sendable] = ["id": Int(element), "option": option]
        guard let entry = PageReader.decode(Aim.self, try await run(PageScript.entry, id, on: spot, watch)) else {
            return "changed"
        }
        switch entry.state {
        case "ready":
            let words = entry.words ?? "", number = entry.number ?? 0
            let answer = try await press(element, values, on: spot, input, watch, check: check) {
                try await input.choose(words, number: number, at: $0)
            }
            guard answer == "done" else { return answer }
            // Lists that a page draws itself over the real one take nothing that way.
            return try await run(PageScript.chosen, id, on: spot, watch)
        case "other": break
        default: return entry.state
        }
        switch try await run(PageScript.isSwitched, id, on: spot, watch) {
        case "ready":
            return try await press(element, values, on: spot, input, watch, check: check) { try await input.press(at: $0) }
        case "no option": return try await run(PageScript.choose, values, on: spot, watch)
        case let other: return other
        }
    }

    /// Input does not end while the page asks something, or when its page went away.
    /// - Returns: How the step ended, or nil when it goes on.
    private func waiting(for body: @escaping () async throws -> Void, on page: any PageActions, _ watch: PageWatch) async throws
        -> String?
    {
        let answer = try await run(on: page, watch) {
            try await body()
            return nil
        }
        return answer
    }
}
