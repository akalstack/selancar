import Foundation
import SelancarAI
import SelancarEngine
import Testing

@testable import Selancar

private final class LedEngine: BrowserEngine {
    var delegate: (any BrowserEngineDelegate)?
    var extensions: (any ExtensionEngine)? { nil }
    var passwords: (any PasswordEngine)? { nil }
    /// "none" for the way without a proxy.
    var ways: [String] = []
    func makePage() -> any PageEngine { BlankPage() }
    func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void) {
        ways.append(proxy.map { "\($0.server) \($0.name) \($0.password.value)" } ?? "none")
        done()
    }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
}

private final class ClosedKeys: KeyStorage, @unchecked Sendable {
    func read(id: String) -> String? { nil }
    func write(id: String, key: String) -> Bool { false }
    func remove(id: String) {}
}

struct ProxyTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "proxy-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "proxy.json") }
    private let keys = KeysInMemory()
    private let work = ProxyChoice(kind: .https, host: "proxy.example", port: 8443, name: "ann")

    private func proxy() -> ProfileProxy { ProfileProxy(file: file, id: "proxy.1", keys: keys) }

    @Test func `the engine hears of the proxy before its first page, also after a start`() async throws {
        try await proxy().change(to: work, password: "made-up")
        let engine = LedEngine()
        proxy().lead(engine)
        #expect(engine.ways == ["https://proxy.example:8443 ann made-up"])
    }

    @Test func `the password is only in the Keychain`() async throws {
        try await proxy().change(to: work, password: "made-up")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("made-up"))
        #expect("\(proxy().engineProxy!)".contains("made-up") == false)
        try await proxy().change(to: nil, password: nil)
        #expect(keys.read(id: "proxy.1") == nil && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func `a file that cannot be read leads nowhere, and not around the proxy`() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: file)
        let engine = LedEngine()
        proxy().lead(engine)
        #expect(engine.ways.first?.contains("unreadable.invalid") == true)
    }

    @Test func `nothing changes when the Keychain does not take the password`() async {
        let proxy = ProfileProxy(file: file, id: "proxy.1", keys: ClosedKeys())
        await #expect(throws: ProfileProxy.Problem.notKept) { try await proxy.change(to: work, password: "made-up") }
        #expect(!proxy.isOn && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func `the profile changes first, and its private windows after it`() async throws {
        let proxy = proxy(), profile = LedEngine(), hidden = LedEngine()
        proxy.lead(profile)
        proxy.lead(hidden)
        try await proxy.change(to: ProxyChoice(kind: .socks5, host: "sea.example", port: 1080, name: "ann"), password: nil)
        #expect(profile.ways == ["none", "socks5://sea.example:1080  "] && hidden.ways == profile.ways)
    }

    @Test(arguments: [
        ("socks5://sea.example:1080", EngineProxy.Kind.socks5, "sea.example", 1080),
        ("sea.example:3128", .http, "sea.example", 3128), ("  sea.example ", .http, "sea.example", 8080),
    ])
    func `a whole address can be pasted`(_ text: String, _ kind: EngineProxy.Kind, _ host: String, _ port: Int) {
        var choice = ProxyChoice()
        choice.read(text)
        #expect(choice == ProxyChoice(kind: kind, host: host, port: port) && choice.isComplete)
    }

    @Test func `what is no address is not taken`() {
        #expect(!ProxyChoice(host: "sea example").isComplete)
        #expect(!ProxyChoice(host: "sea.example/path").isComplete)
        #expect(!ProxyChoice(host: "sea.example", port: 70_000).isComplete)
    }

    @Test func `only an encrypted address can look up names`() {
        #expect(NameChoice.isServer("https://dns.example/dns-query"))
        #expect(NameChoice.isServer("https://dns.example/dns-query{?dns}"))
        #expect(!NameChoice.isServer("http://dns.example/dns-query") && !NameChoice.isServer("dns.example"))
        #expect(NameChoice.servers.values.allSatisfy(NameChoice.isServer))
    }
}
