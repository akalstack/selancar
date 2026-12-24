import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// What the person wrote down for a profile. The password is in the Keychain.
struct ProxyChoice: Codable, Equatable {
    var kind = EngineProxy.Kind.http
    var host = ""
    var port = 8080
    var name = ""

    /// Also takes a whole address, such as "socks5://proxy.example:1080".
    mutating func read(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("://") || text.contains(":"),
            let parts = URLComponents(string: text.contains("://") ? text : "none://\(text)"), let host = parts.host,
            !host.isEmpty
        else { return host = text }
        self.host = host
        if let kind = parts.scheme.flatMap({ EngineProxy.Kind(rawValue: $0.lowercased()) }) { self.kind = kind }
        if let port = parts.port { self.port = port }
    }

    var isComplete: Bool {
        !host.isEmpty && (1...65535).contains(port)
            && host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }
}

/// The proxy of one profile. Its private windows use it too.
@Observable
final class ProfileProxy {
    enum Problem: Error, Equatable { case notKept }

    /// Nil goes straight to the network.
    private(set) var choice: ProxyChoice?
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let id: String
    @ObservationIgnored private let keys: any KeyStorage
    @ObservationIgnored private var engines: [() -> (any BrowserEngine)?] = []

    init(file: URL?, id: String, keys: any KeyStorage) {
        (self.file, self.id, self.keys) = (file, id, keys)
        guard let file, let data = try? Data(contentsOf: file) else { return }
        // One that cannot be read leads nowhere. Going around it would be worse.
        choice = (try? JSONDecoder().decode(ProxyChoice.self, from: data)) ?? ProxyChoice(host: "unreadable.invalid", port: 9)
    }

    /// Tests and scripts never touch the Keychain.
    static func of(_ profile: Profile, folder: URL?) -> ProfileProxy {
        let isReal = folder != nil && !AppFolders.isApart
        return ProfileProxy(
            file: folder?.appending(path: "proxy.json"), id: "proxy.\(profile.id.value)",
            keys: isReal ? KeychainKeys(service: "com.akalstack.selancar.proxies", label: "Selancar proxy") : KeysInMemory())
    }

    var isOn: Bool { choice != nil }
    var hasPassword: Bool { choice.map { !$0.name.isEmpty } == true && keys.read(id: id) != nil }

    var engineProxy: EngineProxy? { choice.map { proxy($0, password: nil) } }

    /// - Parameter password: Nil for the one that is kept.
    func proxy(_ choice: ProxyChoice, password: String?) -> EngineProxy {
        let password = choice.name.isEmpty || choice.kind == .socks5 ? "" : password ?? keys.read(id: id) ?? ""
        return EngineProxy(kind: choice.kind, host: choice.host, port: choice.port, name: choice.name, password: Secret(password))
    }

    /// Before its first page.
    func lead(_ engine: any BrowserEngine) {
        engines.removeAll { $0() == nil }
        engines.append { [weak engine] in engine }
        // Without one it has to hear it too: the last time there may have been one.
        engine.setProxy(engineProxy) {}
    }

    /// Returns when nothing goes the old way any more.
    /// - Parameter password: Nil keeps the one there is.
    func change(to new: ProxyChoice?, password: String?) async throws(Problem) {
        var new = new
        if new?.kind == .socks5 { new?.name = "" }
        if new == nil || new?.name.isEmpty == true {
            keys.remove(id: id)
        } else if let password {
            guard keys.write(id: id, key: password) else { throw .notKept }
        }
        if let file {
            do {
                if let new {
                    try FileManager.default.createDirectory(
                        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try JSONEncoder().encode(new).write(to: file, options: .atomic)
                } else if FileManager.default.fileExists(atPath: file.path) {
                    try FileManager.default.removeItem(at: file)
                }
            } catch { throw .notKept }
        }
        choice = new
        // The one of the profile first. Its private windows share the network with it.
        for engine in engines.compactMap({ $0() }) {
            await withCheckedContinuation { waiting in engine.setProxy(engineProxy) { waiting.resume() } }
        }
    }

    func forget() { keys.remove(id: id) }

    // MARK: Test

    enum Answer: Equatable { case works, wrongPassword, silent(String) }

    /// Opens one page through it, without cookies and without keeping anything.
    static func test(_ proxy: EngineProxy, with address: URL = URL(string: "https://example.com/")!) async -> Answer {
        let settings = URLSessionConfiguration.ephemeral
        settings.proxyConfigurations = [proxy.configuration]
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 20
        let session = URLSession(configuration: settings)
        defer { session.invalidateAndCancel() }
        do {
            let (_, response) = try await session.data(from: address)
            return (response as? HTTPURLResponse)?.statusCode == 407 ? .wrongPassword : .works
        } catch {
            let code = (error as NSError).code
            // What macOS says when a proxy wants a name or another password.
            let isRefused = code == URLError.userAuthenticationRequired.rawValue || code == 311
            return isRefused ? .wrongPassword : .silent(error.localizedDescription)
        }
    }
}
