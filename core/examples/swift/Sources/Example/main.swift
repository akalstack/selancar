// What the app has to bring: a browser, a place for keys, and somebody who listens.

import Foundation
import SelancarAI

/// One page with one button. In the app this is the real browser.
final class OnePage: Browser {
    let tab = TabFacts(id: "tab", url: "https://shop.example/red", title: "Red shoes", signedIn: false, private: false)
    let buy = ElementFacts(
        id: 7, role: .button, label: "Buy now", inputType: "", autocomplete: "", href: nil, downloads: false,
        submits: false, form: nil, frameUrl: nil, context: "")

    func facts(chat: String, action: BrowserAction) async throws -> Facts {
        note("facts")
        switch action {
        case .readPage: return Facts(tab: tab, targetSignedIn: false)
        case .click: return Facts(tab: tab, elements: [buy], targetSignedIn: false)
        default: throw BrowserError.NotPossible(reason: "this example has one page")
        }
    }

    func perform(chat: String, action: BrowserAction, expected: Facts) async throws -> Outcome {
        note("perform")
        guard case .readPage = action else { fatalError("The click was not allowed, so it must not come here.") }
        return Outcome(tab: tab, page: [.text(text: "Red shoes cost 45."), .element(facts: buy, value: "")])
    }

    func undo(token: String) async throws {}
    func checkPage(routine: String, url: String) async throws -> PageLook { PageLook(url: url, text: "") }
}

/// In the app this is the Keychain.
final class KeysInMemory: KeyStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String] = [:]
    func read(id: String) -> String? { lock.withLock { keys[id] } }
    func write(id: String, key: String) -> Bool {
        note("keys")
        lock.withLock { keys[id] = key }
        return true
    }
    func remove(id: String) { lock.withLock { keys[id] = nil } }
}

/// Hands the events to the main thread, as the app does for its views.
final class Listener: ChatListener {
    let stream: AsyncStream<[ChatEvent]>
    private let send: AsyncStream<[ChatEvent]>.Continuation
    init() { (stream, send) = AsyncStream.makeStream() }
    func changed(chat: String, events: [ChatEvent]) {
        note("events")
        send.yield(events)
    }
    func routines(news: [RoutineNews]) { note("news") }
}

/// The core must never call the app on the main thread, because these calls may take time.
func note(_ what: String) {
    precondition(!Thread.isMainThread, "\(what) came on the main thread")
}

@MainActor
func run() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "selancar-example-\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let model = try PretendModel()
    let address = await model.start()

    // Notices when the main thread is held up.
    var longest: Duration = .zero
    let heartbeat = Task {
        var last = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(2))
            longest = max(longest, last.duration(to: .now))
            last = .now
        }
    }

    let listener = Listener()
    let page = OnePage()
    // One core for the app, and one engine for each profile, which knows nothing of the others.
    let core = try await Core.open(folder: folder.path, first: "home", keys: KeysInMemory())
    let engine = try await core.profile(id: "home", browser: page, listener: listener)
    let api = try await core.addApi(
        name: "Pretend", style: .openAi, address: address, key: "secret",
        models: [ApiModel(id: "pretend", canAct: true, readsPictures: false, context: 32_000)])
    let ai = AiChoice(kind: .api, connection: api.id, model: "pretend", effort: nil, fast: false)
    let chat = try await engine.newChat(ai: ai, mode: .auto)
    try await engine.shareTabs(chat: chat, tabs: [page.tab])
    try await engine.send(chat: chat, text: "What do they cost?", attachments: [], onlySites: [], delivery: .whenDone)

    events: for await batch in listener.stream {
        for event in batch {
            switch event {
            case .text(_, let text): print("AI: \(text)")
            case .stepChanged(_, let step): print("Step: \(step.title), \(step.state)")
            case .question(let question):
                print("Card: \(question.title) \(question.details)")
                _ = engine.answer(chat: chat, question: question.id, choice: .dontAllow)
            case .ended(_, let ending):
                print("Ended: \(ending)")
                break events
            default: break
            }
        }
    }
    heartbeat.cancel()
    print("Longest wait of the main thread: \(longest)")

    if CommandLine.arguments.contains("--apps") {
        for kind in [AiKind.claudeCode, .codex, .openCode] {
            let app = try await core.app(kind: kind, login: nil)
            let state = app.ready ? "ready, \(app.models.count) models" : app.problem?.text ?? "not ready"
            print("\(kind): \(state)")
        }
    }
    try await engine.deleteChat(chat: chat)
    await core.shutDown()
}

try await run()
