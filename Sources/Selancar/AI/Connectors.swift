import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// A row of the list beside the input.
struct ConnectorChoice: Identifiable, Equatable {
    var id: String
    var name: String
    var detail: String
}

/// The connectors the person added, and how each of them is doing. The core runs the connections.
@Observable
final class Connectors {
    /// What one is doing right now. Nil is nothing.
    enum Work: Equatable { case looking, signingIn }

    @ObservationIgnored private unowned let center: AICenter
    @ObservationIgnored private unowned let host: ProfileAI
    private(set) var all: [Connector] = []
    private(set) var work: [String: Work] = [:]
    private(set) var problems: [String: String] = [:]
    private(set) var needSignIn: Set<String> = []
    /// Services that only let in apps they know. The person can enter what the service gave them.
    private(set) var needApp: Set<String> = []
    /// What they sent as their icon, after it was looked at.
    private(set) var pictures: [String: NSImage] = [:]
    private var folder: URL { center.shared.home.folder }

    init(center: AICenter, host: ProfileAI) {
        self.center = center
        self.host = host
    }

    /// "add_task" and "addTask" are for programs.
    static func title(of tool: ConnectorTool) -> String {
        guard tool.title.isEmpty else { return tool.title }
        let words = tool.name.replacing(/[_\-.]+/, with: " ").replacing(/([a-z])([A-Z])/) { "\($0.1) \($0.2.lowercased())" }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    func read(_ engine: Engine) async {
        all = (try? await engine.connectors()) ?? []
        for connector in all where pictures[connector.id] == nil {
            if let picture = ConnectorPicture.read(connector.id, in: folder) { pictures[connector.id] = picture }
        }
    }

    // MARK: Its icon

    /// The addresses in the reviewed list, and the entry of each.
    private var known: [String: String] {
        Dictionary(
            center.shared.skills.gallery.compactMap { item in
                if case .connector(let address, _, _, _, _) = item.what { (address, item.id) } else { nil }
            }, uniquingKeysWith: { first, _ in first })
    }

    /// Of one that is not here yet.
    func mark(name: String, address: String) -> ServiceMark {
        ServiceMark.connector(id: "", name: name, address: address, known: known, hasPicture: false)
    }

    func mark(of connector: Connector) -> ServiceMark {
        let address: String? = if case .web(let address, _) = connector.place { address } else { nil }
        return ServiceMark.connector(
            id: connector.id, name: connector.name, address: address, known: known, hasPicture: pictures[connector.id] != nil)
    }

    /// Only while the person adds or tests it. One whose icon ships with the app is not asked for any.
    private func fetchPicture(_ id: String, _ engine: Engine) async {
        guard let connector = self[id] else { return }
        if case .service = mark(of: connector) { return }
        guard let data = try? await engine.connectorIcon(id: id), self[id] != nil else { return }
        pictures[id] = ConnectorPicture.keep(data, for: id, in: folder)
    }

    subscript(id: String) -> Connector? { all.first { $0.id == id } }

    /// What the text means. Nothing is started for it.
    func understand(_ text: String) async throws -> [NewConnector] { try await center.open().readConnector(text: text) }

    func add(_ new: NewConnector) async throws -> String {
        let engine = try await center.open()
        let added = try await engine.addConnector(new: new)
        await read(engine)
        look(at: added.id)
        return added.id
    }

    func at(_ address: String) -> Connector? {
        all.first { if case .web(let known, _) = $0.place { known == address } else { false } }
    }

    /// From the Gallery: adds it, and the person signs in right away when it needs that. When the service refuses, or the
    /// person closes its page, nothing of it stays.
    /// - Returns: Why it could not be added.
    func connect(name: String, address: String, key: String = "") async -> String? {
        do {
            let engine = try await center.open()
            let headers = key.isEmpty ? [:] : ["Authorization": "Bearer \(key)"]
            let id = try await engine.addConnector(
                new: NewConnector(name: name, place: .web(address: address, headers: headers))
            ).id
            await read(engine)
            await lookNow(id)
            if needSignIn.contains(id), await signInNow(id, returnsToGallery: true) { await lookNow(id) }
            if isReady(id) {
                host.notify(Notice(text: say("\(self[id]?.name ?? name) is connected")))
                return nil
            }
            // It waits for what the person got from the service.
            if needApp.contains(id) { return nil }
            let words = problems[id] ?? say("The sign-in did not work.")
            remove(id)
            return words
        } catch { return AICenter.words(error) }
    }

    /// It answered, and nothing is missing.
    func isReady(_ id: String) -> Bool {
        work[id] == nil && problems[id] == nil && !needSignIn.contains(id) && !needApp.contains(id) && self[id]?.lookedAt != nil
    }

    func setInNewChats(_ id: String, _ isOn: Bool) {
        Task { [host, center] in
            defer { keep(host, center) }
            guard let engine = try? await center.open() else { return }
            try? await engine.setConnectorInNewChats(id: id, on: isOn)
            await read(engine)
        }
    }

    /// The connector stays, and the person can sign in again.
    func signOut(_ id: String) {
        Task { [host, center] in
            defer { keep(host, center) }
            guard let engine = try? await center.open() else { return }
            try? await engine.signOutOfConnector(id: id)
            problems[id] = nil
            needSignIn.insert(id)
            await read(engine)
        }
    }

    /// Connects anew and reads what it can do.
    func look(at id: String) {
        guard work[id] == nil else { return }
        // Before the task begins, so nobody starts it twice.
        work[id] = .looking
        Task { [host, center] in
            defer { keep(host, center) }
            work[id] = nil
            await lookNow(id)
        }
    }

    /// Where it stopped: it looks, and the person signs in when that is what is missing.
    func goOn(_ id: String) async {
        await lookNow(id)
        guard needSignIn.contains(id), work[id] == nil, await signInNow(id, returnsToGallery: true) else { return }
        await lookNow(id)
    }

    private func lookNow(_ id: String) async {
        guard work[id] == nil else { return }
        work[id] = .looking
        defer { work[id] = nil }
        do {
            let engine = try await center.open()
            let report = try await engine.lookAtConnector(id: id)
            problems[id] = report.needsSignIn ? nil : report.problem
            if report.needsSignIn { needSignIn.insert(id) } else { needSignIn.remove(id) }
            await read(engine)
            if !report.needsSignIn, report.problem == nil { await fetchPicture(id, engine) }
        } catch { problems[id] = AICenter.words(error) }
    }

    func remove(_ id: String) {
        Task { [host, center] in
            defer { keep(host, center) }
            guard let engine = try? await center.open() else { return }
            try? await engine.removeConnector(id: id)
            (problems[id], work[id]) = (nil, nil)
            needSignIn.remove(id)
            needApp.remove(id)
            pictures[id] = nil
            ConnectorPicture.remove(id, in: folder)
            await read(engine)
        }
    }

    /// The person signs in on the service's own page, in a tab like any other.
    func signIn(_ id: String) {
        guard work[id] == nil else { return }
        Task { [host, center] in
            defer { keep(host, center) }
            guard await signInNow(id, returnsToGallery: true) else { return }
            look(at: id)
            host.notify(Notice(text: say("Signed in to \(self[id]?.name ?? say("the app"))")))
        }
    }

    /// - Parameter returnsToGallery: Goes back there when the person is still at the sign-in. A card in a chat has its own place.
    private func signInNow(_ id: String, returnsToGallery: Bool = false) async -> Bool {
        work[id] = .signingIn
        problems[id] = nil
        defer { work[id] = nil }
        var tab: TabID?
        do {
            let engine = try await center.open()
            let address = try await engine.beginConnectorSignIn(id: id)
            if let url = URL(string: address), ["https", "http"].contains(url.scheme), let shell = host.window() {
                tab = shell.store.open(url, from: .pointer)
            }
            let watch = tab.map { tab in
                Task { [host, center] in
                    // Whoever closes the page of the sign-in does not want it any more.
                    while !Task.isCancelled, host.shell(of: tab) != nil { try? await Task.sleep(for: .milliseconds(400)) }
                    if !Task.isCancelled { center.engine?.cancelConnectorSignIn(id: id) }
                }
            }
            defer { watch?.cancel() }
            try await engine.finishConnectorSignIn(id: id)
            needSignIn.remove(id)
            needApp.remove(id)
            if returnsToGallery, let tab, let shell = host.shell(of: tab), shell.store.activeID == tab,
                shell.store.tabs.tabs.contains(where: { $0.url?.isGallery == true })
            {
                shell.openGallery()
            }
        } catch {
            problems[id] = AICenter.words(error)
            if case EngineError.Problem(let problem) = error, problem.kind == .needsClientId { needApp.insert(id) }
        }
        if let tab {
            Task { [host] in
                defer { keep(host) }; await closeReturn(tab)
            }
        }
        return problems[id] == nil
    }

    struct SetUpProblem: Error { var words: String }

    /// From a card in a chat: adds it, signs in and tests it, one after the other. Nothing stays when it does not work.
    func setUp(name: String, address: String, key: String) async -> Result<Connector, SetUpProblem> {
        var added: String?
        do {
            let engine = try await center.open()
            let headers = key.isEmpty ? [:] : ["Authorization": "Bearer \(key)"]
            let id = try await engine.addConnector(
                new: NewConnector(name: name, place: .web(address: address, headers: headers))
            ).id
            added = id
            await read(engine)
            var report = try await engine.lookAtConnector(id: id)
            if report.needsSignIn {
                guard await signInNow(id) else { throw SetUpProblem(words: problems[id] ?? say("The sign-in did not work.")) }
                report = try await engine.lookAtConnector(id: id)
            }
            if let problem = report.problem { throw SetUpProblem(words: problem) }
            await read(engine)
            guard !report.needsSignIn, let connector = self[id] else {
                throw SetUpProblem(words: say("The sign-in did not work."))
            }
            return .success(connector)
        } catch {
            if let added { remove(added) }
            return .failure((error as? SetUpProblem) ?? SetUpProblem(words: AICenter.words(error)))
        }
    }

    /// The last page only says that it can be closed. It may arrive a moment after the answer did.
    private func closeReturn(_ tab: TabID) async {
        for _ in 0..<30 {
            guard let store = host.shell(of: tab)?.store, let url = store.tabs[tab]?.url else { return }
            if url.host() == "127.0.0.1", url.path() == "/callback" { return store.close(tab, from: .pointer) }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func cancelSignIn(_ id: String) { center.engine?.cancelConnectorSignIn(id: id) }

    var returnAddress: String { center.engine?.connectorReturnAddress() ?? "" }

    func setApp(_ id: String, clientID: String, secret: String) {
        Task { [host, center] in
            defer { keep(host, center) }
            do {
                try await center.open().setConnectorApp(id: id, clientId: clientID, secret: secret.isEmpty ? nil : secret)
                signIn(id)
            } catch { problems[id] = AICenter.words(error) }
        }
    }

    /// One short line that says how it is.
    func words(for connector: Connector) -> String {
        let id = connector.id
        switch work[id] {
        case .looking: return say("Connecting…")
        case .signingIn: return say("Waiting for you to sign in")
        case nil: break
        }
        if needSignIn.contains(id) { return say("Sign in to use it") }
        if let problem = problems[id] { return problem }
        guard connector.lookedAt != nil else { return say("Not tested yet") }
        return say(connector.tools.count, "1 tool", "\(connector.tools.count) tools")
    }

    static func place(of connector: Connector) -> String {
        switch connector.place {
        case .program(let command, let args, _): ([command] + args).joined(separator: " ")
        case .web(let address, _): address
        }
    }
}

extension ShellModel {
    /// Of the chat in view, or for the one that begins with the next question.
    var connectorIDs: [String] { (view != .start ? chat?.connectors : nil) ?? self.input?.connectors ?? usualConnectors }

    /// What a new chat begins with. Nothing, until the person says so for a connector.
    var usualConnectors: [String] {
        guard ai.isOn(.connectors) else { return [] }
        return center?.connectors.all.filter(\.inNewChats).map(\.id) ?? []
    }

    /// Without those that were removed.
    var chosenConnectors: [ConnectorChoice] {
        guard ai.isOn(.connectors) else { return [] }
        let ids = connectorIDs
        return ids.isEmpty ? [] : connectorChoices.filter { ids.contains($0.id) }
    }

    var connectorChoices: [ConnectorChoice] {
        guard let connectors = center?.connectors else { return [] }
        return connectors.all.map { ConnectorChoice(id: $0.id, name: $0.name, detail: connectors.words(for: $0)) }
    }

    /// The list stays open, so several can be chosen.
    func toggle(_ choice: ConnectorChoice) {
        var ids = connectorIDs.filter { $0 != choice.id }
        if ids.count == connectorIDs.count { ids.append(choice.id) }
        withAnimation(motion.fade) {
            if view != .start, let chat, let core = chats?.core {
                core.setConnectors(ids, for: chat.id)
            } else {
                self.input?.connectors = ids
            }
        }
    }
}
