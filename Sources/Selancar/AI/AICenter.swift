import Foundation
import SelancarAI
import SelancarCore

/// The AI of one profile, apart from its chats: its engine, what it may do, its connectors and routines.
@Observable
final class AICenter {
    /// Where the chats are and who keeps the keys.
    struct Home {
        var folder: URL
        var keys: any KeyStorage
        /// Used in tests: an API that is there from the beginning, and the only one.
        var api: String?
        /// A run that leaves nothing behind.
        var isTemporary = false
        /// A private window begins with the skills that are there. What is changed in it goes with it.
        var skillsFrom: URL?
        var isPrivate: Bool { skillsFrom != nil }

        static var ofThePerson: Home {
            let support = AppFolders.root.appending(path: "AI")
            return Home(folder: support, keys: KeychainKeys())
        }

        nonisolated private static let privateName = "selancar-private-"

        /// For a private window. It is gone with the window.
        static func ofPrivateWindow(besides others: Home) -> Home {
            var home = temporary(api: others.api)
            home.skillsFrom = others.folder
            home.folder = FileManager.default.temporaryDirectory.appending(
                path: "\(privateName)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)")
            return home
        }

        /// Before the core opens. Files are written whole, so a copy never has half of one.
        func bringSkills() {
            guard let skillsFrom else { return }
            let files = FileManager.default
            try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for name in ["skills", "skills.json"] {
                try? files.copyItem(at: skillsFrom.appending(path: name), to: folder.appending(path: name))
            }
        }

        /// After a crash such a folder is still there.
        static func removeLeftovers() {
            Task.detached {
                let files = FileManager.default, folder = files.temporaryDirectory
                for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] {
                    guard let kind = [privateName, FilmVideo.leftover].first(where: name.hasPrefix) else { continue }
                    let process = name.dropFirst(kind.count).split(separator: "-").first.flatMap { Int32($0) }
                    if let process, kill(process, 0) == 0 { continue }
                    try? files.removeItem(at: folder.appending(path: name))
                }
            }
        }

        static func temporary(api: String? = nil) -> Home {
            Home(
                folder: FileManager.default.temporaryDirectory.appending(path: "selancar-ai-\(UUID().uuidString)"),
                keys: KeysInMemory(), api: api, isTemporary: true)
        }
    }

    @ObservationIgnored let shared: AICore
    @ObservationIgnored unowned let host: ProfileAI
    @ObservationIgnored private(set) var hands: BrowserHands!
    @ObservationIgnored private(set) var engine: Engine?
    @ObservationIgnored private var opening: Task<Engine, any Error>?
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored var heard: (String, [ChatEvent]) -> Void = { _, _ in }

    /// What the person allowed for good, in this profile.
    private(set) var rules: ProfileRules?
    @ObservationIgnored private var rulesWork: Task<Void, Never>?
    @ObservationIgnored private(set) var connectors: Connectors!
    @ObservationIgnored private(set) var memory: Memory!
    @ObservationIgnored private(set) var routines: Routines!
    /// Why the core could not be opened.
    private(set) var failure: String?

    init(shared: AICore, host: ProfileAI) {
        self.shared = shared
        self.host = host
        hands = BrowserHands(host: host, center: self)
        connectors = Connectors(center: self, host: host)
        memory = Memory(center: self, host: host)
        routines = Routines(center: self, host: host)
    }

    // MARK: On and off

    func open() async throws -> Engine {
        guard !isClosed else { throw CancellationError() }
        // The window may close while this waits.
        let host = host
        if let engine { return engine }
        if let opening { return try await opening.value }
        let before = host.closing
        let ears = CoreEars { [weak self] chat, events in
            if let passing = self?.shared.passing[chat] { passing.hear(events) } else { self?.heard(chat, events) }
        } news: { [weak self] news in
            self?.routines.hear(news)
        }
        let task = Task { [shared, hands] in
            defer { keep(host) }
            // Turned off and on again at once: the one before has to let go of the chats first.
            await before?.value
            let core = try await shared.open(for: self)
            let engine = try await core.profile(id: host.id, browser: CoreBrowser(hands!), listener: ears)
            if host.ai.isOn(.chat) {
                rules = try? await engine.rules()
                await connectors.read(engine)
                await memory.read(engine)
            }
            await routines.read(engine)
            return engine
        }
        opening = task
        defer { opening = nil }
        do {
            let engine = try await task.value
            // Turned off while it was opening. Whoever turned it off closes it.
            guard !isClosed else { throw CancellationError() }
            self.engine = engine
            failure = nil
            return engine
        } catch {
            failure = Self.words(error)
            throw error
        }
    }

    /// Everything of this profile stops, and nothing of it is left running.
    /// - Parameter turnsOff: The person turned AI off. Otherwise what was cut off may go on at the next start.
    func close(turnsOff: Bool) async {
        isClosed = true
        // Whoever comes next may open the same folder, so one that is still opening ends first.
        let last: Engine? = if let engine { engine } else { try? await opening?.value }
        engine = nil
        hands.stop()
        routines.close()
        if let last {
            if turnsOff { await shared.turnOff() }
            await last.shutDown()
        }
        await shared.leave(self)
    }

    // MARK: What is always allowed

    /// Something can only be taken away here. It is added on a card.
    func changeRules(_ body: (inout ProfileRules) -> Void) {
        guard var next = rules else { return }
        body(&next)
        rules = next
        readRules(after: next)
    }

    /// The core changes them too, when a card is answered with "Always on this site".
    func readRules(after change: ProfileRules? = nil) {
        rulesWork = Task { [host, last = rulesWork] in
            defer { keep(host) }
            await last?.value
            guard let engine else { return }
            if let change { try? await engine.changeRules(new: change) }
            if let fresh = try? await engine.rules(), self.engine != nil { rules = fresh }
        }
    }

    // MARK: What all profiles share

    var sources: [AISource] { shared.sources }
    var looking: Set<String> { shared.looking }
    var hasLooked: Bool { shared.hasLooked }
    var settings: AiSettings? { shared.settings }
    func changeSettings(_ body: @escaping (inout AiSettings) -> Void) { shared.changeSettings(body) }
    var favorites: [String] {
        get { shared.favorites }
        set { shared.favorites = newValue }
    }
    var defaultChoice: AiChoice? { shared.defaultChoice }
    func choice(for source: AISource, model: AISource.Model? = nil) -> AiChoice { shared.choice(for: source, model: model) }
    func source(of choice: AiChoice) -> AISource? { shared.source(of: choice) }
    func model(of choice: AiChoice) -> AISource.Model? { shared.model(of: choice) }
    func name(of choice: AiChoice) -> String { shared.name(of: choice) }
    func take(_ usage: PlanUsage, for choice: AiChoice) { shared.take(usage, for: choice) }

    func look() async {
        _ = try? await open()
        await shared.look()
        tell()
    }

    /// Another model answered than the list names as the default: the plan has changed, so the list is old.
    func compare(_ chat: CoreChat) async {
        guard chat.ai.kind != .api, AIModels.picked(in: chat.ai) == nil,
            let answered = chat.messages.last(where: { $0.author == .ai })?.ai?.model, answered != model(of: chat.ai)?.id
        else { return }
        await look()
    }

    func localApps() async -> [LocalApp] {
        _ = try? await open()
        return await shared.localApps()
    }

    func testAPI(address: String, key: String?) async throws -> TestReport {
        _ = try await open()
        return try await shared.testAPI(address: address, key: key)
    }

    func addAPI(name: String, report: TestReport, address: String, key: String?) async throws {
        _ = try await open()
        try await shared.addAPI(name: name, report: report, address: address, key: key)
    }

    func removeAPI(_ id: String) async { await shared.removeAPI(id) }

    func setOn(_ isOn: Bool, api id: String) async {
        _ = try? await open()
        await shared.setOn(isOn, api: id)
    }

    // Plan, key or off

    func setOn(_ isOn: Bool, _ provider: AIProvider) async {
        _ = try? await open()
        await shared.setOn(isOn, provider)
        tell()
    }

    func setWay(_ way: AppWay, _ provider: AIProvider) async {
        _ = try? await open()
        await shared.setWay(way, provider)
        tell()
    }

    func setKey(_ key: String, _ provider: AIProvider) async throws {
        _ = try await open()
        try await shared.setKey(key, provider)
        tell()
    }

    func signIn(_ provider: AIProvider) async {
        _ = try? await open()
        await shared.signIn(provider)
        tell()
    }

    func signOut(_ provider: AIProvider) async {
        _ = try? await open()
        await shared.signOut(provider)
        tell()
    }

    func get(_ program: ProgramHelper) async {
        _ = try? await open()
        await program.get()
        tell()
    }

    func removeKey(_ provider: AIProvider) async {
        _ = try? await open()
        await shared.removeKey(provider)
        tell()
    }

    /// A model the person had chosen may be missing now.
    private func tell() { if let lost = shared.takeLostPick() { host.notify(Notice(text: lost, kind: "model")) } }

    func addLogin(_ provider: AIProvider, name: String, folder: URL) async throws {
        _ = try await open()
        try await shared.addLogin(provider, name: name, folder: folder)
    }

    func removeLogin(_ id: String) async { await shared.removeLogin(id) }

    // MARK: Words

    static func words(_ error: any Error) -> String {
        switch error {
        case EngineError.AiIsOff: say("AI is off in Settings.")
        case EngineError.NoSuchChat: say("This chat is no longer there.")
        case EngineError.Busy: say("AI is still working. Wait, or stop it first.")
        case EngineError.CouldNotSave(let reason): say("The chat could not be saved: \(reason)")
        case EngineError.Problem(let problem): problem.text
        case BrowserError.NotPossible(let reason): reason
        case let missing as ModelMissing: missing.text
        default: say("Something went wrong. Try again.")
        }
    }
}

/// Hears from the core on one of its threads and tells the main thread, in the same order.
nonisolated private final class CoreEars: ChatListener {
    private let tell: @MainActor @Sendable (String, [ChatEvent]) -> Void
    private let news: @MainActor @Sendable ([RoutineNews]) -> Void

    init(
        _ tell: @escaping @MainActor @Sendable (String, [ChatEvent]) -> Void,
        news: @escaping @MainActor @Sendable ([RoutineNews]) -> Void
    ) {
        self.tell = tell
        self.news = news
    }

    func routines(news: [RoutineNews]) {
        DispatchQueue.main.async { [tell = self.news] in MainActor.assumeIsolated { tell(news) } }
    }

    func changed(chat: String, events: [ChatEvent]) {
        DispatchQueue.main.async { [tell] in MainActor.assumeIsolated { tell(chat, events) } }
    }
}
