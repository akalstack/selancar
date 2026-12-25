import AppKit
import SelancarAI
import SelancarCore

/// The AI apps on this Mac that the person let into Selancar: Settings shows them, and the first connection of each asks
/// with one card. What they do is in their chats.
@Observable
final class OtherApps {
    @ObservationIgnored unowned let shared: AICore
    private(set) var all: [OutsideApp] = []
    private(set) var hasRead = false
    /// The first card of an app, one after the other.
    private(set) var asks: [OutsideAsk] = []
    /// Known apps that are on this Mac, with the program of those that have a command.
    private(set) var found: [String: String?] = [:]
    var problem: String?

    @ObservationIgnored weak var windows: WindowCenter?
    @ObservationIgnored private var core: Core?
    /// The person's own settings files. A test has a folder of its own.
    @ObservationIgnored let connector: AppConnector?

    init(shared: AICore) {
        self.shared = shared
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/selancar-mcp")
        let home =
            LaunchOptions.usesScratch
            ? shared.home.folder.appending(path: "home") : FileManager.default.homeDirectoryForCurrentUser
        // A build without a bundle has no program to start.
        connector =
            FileManager.default.isExecutableFile(atPath: helper.path) && !shared.home.isPrivate
            ? AppConnector(
                home: home, copies: shared.home.folder.appending(path: "other-apps/before"),
                helper: helper.path(percentEncoded: false)) : nil
    }

    var isAvailable: Bool { connector != nil }
    var ask: OutsideAsk? { asks.first }

    /// Lets apps in, when there are any.
    func begin(_ core: Core) async {
        guard let connector else { return }
        self.core = core
        let door = OutsideDoor { [weak self] news in Task { @MainActor in self?.hear(news) } }
        do { try await core.openDoor(bridge: connector.helper, team: OutsideDoor.ownTeam, watcher: door) } catch {
            problem = AICenter.words(error)
        }
        await read()
    }

    func forget() {
        (core, all, asks, hasRead) = (nil, [], [], false)
        windows?.showAsk()
    }

    private func hear(_ news: OutsideDoor.OutsideNews) {
        switch news {
        case .asks(let ask):
            guard !asks.contains(where: { $0.app == ask.app }) else { return }
            asks.append(ask)
            News.tell(ask.name, say("Wants to work in Selancar"))
            // One that is open stays until it is answered.
            if asks.count == 1 { windows?.showAsk() }
        case .asksNoMore(let app):
            guard asks.contains(where: { $0.app == app }) else { return }
            asks.removeAll { $0.app == app }
            windows?.showAsk()
        case .wakes(let profile): windows?.wake(profile)
        case .changed: Task { await read() }
        }
    }

    private func read() async {
        guard let core, let all = try? await core.outsideApps() else { return }
        self.all = all
        hasRead = true
    }

    func app(_ id: String) -> OutsideApp? { all.first { $0.id == id } }

    // MARK: The first card

    func answer(_ ask: OutsideAsk, profile: String?, mode: AIMode) {
        asks.removeAll { $0.app == ask.app }
        Task {
            try? await core?.answerOutside(app: ask.app, profile: profile, mode: mode)
            await read()
        }
    }

    // MARK: Connecting

    /// Which known apps are on this Mac. Nothing of them is started.
    func look() async {
        var found: [String: String?] = [:]
        for app in KnownApp.all {
            if let provider = app.provider {
                if let program = await core?.installedProgram(kind: AIModels.kind(of: provider)) { found[app.id] = program }
            } else if let bundle = app.bundle, NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil {
                found[app.id] = .some(nil)
            }
        }
        self.found = found
    }

    /// Known apps that could be connected now.
    var offered: [KnownApp] {
        KnownApp.all.filter { app in found[app.id] != nil && !all.contains { $0.known == app.id } }
    }

    /// A place for an app, and what has to change in it. Nothing is changed yet.
    func prepare(_ name: String, _ known: KnownApp?) async -> (app: OutsideApp, change: AppChange?, words: String)? {
        guard let core, let connector else { return nil }
        do {
            let app = try await core.addOutside(name: name, known: known?.id)
            await read()
            let pass = core.outsidePass(app: app.id)
            return (
                app, known.flatMap { connector.change(for: $0, program: found[$0.id] ?? nil, pass: pass) },
                connector.words(pass: pass)
            )
        } catch {
            problem = AICenter.words(error)
            return nil
        }
    }

    /// - Returns: Why it did not work.
    func connect(_ app: OutsideApp, _ change: AppChange) async -> String? {
        guard let core, let connector else { return say("AI is turned off.") }
        do {
            try await connector.add(change, pass: core.outsidePass(app: app.id))
            return nil
        } catch { return error.words }
    }

    /// Out of the other app too, when Selancar put it there.
    /// - Returns: False when the entry in the other app is still there. It leads nowhere then.
    @discardableResult
    func remove(_ app: OutsideApp) async -> Bool {
        guard let core, let connector else { return false }
        var isOut = true
        if let known = KnownApp.of(app.known) {
            isOut = await connector.remove(known, program: found[known.id] ?? nil, pass: core.outsidePass(app: app.id))
        }
        do { try await core.removeOutside(app: app.id) } catch { problem = AICenter.words(error) }
        await read()
        return isOut
    }

    /// It was never put into the other app.
    func drop(_ app: OutsideApp) async {
        try? await core?.removeOutside(app: app.id)
        await read()
    }

    /// With one profile there is nothing to say about it.
    var hasProfiles: Bool { (windows?.profiles.all.count ?? 1) > 1 }

    func change(_ id: String, _ body: (inout OutsideApp) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        body(&all[index])
        let new = all[index]
        Task {
            try? await core?.changeOutside(new: new)
            await read()
        }
    }

    func allowStranger(_ id: String) {
        Task {
            try? await core?.allowStranger(app: id)
            await read()
        }
    }

    /// The text for an app without a button here.
    func words(for app: OutsideApp) -> String? { core.flatMap { connector?.words(pass: $0.outsidePass(app: app.id)) } }
}
