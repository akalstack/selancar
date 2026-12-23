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

    func read(_ engine: Engine) async { all = (try? await engine.connectors()) ?? [] }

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

    func has(address: String) -> Bool {
        all.contains { if case .web(let known, _) = $0.place { known == address } else { false } }
    }

    /// Signing in, or what is still missing, is said beside it in Settings.
    /// - Returns: Why it could not be added.
    func addFromGallery(name: String, address: String, key: String) async -> String? {
        do {
            let headers = key.isEmpty ? [:] : ["Authorization": "Bearer \(key)"]
            _ = try await add(NewConnector(name: name, place: .web(address: address, headers: headers)))
            return nil
        } catch { return AICenter.words(error) }
    }

    /// Connects anew and reads what it can do.
    func look(at id: String) {
        guard work[id] == nil else { return }
        work[id] = .looking
        Task { [host, center] in
            defer { keep(host, center) }
            defer { work[id] = nil }
            do {
                let engine = try await center.open()
                let report = try await engine.lookAtConnector(id: id)
                problems[id] = report.needsSignIn ? nil : report.problem
                if report.needsSignIn { needSignIn.insert(id) } else { needSignIn.remove(id) }
                await read(engine)
            } catch { problems[id] = AICenter.words(error) }
        }
    }

    func remove(_ id: String) {
        Task { [host, center] in
            defer { keep(host, center) }
            guard let engine = try? await center.open() else { return }
            try? await engine.removeConnector(id: id)
            (problems[id], work[id]) = (nil, nil)
            needSignIn.remove(id)
            needApp.remove(id)
            await read(engine)
        }
    }

    /// The person signs in on the service's own page, in a tab like any other.
    func signIn(_ id: String) {
        guard work[id] == nil else { return }
        Task { [host, center] in
            defer { keep(host, center) }
            guard await signInNow(id) else { return }
            look(at: id)
            host.notify(Notice(text: "Signed in to \(self[id]?.name ?? "the connector")"))
        }
    }

    private func signInNow(_ id: String) async -> Bool {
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
            try await engine.finishConnectorSignIn(id: id)
            needSignIn.remove(id)
            needApp.remove(id)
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
                guard await signInNow(id) else { throw SetUpProblem(words: problems[id] ?? "The sign-in did not work.") }
                report = try await engine.lookAtConnector(id: id)
            }
            if let problem = report.problem { throw SetUpProblem(words: problem) }
            await read(engine)
            guard !report.needsSignIn, let connector = self[id] else { throw SetUpProblem(words: "The sign-in did not work.") }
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
        case .looking: return "Connecting…"
        case .signingIn: return "Waiting for you to sign in"
        case nil: break
        }
        if needSignIn.contains(id) { return "Sign in to use it" }
        if let problem = problems[id] { return problem }
        guard connector.lookedAt != nil else { return "Not tested yet" }
        return connector.tools.count == 1 ? "1 tool" : "\(connector.tools.count) tools"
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
    var connectorIDs: [String] { (view != .start ? chat?.connectors : nil) ?? self.input?.connectors ?? [] }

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
