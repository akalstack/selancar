import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Whoever stands between a page and what it wants while something works in it.
protocol PageAsking: AnyObject {
    /// The page waits for the person right now.
    var isAsking: Bool { get }
    /// Called once when the page begins to ask.
    var didAsk: (() -> Void)? { get set }
}

/// Presses and types in a page like a hand would. It knows neither AI nor macros, and both use it. Only Chromium can do
/// it. With macOS's own engine, a script does the step.
enum PageHand {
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

    /// A point in a frame, as a point of the page. Nil when something lies over it.
    /// - Parameter isFree: Whether that matters.
    static func point(_ x: Double, _ y: Double, of spot: Spot, isFree: Bool = true) async -> CGPoint? {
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
    static func doByHand(
        _ step: Step, _ elements: [UInt64], _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput,
        _ watch: any PageAsking, check: () throws -> Void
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

    private static func press(
        _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput, _ watch: any PageAsking,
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
            throw BrowserError.NotPossible(
                reason: aim.by.flatMap { $0.isEmpty ? nil : say("“\($0)” lies over it. Close that first.") }
                    ?? say("Something else on the page lies over it. Close that first."))
        default: return "changed"
        }
        guard let x = aim.x, let y = aim.y, let place = await point(x, y, of: spot) else {
            _ = try? await spot.run(PageScript.pressed, ["id": Int(element)])
            throw BrowserError.NotPossible(reason: say("Something else on the page lies over it."))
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

    private static func ancestors(of place: FramePlace) -> [Int] {
        var all: [Int] = [], id = place.frame.parent
        while id != 0, !all.contains(id), let next = place.frames.first(where: { $0.id == id }) {
            all.append(id)
            id = next.parent
        }
        return all
    }

    private static func type(_ text: String, _ element: UInt64, on spot: Spot, _ input: any PageInput, _ watch: any PageAsking)
        async throws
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

    private static func pressReturn(
        _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput, _ watch: any PageAsking
    ) async throws -> String? {
        switch try await run(PageScript.beforeReturn, ["id": Int(element)], on: spot, watch) {
        case "ready":
            if let ended = try await waiting(for: { try await input.press(key: .enter) }, on: spot, watch) { return ended }
            return try await run(PageScript.pressed, ["id": Int(element)], on: spot, watch)
        case "other": return try await run(PageScript.returnByScript, ["id": Int(element)], on: spot, watch)
        case let other: return other
        }
    }

    private static func choose(
        _ option: String, _ element: UInt64, _ values: [String: any Sendable], on spot: Spot, _ input: any PageInput,
        _ watch: any PageAsking, check: () throws -> Void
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
    private static func waiting(for body: @escaping () async throws -> Void, on page: any PageActions, _ watch: any PageAsking)
        async throws
        -> String?
    {
        let answer = try await run(on: page, watch) {
            try await body()
            return nil
        }
        return answer
    }

    // MARK: Scripts

    static func run(
        _ script: String, _ values: [String: any Sendable], on page: any PageActions, _ watch: any PageAsking
    ) async throws -> String? {
        try await run(on: page, watch) { try await page.run(script, values) }
    }

    static func run(on page: any PageActions, _ watch: any PageAsking, _ body: @escaping () async throws -> String?) async throws
        -> String?
    {
        let (answers, answer) = AsyncStream<Result<String?, any Error>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        watch.didAsk = { answer.yield(.success("asks")) }
        defer { watch.didAsk = nil }
        let before = page.documentURL
        Task {
            do { answer.yield(.success(try await body())) } catch { answer.yield(.failure(error)) }
            answer.finish()
        }
        for await result in answers {
            switch result {
            case .success(let text): return text
            case .failure(let error as PageScriptError): throw BrowserHands.explain(error)
            // The press worked so well that its page is gone.
            case .failure:
                if page.documentURL != before || ((page as? Spot)?.page ?? page as? any PageEngine)?.state.isLoading == true {
                    return "done"
                }
            }
        }
        throw BrowserError.PageChanged
    }
}
