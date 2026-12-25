import Foundation
import AppKit
import SelancarAI
import SelancarCore

/// What the AI of all profiles shares: the core itself, who can answer, and the choices that hold everywhere. It knows
/// nothing of what was done with it.
///
/// The core exists only while somebody uses AI. No AI program is started and nothing is looked for before the person asks
/// something or opens the list.
@Observable
final class AICore {
    let home: AICenter.Home
    @ObservationIgnored private let ai: AISettings
    /// What was made before profiles had AI of their own goes to this one.
    @ObservationIgnored private let first: String
    /// Nil in a private window, which has nothing to do again.
    @ObservationIgnored private let hasRoutines: Bool
    @ObservationIgnored private(set) var core: Core?
    @ObservationIgnored private var opening: Task<Core, any Error>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    /// The profiles with a routine that only runs a macro. Those go on while AI is off.
    private(set) var macroProfiles: Set<String>
    /// The profiles that use it now. With the last one it closes.
    @ObservationIgnored private var users: Set<ObjectIdentifier> = []
    /// Questions without a chat, by the name the core gave them.
    @ObservationIgnored var passing: [String: PassingChat] = [:]

    /// Who can answer, in the order of the list. Remembered from the last time, so the list is there at once.
    private(set) var sources: [AISource]
    /// The program of each is looked at right now.
    private(set) var looking: Set<String> = []
    private(set) var hasLooked = false
    @ObservationIgnored private var lostPick: String?
    @ObservationIgnored private var lookWork: Task<Void, Never>?
    private(set) var apis: [ApiConnection] = []
    private(set) var logins: [Login] = []
    /// How each installed app is used: with its login, with a key, or not at all.
    private(set) var uses: [AppUse] = []
    private(set) var settings: AiSettings?
    @ObservationIgnored private(set) var skills: Skills!
    @ObservationIgnored private(set) var otherApps: OtherApps!
    @ObservationIgnored let replays: Replays
    @ObservationIgnored private(set) var programs: [AIProvider: ProgramHelper] = [:]
    @ObservationIgnored private var settingsWork: Task<Void, Never>?

    init(home: AICenter.Home, ai: AISettings, first: String, hasRoutines: Bool = true) {
        self.home = home
        self.ai = ai
        self.first = first
        self.hasRoutines = hasRoutines
        replays = Replays(home: home)
        macroProfiles = home.isTemporary ? [] : Set(Preferences.load("macroRoutines", [String]()))
        sources = home.isTemporary ? [] : Preferences.load("aiSources", [AISource]())
        skills = Skills(shared: self)
        otherApps = OtherApps(shared: self)
        for provider in Self.apps where downloadSize(kind: AIModels.kind(of: provider)) != nil {
            programs[provider] = ProgramHelper(provider, shared: self)
        }
    }

    /// It does the work for added models too.
    var openCode: ProgramHelper { programs[.openCode]! }

    func keepMacroRoutines(_ isOn: Bool, of profile: String) {
        if isOn { macroProfiles.insert(profile) } else { macroProfiles.remove(profile) }
        if !home.isTemporary { Preferences.save(macroProfiles.sorted(), "macroRoutines") }
    }

    // MARK: On and off

    func open(for user: AnyObject) async throws -> Core {
        let core = try await openCore(for: user)
        // It was there for macros alone, and AI is on now.
        if ai.isOn(.chat), settings?.aiOn == false { try await prepare(core) }
        return core
    }

    private func openCore(for user: AnyObject) async throws -> Core {
        users.insert(ObjectIdentifier(user))
        if let core { return core }
        if let opening { return try await opening.value }
        let task = Task { [home, first, before = closing] in
            // Turned off and on again at once: the one before has to let go of the folder first.
            await before?.value
            home.bringSkills()
            let core = try await Core.open(folder: home.folder.path(percentEncoded: false), first: first, keys: home.keys)
            try await prepare(core)
            return core
        }
        opening = task
        defer { opening = nil }
        let core = try await task.value
        self.core = core
        watchMemory(for: core)
        return core
    }

    /// Several pages at once take memory. When the Mac runs short, AI works on fewer, and goes back to four afterwards.
    private func watchMemory(for core: Core) {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: .main)
        source.setEventHandler { [weak core, weak source] in
            guard let event = source?.data else { return }
            core?.setPagesAtOnce(count: event.contains(.critical) ? 1 : event.contains(.warning) ? 2 : UInt32(TaskPages.together))
        }
        source.activate()
        pressure = source
    }
    @ObservationIgnored private var pressure: (any DispatchSourceMemoryPressure)?

    /// The last one to leave closes it.
    func leave(_ user: AnyObject) async {
        users.remove(ObjectIdentifier(user))
        guard users.isEmpty else { return }
        _ = try? await opening?.value
        // Somebody may have come back meanwhile.
        guard users.isEmpty, let last = core else { return await closing?.value ?? () }
        core = nil
        pressure = nil
        settings = nil
        skills.forget()
        otherApps.forget()
        looking = []
        let task = Task { await last.shutDown() }
        closing = task
        await task.value
    }

    private func opened() throws -> Core {
        guard let core else { throw EngineError.AiIsOff }
        return core
    }

    /// AI was turned off. Everything ends as if the person had stopped it.
    func turnOff() async {
        guard let core else { return }
        // In line with the other changes, or one that began before could turn it on again.
        let task = Task { [last = settingsWork] in
            await last?.value
            guard var fresh = try? await core.settings(), fresh.aiOn else { return }
            fresh.aiOn = false
            try? await core.changeSettings(new: fresh)
            if self.core != nil { settings = fresh }
        }
        settingsWork = task
        await task.value
    }

    private func take(_ ai: AIFeatures, _ settings: inout AiSettings) {
        settings.browsingOn = ai.isOn(.browsing)
        settings.connectorsOn = ai.isOn(.connectors)
        settings.memoryOn = ai.isOn(.memory)
        settings.routinesOn = ai.isOn(.routines) && hasRoutines
    }

    private func prepare(_ core: Core) async throws {
        var settings = try await core.settings()
        settings.aiOn = ai.isOn(.chat)
        take(ai.features, &settings)
        try await core.changeSettings(new: settings)
        // Nothing of AI is looked for, not even whether it is there.
        guard settings.aiOn else { return self.settings = settings }
        // The pretend model needs no program beside it.
        if home.api != nil { core.useLoop() }
        if let api = home.api, try await core.apis().isEmpty {
            let report = try await core.testApi(style: nil, address: api, key: nil, model: nil)
            let models =
                report.models.isEmpty ? [ApiModel(id: "test", canAct: true, readsPictures: true, context: 64000)] : report.models
            let added = try await core.addApi(
                name: "Test model", style: report.style ?? .openAi, address: api, key: nil, models: models)
            settings.defaultAi = AiChoice(kind: .api, connection: added.id, model: models.first?.id, effort: nil, fast: false)
            try await core.changeSettings(new: settings)
        }
        self.settings = settings
        logins = try await core.logins()
        uses = try await core.appUses()
        await refreshAPIs(core)
        await skills.begin(core)
        await otherApps.begin(core)
        for program in programs.values { await program.look(in: core) }
    }

    func featuresChanged() { changeSettings { [self] in take(ai.features, &$0) } }

    /// Also while AI is off: then the core opens for this alone.
    func removeProfile(_ id: String) async throws {
        let visit = NSObject()
        let core = try await open(for: visit)
        do { try await core.removeProfile(id: id) } catch {
            await leave(visit)
            throw error
        }
        skills.forget(profile: id)
        await replays.files?.remove(profile: id)
        await leave(visit)
    }

    // MARK: Settings

    /// Each change starts from what the core has now, one after the other.
    func changeSettings(_ body: @escaping (inout AiSettings) -> Void) {
        guard var next = settings else { return }
        body(&next)
        guard next != settings else { return }
        settings = next
        settingsWork = Task { [last = settingsWork] in
            await last?.value
            guard let core, var fresh = try? await core.settings() else { return }
            body(&fresh)
            try? await core.changeSettings(new: fresh)
            if self.core != nil { settings = fresh }
        }
    }

    /// Returns once all changes so far are with the core.
    func settle() async { await settingsWork?.value }

    /// Models the person wants first in the list, by `AIList.key`.
    var favorites: [String] = Preferences.load("favoriteModels", []) { didSet { Preferences.save(favorites, "favoriteModels") } }

    /// Who answers in a new chat.
    var defaultChoice: AiChoice? {
        if let choice = settings?.defaultAi, let source = source(of: choice),
            // One the person turned off is not replaced. The chat says so and asks.
            source.isReady || source.isOff || !hasLooked
        {
            return choice
        }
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
        guard let source = source(of: choice) else { return nil }
        guard let picked = AIModels.picked(in: choice) else { return source.defaultModel }
        return source.models.first { $0.id == picked }
    }

    /// "Claude · Haiku". Only the name of the AI while its list is not known.
    func name(of choice: AiChoice) -> String {
        guard let source = source(of: choice) else { return AIModels.name(of: choice) }
        let model = model(of: choice).map(source.title(of:)) ?? AIModels.picked(in: choice).map(AIModels.readable)
        if source.provider == .other { return model ?? source.name }
        return [source.name, model].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Looking who is there

    static let apps: [AIProvider] = [.claude, .codex, .openCode, .grokBuild, .antigravity, .muse]

    /// Asks the installed AI apps. This starts each of them for a moment, so it only happens when someone needs it.
    /// Whoever asks while it is under way waits for the same answer.
    func look() async {
        let task = lookWork ?? Task { await lookNow(Self.apps) }
        lookWork = task
        await task.value
        if lookWork == task { lookWork = nil }
    }

    private func lookNow(_ apps: [AIProvider]) async {
        for app in apps where way(of: app) == .off { markOff(app) }
        let apps = apps.filter { way(of: $0) != .off }
        guard home.api == nil, let core else { return hasLooked = true }
        let wanted =
            apps.map { ($0, nil as Login?) }
            + logins.map { (AIModels.provider(of: $0.kind), $0) }.filter { apps.contains($0.0) }
        await withTaskGroup(of: (AIProvider, Login?, AppInfo?).self) { group in
            for (provider, login) in wanted {
                let id = provider.rawValue + (login.map { ":\($0.id)" } ?? "")
                guard looking.insert(id).inserted else { continue }
                group.addTask { (provider, login, try? await core.app(kind: AIModels.kind(of: provider), login: login?.id)) }
            }
            for await (provider, login, info) in group { take(info, provider, login) }
        }
        await refreshAPIs(core)
        hasLooked = true
    }

    private func take(_ info: AppInfo?, _ provider: AIProvider, _ login: Login?) {
        looking.remove(provider.rawValue + (login.map { ":\($0.id)" } ?? ""))
        // Turned off while it was looked at.
        guard way(of: provider) != .off else { return markOff(provider) }
        var source = AISource(provider: provider, connection: login?.id, name: login?.name ?? provider.title)
        if let info {
            source.version = info.version
            source.isInstalled = info.installed
            source.isReady = info.ready
            source.problem = info.ready ? nil : info.problem?.text ?? say("Not ready")
            source.trouble = info.ready ? nil : info.problem.flatMap { AISource.Trouble($0.kind) }
            source.models = info.models.map {
                AISource.Model(
                    id: $0.id, name: $0.name, efforts: $0.efforts, defaultEffort: $0.defaultEffort, fast: $0.fast,
                    readsPictures: $0.readsPictures, canAct: $0.canAct, isDefault: $0.isDefault, isOlder: $0.isOlder)
            }
            if source.isReady { lostPick = dropPicks(from: source) ?? lostPick }
            source.take(info.usage)
            // An extra login is always a login.
            source.way = login == nil ? way(of: provider) : .signIn
            source.hasKey = login == nil && use(of: provider)?.keyEnd != nil
        } else {
            source.problem = say("Could not be checked")
        }
        put(source)
    }

    /// Said once, by whoever asked for the list.
    func takeLostPick() -> String? {
        defer { lostPick = nil }
        return lostPick
    }

    /// How much of a plan is used, as the last answer said.
    func take(_ usage: PlanUsage, for choice: AiChoice) {
        guard var source = source(of: choice), !source.isByKey, !source.isOff else { return }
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

    // MARK: Plan, key or off

    func use(of provider: AIProvider) -> AppUse? { uses.first { $0.kind == AIModels.kind(of: provider) } }

    func way(of provider: AIProvider) -> AISource.Way {
        switch use(of: provider)?.way {
        case .key: .key
        case .off: .off
        case .signIn, nil: .signIn
        }
    }

    /// Its models stay remembered, so old chats keep the names.
    private func markOff(_ provider: AIProvider) {
        var known = sources.filter { $0.provider == provider }
        if !known.contains(where: { $0.connection == nil }) { known.append(AISource(provider: provider, name: provider.title)) }
        for var source in known {
            (source.way, source.isReady, source.isUsedUp, source.usage, source.problem) = (.off, false, false, [], nil)
            source.trouble = nil
            put(source)
        }
    }

    /// From the next message on. On again it is as it was before.
    func setOn(_ isOn: Bool, _ provider: AIProvider) async {
        await setWay(isOn ? use(of: provider)?.beforeOff ?? .signIn : .off, provider)
    }

    func setWay(_ way: AppWay, _ provider: AIProvider) async {
        guard let core, use(of: provider)?.way != way else { return }
        try? await core.setAppWay(kind: AIModels.kind(of: provider), way: way)
        await changed(provider, core)
    }

    /// Throws when the service does not take the key. Then nothing has changed.
    func setKey(_ key: String, _ provider: AIProvider) async throws {
        let core = try opened()
        try await core.setAppKey(kind: AIModels.kind(of: provider), key: key)
        await changed(provider, core)
    }

    func removeKey(_ provider: AIProvider) async {
        guard let core else { return }
        try? await core.removeAppKey(kind: AIModels.kind(of: provider))
        await changed(provider, core)
    }

    func setOn(_ isOn: Bool, api id: String) async {
        guard let core else { return }
        try? await core.setApiOn(id: id, on: isOn)
        await refreshAPIs(core)
    }

    /// The other way can have other models and another default.
    private func changed(_ provider: AIProvider, _ core: Core) async {
        uses = (try? await core.appUses()) ?? uses
        if way(of: provider) == .off { return markOff(provider) }
        // One look that began before still has the old way.
        await lookWork?.value
        await lookNow([provider])
    }

    // MARK: Signing in

    /// The person is in the browser with the sign-in of an app.
    private(set) var signingIn: Set<AIProvider> = []
    /// Why the last sign-in did not work.
    private(set) var signInProblems: [AIProvider: String] = [:]

    /// Codex and Antigravity keep their logins themselves. For Grok Build the Keychain keeps it.
    func signIn(_ provider: AIProvider) async {
        guard let core, signingIn.insert(provider).inserted else { return }
        signInProblems[provider] = nil
        do { try await core.signIn(kind: AIModels.kind(of: provider), page: SignInTab()) } catch {
            if !stopped.contains(provider) { signInProblems[provider] = AICenter.words(error) }
        }
        stopped.remove(provider)
        signingIn.remove(provider)
        await lookWork?.value
        await lookNow([provider])
    }

    func signOut(_ provider: AIProvider) async {
        try? await core?.signOut(kind: AIModels.kind(of: provider))
        await lookWork?.value
        await lookNow([provider])
    }

    @ObservationIgnored private var stopped: Set<AIProvider> = []

    /// The code Google shows after the sign-in to Antigravity. Nil when it was taken.
    func giveCode(_ code: String, _ provider: AIProvider) -> String? {
        do { try core?.giveCode(kind: AIModels.kind(of: provider), code: code) } catch { return AICenter.words(error) }
        return nil
    }

    func stopSigningIn(_ provider: AIProvider) {
        guard signingIn.contains(provider) else { return }
        stopped.insert(provider)
        core?.stopSigningIn(kind: AIModels.kind(of: provider))
    }

    // MARK: New ones

    private static let knownKey = "knownAIApps"

    /// Apps that came with an update and that nobody saw yet. Told once, in Settings.
    static func newApps() -> [AIProvider] {
        // Before the list was kept there were these three.
        let known = Preferences.load(knownKey, [AIProvider.claude, .codex, .openCode])
        return apps.filter { !known.contains($0) }
    }

    static func rememberApps() { Preferences.save(apps, knownKey) }

    // MARK: Models that were added

    private func refreshAPIs(_ core: Core) async {
        apis = (try? await core.apis()) ?? []
        sources.removeAll { source in source.provider == .other && !apis.contains { $0.id == source.connection } }
        for api in apis {
            var source = AISource(provider: .other, connection: api.id, name: api.name, isReady: !api.models.isEmpty)
            source.place = Self.place(of: api.address)
            source.problem = api.models.isEmpty ? say("It has no model yet") : nil
            if api.off { (source.isReady, source.way) = (false, .off) }
            source.models = api.models.map {
                AISource.Model(id: $0.id, name: $0.id, readsPictures: $0.readsPictures ?? false, canAct: $0.canAct ?? true)
            }
            put(source)
        }
        sort()
    }

    /// Its words stay on this Mac or in the person's own network.
    static func isNear(_ source: AISource) -> Bool {
        source.place == say("On this Mac") || source.place == say("On your network")
    }

    static func place(of address: String) -> String {
        guard let host = URL(string: address)?.host()?.lowercased() else { return address }
        if host == "localhost" || host.hasPrefix("127.") || host == "::1" { return say("On this Mac") }
        let isNear =
            !host.contains(".") || host.hasSuffix(".local") || host.hasPrefix("192.168.") || host.hasPrefix("10.")
            || host.range(of: #"^172\.(1[6-9]|2\d|3[01])\."#, options: .regularExpression) != nil
        return isNear ? say("On your network") : host
    }

    func localApps() async -> [LocalApp] {
        guard let core else { return [] }
        return (try? await core.findLocalApps()) ?? []
    }

    func testAPI(address: String, key: String?) async throws -> TestReport {
        try await opened().testApi(style: nil, address: address, key: key, model: nil)
    }

    func addAPI(name: String, report: TestReport, address: String, key: String?) async throws {
        let core = try opened()
        _ = try await core.addApi(name: name, style: report.style ?? .openAi, address: address, key: key, models: report.models)
        await refreshAPIs(core)
    }

    func removeAPI(_ id: String) async {
        guard let core else { return }
        let wasNear = sources.first { $0.connection == id }.map(Self.isNear) ?? true
        try? await core.removeApi(id: id)
        await refreshAPIs(core)
        // One on this Mac stays the choice for work in the background, which then says that it is gone. Else that work would go
        // online with the next run.
        if settings?.defaultAi?.connection == id, !wasNear { changeSettings { $0.defaultAi = nil } }
    }

    func addLogin(_ provider: AIProvider, name: String, folder: URL) async throws {
        let core = try opened()
        _ = try await core.addLogin(kind: AIModels.kind(of: provider), name: name, folder: folder.path(percentEncoded: false))
        logins = try await core.logins()
        await look()
    }

    func removeLogin(_ id: String) async {
        guard let core else { return }
        try? await core.removeLogin(id: id)
        logins = (try? await core.logins()) ?? []
        sources.removeAll { $0.connection == id }
        sort()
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

extension AISource.Trouble {
    init?(_ kind: ProblemKind) {
        switch kind {
        case .notSignedIn: self = .signedOut
        case .notSafe: self = .notAvailable
        case .needsOpenCode: self = .needsOpenCode
        default: return nil
        }
    }
}

/// Opens the page of a sign-in in a tab, like a link from another app.
private final class SignInTab: SignInPage {
    func show(address: String) {
        guard let url = URL(string: address), url.scheme == "https" else { return }
        Task { @MainActor in NSApp.delegate?.application?(NSApp, open: [url]) }
    }
}
