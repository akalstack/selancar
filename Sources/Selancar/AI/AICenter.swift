import Foundation
import SelancarAI
import SelancarCore

/// Everything about AI that is not one chat: the core itself, who can answer, and the settings.
///
/// The core exists only while AI chat is on. No AI program is started and nothing is looked for before the person
/// asks something or opens the list.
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

        static var ofThePerson: Home {
            let support = AppFolders.root.appending(path: "AI")
            return Home(folder: support, keys: KeychainKeys())
        }

        nonisolated private static let privateName = "selancar-private-"

        /// For a private window. It is gone with the window.
        static func ofPrivateWindow() -> Home {
            var home = temporary()
            home.folder = FileManager.default.temporaryDirectory.appending(
                path: "\(privateName)\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)")
            return home
        }

        /// After a crash such a folder is still there.
        static func removeLeftovers() {
            Task.detached {
                let files = FileManager.default, folder = files.temporaryDirectory
                for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(privateName) {
                    let process = name.dropFirst(privateName.count).split(separator: "-").first.flatMap { Int32($0) }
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

    @ObservationIgnored private let home: Home
    @ObservationIgnored private unowned let shell: ShellModel
    @ObservationIgnored private(set) var hands: BrowserHands!
    @ObservationIgnored private(set) var engine: Engine?
    @ObservationIgnored private var opening: Task<Engine, any Error>?
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored var passing: [String: PassingChat] = [:]
    @ObservationIgnored var heard: (String, [ChatEvent]) -> Void = { _, _ in }

    /// Who can answer, in the order of the list. Remembered from the last time, so the list is there at once.
    private(set) var sources: [AISource]
    /// The program of each is looked at right now.
    private(set) var looking: Set<String> = []
    private(set) var hasLooked = false
    @ObservationIgnored private var lookWork: Task<Void, Never>?
    private(set) var apis: [ApiConnection] = []
    private(set) var logins: [Login] = []
    private(set) var settings: AiSettings?
    @ObservationIgnored private(set) var connectors: Connectors!
    @ObservationIgnored private(set) var routines: Routines!
    @ObservationIgnored private var settingsWork: Task<Void, Never>?
    /// Why the core could not be opened.
    private(set) var failure: String?

    init(home: Home, shell: ShellModel) {
        self.home = home
        self.shell = shell
        sources = home.isTemporary ? [] : Preferences.load("aiSources", [AISource]())
        hands = BrowserHands(shell: shell, center: self)
        connectors = Connectors(center: self, shell: shell)
        routines = Routines(center: self, shell: shell)
    }

    // MARK: On and off

    func open() async throws -> Engine {
        guard !isClosed else { throw CancellationError() }
        // The window may close while this waits.
        let shell = shell
        if let engine { return engine }
        if let opening { return try await opening.value }
        let closing = shell.closing
        let task = Task { [home, hands, weak self] in
            // Turned off and on again at once: the one before has to let go of the chats first.
            await closing?.value
            let ears = CoreEars { chat, events in
                if let passing = self?.passing[chat] { passing.hear(events) } else { self?.heard(chat, events) }
            } news: { news in
                self?.routines.hear(news)
            }
            let engine = try await Engine.open(
                folder: home.folder.path(percentEncoded: false), browser: CoreBrowser(hands!), listener: ears, keys: home.keys)
            try await self?.prepare(engine)
            return engine
        }
        opening = task
        defer { opening = nil }
        do {
            let engine = try await task.value
            // Turned off while it was opening.
            guard !isClosed else { throw CancellationError() }
            guard shell.ai.isOn(.chat) else {
                await engine.shutDown()
                throw CancellationError()
            }
            self.engine = engine
            failure = nil
            return engine
        } catch {
            failure = Self.words(error)
            throw error
        }
    }

    private func prepare(_ engine: Engine) async throws {
        var settings = try await engine.settings()
        settings.aiOn = true
        settings.browsingOn = shell.ai.isOn(.browsing)
        settings.connectorsOn = shell.ai.isOn(.connectors)
        settings.routinesOn = shell.hasRoutines
        settings.searchSite = AddressInput.searchURL(for: "").host()
        try await engine.changeSettings(new: settings)
        if let api = home.api, try await engine.apis().isEmpty {
            let report = try await engine.testApi(style: nil, address: api, key: nil, model: nil)
            let models =
                report.models.isEmpty ? [ApiModel(id: "test", canAct: true, readsPictures: true, context: 64000)] : report.models
            let added = try await engine.addApi(
                name: "Test model", style: report.style ?? .openAi, address: api, key: nil, models: models)
            settings.defaultAi = AiChoice(kind: .api, connection: added.id, model: models.first?.id, effort: nil, fast: false)
            try await engine.changeSettings(new: settings)
        }
        self.settings = settings
        logins = try await engine.logins()
        await connectors.read(engine)
        await routines.read(engine)
        await refreshAPIs(engine)
    }

    /// Everything stops, and nothing of AI is left running.
    func close() async {
        isClosed = true
        // Whoever comes next may open the same folder, so one that is still opening ends first.
        let last: Engine? = if let engine { engine } else { try? await opening?.value }
        guard let engine = last else { return }
        self.engine = nil
        hands.stop()
        routines.close()
        if var settings = try? await engine.settings() {
            settings.aiOn = false
            try? await engine.changeSettings(new: settings)
        }
        await engine.shutDown()
        settings = nil
        looking = []
    }

    func featuresChanged() {
        let ai = shell.ai.features
        changeSettings { [shell] in
            $0.browsingOn = ai.isOn(.browsing)
            $0.connectorsOn = ai.isOn(.connectors)
            $0.routinesOn = shell.hasRoutines
        }
    }

    // MARK: Settings

    /// The core changes them too, when a card is answered with "Always on this site". So each change
    /// starts from what the core has now, one after the other.
    func changeSettings(_ body: @escaping (inout AiSettings) -> Void) {
        guard var next = settings else { return }
        body(&next)
        guard next != settings else { return }
        settings = next
        readSettings(after: body)
    }

    func readSettings(after body: ((inout AiSettings) -> Void)? = nil) {
        settingsWork = Task { [shell, last = settingsWork] in
            defer { keep(shell) }
            await last?.value
            guard let engine, var fresh = try? await engine.settings() else { return }
            if let body {
                body(&fresh)
                try? await engine.changeSettings(new: fresh)
            }
            if self.engine != nil { settings = fresh }
        }
    }

    /// Models the person wants first in the list, by `AIList.key`.
    var favorites: [String] = Preferences.load("favoriteModels", []) { didSet { Preferences.save(favorites, "favoriteModels") } }

    /// Who answers in a new chat.
    var defaultChoice: AiChoice? {
        if let choice = settings?.defaultAi, let source = source(of: choice), source.isReady || !hasLooked { return choice }
        return sources.first { $0.isReady }.map { choice(for: $0) }
    }

    func choice(for source: AISource, model: AISource.Model? = nil) -> AiChoice {
        // An AI app has a default model of its own. An API has none.
        let model = model ?? (source.provider == .other ? source.models.first : nil)
        return AiChoice(kind: source.kind, connection: source.connection, model: model?.id, effort: nil, fast: false)
    }

    func source(of choice: AiChoice) -> AISource? {
        sources.first { $0.kind == choice.kind && $0.connection == choice.connection }
    }

    func model(of choice: AiChoice) -> AISource.Model? {
        source(of: choice)?.models.first { $0.id == choice.model }
    }

    /// "Claude · Haiku"
    func name(of choice: AiChoice) -> String {
        guard let source = source(of: choice) else { return AIModels.name(of: choice) }
        let model = choice.model.map { id in source.models.first { $0.id == id }.map(source.title(of:)) ?? id }
        if source.provider == .other { return model ?? source.name }
        return [source.name, model].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Looking who is there

    private static let apps: [AIProvider] = [.claude, .codex, .openCode]

    /// Asks the installed AI apps. This starts each of them for a moment, so it only happens when someone needs it.
    /// Whoever asks while it is under way waits for the same answer.
    func look() async {
        let task =
            lookWork
            ?? Task { [shell] in
                defer { keep(shell) }
                await lookNow()
            }
        lookWork = task
        await task.value
        if lookWork == task { lookWork = nil }
    }

    private func lookNow() async {
        guard home.api == nil, let engine = try? await open() else { return hasLooked = true }
        let wanted = Self.apps.map { ($0, nil as Login?) } + logins.map { (AIModels.provider(of: $0.kind), $0) }
        await withTaskGroup(of: (AIProvider, Login?, AppInfo?).self) { group in
            for (provider, login) in wanted {
                let id = provider.rawValue + (login.map { ":\($0.id)" } ?? "")
                guard looking.insert(id).inserted else { continue }
                group.addTask { (provider, login, try? await engine.app(kind: AIModels.kind(of: provider), login: login?.id)) }
            }
            for await (provider, login, info) in group { take(info, provider, login) }
        }
        await refreshAPIs(engine)
        hasLooked = true
    }

    private func take(_ info: AppInfo?, _ provider: AIProvider, _ login: Login?) {
        looking.remove(provider.rawValue + (login.map { ":\($0.id)" } ?? ""))
        var source = AISource(provider: provider, connection: login?.id, name: login?.name ?? provider.title)
        if let info {
            source.version = info.version
            source.isReady = info.ready
            source.problem = info.ready ? nil : info.problem?.text ?? "Not ready"
            source.models = info.models.map {
                AISource.Model(
                    id: $0.id, name: $0.name, efforts: $0.efforts, fast: $0.fast, readsPictures: $0.readsPictures,
                    canAct: $0.canAct)
            }
            source.take(info.usage)
        } else {
            source.problem = "Could not be checked"
        }
        put(source)
    }

    /// How much of a plan is used, as the last answer said.
    func take(_ usage: PlanUsage, for choice: AiChoice) {
        guard var source = source(of: choice) else { return }
        source.take(usage)
        put(source)
    }

    private func put(_ source: AISource) {
        if let index = sources.firstIndex(where: { $0.id == source.id }) {
            if sources[index] != source { sources[index] = source }
        } else {
            sources.append(source)
        }
        sort()
    }

    private func sort() {
        let order = Self.apps + [.other, .demo]
        let sorted = sources.enumerated().sorted {
            let (a, b) = (order.firstIndex(of: $0.element.provider)!, order.firstIndex(of: $1.element.provider)!)
            return a != b ? a < b : $0.offset < $1.offset
        }.map(\.element)
        if sorted != sources { sources = sorted }
        if !home.isTemporary { Preferences.save(sources, "aiSources") }
    }

    // MARK: Models that were added

    private func refreshAPIs(_ engine: Engine) async {
        apis = (try? await engine.apis()) ?? []
        sources.removeAll { source in source.provider == .other && !apis.contains { $0.id == source.connection } }
        for api in apis {
            var source = AISource(provider: .other, connection: api.id, name: api.name, isReady: !api.models.isEmpty)
            source.place = Self.place(of: api.address)
            source.problem = api.models.isEmpty ? "It has no model yet" : nil
            source.models = api.models.map {
                AISource.Model(id: $0.id, name: $0.id, readsPictures: $0.readsPictures ?? false, canAct: $0.canAct ?? true)
            }
            put(source)
        }
        sort()
    }

    static func place(of address: String) -> String {
        guard let host = URL(string: address)?.host()?.lowercased() else { return address }
        if host == "localhost" || host.hasPrefix("127.") || host == "::1" { return "On this Mac" }
        let isNear =
            !host.contains(".") || host.hasSuffix(".local") || host.hasPrefix("192.168.") || host.hasPrefix("10.")
            || host.range(of: #"^172\.(1[6-9]|2\d|3[01])\."#, options: .regularExpression) != nil
        return isNear ? "On your network" : host
    }

    func localApps() async -> [LocalApp] {
        guard let engine = try? await open() else { return [] }
        return (try? await engine.findLocalApps()) ?? []
    }

    func testAPI(address: String, key: String?) async throws -> TestReport {
        try await open().testApi(style: nil, address: address, key: key, model: nil)
    }

    func addAPI(name: String, report: TestReport, address: String, key: String?) async throws {
        let engine = try await open()
        _ = try await engine.addApi(name: name, style: report.style ?? .openAi, address: address, key: key, models: report.models)
        await refreshAPIs(engine)
    }

    func removeAPI(_ id: String) async {
        guard let engine else { return }
        try? await engine.removeApi(id: id)
        await refreshAPIs(engine)
        if settings?.defaultAi?.connection == id { changeSettings { $0.defaultAi = nil } }
    }

    func addLogin(_ provider: AIProvider, name: String, folder: URL) async throws {
        let engine = try await open()
        _ = try await engine.addLogin(kind: AIModels.kind(of: provider), name: name, folder: folder.path(percentEncoded: false))
        logins = try await engine.logins()
        await look()
    }

    func removeLogin(_ id: String) async {
        guard let engine else { return }
        try? await engine.removeLogin(id: id)
        logins = (try? await engine.logins()) ?? []
        sources.removeAll { $0.connection == id }
        sort()
    }

    // MARK: Words

    static func words(_ error: any Error) -> String {
        switch error {
        case EngineError.AiIsOff: "AI is off in Settings."
        case EngineError.NoSuchChat: "This chat is no longer there."
        case EngineError.Busy: "AI is still working. Wait, or stop it first."
        case EngineError.CouldNotSave(let reason): "The chat could not be saved: \(reason)"
        case EngineError.Problem(let problem): problem.text
        case BrowserError.NotPossible(let reason): reason
        default: "Something went wrong. Try again."
        }
    }
}

extension AISource {
    fileprivate mutating func take(_ usage: PlanUsage?) {
        self.usage =
            usage?.windows.map {
                Usage(
                    name: $0.name, percent: $0.usedPercent,
                    resetsAt: $0.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) })
            } ?? []
        isUsedUp = usage?.limitReached ?? false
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
