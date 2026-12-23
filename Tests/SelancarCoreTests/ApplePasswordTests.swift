import Foundation
import Testing

@testable import SelancarCore

/// Against Tools/demo/apple_helper.py, which has its own mathematics. The real one is never started here.
@Suite struct ApplePasswordTests {
    private static let demo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Tools/demo/apple_helper.py")

    private struct Pretend {
        let file = FileManager.default.temporaryDirectory.appending(path: "selancar-\(UUID().uuidString).json")
        let helper: AppleHelper

        init(base64: Bool = true, lies: Bool = false) throws {
            let logins: [[String: Any]] = [
                ["name": "ann", "password": "one", "sites": ["tides.example"], "code": "123456"],
                ["name": "ben", "password": "two", "sites": ["www.tides.example", "https://sign.tides.example/in"]],
                ["name": "eve", "password": "three", "sites": ["tides-login.example"]],
            ]
            try JSONSerialization.data(withJSONObject: ["logins": logins, "base64": base64, "lies": lies]).write(to: file)
            helper = AppleHelper(program: URL(filePath: "/usr/bin/python3"), arguments: ["-B", demo.path, file.path])
        }

        func state() throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        }
        func code() throws -> String { try #require(try state()["code"] as? String) }
        func pair() async throws {
            try await helper.showCode()
            try await helper.pair(code: code())
        }
    }

    @Test(arguments: [true, false]) func `with the six digits both sides agree`(base64: Bool) async throws {
        let pretend = try Pretend(base64: base64)
        await #expect(throws: AppleHelper.Problem.needsCode) { try await pretend.helper.logins(for: "tides.example") }
        try await pretend.pair()
        #expect(try pretend.state()["browser"] as? String == "Selancar")
        let found = try await pretend.helper.logins(for: "tides.example")
        #expect(found.map(\.username) == ["ann"], "only what was saved for exactly this site")
        #expect(try await pretend.helper.password(of: found[0], for: "tides.example") == "one")
    }

    @Test func `other digits open nothing, and new ones do`() async throws {
        let pretend = try Pretend()
        try await pretend.helper.showCode()
        let wrong = try pretend.code() == "000000" ? "000001" : "000000"
        await #expect(throws: AppleHelper.Problem.wrongCode) { try await pretend.helper.pair(code: wrong) }
        await #expect(throws: AppleHelper.Problem.needsCode) { try await pretend.helper.pair(code: pretend.code()) }
        #expect(await !pretend.helper.isPaired)
        try await pretend.pair()
        #expect(await pretend.helper.isPaired)
    }

    @Test func `a program that only claims to know the digits is not believed`() async throws {
        let pretend = try Pretend(lies: true)
        await #expect(throws: AppleHelper.Problem.failed) { try await pretend.pair() }
        #expect(await !pretend.helper.isPaired)
    }

    @Test func `a password is never asked for on another site`() async throws {
        let pretend = try Pretend()
        try await pretend.pair()
        let login = AppleLogin(username: "ann", sites: ["tides.example"])
        #expect(try await pretend.helper.password(of: login, for: "tides-login.example") == nil)
        #expect((try pretend.state()["log"] as? [Any])?.isEmpty == true)
    }

    @Test func `saving hands it over, and codes come from there`() async throws {
        let pretend = try Pretend()
        try await pretend.pair()
        try await pretend.helper.save("cleo", "four", for: "new.example")
        #expect(try await pretend.helper.logins(for: "new.example").map(\.username) == ["cleo"])
        #expect(try await pretend.helper.code(for: "tides.example")?.code == "123456")
        #expect(try await pretend.helper.code(for: "new.example") == nil)
    }

    @Test func `what macOS ends at once is not available, and nothing else breaks`() async {
        for program in ["/usr/bin/false", "/nowhere/helper"] {
            let helper = AppleHelper(program: URL(filePath: program))
            await #expect(throws: AppleHelper.Problem.notAvailable) { try await helper.check() }
            await #expect(throws: AppleHelper.Problem.notAvailable) { try await helper.showCode() }
        }
        await #expect(throws: AppleHelper.Problem.notAvailable) { try await AppleHelper(program: nil).check() }
    }

    @Test func `one that says nothing is not waited for forever`() async {
        let helper = AppleHelper(program: URL(filePath: "/bin/sleep"), arguments: ["30"], patience: .milliseconds(100))
        await #expect(throws: AppleHelper.Problem.notAvailable) { try await helper.check() }
    }

    @Test(arguments: [
        ("tides.example", "tides.example", true), ("https://Tides.example/in", "tides.example", true),
        ("www.tides.example", "tides.example", false), ("tides.example", "sign.tides.example", false),
        ("tides.example.evil.example", "tides.example", false), ("", "", false),
    ])
    func `only the exact site counts`(saved: String, host: String, belongs: Bool) {
        #expect(AppleLogin(username: "", sites: [saved]).belongs(to: host) == belongs)
    }

    @Test func `answers in pieces are put together, and endless ones end it`() throws {
        var frames = AppleFrames()
        let both = AppleMessages.frame(Data("one".utf8)) + AppleMessages.frame(Data("two".utf8))
        #expect(frames.add(both.prefix(5)) == [])
        #expect(frames.add(both.dropFirst(5)) == [Data("one".utf8), Data("two".utf8)])
        #expect(frames.add(Data([255, 255, 255, 127])) == nil)
    }

    @Test func `large numbers calculate like small ones`() {
        let modulus = Remainders(modulus: BigNumber(parts: [0xFFFF_FFFF_FFFF_FFC5]))
        // 3^(2^64 - 59 - 1) is 1, as 2^64 - 59 is a prime number.
        #expect(modulus.power(BigNumber([3]), BigNumber(parts: [0xFFFF_FFFF_FFFF_FFC4])) == BigNumber([1]))
        #expect(modulus.product(BigNumber(parts: [1 << 63]), BigNumber([4])) == BigNumber([118]))
        #expect(BigNumber([0, 0, 1, 0]).bytes == Data([1, 0]) && BigNumber([1]).bytes(count: 3) == Data([0, 0, 1]))
    }

    @Test func `what was agreed on cannot be printed`() async throws {
        let pairing = ApplePairing(usesBase64: true)
        let session = AppleSession(name: "made-up", usesBase64: true, key: .init(size: .bits128))
        #expect("\(session)" == "•••" && !String(reflecting: session).contains("made-up"))
        #expect(pairing.name != ApplePairing(usesBase64: true).name)
    }
}
